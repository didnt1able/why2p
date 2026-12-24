package browser

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"unicode"
)

type CustomBrowser struct {
	ID        string   `json:"id"`
	Name      string   `json:"name"`
	Kind      Kind     `json:"kind"`
	Path      string   `json:"path,omitempty"`
	Flatpak   string   `json:"flatpak,omitempty"`
	ExtraArgs []string `json:"extraArgs,omitempty"`
}

type customFile struct {
	Browsers []CustomBrowser `json:"browsers"`
}

func LoadCustom(path string) ([]CustomBrowser, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, err
	}
	var file customFile
	if err := json.Unmarshal(raw, &file); err != nil {
		var list []CustomBrowser
		if err2 := json.Unmarshal(raw, &list); err2 != nil {
			return nil, err
		}
		file.Browsers = list
	}
	out := make([]CustomBrowser, 0, len(file.Browsers))
	for _, b := range file.Browsers {
		if strings.TrimSpace(b.Name) == "" {
			continue
		}
		out = append(out, b)
	}
	return out, nil
}

func SaveCustom(path string, list []CustomBrowser) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	raw, err := json.MarshalIndent(customFile{Browsers: list}, "", "  ")
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func UpsertCustom(path string, in CustomBrowser) (CustomBrowser, []CustomBrowser, error) {
	normalized, err := NormalizeCustom(in)
	if err != nil {
		return CustomBrowser{}, nil, err
	}
	list, err := LoadCustom(path)
	if err != nil {
		return CustomBrowser{}, nil, err
	}
	replaced := false
	for i, existing := range list {
		if existing.ID == normalized.ID {
			list[i] = normalized
			replaced = true
			break
		}
	}
	if !replaced {
		list = append(list, normalized)
	}
	if err := SaveCustom(path, list); err != nil {
		return CustomBrowser{}, nil, err
	}
	return normalized, list, nil
}

func RemoveCustom(path, id string) ([]CustomBrowser, error) {
	id = strings.TrimSpace(id)
	if id == "" {
		return nil, fmt.Errorf("custom browser id required")
	}
	list, err := LoadCustom(path)
	if err != nil {
		return nil, err
	}
	out := make([]CustomBrowser, 0, len(list))
	found := false
	for _, b := range list {
		if b.ID == id {
			found = true
			continue
		}
		out = append(out, b)
	}
	if !found {
		return nil, fmt.Errorf("custom browser not found")
	}
	if err := SaveCustom(path, out); err != nil {
		return nil, err
	}
	return out, nil
}

func NormalizeCustom(in CustomBrowser) (CustomBrowser, error) {
	name := strings.TrimSpace(in.Name)
	if name == "" {
		return CustomBrowser{}, fmt.Errorf("name required")
	}
	if len(name) > 80 {
		return CustomBrowser{}, fmt.Errorf("name too long")
	}
	if hasControl(name) {
		return CustomBrowser{}, fmt.Errorf("invalid name")
	}

	kind := Kind(strings.ToLower(strings.TrimSpace(string(in.Kind))))
	switch kind {
	case KindFirefox, KindChromium, KindGeneric:
	case "":
		kind = ClassifyKind(in.Path, in.Flatpak, name)
	default:
		return CustomBrowser{}, fmt.Errorf("kind must be firefox, chromium, or generic")
	}

	path := strings.TrimSpace(in.Path)
	flatpak := strings.TrimSpace(in.Flatpak)
	if path != "" && flatpak == "" && looksLikeFlatpakID(path) && !strings.Contains(path, "/") {
		flatpak = path
		path = ""
	}
	if path == "" && flatpak == "" {
		return CustomBrowser{}, fmt.Errorf("binary path or Flatpak ID required")
	}
	if path != "" {
		if err := validateBrowserPath(path); err != nil {
			return CustomBrowser{}, err
		}
		path = filepath.Clean(path)
	}
	if flatpak != "" {
		if err := validateFlatpakID(flatpak); err != nil {
			return CustomBrowser{}, err
		}
	}

	args, err := validateExtraArgs(in.ExtraArgs)
	if err != nil {
		return CustomBrowser{}, err
	}

	id := strings.TrimSpace(in.ID)
	if id == "" {
		id = "custom-" + slugID(name)
	}
	if !validCustomID(id) {
		return CustomBrowser{}, fmt.Errorf("invalid custom browser id")
	}

	return CustomBrowser{
		ID:        id,
		Name:      name,
		Kind:      kind,
		Path:      path,
		Flatpak:   flatpak,
		ExtraArgs: args,
	}, nil
}

func validateBrowserPath(path string) error {
	if hasControl(path) || strings.ContainsAny(path, "\x00") {
		return fmt.Errorf("invalid browser path")
	}
	if !filepath.IsAbs(path) {
		return fmt.Errorf("browser path must be absolute")
	}
	clean := filepath.Clean(path)
	info, err := os.Stat(clean)
	if err != nil {
		return fmt.Errorf("browser path not found")
	}
	if info.IsDir() {
		return fmt.Errorf("browser path must be a file")
	}
	if info.Mode()&0o111 == 0 {
		return fmt.Errorf("browser path is not executable")
	}
	return nil
}

func validateFlatpakID(id string) error {
	if !looksLikeFlatpakID(id) {
		return fmt.Errorf("invalid Flatpak ID")
	}
	return nil
}

func validateExtraArgs(args []string) ([]string, error) {
	if len(args) == 0 {
		return nil, nil
	}
	if len(args) > 32 {
		return nil, fmt.Errorf("too many extra arguments")
	}
	out := make([]string, 0, len(args))
	for _, arg := range args {
		if arg == "" {
			continue
		}
		if hasControl(arg) || strings.Contains(arg, "\x00") {
			return nil, fmt.Errorf("invalid extra argument")
		}
		if len(arg) > 512 {
			return nil, fmt.Errorf("extra argument too long")
		}
		out = append(out, arg)
	}
	return out, nil
}

func validCustomID(id string) bool {
	if id == "" || len(id) > 80 {
		return false
	}
	for i, r := range id {
		if unicode.IsLetter(r) || unicode.IsDigit(r) || r == '-' || r == '_' {
			continue
		}
		if i == 0 {
			return false
		}
		return false
	}
	return true
}

func hasControl(s string) bool {
	for _, r := range s {
		if r < 32 || r == 127 {
			return true
		}
	}
	return false
}
