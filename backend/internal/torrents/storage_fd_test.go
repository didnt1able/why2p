package torrents

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

func TestStorageCapsOpenFiles(t *testing.T) {
	root := t.TempDir()
	dir := filepath.Join(root, "bundle")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	const n = 80
	for i := 0; i < n; i++ {
		name := filepath.Join(dir, fmt.Sprintf("f%03d.bin", i))
		if err := os.WriteFile(name, bytes.Repeat([]byte{byte(i)}, 64), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	raw, _, err := Build(dir, []string{"http://tracker2.postman.i2p/announce.php"}, 64)
	if err != nil {
		t.Fatal(err)
	}
	meta, err := Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	st, err := openStorage(meta, dir, false, true, root)
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	if got := st.OpenFiles(); got != 0 {
		t.Fatalf("openStorage kept %d files open", got)
	}
	for i := 0; i < n; i++ {
		off := int64(i) * 64
		got, err := st.ReadAt(off, 64)
		if err != nil {
			t.Fatal(err)
		}
		if got[0] != byte(i) {
			t.Fatalf("file %d payload %v", i, got[:4])
		}
		if st.OpenFiles() > maxOpenFiles {
			t.Fatalf("open files = %d, cap %d", st.OpenFiles(), maxOpenFiles)
		}
	}
	if st.OpenFiles() > maxOpenFiles {
		t.Fatalf("open files after scan = %d", st.OpenFiles())
	}
}
