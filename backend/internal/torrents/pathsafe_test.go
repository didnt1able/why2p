package torrents

import (
	"crypto/sha1"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestSafeNameCannotEscape(t *testing.T) {
	cases := []string{
		"",
		".",
		"..",
		"../outside",
		"..\\outside",
		"/etc/passwd",
		"C:\\Windows",
		"foo/../../etc",
		"foo\x00bar",
	}
	for _, name := range cases {
		got := safeName(name)
		if got == "" || got == "." || got == ".." {
			t.Fatalf("safeName(%q) = %q", name, got)
		}
		if strings.ContainsAny(got, `/\`) || strings.ContainsRune(got, 0) {
			t.Fatalf("safeName(%q) kept a separator: %q", name, got)
		}
		if filepath.Base(got) != got {
			t.Fatalf("safeName(%q) = %q is not a single segment", name, got)
		}
	}
}

func TestParseRejectsTraversalNamesAndPaths(t *testing.T) {
	if _, err := Parse(mustTorrent(t, "../escape.txt", nil)); err == nil {
		t.Fatal("expected single-file ../ name to be rejected")
	}
	if _, err := Parse(mustTorrent(t, "bundle", [][]string{{"..", "escape.txt"}})); err == nil {
		t.Fatal("expected multi-file .. segment to be rejected")
	}
	if _, err := Parse(mustTorrent(t, "bundle", [][]string{{"ok", "foo/bar"}})); err == nil {
		t.Fatal("expected slash inside a path segment to be rejected")
	}
	if _, err := Parse(mustTorrent(t, "bundle", [][]string{{""}})); err == nil {
		t.Fatal("expected empty path segment to be rejected")
	}
}

func TestAddBytesRejectsTraversalTorrents(t *testing.T) {
	root := t.TempDir()
	downloadDir := filepath.Join(root, "dl")
	m := New(filepath.Join(root, "state"), Options{DownloadDir: downloadDir})

	if _, err := m.AddBytes(mustTorrent(t, "../escape.txt", nil)); err == nil {
		t.Fatal("AddBytes accepted a single-file traversal torrent")
	}
	if _, err := m.AddBytes(mustTorrent(t, "bundle", [][]string{{"..", "..", "escape.txt"}})); err == nil {
		t.Fatal("AddBytes accepted a multi-file traversal torrent")
	}
	if _, err := os.Stat(filepath.Join(root, "escape.txt")); err == nil {
		t.Fatal("traversal torrent wrote outside the download directory")
	}
}

func TestOpenStorageRejectsEscapingFilePaths(t *testing.T) {
	root := t.TempDir()
	downloadDir := filepath.Join(root, "dl")
	if err := os.MkdirAll(downloadDir, 0o755); err != nil {
		t.Fatal(err)
	}
	savePath := filepath.Join(downloadDir, "bundle")
	meta := &Meta{
		Name:  "bundle",
		Total: 4,
		Files: []FileEntry{{Path: filepath.Join("..", "escape.txt"), Length: 4}},
	}
	if _, err := openStorage(meta, savePath, true, false, downloadDir); err == nil {
		t.Fatal("openStorage created a file outside the download directory")
	}
	if _, err := os.Stat(filepath.Join(downloadDir, "escape.txt")); err == nil {
		t.Fatal("escaping file was created")
	}

	single := &Meta{
		Name:  "../escape.txt",
		Total: 4,
		Files: []FileEntry{{Path: "../escape.txt", Length: 4}},
	}
	outside := filepath.Join(root, "escape.txt")
	if _, err := openStorage(single, outside, true, false, downloadDir); err == nil {
		t.Fatal("openStorage wrote a single-file torrent outside downloadDir")
	}
}

func TestRemoveDeleteFilesStaysInsideDownloadDir(t *testing.T) {
	root := t.TempDir()
	downloadDir := filepath.Join(root, "dl")
	if err := os.MkdirAll(downloadDir, 0o755); err != nil {
		t.Fatal(err)
	}
	secret := filepath.Join(root, "secret.txt")
	if err := os.WriteFile(secret, []byte("keep-me"), 0o644); err != nil {
		t.Fatal(err)
	}
	inside := filepath.Join(downloadDir, "payload")
	if err := os.MkdirAll(inside, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(inside, "file.txt"), []byte("gone"), 0o644); err != nil {
		t.Fatal(err)
	}

	m := New(filepath.Join(root, "state"), Options{DownloadDir: downloadDir})
	m.mu.Lock()
	m.items = []*item{
		{Record: Record{ID: "escape", SavePath: filepath.Join(downloadDir, "..", "secret.txt")}, ConfineRoot: downloadDir},
		{Record: Record{ID: "safe", SavePath: inside}, ConfineRoot: downloadDir},
	}
	m.mu.Unlock()

	if err := m.Remove("escape", true); err == nil {
		t.Fatal("expected delete-with-files to fail for a path outside the download directory")
	}
	if len(m.List()) != 2 {
		t.Fatalf("failed delete removed the torrent record: %+v", m.List())
	}
	got, err := os.ReadFile(secret)
	if err != nil {
		t.Fatal(err)
	}
	if string(got) != "keep-me" {
		t.Fatalf("secret = %q", got)
	}

	if err := m.Remove("safe", true); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(inside); !os.IsNotExist(err) {
		t.Fatalf("expected confined payload to be deleted, err=%v", err)
	}
}

func TestSetDownloadDirKeepsExistingTorrentRoot(t *testing.T) {
	root := t.TempDir()
	downloadDir := filepath.Join(root, "dl")
	m := New(filepath.Join(root, "state"), Options{DownloadDir: downloadDir})
	raw := mustTorrent(t, "note.txt", nil)
	rec, err := m.AddBytes(raw)
	if err != nil {
		t.Fatal(err)
	}
	meta, err := Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	st, err := openStorage(meta, rec.SavePath, true, false, downloadDir)
	if err != nil {
		t.Fatal(err)
	}
	st.Close()

	nextDir := filepath.Join(root, "other")
	if err := m.SetDownloadDir(nextDir); err != nil {
		t.Fatal(err)
	}
	m.mu.Lock()
	it := m.byID(rec.ID)
	confine := m.confineRootLocked(it)
	save := it.SavePath
	m.mu.Unlock()
	if confine != downloadDir {
		t.Fatalf("confine root = %s, want %s", confine, downloadDir)
	}
	st, err = openStorage(meta, save, false, false, confine)
	if err != nil {
		t.Fatal(err)
	}
	st.Close()
	if err := m.Recheck(rec.ID); err != nil {
		t.Fatalf("recheck after download dir change: %v", err)
	}
	if _, err := openStorage(meta, save, false, false, nextDir); err == nil {
		t.Fatal("storage open should stay bound to the torrent's original download directory")
	}
	escaped := &Meta{
		Name:  "note.txt",
		Total: 1,
		Files: []FileEntry{{Path: filepath.Join("..", "secret.txt"), Length: 1}},
	}
	if _, err := openStorage(escaped, save, false, false, confine); err == nil {
		t.Fatal("escaped file path should still be rejected after download dir change")
	}
}

func mustTorrent(t *testing.T, name string, files [][]string) []byte {
	t.Helper()
	piece := sha1.Sum([]byte("x"))
	info := map[string]any{
		"name":         name,
		"piece length": int64(16),
		"pieces":       string(piece[:]),
	}
	if len(files) == 0 {
		info["length"] = int64(1)
	} else {
		var list []any
		for _, parts := range files {
			path := make([]any, 0, len(parts))
			for _, part := range parts {
				path = append(path, part)
			}
			list = append(list, map[string]any{"length": int64(1), "path": path})
		}
		info["files"] = list
	}
	raw, err := Marshal(map[string]any{
		"announce": "http://tracker2.postman.i2p/announce.php",
		"info":     info,
	})
	if err != nil {
		t.Fatal(err)
	}
	return raw
}
