package logs

import (
	"os"
	"path/filepath"
	"testing"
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
