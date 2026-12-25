package torrents

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestNoteStatsDoesNotRewriteStateEveryCall(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "note.txt")
	if err := os.WriteFile(src, []byte("payload-bytes-for-state-debounce"), 0o644); err != nil {
		t.Fatal(err)
	}
	dir := filepath.Join(root, "state")
	m := New(dir, Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "note.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	before, err := os.Stat(filepath.Join(dir, "state.json"))
	if err != nil {
		t.Fatal(err)
	}
	time.Sleep(20 * time.Millisecond)
	have := []bool{true}
	for i := 0; i < 50; i++ {
		m.noteStats(rec.ID, have, rec.Size, int64(i), 0, 0, 1)
	}
	after, err := os.Stat(filepath.Join(dir, "state.json"))
	if err != nil {
		t.Fatal(err)
	}
	if after.ModTime().After(before.ModTime()) {
		t.Fatalf("progress-only noteStats rewrote state.json")
	}
	start := time.Now()
	for i := 0; i < 200; i++ {
		if got := m.List(); len(got) != 1 {
			t.Fatalf("list = %+v", got)
		}
	}
	if elapsed := time.Since(start); elapsed > 200*time.Millisecond {
		t.Fatalf("List blocked for %s", elapsed)
	}
}

func TestHaveBitsRoundTrip(t *testing.T) {
	have := []bool{true, false, true, true, false, false, false, true, true}
	it := item{Have: append([]bool(nil), have...)}
	it.packHave()
	if len(it.Have) != 0 || it.HaveBits == "" || it.HaveCount != len(have) {
		t.Fatalf("packed %+v", it)
	}
	it.restoreHave()
	if len(it.Have) != len(have) {
		t.Fatalf("restored %v", it.Have)
	}
	for i := range have {
		if it.Have[i] != have[i] {
			t.Fatalf("bit %d: got %v want %v", i, it.Have[i], have[i])
		}
	}
}

func BenchmarkManagerList(b *testing.B) {
	root := b.TempDir()
	src := filepath.Join(root, "note.txt")
	if err := os.WriteFile(src, []byte("benchmark-payload"), 0o644); err != nil {
		b.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	if _, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "note.torrent"), true); err != nil {
		b.Fatal(err)
	}
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		_ = m.List()
	}
}
