package logs

import (
	"bufio"
	"os"
	"strings"
	"sync"
)

type Line struct {
	Raw   string `json:"raw"`
	Level string `json:"level"`
}

type Reader struct {
	path string
	mu   sync.Mutex
}

func New(path string) *Reader { return &Reader{path: path} }

func (r *Reader) Path() string { return r.path }

func (r *Reader) Tail(limit int, level, query string) ([]Line, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	f, err := os.Open(r.path)
	if err != nil {
		if os.IsNotExist(err) {
			return []Line{}, nil
		}
		return nil, err
	}
	defer f.Close()
	var all []Line
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 0, 64*1024), 1024*1024)
	level = strings.ToLower(strings.TrimSpace(level))
	query = strings.ToLower(strings.TrimSpace(query))
	for sc.Scan() {
		raw := sc.Text()
		lv := DetectLevel(raw)
		if level != "" && level != "all" && lv != level {
			continue
		}
		if query != "" && !strings.Contains(strings.ToLower(raw), query) {
			continue
		}
		all = append(all, Line{Raw: raw, Level: lv})
	}
	if err := sc.Err(); err != nil {
		return nil, err
	}
	if limit > 0 && len(all) > limit {
		all = all[len(all)-limit:]
	}
	return all, nil
}

func (r *Reader) Clear() error {
	r.mu.Lock()
	defer r.mu.Unlock()
	return os.WriteFile(r.path, nil, 0o600)
}

func (r *Reader) Export() ([]byte, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	b, err := os.ReadFile(r.path)
	if err != nil && os.IsNotExist(err) {
		return []byte{}, nil
	}
	return b, err
}

func DetectLevel(line string) string {
	u := strings.ToLower(line)
	switch {
	case strings.Contains(u, "error") || strings.Contains(u, "crit"):
		return "error"
	case strings.Contains(u, "warn"):
		return "warn"
	case strings.Contains(u, "debug"):
		return "debug"
	default:
		return "info"
	}
}

// Follow returns newly appended lines after offset bytes.
func Follow(path string, offset int64) (lines []string, next int64, err error) {
	f, err := os.Open(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, 0, nil
		}
		return nil, offset, err
	}
	defer f.Close()
	st, err := f.Stat()
	if err != nil {
		return nil, offset, err
	}
	if st.Size() < offset {
		offset = 0
	}
	if _, err := f.Seek(offset, 0); err != nil {
		return nil, offset, err
	}
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		lines = append(lines, sc.Text())
	}
	return lines, st.Size(), sc.Err()
}
