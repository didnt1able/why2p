#!/usr/bin/env python3
"""Unit tests for scheduled package-update detection."""

from __future__ import annotations

import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_package_updates as cpu


class ParseAndCompareTests(unittest.TestCase):
    def test_parse_strips_v_and_go_prefixes(self) -> None:
        self.assertEqual(cpu.parse_version("v5.2.4").parts, (5, 2, 4))
        self.assertEqual(cpu.parse_version("go1.27.5").parts, (1, 27, 5))
        self.assertEqual(cpu.parse_version("3.0.0.1").parts, (3, 0, 0, 1))

    def test_parse_rejects_garbage(self) -> None:
        with self.assertRaises(cpu.UpdateCheckError):
            cpu.parse_version("continuous")
        with self.assertRaises(cpu.UpdateCheckError):
            cpu.parse_version("")

    def test_compare_orders_i2pd_four_part_tags(self) -> None:
        self.assertLess(cpu.compare_versions("3.0.0", "3.0.0.1"), 0)
        self.assertGreater(cpu.compare_versions("3.0.0.1", "3.0.0"), 0)
        self.assertEqual(cpu.compare_versions("2.61.0", "2.61.0"), 0)


class I2pdSignificanceTests(unittest.TestCase):
    def test_two_x_minor_is_major_release(self) -> None:
        # i2pd 2.X.0 uses X as the major release number.
        self.assertTrue(cpu.i2pd_is_significant("2.58.0", "2.59.0"))
        self.assertTrue(cpu.i2pd_is_significant("2.60.0", "2.61.0"))

    def test_two_x_patch_is_ignored(self) -> None:
        self.assertFalse(cpu.i2pd_is_significant("2.53.0", "2.53.1"))
        self.assertFalse(cpu.i2pd_is_significant("2.50.1", "2.50.2"))

    def test_three_x_minor_is_significant_patch_is_not(self) -> None:
        self.assertTrue(cpu.i2pd_is_significant("3.0.0.1", "3.1.0"))
        self.assertTrue(cpu.i2pd_is_significant("2.61.0", "3.0.0"))
        self.assertFalse(cpu.i2pd_is_significant("3.0.0", "3.0.0.1"))
        self.assertFalse(cpu.i2pd_is_significant("3.0.0.1", "3.0.0.1"))

    def test_older_or_equal_is_not_significant(self) -> None:
        self.assertFalse(cpu.i2pd_is_significant("3.0.0.1", "3.0.0"))
        self.assertFalse(cpu.i2pd_is_significant("2.59.0", "2.58.0"))


class SemverAndToolchainTests(unittest.TestCase):
    def test_semver_major_bump_is_significant(self) -> None:
        self.assertTrue(cpu.semver_is_significant("1.0.9", "2.0.0"))
        self.assertTrue(cpu.semver_is_significant("v1.13.1", "v2.0.0"))

    def test_semver_patch_and_minor_are_ignored_after_1_0(self) -> None:
        self.assertFalse(cpu.semver_is_significant("1.2.2", "1.2.3"))
        self.assertFalse(cpu.semver_is_significant("1.2.2", "1.7.0"))
        self.assertFalse(cpu.semver_is_significant("5.1.0", "5.2.4"))

    def test_zero_x_minor_bump_is_significant(self) -> None:
        self.assertTrue(cpu.semver_is_significant("0.31.0", "0.62.0"))
        self.assertTrue(cpu.semver_is_significant("0.9.2", "1.0.0"))
        self.assertFalse(cpu.semver_is_significant("0.9.2", "0.9.3"))

    def test_toolchain_major_or_minor_only(self) -> None:
        self.assertTrue(cpu.toolchain_is_significant("1.22", "1.27.5"))
        self.assertTrue(cpu.toolchain_is_significant("3.50.3", "3.51.0"))
        self.assertTrue(cpu.toolchain_is_significant("3.50.3", "4.0.0"))
        self.assertFalse(cpu.toolchain_is_significant("3.50.3", "3.50.4"))
        self.assertFalse(cpu.toolchain_is_significant("1.22.2", "1.22.9"))
        self.assertFalse(cpu.toolchain_is_significant("1.27.5", "1.26.12"))


