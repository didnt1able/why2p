package logs

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestRotateFilesKeepsBoundedBackups(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "i2pd.log")
	if err := os.WriteFile(path, []byte("first\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := RotateFiles(path, 3); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte("second\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := RotateFiles(path, 3); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte("third\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := RotateFiles(path, 3); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte("fourth\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := RotateFiles(path, 3); err != nil {
		t.Fatal(err)
	}

	if _, err := os.Stat(BackupPath(path, 4)); !os.IsNotExist(err) {
		t.Fatal("kept more than 3 backups")
	}
	got1, _ := os.ReadFile(BackupPath(path, 1))
	got2, _ := os.ReadFile(BackupPath(path, 2))
	got3, _ := os.ReadFile(BackupPath(path, 3))
	if string(got1) != "fourth\n" || string(got2) != "third\n" || string(got3) != "second\n" {
		t.Fatalf("backups = %q %q %q", got1, got2, got3)
	}
	active, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(active) != 0 {
		t.Fatalf("active log was not recreated empty: %q", active)
	}
}

func TestRotateIfNeededCapsActiveAndBackupSize(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "i2pd.log")
	body := strings.Repeat("12:00:00 info leftover floodfill log line\n", 4000)
	if err := os.WriteFile(path, []byte("HEAD-MARKER\n"+body+"TAIL-MARKER\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	st, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	maxBytes := int64(8 << 10)
	if st.Size() <= maxBytes {
		t.Fatalf("fixture too small: %d", st.Size())
	}

	reopened := 0
	rotated, err := RotateIfNeeded(path, maxBytes, 3, func() error {
		reopened++
		return nil
	}, 0)
	if err != nil {
		t.Fatal(err)
	}
	if !rotated {
		t.Fatal("expected rotation")
	}
	if reopened != 1 {
		t.Fatalf("reopen calls = %d", reopened)
	}
	active, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if active.Size() != 0 {
		t.Fatalf("active size = %d", active.Size())
	}
	backup, err := os.Stat(BackupPath(path, 1))
	if err != nil {
		t.Fatal(err)
	}
	if backup.Size() <= maxBytes {
		t.Fatal("fresh rotation should keep the closed log until the next trim pass")
	}
	if err := TrimToTail(BackupPath(path, 1), maxBytes); err != nil {
		t.Fatal(err)
	}
	backup, err = os.Stat(BackupPath(path, 1))
	if err != nil {
		t.Fatal(err)
	}
	if backup.Size() > maxBytes {
		t.Fatalf("backup size %d exceeds cap %d", backup.Size(), maxBytes)
	}
	raw, err := os.ReadFile(BackupPath(path, 1))
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(raw), "TAIL-MARKER") {
		t.Fatal("trimmed backup lost the newest lines")
	}
	if strings.Contains(string(raw), "HEAD-MARKER") {
		t.Fatal("trimmed backup still contains the start of a huge log")
	}

	r := New(path)
	if err := os.WriteFile(path, []byte("after-rotate info ready\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	lines, err := r.Tail(10, "", "")
	if err != nil {
		t.Fatal(err)
	}
	if len(lines) != 1 || lines[0].Raw != "after-rotate info ready" {
		t.Fatalf("tail after rotation = %+v", lines)
	}
}

func TestRotateIfNeededLeavesSmallLogAlone(t *testing.T) {
	path := filepath.Join(t.TempDir(), "i2pd.log")
	if err := os.WriteFile(path, []byte("small\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	rotated, err := RotateIfNeeded(path, DefaultLogMaxBytes, DefaultLogKeep, nil, 0)
	if err != nil {
		t.Fatal(err)
	}
	if rotated {
		t.Fatal("small log should not rotate")
	}
	raw, _ := os.ReadFile(path)
	if string(raw) != "small\n" {
		t.Fatalf("log changed: %q", raw)
	}
}
