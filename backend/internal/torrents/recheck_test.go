package torrents

import (
	"os"
	"path/filepath"
	"testing"
)

func TestRecheckRestoresStateWhenMetadataMissing(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "note.txt")
	if err := os.WriteFile(src, []byte("recheck-restore"), 0o644); err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "note.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	before := rec.State
	m.mu.Lock()
	it := m.byID(rec.ID)
	path := it.TorrentFile
	it.TorrentFile = ""
	m.mu.Unlock()
	if err := m.Recheck(rec.ID); err == nil {
		t.Fatal("expected recheck to fail without metadata")
	}
	m.mu.Lock()
	got := m.byID(rec.ID)
	state, errText := got.State, got.Error
	got.TorrentFile = path
	m.mu.Unlock()
	if state == "checking" {
		t.Fatalf("state stuck in checking")
	}
	if state != before && state != "seeding" && state != "paused" && state != "downloading" {
		t.Fatalf("state = %q, want previous %q", state, before)
	}
	if errText == "" {
		t.Fatal("expected recheck error to be recorded")
	}
}