class ManifestAndParserTests(unittest.TestCase):
    def test_load_versions_env_requires_pins(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "versions.env"
            path.write_text("I2PD_VERSION=3.0.0.1\n", encoding="utf-8")
            with self.assertRaises(cpu.UpdateCheckError):
                cpu.load_versions_env(path)

    def test_parse_go_mod_and_pubspec(self) -> None:
        go_mod = """
module example

go 1.22

require (
	github.com/godbus/dbus/v5 v5.1.0
	golang.org/x/crypto v0.31.0
)
"""
        go_version, requires = cpu.parse_go_mod(go_mod)
        self.assertEqual(go_version, "1.22")
        self.assertEqual(
            requires,
            [
                ("github.com/godbus/dbus/v5", "v5.1.0"),
                ("golang.org/x/crypto", "v0.31.0"),
            ],
        )
        pubspec = """
dependencies:
  flutter:
    sdk: flutter
  http: ^1.2.2
  desktop_drop: 0.9.2
dev_dependencies:
  flutter_lints: ^6.0.0
"""
        deps = cpu.parse_pubspec(pubspec)
        self.assertEqual(
            deps,
            [
                ("dependencies", "http", "^1.2.2"),
                ("dependencies", "desktop_drop", "0.9.2"),
                ("dev_dependencies", "flutter_lints", "^6.0.0"),
            ],
        )


class LatestLookupTests(unittest.TestCase):
    def test_latest_i2pd_prefers_newer_tag_over_github_release(self) -> None:
        def fetch(url: str) -> bytes:
            if url.endswith("/releases?per_page=30"):
                return json.dumps(
                    [
                        {"tag_name": "3.0.0", "draft": False, "prerelease": False},
                        {"tag_name": "2.61.0", "draft": False, "prerelease": False},
                    ]
                ).encode()
            if url.endswith("/tags?per_page=30"):
                return json.dumps(
                    [
                        {"name": "v0.3.0-1stbinrelease"},
                        {"name": "3.0.0.1"},
                        {"name": "3.0.0"},
                    ]
                ).encode()
            raise AssertionError(url)

        self.assertEqual(cpu.latest_i2pd_version(fetch), "3.0.0.1")

    def test_latest_go_and_flutter(self) -> None:
        def fetch(url: str) -> bytes:
            if "go.dev/dl" in url:
                return json.dumps(
                    [
                        {"version": "go1.27.5", "stable": True},
                        {"version": "go1.26.12", "stable": True},
                        {"version": "go1.28rc1", "stable": False},
                    ]
                ).encode()
            if "releases_linux.json" in url:
                return json.dumps(
                    {
                        "current_release": {"stable": "abc"},
                        "releases": [
                            {
                                "hash": "abc",
                                "channel": "stable",
                                "version": "3.50.4",
                            }
                        ],
                    }
                ).encode()
            raise AssertionError(url)

        self.assertEqual(cpu.latest_go_version(fetch), "1.27.5")
        self.assertEqual(cpu.latest_flutter_version(fetch), "3.50.4")

    def test_next_go_major_module_finds_v2_path(self) -> None:
        def fetch(url: str) -> bytes:
            if url.endswith("/github.com/oschwald/maxminddb-golang/v2/@latest"):
                return json.dumps({"Version": "v2.10.1"}).encode()
            raise cpu.UpdateCheckError(f"HTTP 404 fetching {url}")

        found = cpu.next_go_major_module(
            "github.com/oschwald/maxminddb-golang", "v1.13.1", fetch
        )
        self.assertEqual(
            found, ("github.com/oschwald/maxminddb-golang/v2", "v2.10.1")
        )

    def test_fetch_errors_are_wrapped(self) -> None:
        def fetch(url: str) -> bytes:
            raise cpu.UpdateCheckError(f"failed to fetch {url}: timed out")

        with self.assertRaises(cpu.UpdateCheckError):
            cpu.latest_go_version(fetch)

        def bad_json(url: str) -> bytes:
            return b"not-json"

        with self.assertRaises(cpu.UpdateCheckError):
            cpu.latest_flutter_version(bad_json)


class CheckUpdatesIntegrationTests(unittest.TestCase):
    def _write_tree(self, root: Path) -> None:
        (root / "packaging").mkdir()
        (root / "backend").mkdir()
        (root / "frontend").mkdir()
        (root / "packaging" / "versions.env").write_text(
            "I2PD_VERSION=2.58.0\nGO_VERSION=1.22\nFLUTTER_VERSION=3.50.3\n",
            encoding="utf-8",
        )
        (root / "backend" / "go.mod").write_text(
            "module example\n\ngo 1.22\n\nrequire (\n"
            "\tgithub.com/godbus/dbus/v5 v5.1.0\n"
            "\tgolang.org/x/crypto v0.31.0\n)\n",
            encoding="utf-8",
        )
        (root / "frontend" / "pubspec.yaml").write_text(
            "name: example\n"
            "dependencies:\n"
            "  flutter:\n"
            "    sdk: flutter\n"
            "  cupertino_icons: ^1.0.8\n"
            "  http: ^1.2.2\n",
            encoding="utf-8",
        )

    def _fetch_map(self) -> dict[str, object]:
        return {
            "https://api.github.com/repos/PurpleI2P/i2pd/releases?per_page=30": [
                {"tag_name": "2.59.0", "draft": False, "prerelease": False}
            ],
            "https://api.github.com/repos/PurpleI2P/i2pd/tags?per_page=30": [
                {"name": "2.59.0"},
                {"name": "2.58.0"},
            ],
            "https://go.dev/dl/?mode=json": [
                {"version": "go1.22.9", "stable": True},
            ],
            "https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json": {
                "current_release": {"stable": "h"},
                "releases": [{"hash": "h", "channel": "stable", "version": "3.50.4"}],
            },
            "https://proxy.golang.org/github.com/godbus/dbus/v5/@latest": {
                "Version": "v5.2.4"
            },
            "https://proxy.golang.org/github.com/godbus/dbus/v6/@latest": None,
            "https://proxy.golang.org/golang.org/x/crypto/@latest": {"Version": "v0.31.1"},
            "https://proxy.golang.org/golang.org/x/crypto/v2/@latest": None,
            "https://proxy.golang.org/github.com/godbus/dbus/v7/@latest": None,
            "https://pub.dev/api/packages/cupertino_icons": {
                "latest": {"version": "2.0.0"}
            },
            "https://pub.dev/api/packages/http": {"latest": {"version": "1.7.0"}},
        }

    def test_check_detects_i2pd_and_pub_major_ignores_patches(self) -> None:
        mapping = self._fetch_map()

        def fetch(url: str) -> bytes:
            if url not in mapping or mapping[url] is None:
                raise cpu.UpdateCheckError(f"HTTP 404 fetching {url}")
            return json.dumps(mapping[url]).encode()

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_tree(root)
            updates = cpu.check_updates(fetch=fetch, root=root)

        by_name = {item.name: item for item in updates}
        self.assertTrue(by_name["i2pd"].significant)
        self.assertEqual(by_name["i2pd"].latest, "2.59.0")
        self.assertFalse(by_name["Go"].significant)
        self.assertFalse(by_name["Flutter"].significant)
        self.assertFalse(by_name["github.com/godbus/dbus/v5"].significant)
        self.assertFalse(by_name["golang.org/x/crypto"].significant)
        self.assertTrue(by_name["cupertino_icons"].significant)
        self.assertFalse(by_name["http"].significant)

    def test_apply_pins_and_pub_constraints_without_tools(self) -> None:
        mapping = self._fetch_map()

        def fetch(url: str) -> bytes:
            if url not in mapping or mapping[url] is None:
                raise cpu.UpdateCheckError(f"HTTP 404 fetching {url}")
            return json.dumps(mapping[url]).encode()

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self._write_tree(root)
            updates = cpu.check_updates(fetch=fetch, root=root)
            cpu.apply_updates(updates, root=root, run_tools=False)
            versions = cpu.load_versions_env(root / "packaging" / "versions.env")
            pubspec = (root / "frontend" / "pubspec.yaml").read_text(encoding="utf-8")

        self.assertEqual(versions["I2PD_VERSION"], "2.59.0")
        self.assertEqual(versions["GO_VERSION"], "1.22")
        self.assertEqual(versions["FLUTTER_VERSION"], "3.50.3")
        self.assertIn("cupertino_icons: ^2.0.0", pubspec)
        self.assertIn("http: ^1.2.2", pubspec)


class CliTests(unittest.TestCase):
    def test_check_writes_summary_and_github_output(self) -> None:
        updates = [
            cpu.Update(
                name="i2pd",
                kind="bundled",
                current="2.58.0",
                latest="2.59.0",
                significant=True,
                reason="i2pd bump",
            )
        ]
        with tempfile.TemporaryDirectory() as tmp:
            report = Path(tmp) / "report.json"
            summary = Path(tmp) / "summary.md"
            output = Path(tmp) / "github_output"
            with mock.patch.object(cpu, "check_updates", return_value=updates):
                with mock.patch.dict(
                    "os.environ", {"GITHUB_OUTPUT": str(output)}, clear=False
                ):
                    rc = cpu.main(
                        [
                            "check",
                            "--report",
                            str(report),
                            "--summary",
                            str(summary),
                        ]
                    )
            self.assertEqual(rc, 0)
            self.assertTrue(report.is_file())
            text = summary.read_text(encoding="utf-8")
            self.assertIn("i2pd", text)
            self.assertIn("2.59.0", text)
            output_text = output.read_text(encoding="utf-8")
            self.assertIn("rebuild=true", output_text)

    def test_check_returns_error_on_fetch_failure(self) -> None:
        with mock.patch.object(
            cpu, "check_updates", side_effect=cpu.UpdateCheckError("boom")
        ):
            stderr = io.StringIO()
            with mock.patch.object(sys, "stderr", stderr):
                rc = cpu.main(["check"])
        self.assertEqual(rc, 2)
        self.assertIn("boom", stderr.getvalue())

    def test_no_major_updates_sets_rebuild_false(self) -> None:
        updates = [
            cpu.Update(
                name="Flutter",
                kind="toolchain",
                current="3.50.3",
                latest="3.50.4",
                significant=False,
                reason="patch only",
            )
        ]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "github_output"
            with mock.patch.object(cpu, "check_updates", return_value=updates):
                with mock.patch.dict(
                    "os.environ", {"GITHUB_OUTPUT": str(output)}, clear=False
                ):
                    rc = cpu.main(["check", "--json"])
            self.assertEqual(rc, 0)
            self.assertIn("rebuild=false", output.read_text(encoding="utf-8"))

    def test_force_rebuild_sets_rebuild_true(self) -> None:
        updates = [
            cpu.Update(
                name="Flutter",
                kind="toolchain",
                current="3.50.3",
                latest="3.50.4",
                significant=False,
                reason="patch only",
            )
        ]
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "github_output"
            with mock.patch.object(cpu, "check_updates", return_value=updates):
                with mock.patch.dict(
                    "os.environ", {"GITHUB_OUTPUT": str(output)}, clear=False
                ):
                    rc = cpu.main(["check", "--force-rebuild", "--json"])
            self.assertEqual(rc, 0)
            self.assertIn("rebuild=true", output.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
