package addressbook

import (
	"bufio"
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
			if _, ok := seen[e.Host]; !ok {
				seen[e.Host] = e
			}
		}
	}
	addFile(hostsFile, "hosts")
	addFile(filepath.Join(addressbookDir, "addresses.csv"), "subscription")
	addFile(filepath.Join(addressbookDir, "local.csv"), "local")
	addFile(filepath.Join(addressbookDir, "privatehosts.txt"), "local")

	out := make([]Entry, 0, len(seen))
	for _, e := range seen {
		out = append(out, e)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Host < out[j].Host })
	return out, nil
}

func AddLocal(addressbookDir, host, dest string) error {
	host = strings.ToLower(strings.TrimSpace(host))
	dest = strings.TrimSpace(dest)
	if host == "" || dest == "" {
		return os.ErrInvalid
	}
	if !strings.HasSuffix(host, ".i2p") {
		host += ".i2p"
	}
	if err := os.MkdirAll(addressbookDir, 0o700); err != nil {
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

func RemoveLocal(addressbookDir, host string) error {
	host = strings.ToLower(strings.TrimSpace(host))
	path := filepath.Join(addressbookDir, "local.csv")
	entries, err := parseFile(path, "local")
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	out := entries[:0]
	for _, e := range entries {
		if e.Host != host {
			out = append(out, e)
		}
	}
	return writeCSV(path, out)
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
		out = append(out, Entry{Host: strings.ToLower(host), Destination: dest, Source: source})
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
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(b.String()), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}
