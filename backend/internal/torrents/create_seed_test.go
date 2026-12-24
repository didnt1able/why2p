package torrents

import (
	"bytes"
	"context"
	"net/url"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"
)

func TestCreateAndSeedWhileLoopRunning(t *testing.T) {
	root := t.TempDir()
	downloadDir := filepath.Join(root, "dl")
	m := New(filepath.Join(root, "state"), Options{DownloadDir: downloadDir})
	m.Start()
	t.Cleanup(m.Stop)
	time.Sleep(50 * time.Millisecond)

	fileSrc := filepath.Join(root, "single.txt")
	filePayload := bytes.Repeat([]byte("single-file-seed-payload-"), 800)
	if err := os.WriteFile(fileSrc, filePayload, 0o644); err != nil {
		t.Fatal(err)
	}
	fileRec, err := m.Create(fileSrc, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "single.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	assertCreatedSeeder(t, m, fileRec.ID, fileSrc, int64(len(filePayload)))
	assertNoPlaceholder(t, downloadDir, "single.txt")
	assertPieceReads(t, m, fileRec.ID, filePayload)

	folder := filepath.Join(root, "bundle")
	if err := os.MkdirAll(filepath.Join(folder, "nested"), 0o755); err != nil {
		t.Fatal(err)
	}
	partA := bytes.Repeat([]byte("folder-a-"), 1200)
	partB := bytes.Repeat([]byte("folder-b-"), 900)
	if err := os.WriteFile(filepath.Join(folder, "a.txt"), partA, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(folder, "nested", "b.txt"), partB, 0o644); err != nil {
		t.Fatal(err)
	}
	folderRec, err := m.Create(folder, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "bundle.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	assertCreatedSeeder(t, m, folderRec.ID, folder, int64(len(partA)+len(partB)))
	assertNoPlaceholder(t, downloadDir, "bundle")
	assertPieceReads(t, m, folderRec.ID, append(append([]byte(nil), partA...), partB...))
}

func TestCreatedTorrentAnnouncesLeftZero(t *testing.T) {
	netw := startFakeSAM(t)
	var mu sync.Mutex
	var lefts []string
	root := t.TempDir()
	src := filepath.Join(root, "announce.txt")
	payload := []byte("announce left zero for created torrent")
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{
		DownloadDir: filepath.Join(root, "dl"),
		Endpoints:   netw.endpoints("http://127.0.0.1:9"),
		Announce: func(ctx context.Context, tracker string, q url.Values) ([]string, error) {
			mu.Lock()
			lefts = append(lefts, q.Get("left"))
			mu.Unlock()
			return nil, nil
		},
	})
	if _, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "announce.torrent"), true); err != nil {
		t.Fatal(err)
	}
	m.Start()
	t.Cleanup(m.Stop)
	waitFor(t, 8*time.Second, func() bool {
		mu.Lock()
		defer mu.Unlock()
		return len(lefts) > 0
	})
	mu.Lock()
	defer mu.Unlock()
	for _, left := range lefts {
		if left != "0" {
			t.Fatalf("announce left = %q, want 0", left)
		}
	}
}

func TestCreateSeedsReadOnlySourceWithoutMutation(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "readonly.txt")
	payload := bytes.Repeat([]byte("read-only-source-"), 400)
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(src, 0o444); err != nil {
		t.Fatal(err)
	}
	before, err := os.Stat(src)
	if err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	m.Start()
	t.Cleanup(m.Stop)
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "readonly.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	assertCreatedSeeder(t, m, rec.ID, src, int64(len(payload)))
	assertPieceReads(t, m, rec.ID, payload)
	got, err := os.ReadFile(src)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatal("read-only source content changed")
	}
	after, err := os.Stat(src)
	if err != nil {
		t.Fatal(err)
	}
	if after.Size() != before.Size() {
		t.Fatalf("read-only source size %d -> %d", before.Size(), after.Size())
	}
	if after.Mode().Perm() != 0o444 {
		t.Fatalf("read-only source mode = %o", after.Mode().Perm())
	}
}

