package torrents

import (
	"bytes"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestFilePrioritySkipAndPieceWanted(t *testing.T) {
	root := t.TempDir()
	dir := filepath.Join(root, "bundle")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	keep := bytes.Repeat([]byte("keep-file-"), 400)
	skip := bytes.Repeat([]byte("skip-file-"), 400)
	if err := os.WriteFile(filepath.Join(dir, "keep.txt"), keep, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "skip.txt"), skip, 0o644); err != nil {
		t.Fatal(err)
	}
	raw, _, err := Build(dir, []string{"http://tracker2.postman.i2p/announce.php"}, 64)
	if err != nil {
		t.Fatal(err)
	}
	meta, err := Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.AddBytes(raw)
	if err != nil {
		t.Fatal(err)
	}
	files, err := m.Files(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(files) != 2 {
		t.Fatalf("files = %d", len(files))
	}
	skipIndex := 0
	for _, file := range files {
		if file.Path == "skip.txt" || filepath.Base(file.Path) == "skip.txt" {
			skipIndex = file.Index
		}
	}
	if err := m.SetFilePriority(rec.ID, skipIndex, "skip"); err != nil {
		t.Fatal(err)
	}
	files, err = m.Files(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	if files[skipIndex].Priority != "skip" {
		t.Fatalf("priority = %s", files[skipIndex].Priority)
	}
	prio := []string{prioNormal, prioNormal}
	prio[skipIndex] = prioSkip
	wanted := 0
	skippedOnly := 0
	for i := range meta.Pieces {
		if pieceWanted(meta, prio, i) {
			wanted++
		} else {
			skippedOnly++
		}
	}
	if skippedOnly == 0 {
		t.Fatal("expected at least one piece belonging only to the skipped file")
	}
	if wanted == 0 {
		t.Fatal("expected wanted pieces for the kept file")
	}
}

func TestSpeedLimiterHonorsRate(t *testing.T) {
	lim := &Limiter{}
	lim.SetRate(0)
	start := time.Now()
	lim.Wait(1024)
	if time.Since(start) > 50*time.Millisecond {
		t.Fatal("unlimited limiter blocked")
	}
	lim.SetRate(8 * 1024)
	start = time.Now()
	lim.Wait(8 * 1024)
	lim.Wait(8 * 1024)
	elapsed := time.Since(start)
	if elapsed < 700*time.Millisecond {
		t.Fatalf("limited waits finished too quickly: %s", elapsed)
	}
}

func TestSeedRatioAutoPause(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "ratio.txt")
	payload := bytes.Repeat([]byte("ratio-payload-"), 200)
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "ratio.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	if err := m.SetTorrentLimits(rec.ID, 0, 0, 1.0, false); err != nil {
		t.Fatal(err)
	}
	m.mu.Lock()
	it := m.byID(rec.ID)
	it.Uploaded = it.Downloaded + 10
	it.State = "seeding"
	it.Progress = 100
	have := append([]bool(nil), it.Have...)
	down, up := it.Downloaded, it.Uploaded
	m.mu.Unlock()
	m.noteStats(rec.ID, have, down, up, 0, 0, 0)
	got := m.List()[0]
	if got.State != "paused" {
		t.Fatalf("state = %s, want paused after seed ratio", got.State)
	}
}

func TestForceRecheckDoesNotTruncateSource(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "seed.bin")
	payload := bytes.Repeat([]byte("recheck-source-bytes-"), 300)
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	before, err := os.Stat(src)
	if err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	m.Start()
	t.Cleanup(m.Stop)
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "seed.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	assertCreatedSeeder(t, m, rec.ID, src, int64(len(payload)))
	if err := m.Recheck(rec.ID); err != nil {
		t.Fatal(err)
	}
	after, err := os.Stat(src)
	if err != nil {
		t.Fatal(err)
	}
	if after.Size() != before.Size() {
		t.Fatalf("source size %d -> %d", before.Size(), after.Size())
	}
	got, err := os.ReadFile(src)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatal("recheck mutated source content")
	}
	assertCreatedSeeder(t, m, rec.ID, src, int64(len(payload)))
	assertNoPlaceholder(t, filepath.Join(root, "dl"), "seed.bin")
}

