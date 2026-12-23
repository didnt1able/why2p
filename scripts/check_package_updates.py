#!/usr/bin/env python3
"""Check upstream versions for the AppImage builder and apply major updates.

i2pd historically used 2.X.0 tags where X is the major release, so any bump of
the first or second numeric component is treated as significant. Patch-only
bumps (third component and beyond, including 3.0.0.1) are ignored.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Callable, Iterable

ROOT = Path(__file__).resolve().parents[1]
VERSIONS_FILE = ROOT / "packaging" / "versions.env"
GO_MOD = ROOT / "backend" / "go.mod"
PUBSPEC = ROOT / "frontend" / "pubspec.yaml"
USER_AGENT = "why2p-package-update-checker"

FetchFn = Callable[[str], bytes]


class UpdateCheckError(RuntimeError):
    """Raised when version data cannot be fetched or parsed."""


@dataclass(frozen=True)
class Version:
    parts: tuple[int, ...]
    raw: str

    def padded(self, width: int) -> tuple[int, ...]:
        if len(self.parts) >= width:
            return self.parts
        return self.parts + (0,) * (width - len(self.parts))


@dataclass
class Update:
    name: str
    kind: str
    current: str
    latest: str
    significant: bool
    reason: str
    extra: dict = field(default_factory=dict)


def parse_version(value: str) -> Version:
    raw = (value or "").strip()
    if not raw:
        raise UpdateCheckError("empty version string")
    cleaned = raw[1:] if raw[:1] in {"v", "V"} else raw
    if cleaned.lower().startswith("go"):
        cleaned = cleaned[2:]
    match = re.fullmatch(r"(\d+(?:\.\d+)*)", cleaned)
    if not match:
        raise UpdateCheckError(f"unrecognized version: {value!r}")
    parts = tuple(int(piece) for piece in match.group(1).split("."))
    return Version(parts=parts, raw=raw)


def compare_versions(left: str, right: str) -> int:
    a = parse_version(left)
    b = parse_version(right)
    width = max(len(a.parts), len(b.parts))
    ap = a.padded(width)
    bp = b.padded(width)
    return (ap > bp) - (ap < bp)


def i2pd_is_significant(current: str, latest: str) -> bool:
    """Return True when i2pd's major line moved.

    For 2.X.0 tags, X is the project's major release number, so 2.58.0 -> 2.59.0
    is significant. The same first/second-component rule applies to 3.x tags.
    """
    if compare_versions(latest, current) <= 0:
        return False
    cur = parse_version(current).padded(2)
    new = parse_version(latest).padded(2)
    return new[0] > cur[0] or new[1] > cur[1]


def toolchain_is_significant(current: str, latest: str) -> bool:
    """Go and Flutter rebuilds trigger on a new major or minor release."""
    if compare_versions(latest, current) <= 0:
        return False
    cur = parse_version(current).padded(2)
    new = parse_version(latest).padded(2)
    return (new[0], new[1]) > (cur[0], cur[1])


def semver_is_significant(current: str, latest: str) -> bool:
    """Major bumps are significant. For 0.x packages, a minor bump is too."""
    if compare_versions(latest, current) <= 0:
        return False
    cur = parse_version(current)
    new = parse_version(latest)
    cur_major = cur.parts[0]
    new_major = new.parts[0]
    if new_major > cur_major:
        return True
    if cur_major == 0:
        cur_minor = cur.parts[1] if len(cur.parts) > 1 else 0
        new_minor = new.parts[1] if len(new.parts) > 1 else 0
        return new_minor > cur_minor
    return False


def default_fetch(url: str) -> bytes:
    headers = {"User-Agent": USER_AGENT, "Accept": "application/json"}
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token and "api.github.com" in url:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.read()
    except urllib.error.HTTPError as exc:
        raise UpdateCheckError(f"HTTP {exc.code} fetching {url}") from exc
    except urllib.error.URLError as exc:
        raise UpdateCheckError(f"failed to fetch {url}: {exc.reason}") from exc


def fetch_json(url: str, fetch: FetchFn) -> object:
    try:
        payload = fetch(url)
    except UpdateCheckError:
        raise
    except Exception as exc:  # pragma: no cover - defensive
        raise UpdateCheckError(f"failed to fetch {url}: {exc}") from exc
    try:
        return json.loads(payload.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise UpdateCheckError(f"invalid JSON from {url}") from exc


def load_versions_env(path: Path = VERSIONS_FILE) -> dict[str, str]:
    if not path.is_file():
        raise UpdateCheckError(f"missing version manifest: {path}")
    values: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "=" not in stripped:
            continue
        key, value = stripped.split("=", 1)
        values[key.strip()] = value.strip()
    required = ("I2PD_VERSION", "GO_VERSION", "FLUTTER_VERSION")
    missing = [key for key in required if not values.get(key)]
    if missing:
        raise UpdateCheckError(f"version manifest missing {', '.join(missing)}")
    return values


def write_versions_env(values: dict[str, str], path: Path = VERSIONS_FILE) -> None:
    existing = path.read_text(encoding="utf-8") if path.is_file() else ""
    keys_written: set[str] = set()
    lines: list[str] = []
    for line in existing.splitlines():
        stripped = line.strip()
        if stripped and not stripped.startswith("#") and "=" in stripped:
            key = stripped.split("=", 1)[0].strip()
            if key in values:
                lines.append(f"{key}={values[key]}")
                keys_written.add(key)
                continue
        lines.append(line)
    for key, value in values.items():
        if key not in keys_written:
            lines.append(f"{key}={value}")
    text = "\n".join(lines).rstrip() + "\n"
    path.write_text(text, encoding="utf-8")


def parse_go_mod(text: str) -> tuple[str, list[tuple[str, str]]]:
    go_version = ""
    requires: list[tuple[str, str]] = []
    in_require = False
    for raw in text.splitlines():
        line = raw.split("//", 1)[0].strip()
        if not line:
            continue
        if line.startswith("go "):
            go_version = line.split()[1]
            continue
        if line == "require (":
            in_require = True
            continue
        if in_require and line == ")":
            in_require = False
            continue
        if in_require or line.startswith("require "):
            parts = line.replace("require ", "", 1).split()
            if len(parts) >= 2:
                requires.append((parts[0], parts[1]))
    if not go_version:
        raise UpdateCheckError("backend/go.mod is missing a go directive")
    return go_version, requires


def parse_pubspec(text: str) -> list[tuple[str, str, str]]:
    """Return (section, name, constraint) for hosted dependencies."""
    deps: list[tuple[str, str, str]] = []
    section = ""
    in_deps = False
    current_name = ""
    for raw in text.splitlines():
        if re.match(r"^[A-Za-z0-9_]+:\s*$", raw):
            section = raw.split(":", 1)[0]
            in_deps = section in {"dependencies", "dev_dependencies"}
            current_name = ""
            continue
        if not in_deps:
            continue
        match = re.match(r"^  ([A-Za-z0-9_]+):\s*(.*)$", raw)
        if match:
            current_name = match.group(1)
            value = match.group(2).strip().strip("'\"")
            if value and value != "sdk":
                deps.append((section, current_name, value))
            continue
        if current_name and re.match(r"^    sdk:\s*", raw):
            continue
    return deps


def constraint_version(constraint: str) -> str:
    cleaned = constraint.strip().strip("'\"")
    cleaned = cleaned.lstrip("^~>=<")
    cleaned = cleaned.split()[0] if cleaned else cleaned
    if not cleaned:
        raise UpdateCheckError(f"empty pub constraint: {constraint!r}")
    parse_version(cleaned)
    return cleaned


def latest_i2pd_version(fetch: FetchFn) -> str:
    releases = fetch_json(
        "https://api.github.com/repos/PurpleI2P/i2pd/releases?per_page=30", fetch
    )
    tags = fetch_json(
        "https://api.github.com/repos/PurpleI2P/i2pd/tags?per_page=30", fetch
    )
    if not isinstance(releases, list) or not isinstance(tags, list):
        raise UpdateCheckError("unexpected i2pd GitHub API response")
    candidates: list[str] = []
    for release in releases:
        if not isinstance(release, dict):
            continue
        if release.get("draft") or release.get("prerelease"):
            continue
        tag = str(release.get("tag_name") or "")
        if tag:
            candidates.append(tag)
    for tag in tags:
        if isinstance(tag, dict) and tag.get("name"):
            candidates.append(str(tag["name"]))
    parsed: list[tuple[Version, str]] = []
    for candidate in candidates:
        try:
            parsed.append((parse_version(candidate), candidate.lstrip("vV")))
        except UpdateCheckError:
            continue
    if not parsed:
        raise UpdateCheckError("no parseable i2pd releases or tags found")
    parsed.sort(key=lambda item: item[0].padded(4))
    return parsed[-1][1]


def latest_go_version(fetch: FetchFn) -> str:
    data = fetch_json("https://go.dev/dl/?mode=json", fetch)
    if not isinstance(data, list):
        raise UpdateCheckError("unexpected Go release feed")
    stables: list[str] = []
    for item in data:
        if isinstance(item, dict) and item.get("stable") and item.get("version"):
            stables.append(str(item["version"]))
    if not stables:
        raise UpdateCheckError("no stable Go releases found")
    stables.sort(key=lambda value: parse_version(value).padded(3))
    latest = stables[-1]
    return latest[2:] if latest.lower().startswith("go") else latest


def latest_flutter_version(fetch: FetchFn) -> str:
    data = fetch_json(
        "https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json",
        fetch,
    )
    if not isinstance(data, dict):
        raise UpdateCheckError("unexpected Flutter release feed")
    current = data.get("current_release") or {}
    stable_hash = current.get("stable") if isinstance(current, dict) else None
    releases = data.get("releases") or []
    if not stable_hash or not isinstance(releases, list):
        raise UpdateCheckError("Flutter stable release hash missing")
    for release in releases:
        if (
            isinstance(release, dict)
            and release.get("hash") == stable_hash
            and release.get("channel") == "stable"
            and release.get("version")
        ):
            return str(release["version"])
    raise UpdateCheckError("Flutter stable version not found in release feed")


def latest_go_module(module: str, fetch: FetchFn) -> str:
    encoded = module.replace("/", "/")
    data = fetch_json(f"https://proxy.golang.org/{encoded}/@latest", fetch)
    if not isinstance(data, dict) or not data.get("Version"):
        raise UpdateCheckError(f"no latest version for Go module {module}")
    return str(data["Version"])


def next_go_major_module(module: str, current: str, fetch: FetchFn) -> tuple[str, str] | None:
    """If a higher major module path exists, return (path, version)."""
    try:
        current_major = parse_version(current).parts[0]
    except UpdateCheckError:
        return None
    path_match = re.search(r"/v(\d+)$", module)
    path_major = int(path_match.group(1)) if path_match else max(current_major, 1)
    base = re.sub(r"/v\d+$", "", module)
    found: tuple[str, str] | None = None
    start = max(path_major, current_major, 1) + 1
    if start < 2:
        start = 2
    for candidate_major in range(start, start + 5):
        path = f"{base}/v{candidate_major}"
        if path == module:
            continue
        try:
            version = latest_go_module(path, fetch)
        except UpdateCheckError:
            if found is not None:
                break
            continue
        found = (path, version)
    return found


def latest_pub_package(name: str, fetch: FetchFn) -> str:
    data = fetch_json(f"https://pub.dev/api/packages/{name}", fetch)
    if not isinstance(data, dict):
        raise UpdateCheckError(f"unexpected pub.dev response for {name}")
    latest = data.get("latest") or {}
    version = latest.get("version") if isinstance(latest, dict) else None
    if not version:
        raise UpdateCheckError(f"no latest version for pub package {name}")
    return str(version)


def check_updates(fetch: FetchFn = default_fetch, root: Path = ROOT) -> list[Update]:
    versions = load_versions_env(root / "packaging" / "versions.env")
    go_mod_text = (root / "backend" / "go.mod").read_text(encoding="utf-8")
    pubspec_text = (root / "frontend" / "pubspec.yaml").read_text(encoding="utf-8")
    go_directive, go_requires = parse_go_mod(go_mod_text)
    pub_deps = parse_pubspec(pubspec_text)

    updates: list[Update] = []

    i2pd_latest = latest_i2pd_version(fetch)
    i2pd_current = versions["I2PD_VERSION"]
    updates.append(
        Update(
            name="i2pd",
            kind="bundled",
            current=i2pd_current,
            latest=i2pd_latest,
            significant=i2pd_is_significant(i2pd_current, i2pd_latest),
            reason="i2pd 2.X.0/3.x first-or-second component bump"
            if i2pd_is_significant(i2pd_current, i2pd_latest)
            else "no significant i2pd release",
        )
    )

    go_latest = latest_go_version(fetch)
    go_current = versions["GO_VERSION"]
    updates.append(
        Update(
            name="Go",
            kind="toolchain",
            current=go_current,
            latest=go_latest,
            significant=toolchain_is_significant(go_current, go_latest),
            reason="new Go major/minor release"
            if toolchain_is_significant(go_current, go_latest)
            else "no new Go major/minor release",
            extra={"go_mod": go_directive},
        )
    )

    flutter_latest = latest_flutter_version(fetch)
    flutter_current = versions["FLUTTER_VERSION"]
    updates.append(
        Update(
            name="Flutter",
            kind="toolchain",
            current=flutter_current,
            latest=flutter_latest,
            significant=toolchain_is_significant(flutter_current, flutter_latest),
            reason="new Flutter major/minor release"
            if toolchain_is_significant(flutter_current, flutter_latest)
            else "no new Flutter major/minor release",
        )
    )

    for module, current in go_requires:
        latest = latest_go_module(module, fetch)
        significant = semver_is_significant(current, latest)
        extra: dict = {"module": module}
        next_major = next_go_major_module(module, current, fetch)
        if next_major is not None:
            next_path, next_version = next_major
            if next_path != module:
                latest = next_version
                significant = True
                extra["next_module"] = next_path
        updates.append(
            Update(
                name=module,
                kind="go-module",
                current=current,
                latest=latest,
                significant=significant,
                reason="major or significant Go module bump"
                if significant
                else "no major Go module bump",
                extra=extra,
            )
        )

    for section, name, constraint in pub_deps:
        current = constraint_version(constraint)
        latest = latest_pub_package(name, fetch)
        significant = semver_is_significant(current, latest)
        updates.append(
            Update(
                name=name,
                kind="pub",
                current=constraint,
                latest=latest,
                significant=significant,
                reason="major or significant pub package bump"
                if significant
                else "no major pub package bump",
                extra={"section": section, "constraint": constraint},
            )
        )

    return updates


def significant_updates(updates: Iterable[Update]) -> list[Update]:
    return [item for item in updates if item.significant]


def render_summary(updates: list[Update], force_rebuild: bool, rebuild: bool) -> str:
    lines = [
        "# Scheduled package update check",
        "",
        f"Force rebuild: `{'true' if force_rebuild else 'false'}`",
        f"Rebuild needed: `{'true' if rebuild else 'false'}`",
        "",
        "| Package | Kind | Current | Latest | Significant |",
        "| --- | --- | --- | --- | --- |",
    ]
    for item in updates:
        flag = "yes" if item.significant else "no"
        lines.append(
            f"| {item.name} | {item.kind} | `{item.current}` | `{item.latest}` | {flag} |"
        )
    lines.append("")
    majors = significant_updates(updates)
    if majors:
        lines.append("## Major updates")
        for item in majors:
            lines.append(f"- **{item.name}**: `{item.current}` → `{item.latest}` ({item.reason})")
    elif force_rebuild:
        lines.append("No major updates found. Rebuilding because `force_rebuild` is true.")
    else:
        lines.append("No major updates found. Skipping rebuild and pull request.")
    lines.append("")
    return "\n".join(lines)


def write_github_output(rebuild: bool, updates: list[Update]) -> None:
    output = os.environ.get("GITHUB_OUTPUT")
    if not output:
        return
    majors = significant_updates(updates)
    payload = {
        "rebuild": "true" if rebuild else "false",
        "major_count": str(len(majors)),
        "summary": "; ".join(
            f"{item.name} {item.current}->{item.latest}" for item in majors
        )
        or "none",
    }
    with open(output, "a", encoding="utf-8") as handle:
        for key, value in payload.items():
            handle.write(f"{key}={value}\n")


def apply_pins(updates: list[Update], root: Path = ROOT) -> dict[str, str]:
    versions = load_versions_env(root / "packaging" / "versions.env")
    changed = dict(versions)
    for item in updates:
        if not item.significant:
            continue
        if item.name == "i2pd":
            changed["I2PD_VERSION"] = item.latest
        elif item.name == "Go":
            parsed = parse_version(item.latest)
            # Keep CI on the major.minor line; setup-go accepts 1.27 or 1.27.5.
            changed["GO_VERSION"] = (
                f"{parsed.parts[0]}.{parsed.parts[1]}"
                if len(parsed.parts) >= 2
                else item.latest
            )
        elif item.name == "Flutter":
            changed["FLUTTER_VERSION"] = item.latest
    write_versions_env(changed, root / "packaging" / "versions.env")

    go_mod_path = root / "backend" / "go.mod"
    go_mod = go_mod_path.read_text(encoding="utf-8")
    go_item = next((item for item in updates if item.name == "Go" and item.significant), None)
    if go_item is not None:
        parsed = parse_version(go_item.latest)
        new_directive = (
            f"{parsed.parts[0]}.{parsed.parts[1]}"
            if len(parsed.parts) >= 2
            else go_item.latest
        )
        go_mod = re.sub(r"^go\s+\S+", f"go {new_directive}", go_mod, count=1, flags=re.M)
        go_mod_path.write_text(go_mod, encoding="utf-8")
    return changed


def _run(command: list[str], cwd: Path) -> None:
    try:
        subprocess.run(command, cwd=cwd, check=True)
    except FileNotFoundError as exc:
        raise UpdateCheckError(f"missing tool for {' '.join(command)}") from exc
    except subprocess.CalledProcessError as exc:
        raise UpdateCheckError(
            f"command failed ({exc.returncode}): {' '.join(command)}"
        ) from exc


def _rewrite_go_imports(root: Path, old: str, new: str) -> None:
    backend = root / "backend"
    for path in backend.rglob("*.go"):
        text = path.read_text(encoding="utf-8")
        if old not in text:
            continue
        path.write_text(text.replace(old, new), encoding="utf-8")


def apply_deps(updates: list[Update], root: Path = ROOT, run_tools: bool = True) -> None:
    pubspec_path = root / "frontend" / "pubspec.yaml"
    pubspec = pubspec_path.read_text(encoding="utf-8")
    pub_changed = False
    go_gets: list[str] = []

    for item in updates:
        if not item.significant:
            continue
        if item.kind == "go-module":
            module = str(item.extra.get("next_module") or item.extra.get("module") or item.name)
            current_module = str(item.extra.get("module") or item.name)
            if module != current_module:
                _rewrite_go_imports(root, current_module, module)
            go_gets.append(f"{module}@{item.latest}")
        elif item.kind == "pub":
            name = item.name
            latest = item.latest
            constraint = str(item.extra.get("constraint") or item.current)
            if constraint.startswith("^"):
                replacement = f"^{latest}"
            else:
                replacement = latest
            pattern = re.compile(
                rf"^(\s+{re.escape(name)}:\s*)(['\"]?){re.escape(constraint)}(['\"]?)\s*$",
                re.M,
            )
            new_pubspec, count = pattern.subn(rf"\g<1>\g<2>{replacement}\g<3>", pubspec)
            if count:
                pubspec = new_pubspec
                pub_changed = True

    if pub_changed:
        pubspec_path.write_text(pubspec, encoding="utf-8")

    if not run_tools:
        return

    backend = root / "backend"
    for spec in go_gets:
        _run(["go", "get", spec], cwd=backend)
    if go_gets or any(item.name == "Go" and item.significant for item in updates):
        _run(["go", "mod", "tidy"], cwd=backend)

    frontend = root / "frontend"
    if pub_changed:
        _run(["flutter", "pub", "upgrade", "--major-versions"], cwd=frontend)
    _run(["flutter", "pub", "get"], cwd=frontend)


def apply_updates(
    updates: list[Update], root: Path = ROOT, run_tools: bool = True
) -> dict[str, str]:
    pins = apply_pins(updates, root=root)
    apply_deps(updates, root=root, run_tools=run_tools)
    return pins


def updates_to_json(updates: list[Update]) -> str:
    return json.dumps([asdict(item) for item in updates], indent=2) + "\n"


def updates_from_json(text: str) -> list[Update]:
    data = json.loads(text)
    if not isinstance(data, list):
        raise UpdateCheckError("updates JSON must be a list")
    updates: list[Update] = []
    for item in data:
        if not isinstance(item, dict):
            raise UpdateCheckError("invalid update entry")
        updates.append(
            Update(
                name=str(item["name"]),
                kind=str(item["kind"]),
                current=str(item["current"]),
                latest=str(item["latest"]),
                significant=bool(item["significant"]),
                reason=str(item.get("reason") or ""),
                extra=dict(item.get("extra") or {}),
            )
        )
    return updates


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    check = sub.add_parser("check", help="compare pinned versions with upstream")
    check.add_argument("--json", action="store_true", help="print JSON report")
    check.add_argument("--report", type=Path, help="write JSON report to this path")
    check.add_argument(
        "--force-rebuild",
        action="store_true",
        help="treat the run as a rebuild even with no major updates",
    )
    check.add_argument(
        "--summary",
        type=Path,
        help="write a markdown summary (defaults to $GITHUB_STEP_SUMMARY)",
    )

    apply_pins_cmd = sub.add_parser("apply-pins", help="record updated toolchain/i2pd pins")
    apply_pins_cmd.add_argument("--report", type=Path, required=True)

    apply_deps_cmd = sub.add_parser("apply-deps", help="apply major dependency updates")
    apply_deps_cmd.add_argument("--report", type=Path, required=True)
    apply_deps_cmd.add_argument(
        "--skip-tools",
        action="store_true",
        help="edit manifests only; do not run go/flutter",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        if args.command == "check":
            updates = check_updates()
            force = bool(args.force_rebuild)
            rebuild = force or bool(significant_updates(updates))
            report = updates_to_json(updates)
            if args.report:
                args.report.write_text(report, encoding="utf-8")
            if args.json:
                sys.stdout.write(report)
            else:
                sys.stdout.write(render_summary(updates, force, rebuild))
            summary_path = args.summary
            if summary_path is None and os.environ.get("GITHUB_STEP_SUMMARY"):
                summary_path = Path(os.environ["GITHUB_STEP_SUMMARY"])
            if summary_path is not None:
                summary_path.write_text(
                    render_summary(updates, force, rebuild), encoding="utf-8"
                )
            write_github_output(rebuild, updates)
            return 0
        if args.command == "apply-pins":
            updates = updates_from_json(args.report.read_text(encoding="utf-8"))
            apply_pins(updates)
            return 0
        if args.command == "apply-deps":
            updates = updates_from_json(args.report.read_text(encoding="utf-8"))
            apply_deps(updates, run_tools=not args.skip_tools)
            return 0
    except UpdateCheckError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    parser.error(f"unknown command {args.command}")
    return 2


if __name__ == "__main__":
    sys.exit(main())
