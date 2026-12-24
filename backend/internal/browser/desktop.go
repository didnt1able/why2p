package browser

import (
	"bufio"
	"os"
	"path/filepath"
	"strings"
	"unicode"
)

type desktopEntry struct {
	ID      string
	Name    string
	Binary  string
	Flatpak string
	Path    string
}

func DefaultDesktopDirs() []string {
	home, _ := os.UserHomeDir()
	dataHome := os.Getenv("XDG_DATA_HOME")
	if dataHome == "" && home != "" {
		dataHome = filepath.Join(home, ".local", "share")
	}
	var dirs []string
	add := func(p string) {
		if p == "" {
			return
		}
		for _, existing := range dirs {
			if existing == p {
				return
			}
		}
		dirs = append(dirs, p)
	}
	if dataHome != "" {
		add(filepath.Join(dataHome, "applications"))
		add(filepath.Join(dataHome, "flatpak", "exports", "share", "applications"))
	}
	dataDirs := os.Getenv("XDG_DATA_DIRS")
	if dataDirs == "" {
		dataDirs = "/usr/local/share:/usr/share"
	}
	for _, dir := range strings.Split(dataDirs, ":") {
		dir = strings.TrimSpace(dir)
		if dir == "" {
			continue
		}
		add(filepath.Join(dir, "applications"))
	}
	add("/usr/share/applications")
	add("/usr/local/share/applications")
	if home != "" {
		add(filepath.Join(home, ".local", "share", "applications"))
		add(filepath.Join(home, ".local", "share", "flatpak", "exports", "share", "applications"))
	}
	add("/var/lib/flatpak/exports/share/applications")
	return dirs
}

func ScanDesktopBrowsers(dirs []string) []desktopEntry {
	seenFile := map[string]bool{}
	var out []desktopEntry
	for _, dir := range dirs {
		entries, err := os.ReadDir(dir)
		if err != nil {
			continue
		}
		for _, item := range entries {
			name := item.Name()
			if item.IsDir() || !strings.HasSuffix(name, ".desktop") {
				continue
			}
			path := filepath.Join(dir, name)
			if seenFile[name] {
				continue
			}
			entry, ok := ParseDesktopFile(path)
			if !ok {
				continue
			}
			seenFile[name] = true
			out = append(out, entry)
		}
	}
	return out
}

func ParseDesktopFile(path string) (desktopEntry, bool) {
	f, err := os.Open(path)
	if err != nil {
		return desktopEntry{}, false
	}
	defer f.Close()

	vals := map[string]string{}
	inEntry := false
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			inEntry = line == "[Desktop Entry]"
			continue
		}
		if !inEntry {
			continue
		}
		key, value, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		key = strings.TrimSpace(key)
		if _, exists := vals[key]; exists {
			continue
		}
		vals[key] = strings.TrimSpace(value)
	}

	if desktopTrue(vals["NoDisplay"]) || desktopTrue(vals["Hidden"]) {
		return desktopEntry{}, false
	}
	if typ := vals["Type"]; typ != "" && !strings.EqualFold(typ, "Application") {
		return desktopEntry{}, false
	}
	if !categoryHas(vals["Categories"], "WebBrowser") {
		return desktopEntry{}, false
	}

	execLine := vals["Exec"]
	binary, flatpak := ParseDesktopExec(execLine)
	if try := strings.TrimSpace(vals["TryExec"]); binary == "" && try != "" {
		binary = try
	}
	if flatpak == "" {
		if xp := vals["X-Flatpak"]; xp != "" {
			flatpak = xp
		} else if id := flatpakIDFromDesktopName(filepath.Base(path)); id != "" && strings.Contains(execLine, "flatpak") {
			flatpak = id
		}
	}

	name := vals["Name"]
	id := strings.TrimSuffix(filepath.Base(path), ".desktop")
	if name == "" {
		name = id
	}
	if binary == "" && flatpak == "" {
		return desktopEntry{}, false
	}
	return desktopEntry{
		ID:      id,
		Name:    name,
		Binary:  binary,
		Flatpak: flatpak,
		Path:    path,
	}, true
}

func ParseDesktopExec(execLine string) (binary, flatpak string) {
	tokens := splitExec(execLine)
	if len(tokens) == 0 {
		return "", ""
	}
	i := 0
	for i < len(tokens) && isEnvAssign(tokens[i]) {
		i++
	}
	if i < len(tokens) && filepath.Base(tokens[i]) == "env" {
		i++
		for i < len(tokens) && (isEnvAssign(tokens[i]) || strings.HasPrefix(tokens[i], "-")) {
			i++
		}
	}
	if i >= len(tokens) {
		return "", ""
	}
	cmd := tokens[i]
	base := filepath.Base(cmd)
	if base == "flatpak" {
		return "", flatpakIDFromArgs(tokens[i+1:])
	}
	if base == "sh" || base == "bash" || base == "dash" {
		return "", ""
	}
	return cmd, ""
}

func flatpakIDFromArgs(args []string) string {
	if len(args) == 0 || args[0] != "run" {
		return ""
	}
	var last string
	for _, arg := range args[1:] {
		if arg == "@@" || arg == "@@u" || strings.HasPrefix(arg, "%") {
			continue
		}
		if strings.HasPrefix(arg, "-") {
			continue
		}
		if looksLikeFlatpakID(arg) {
			last = arg
		}
	}
	return last
}

func looksLikeFlatpakID(s string) bool {
	if strings.Count(s, ".") < 2 {
		return false
	}
	for _, r := range s {
		if unicode.IsLetter(r) || unicode.IsDigit(r) || r == '.' || r == '_' || r == '-' {
			continue
		}
		return false
	}
	return true
}

func flatpakIDFromDesktopName(name string) string {
	id := strings.TrimSuffix(name, ".desktop")
	if looksLikeFlatpakID(id) {
		return id
	}
	return ""
}

func splitExec(s string) []string {
	var tokens []string
	var cur strings.Builder
	inQuote := rune(0)
	escaped := false
	flush := func() {
		if cur.Len() == 0 {
			return
		}
		tokens = append(tokens, cur.String())
		cur.Reset()
	}
	for _, r := range s {
		if escaped {
			cur.WriteRune(r)
			escaped = false
			continue
		}
		if r == '\\' && inQuote != '\'' {
			escaped = true
			continue
		}
		if inQuote != 0 {
			if r == inQuote {
				inQuote = 0
				continue
			}
			cur.WriteRune(r)
			continue
		}
		if r == '"' || r == '\'' {
			inQuote = r
			continue
		}
		if unicode.IsSpace(r) {
			flush()
			continue
		}
		cur.WriteRune(r)
	}
	flush()
	return tokens
}

func isEnvAssign(s string) bool {
	key, _, ok := strings.Cut(s, "=")
	if !ok || key == "" {
		return false
	}
	for i, r := range key {
		if i == 0 && !(unicode.IsLetter(r) || r == '_') {
			return false
		}
		if !(unicode.IsLetter(r) || unicode.IsDigit(r) || r == '_') {
			return false
		}
	}
	return true
}

func desktopTrue(v string) bool {
	switch strings.ToLower(strings.TrimSpace(v)) {
	case "true", "1", "yes":
		return true
	}
	return false
}

func categoryHas(categories, want string) bool {
	for _, part := range strings.Split(categories, ";") {
		if strings.EqualFold(strings.TrimSpace(part), want) {
			return true
		}
	}
	return false
}