func TestTrackerAddRemoveI2POnly(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "track.txt")
	if err := os.WriteFile(src, []byte("tracker policy"), 0o644); err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "track.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	if err := m.AddTracker(rec.ID, "http://tracker.example.com/announce"); err == nil {
		t.Fatal("clearnet tracker was accepted")
	}
	extra := "http://w7tpbzncbcocrqtwwm3nezhnnsw4ozadvi2hmvzdhrqzfxfum7wa.b32.i2p/a"
	if err := m.AddTracker(rec.ID, extra); err != nil {
		t.Fatal(err)
	}
	list, err := m.Trackers(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(list) != 2 {
		t.Fatalf("trackers = %+v", list)
	}
	if err := m.RemoveTracker(rec.ID, extra); err != nil {
		t.Fatal(err)
	}
	list, err = m.Trackers(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(list) != 1 || list[0].URL != "http://tracker2.postman.i2p/announce.php" {
		t.Fatalf("after remove = %+v", list)
	}
	if err := m.Reannounce(rec.ID); err != nil {
		t.Fatal(err)
	}
}

func TestCategoryPersistsAcrossReload(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "cat.txt")
	if err := os.WriteFile(src, []byte("category persist"), 0o644); err != nil {
		t.Fatal(err)
	}
	dir := filepath.Join(root, "state")
	m := New(dir, Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "cat.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	if err := m.SetCategory(rec.ID, "Linux ISOs", []string{"iso", "debian"}); err != nil {
		t.Fatal(err)
	}
	if err := m.SetGlobalLimits(Limits{DownLimit: 2048, UpLimit: 1024, AltDownLimit: 512, AltUpLimit: 256, AltEnabled: true}); err != nil {
		t.Fatal(err)
	}
	again := New(dir, Options{DownloadDir: filepath.Join(root, "other")})
	if err := again.Load(); err != nil {
		t.Fatal(err)
	}
	got := again.List()[0]
	if got.Category != "Linux ISOs" {
		t.Fatalf("category = %s", got.Category)
	}
	if len(got.Tags) != 2 {
		t.Fatalf("tags = %v", got.Tags)
	}
	lim := again.GlobalLimits()
	if !lim.AltEnabled || lim.DownLimit != 2048 || lim.AltUpLimit != 256 {
		t.Fatalf("limits = %+v", lim)
	}
}

func TestPiecesAndDetailEndpointsShape(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "piece.txt")
	payload := bytes.Repeat([]byte("piece-bar-"), 80)
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "piece.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	info, err := m.Pieces(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	if info.Count == 0 || info.PieceLength == 0 || info.Bitfield == "" {
		t.Fatalf("pieces = %+v", info)
	}
	if info.Have != info.Count {
		t.Fatalf("have %d count %d", info.Have, info.Count)
	}
	if info.ActivePieces == nil || info.DownloadingPieces == nil {
		t.Fatalf("active piece slices should be present: %+v", info)
	}
	if len(info.ActivePieces) != 0 {
		t.Fatalf("seed should have no active pieces: %v", info.ActivePieces)
	}
	peers, err := m.Peers(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	if peers == nil {
		t.Fatal("peers slice is nil")
	}
}

func TestPiecesPayloadIncludesActiveDownloadingPieces(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "active.bin")
	payload := bytes.Repeat([]byte("abcdefgh"), 40) // 320 bytes
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	raw, _, err := Build(src, []string{"http://tracker2.postman.i2p/announce.php"}, 64)
	if err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	m.Start()
	t.Cleanup(m.Stop)
	rec, err := m.AddBytes(raw)
	if err != nil {
		t.Fatal(err)
	}
	m.ensureSwarms()
	sw := waitForSwarm(t, m, rec.ID)
	sw.mu.Lock()
	if len(sw.have) < 5 {
		sw.mu.Unlock()
		t.Fatalf("expected several pieces, got %d", len(sw.have))
	}
	// Non-contiguous completion plus overlapping asked/got state.
	sw.have[0] = true
	sw.have[2] = true
	sw.have[4] = true
	if len(sw.asked) > 1 && len(sw.asked[1]) > 0 {
		sw.asked[1][0] = true
	}
	if len(sw.got) > 1 && len(sw.got[1]) > 0 {
		sw.got[1][0] = true // same piece as asked: must be deduplicated
	}
	if len(sw.asked) > 3 && len(sw.asked[3]) > 0 {
		sw.asked[3][0] = true
	}
	if len(sw.got) > 3 && len(sw.got[3]) > 0 {
		sw.got[3][0] = true
	}
	if len(sw.asked) > 0 && len(sw.asked[0]) > 0 {
		sw.asked[0][0] = true // already complete: must not appear as active
	}
	sw.mu.Unlock()

	info, err := m.Pieces(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	if info.Count < 5 {
		t.Fatalf("count = %d", info.Count)
	}
	if info.Have != 3 {
		t.Fatalf("have = %d bitfield=%s", info.Have, info.Bitfield)
	}
	if info.Bitfield == "" {
		t.Fatal("missing bitfield")
	}
	want := []int{1, 3}
	if len(info.ActivePieces) != len(want) {
		t.Fatalf("activePieces = %v want %v", info.ActivePieces, want)
	}
	for i, idx := range want {
		if info.ActivePieces[i] != idx {
			t.Fatalf("activePieces = %v want %v", info.ActivePieces, want)
		}
		if info.DownloadingPieces[i] != idx {
			t.Fatalf("downloadingPieces = %v want %v", info.DownloadingPieces, want)
		}
	}
	for i := 1; i < len(info.ActivePieces); i++ {
		if info.ActivePieces[i] <= info.ActivePieces[i-1] {
			t.Fatalf("active pieces not sorted unique: %v", info.ActivePieces)
		}
	}
}

func waitForSwarm(t *testing.T, m *Manager, id string) *swarm {
	t.Helper()
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		sw := m.swarmFor(id)
		if sw != nil {
			sw.mu.Lock()
			ready := sw.meta != nil && len(sw.have) > 0 && len(sw.asked) == len(sw.have)
			sw.mu.Unlock()
			if ready {
				return sw
			}
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal("swarm did not become ready")
	return nil
}
