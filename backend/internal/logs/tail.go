package logs

import (
	"bufio"
	"bytes"
	"io"
	"os"
	"strings"
	"sync"
)

const (
	tailReadMin    = 256 << 10
	tailReadMax    = 2 << 20
	followMaxBytes = 1 << 20
	scanBufSize    = 64 << 10
	scanMaxToken   = 1024 * 1024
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
	st, err := f.Stat()
	if err != nil {
		return nil, err
	}
	if limit <= 0 {
		limit = 500
	}
	level = strings.ToLower(strings.TrimSpace(level))
	query = strings.ToLower(strings.TrimSpace(query))

	window := int64(tailReadMin)
	size := st.Size()
	for {
		raw, fromStart, err := readTailWindow(f, size, window)
		if err != nil {
			return nil, err
		}
		matched := filterLogLines(raw, level, query)
		if fromStart || len(matched) >= limit || window >= tailReadMax || window >= size {
			if len(matched) > limit {
				matched = matched[len(matched)-limit:]
			}
			return matched, nil
		}
		window *= 2
		if window > tailReadMax {
			window = tailReadMax
		}
	}
}

func readTailWindow(f *os.File, size, window int64) ([]byte, bool, error) {
	if size <= 0 {
		return []byte{}, true, nil
	}
	if window <= 0 {
		window = tailReadMin
	}
	start := size - window
	fromStart := false
	if start <= 0 {
		start = 0
		fromStart = true
	}
	buf := make([]byte, size-start)
	n, err := f.ReadAt(buf, start)
	if err != nil && err != io.EOF {
		return nil, false, err
	}
	buf = buf[:n]
	if !fromStart {
		if i := bytes.IndexByte(buf, '\n'); i >= 0 {
			buf = buf[i+1:]
		} else {
			buf = buf[:0]
		}
	}
	return buf, fromStart, nil
}

func filterLogLines(raw []byte, level, query string) []Line {
	if len(raw) == 0 {
		return []Line{}
	}
	var out []Line
	sc := bufio.NewScanner(bytes.NewReader(raw))
	sc.Buffer(make([]byte, 0, scanBufSize), scanMaxToken)
	for sc.Scan() {
		line := sc.Text()
		lv := DetectLevel(line)
		if level != "" && level != "all" && lv != level {
			continue
		}
		if query != "" && !strings.Contains(strings.ToLower(line), query) {
			continue
		}
		out = append(out, Line{Raw: line, Level: lv})
	}
	if out == nil {
		return []Line{}
	}
	return out
}

func (r *Reader) Clear() error {
	r.mu.Lock()
	defer r.mu.Unlock()
	return os.WriteFile(r.path, nil, 0o600)
}

func (r *Reader) Export() ([]byte, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	f, err := os.Open(r.path)
	if err != nil {
		if os.IsNotExist(err) {
			return []byte{}, nil
		}
		return nil, err
	}
	defer f.Close()
	st, err := f.Stat()
	if err != nil {
		return nil, err
	}
	// Keep exports bounded even if a leftover log grew without rotation.
	const exportMax = 32 << 20
	if st.Size() > exportMax {
		raw, _, err := readTailWindow(f, st.Size(), exportMax)
		return raw, err
	}
	return io.ReadAll(f)
}

func (r *Reader) WriteExport(w io.Writer) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	f, err := os.Open(r.path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	defer f.Close()
	_, err = io.Copy(w, f)
	return err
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
// If the file shrank, it was rotated or truncated and reading restarts at 0.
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
	size := st.Size()
	if size < offset {
		offset = 0
	}
	if size-offset > followMaxBytes {
		offset = size - followMaxBytes
	}
	if _, err := f.Seek(offset, 0); err != nil {
		return nil, offset, err
	}
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 0, scanBufSize), scanMaxToken)
	for sc.Scan() {
		lines = append(lines, sc.Text())
	}
	return lines, size, sc.Err()
}
