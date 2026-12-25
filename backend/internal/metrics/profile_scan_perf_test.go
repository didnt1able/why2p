package metrics

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"i2pd-desktop/backend/internal/xdg"
)

func TestPeerProfileScanReusesUnchangedFiles(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	data := filepath.Join(root, "i2pd")
	const n = 1200
	for i := 0; i < n; i++ {
		writeProfile(t, data, fmt.Sprintf("hash%04dxxxx", i), sampleProfile)
	}

	c := New(dirs)
	start := time.Now()
	snap := c.Refresh(Input{I2PDData: data})
	if elapsed := time.Since(start); elapsed > 2*time.Second {
		t.Fatalf("first scan of %d profiles took %s", n, elapsed)
	}
	if snap.PeerQuality.ProfiledPeers != n {
		t.Fatalf("profiled peers = %d", snap.PeerQuality.ProfiledPeers)
	}

	// Unreadable files prove the next scan reused mtime/size cache instead of
	// opening every profile again.
	_ = filepath.Walk(filepath.Join(data, "peerProfiles"), func(path string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() {
			return err
		}
		return os.Chmod(path, 0)
	})

	c.mu.Lock()
	c.lastProfileScan = time.Now().Add(-profileScanEvery - time.Second)
	c.lastPeerQualityScan = c.lastProfileScan
	c.mu.Unlock()

	start = time.Now()
	snap = c.Refresh(Input{I2PDData: data})
	if elapsed := time.Since(start); elapsed > 500*time.Millisecond {
		t.Fatalf("cached rescan took %s", elapsed)
	}
	if snap.PeerQuality.ProfiledPeers != n {
		t.Fatalf("cached rescan lost peers: %d", snap.PeerQuality.ProfiledPeers)
	}

	start = time.Now()
	for i := 0; i < 20; i++ {
		_ = c.Refresh(Input{I2PDData: data})
		_ = c.PeerQuality(data, 50)
	}
	if elapsed := time.Since(start); elapsed > 300*time.Millisecond {
		t.Fatalf("poll loop rescanned peerProfiles: %s", elapsed)
	}
}

func BenchmarkScanPeerProfileFilesCached(b *testing.B) {
	root := b.TempDir()
	data := filepath.Join(root, "i2pd")
	for i := 0; i < 2000; i++ {
		dir := filepath.Join(data, "peerProfiles", "p"+fmt.Sprintf("%d", i%10))
		_ = os.MkdirAll(dir, 0o700)
		_ = os.WriteFile(filepath.Join(dir, fmt.Sprintf("profile-hash%04dxxxx.txt", i)), []byte(sampleProfile), 0o600)
	}
	_, cache, err := scanPeerProfileFilesCached(data, nil)
	if err != nil {
		b.Fatal(err)
	}
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		_, cache, err = scanPeerProfileFilesCached(data, cache)
		if err != nil {
			b.Fatal(err)
		}
	}
}