func TestRemoveCreatedTorrentKeepsSourceFiles(t *testing.T) {
	root := t.TempDir()
	fileSrc := filepath.Join(root, "keep.txt")
	if err := os.WriteFile(fileSrc, []byte("keep this source file"), 0o644); err != nil {
		t.Fatal(err)
	}
	folder := filepath.Join(root, "keepdir")
	if err := os.MkdirAll(folder, 0o755); err != nil {
		t.Fatal(err)
	}
	nested := filepath.Join(folder, "inside.txt")
	if err := os.WriteFile(nested, []byte("keep this folder source"), 0o644); err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	fileRec, err := m.Create(fileSrc, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "keep.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	folderRec, err := m.Create(folder, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "keepdir.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	if err := m.Remove(fileRec.ID, true); err != nil {
		t.Fatal(err)
	}
	if err := m.Remove(folderRec.ID, true); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(fileSrc); err != nil {
		t.Fatalf("source file was deleted: %v", err)
	}
	if _, err := os.Stat(nested); err != nil {
		t.Fatalf("source folder was deleted: %v", err)
	}
}

func TestPauseResumeAndReloadPreserveCreatedSeeder(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "persist.txt")
	payload := []byte("persist created seeder state")
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	dir := filepath.Join(root, "state")
	downloadDir := filepath.Join(root, "dl")
	m := New(dir, Options{DownloadDir: downloadDir})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "persist.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	assertCreatedSeeder(t, m, rec.ID, src, int64(len(payload)))
	if err := m.Pause(rec.ID); err != nil {
		t.Fatal(err)
	}
	if m.List()[0].State != "paused" {
		t.Fatalf("pause state = %s", m.List()[0].State)
	}
	if err := m.Resume(rec.ID); err != nil {
		t.Fatal(err)
	}
	assertCreatedSeeder(t, m, rec.ID, src, int64(len(payload)))

	again := New(dir, Options{DownloadDir: filepath.Join(root, "other")})
	if err := again.Load(); err != nil {
		t.Fatal(err)
	}
	assertCreatedSeeder(t, again, rec.ID, src, int64(len(payload)))
	again.Start()
	t.Cleanup(again.Stop)
	assertPieceReads(t, again, rec.ID, payload)
	assertCreatedSeeder(t, again, rec.ID, src, int64(len(payload)))
	assertNoPlaceholder(t, downloadDir, "persist.txt")
}

func TestAnnounceLeftClampsCompleteAndNegative(t *testing.T) {
	if got := announceLeft(&item{Record: Record{Size: 50, Progress: 40, State: "downloading", Downloaded: 10}}); got != 40 {
		t.Fatalf("downloading left = %d", got)
	}
	if got := announceLeft(&item{Record: Record{Size: 50, Progress: 100, State: "seeding", Downloaded: 0}}); got != 0 {
		t.Fatalf("complete left = %d", got)
	}
	if got := announceLeft(&item{Record: Record{Size: 50, Progress: 20, State: "seeding", Downloaded: 0}}); got != 0 {
		t.Fatalf("seeding left = %d", got)
	}
	if got := announceLeft(&item{Record: Record{Size: 10, Progress: 50, State: "downloading", Downloaded: 25}}); got != 0 {
		t.Fatalf("negative left = %d", got)
	}
}

func TestSeedOnlyStorageOpensReadOnly(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "seed.bin")
	payload := []byte("seed-only storage payload")
	if err := os.WriteFile(src, payload, 0o444); err != nil {
		t.Fatal(err)
	}
	raw, _, err := Build(src, []string{"http://tracker2.postman.i2p/announce.php"}, 16)
	if err != nil {
		t.Fatal(err)
	}
	meta, err := Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	st, err := openStorage(meta, src, false, true, filepath.Dir(src))
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	got, err := st.ReadAt(0, len(payload))
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatalf("read = %q", got)
	}
	if err := st.WriteAt(0, []byte("xxxx")); err == nil {
		t.Fatal("seed-only storage accepted a write")
	}
	after, err := os.ReadFile(src)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(after, payload) {
		t.Fatal("seed-only storage mutated the source file")
	}
}

func assertCreatedSeeder(t *testing.T, m *Manager, id, savePath string, size int64) {
	t.Helper()
	deadline := time.Now().Add(3 * time.Second)
	for {
		it := snapshotItem(t, m, id)
		ok := it.SavePath == savePath &&
			it.Downloaded == size &&
			it.Size == size &&
			it.Progress == 100 &&
			it.State == "seeding" &&
			it.SeedOnly &&
			allHave(it.Have)
		if ok {
			return
		}
		if time.Now().After(deadline) {
			t.Fatalf("created seeder = %+v have=%v seedOnly=%v downloaded=%d", it.Record, it.Have, it.SeedOnly, it.Downloaded)
		}
		time.Sleep(50 * time.Millisecond)
	}
}

func snapshotItem(t *testing.T, m *Manager, id string) item {
	t.Helper()
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		t.Fatalf("missing torrent %s", id)
	}
	cp := *it
	cp.Have = append([]bool(nil), it.Have...)
	return cp
}

func assertNoPlaceholder(t *testing.T, downloadDir, name string) {
	t.Helper()
	path := filepath.Join(downloadDir, name)
	if _, err := os.Stat(path); err == nil {
		t.Fatalf("placeholder created at %s", path)
	} else if !os.IsNotExist(err) {
		t.Fatal(err)
	}
}

func assertPieceReads(t *testing.T, m *Manager, id string, payload []byte) {
	t.Helper()
	var store *storage
	waitFor(t, 5*time.Second, func() bool {
		m.mu.Lock()
		sw := m.swarms[id]
		m.mu.Unlock()
		if sw == nil {
			return false
		}
		sw.mu.Lock()
		defer sw.mu.Unlock()
		if sw.store == nil || sw.meta == nil || !allHave(sw.have) {
			return false
		}
		store = sw.store
		return true
	})
	got, err := store.ReadAt(0, len(payload))
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatalf("piece bytes = %q", got)
	}
}
