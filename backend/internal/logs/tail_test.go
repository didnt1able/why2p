package logs

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestTailFilterAndClear(t *testing.T) {
	path := filepath.Join(t.TempDir(), "i2pd.log")
	content := "12:00:00 info started\n12:00:01 warn slow\n12:00:02 error boom\n"
	if err := os.WriteFile(path, []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}
	r := New(path)
	lines, err := r.Tail(10, "error", "")
	if err != nil {
		t.Fatal(err)
	}
	if len(lines) != 1 || lines[0].Level != "error" {
		t.Fatalf("filter = %+v", lines)
	}
	if err := r.Clear(); err != nil {
		t.Fatal(err)
	}
	lines, _ = r.Tail(10, "", "")
	if len(lines) != 0 {
		t.Fatalf("clear failed: %+v", lines)
	}
}

func TestTailReadsOnlyTheEndOfALargeLog(t *testing.T) {
	path := filepath.Join(t.TempDir(), "i2pd.log")
	f, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := f.WriteString("START-OF-HUGE-LOG should never be required for tail\n"); err != nil {
		t.Fatal(err)
	}
	chunk := strings.Repeat("12:00:00 info padding line for a large floodfill log file\n", 1024)
	for i := 0; i < 80; i++ { // ~4.5 MiB
		if _, err := f.WriteString(chunk); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := f.WriteString("12:00:09 error last-line-marker\n"); err != nil {
		t.Fatal(err)
	}
	if err := f.Close(); err != nil {
		t.Fatal(err)
	}
	st, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if st.Size() < 4<<20 {
		t.Fatalf("fixture too small: %d", st.Size())
	}

	r := New(path)
	start := time.Now()
	lines, err := r.Tail(20, "", "")
	if err != nil {
		t.Fatal(err)
	}
	if elapsed := time.Since(start); elapsed > 400*time.Millisecond {
		t.Fatalf("tail of large log took %s", elapsed)
	}
	if len(lines) != 20 {
		t.Fatalf("got %d lines", len(lines))
	}
	if lines[len(lines)-1].Raw != "12:00:09 error last-line-marker" {
		t.Fatalf("last line = %q", lines[len(lines)-1].Raw)
	}
	for _, line := range lines {
		if strings.Contains(line.Raw, "START-OF-HUGE-LOG") {
			t.Fatal("tail loaded the beginning of a multi-megabyte log")
		}
	}
}

func TestFollowRestartsAfterRotationOrTruncate(t *testing.T) {
	path := filepath.Join(t.TempDir(), "i2pd.log")
	if err := os.WriteFile(path, []byte("old-1\nold-2\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	lines, next, err := Follow(path, 0)
	if err != nil {
		t.Fatal(err)
	}
	if len(lines) != 2 || next == 0 {
		t.Fatalf("initial follow lines=%v next=%d", lines, next)
	}
	if err := os.WriteFile(path, []byte("new-1\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	lines, next, err = Follow(path, next)
	if err != nil {
		t.Fatal(err)
	}
	if len(lines) != 1 || lines[0] != "new-1" {
		t.Fatalf("after truncate follow=%v next=%d", lines, next)
	}
}
