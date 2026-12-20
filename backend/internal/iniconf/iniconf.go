package iniconf

import (
	"bufio"
	"fmt"
	"os"
	"sort"
	"strings"
)

// File is a simple INI document that preserves unknown keys and comments
// loosely by rewriting a canonical form. Section "" is the global section.
type File struct {
	Global   map[string]string
	Sections map[string]map[string]string
	Order    []string
}

func New() *File {
	return &File{
		Global:   map[string]string{},
		Sections: map[string]map[string]string{},
	}
}

func Parse(text string) *File {
	f := New()
	section := ""
	scanner := bufio.NewScanner(strings.NewReader(text))
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" || strings.HasPrefix(line, "#") || strings.HasPrefix(line, ";") {
			continue
		}
		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			section = strings.TrimSpace(line[1 : len(line)-1])
			if section != "" {
				f.ensureSection(section)
			}
			continue
		}
		key, value, ok := splitKV(line)
		if !ok {
			continue
		}
		if section == "" {
			f.Global[key] = value
		} else {
			f.ensureSection(section)[key] = value
		}
	}
	return f
}

func Load(path string) (*File, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return Parse(string(b)), nil
}

func (f *File) ensureSection(name string) map[string]string {
	if f.Sections[name] == nil {
		f.Sections[name] = map[string]string{}
		f.Order = append(f.Order, name)
	}
	return f.Sections[name]
}

func (f *File) Get(section, key string) string {
	if section == "" {
		return f.Global[key]
	}
	if m := f.Sections[section]; m != nil {
		return m[key]
	}
	return ""
}

func (f *File) GetDefault(section, key, fallback string) string {
	if v := f.Get(section, key); v != "" {
		return v
	}
	return fallback
}

func (f *File) Set(section, key, value string) {
	if section == "" {
		f.Global[key] = value
		return
	}
	f.ensureSection(section)[key] = value
}

func (f *File) Delete(section, key string) {
	if section == "" {
		delete(f.Global, key)
		return
	}
	if m := f.Sections[section]; m != nil {
		delete(m, key)
	}
}

func (f *File) DeleteSection(name string) {
	delete(f.Sections, name)
	out := f.Order[:0]
	for _, s := range f.Order {
		if s != name {
			out = append(out, s)
		}
	}
	f.Order = out
}

func (f *File) Bool(section, key string, fallback bool) bool {
	v := strings.ToLower(strings.TrimSpace(f.Get(section, key)))
	switch v {
	case "true", "yes", "1", "on":
		return true
	case "false", "no", "0", "off":
		return false
	default:
		return fallback
	}
}

func (f *File) String() string {
	var b strings.Builder
	writeMap(&b, f.Global)
	seen := map[string]bool{}
	for _, name := range f.Order {
		if seen[name] {
			continue
		}
		seen[name] = true
		sec := f.Sections[name]
		if sec == nil {
			continue
		}
		b.WriteString("\n[")
		b.WriteString(name)
		b.WriteString("]\n")
		writeMap(&b, sec)
	}
	// Any sections added without going through Order.
	var extra []string
	for name := range f.Sections {
		if !seen[name] {
			extra = append(extra, name)
		}
	}
	sort.Strings(extra)
	for _, name := range extra {
		b.WriteString("\n[")
		b.WriteString(name)
		b.WriteString("]\n")
		writeMap(&b, f.Sections[name])
	}
	return b.String()
}

func (f *File) Save(path string) error {
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(f.String()), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func writeMap(b *strings.Builder, m map[string]string) {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		fmt.Fprintf(b, "%s = %s\n", k, m[k])
	}
}

func splitKV(line string) (string, string, bool) {
	i := strings.IndexAny(line, "=:")
	if i <= 0 {
		return "", "", false
	}
	key := strings.TrimSpace(line[:i])
	value := strings.TrimSpace(line[i+1:])
	if key == "" {
		return "", "", false
	}
	return key, value, true
}

func FormatBool(v bool) string {
	if v {
		return "true"
	}
	return "false"
}
