package addressbook

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

type Entry struct {
	Host        string `json:"host"`
	Destination string `json:"destination"`
	Source      string `json:"source"`
}

func Load(hostsFile, addressbookDir string) ([]Entry, error) {
	seen := map[string]Entry{}
	addFile := func(path, source string) {
		entries, _ := parseFile(path, source)
		for _, e := range entries {
			// Later, more specific files override earlier ones so a re-added
			// local mapping wins over a rewritten subscription copy.
			seen[e.Host] = e
		}
	}
	addFile(hostsFile, "hosts")
	addFile(filepath.Join(addressbookDir, "addresses.csv"), "subscription")
	addFile(filepath.Join(addressbookDir, "local.csv"), "local")
	addFile(filepath.Join(addressbookDir, "privatehosts.txt"), "local")

	deleted := loadDenylist(addressbookDir)
	out := make([]Entry, 0, len(seen))
	for _, e := range seen {
		if deleted[e.Host] {
			continue
		}
		out = append(out, e)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Host < out[j].Host })
	return out, nil
}

func AddLocal(addressbookDir, host, dest string) error {
	host = normalizeHost(host)
	dest = strings.TrimSpace(dest)
	if host == "" || dest == "" {
		return os.ErrInvalid
	}
	if err := os.MkdirAll(addressbookDir, 0o700); err != nil {
		return err
	}
	if err := clearDenylistHost(addressbookDir, host); err != nil {
		return err
	}
	path := filepath.Join(addressbookDir, "local.csv")
	entries, _ := parseFile(path, "local")
	found := false
	for i, e := range entries {
		if e.Host == host {
			entries[i].Destination = dest
			found = true
			break
		}
	}
	if !found {
		entries = append(entries, Entry{Host: host, Destination: dest, Source: "local"})
	}
	return writeCSV(path, entries)
}

// Remove deletes a host from every known addressbook file and records the
// deletion so subscription rewrites cannot restore it after a restart.
func Remove(hostsFile, addressbookDir, host string) error {
	host = normalizeHost(host)
	if host == "" {
		return fmt.Errorf("host is required")
	}
	if err := os.MkdirAll(addressbookDir, 0o700); err != nil {
		return err
	}
	files := []string{
		hostsFile,
		filepath.Join(addressbookDir, "addresses.csv"),
		filepath.Join(addressbookDir, "local.csv"),
		filepath.Join(addressbookDir, "privatehosts.txt"),
	}
	for _, path := range files {
		if path == "" {
			continue
		}
		if err := removeHostFromFile(path, host); err != nil {
			return err
		}
	}
	return addDenylistHost(addressbookDir, host)
}

// RemoveLocal keeps the older helper for callers that only touch local.csv.
func RemoveLocal(addressbookDir, host string) error {
	return Remove("", addressbookDir, host)
}

func normalizeHost(host string) string {
	host = strings.ToLower(strings.TrimSpace(host))
	if host == "" {
		return ""
	}
	if !strings.HasSuffix(host, ".i2p") {
		host += ".i2p"
	}
	return host
}

func denylistPath(addressbookDir string) string {
	return filepath.Join(addressbookDir, "deleted.txt")
}

func loadDenylist(addressbookDir string) map[string]bool {
	out := map[string]bool{}
	f, err := os.Open(denylistPath(addressbookDir))
	if err != nil {
		return out
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		host := normalizeHost(sc.Text())
		if host != "" && !strings.HasPrefix(strings.TrimSpace(sc.Text()), "#") {
			out[host] = true
		}
	}
	return out
}

func addDenylistHost(addressbookDir, host string) error {
	deleted := loadDenylist(addressbookDir)
	deleted[host] = true
	return writeDenylist(addressbookDir, deleted)
}

func clearDenylistHost(addressbookDir, host string) error {
	deleted := loadDenylist(addressbookDir)
	if !deleted[host] {
		return nil
	}
	delete(deleted, host)
	return writeDenylist(addressbookDir, deleted)
}

func writeDenylist(addressbookDir string, deleted map[string]bool) error {
	hosts := make([]string, 0, len(deleted))
	for host := range deleted {
		hosts = append(hosts, host)
	}
	sort.Strings(hosts)
	var b strings.Builder
	for _, host := range hosts {
		b.WriteString(host)
		b.WriteByte('\n')
	}
	return atomicWrite(denylistPath(addressbookDir), []byte(b.String()))
}

func removeHostFromFile(path, host string) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	lines := strings.Split(string(raw), "\n")
	kept := make([]string, 0, len(lines))
	changed := false
	for _, line := range lines {
		entryHost := hostFromLine(line)
		if entryHost != "" && entryHost == host {
			changed = true
			continue
		}
		kept = append(kept, line)
	}
	if !changed {
		return nil
	}
	text := strings.Join(kept, "\n")
	if strings.HasSuffix(string(raw), "\n") && !strings.HasSuffix(text, "\n") {
		text += "\n"
	}
	return atomicWrite(path, []byte(text))
}

func hostFromLine(line string) string {
	trimmed := strings.TrimSpace(line)
	if trimmed == "" || strings.HasPrefix(trimmed, "#") {
		return ""
	}
	i := strings.IndexAny(trimmed, "=,")
	if i <= 0 {
		return ""
	}
	return normalizeHost(trimmed[:i])
}

func parseFile(path, source string) ([]Entry, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var out []Entry
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		host, dest := "", ""
		if i := strings.IndexAny(line, "=,"); i > 0 {
			host = strings.TrimSpace(line[:i])
			dest = strings.TrimSpace(line[i+1:])
		}
		if host == "" || dest == "" {
			continue
		}
		out = append(out, Entry{Host: normalizeHost(host), Destination: dest, Source: source})
	}
	return out, sc.Err()
}

func writeCSV(path string, entries []Entry) error {
	var b strings.Builder
	for _, e := range entries {
		b.WriteString(e.Host)
		b.WriteByte(',')
		b.WriteString(e.Destination)
		b.WriteByte('\n')
	}
	return atomicWrite(path, []byte(b.String()))
}

func atomicWrite(path string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}
