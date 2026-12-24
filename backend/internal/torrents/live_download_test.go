package torrents

import (
	"net/url"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestLiveSAMTorrentDownload(t *testing.T) {
	if os.Getenv("I2P_LIVE_SAM") == "" {
		t.Skip("live SAM check is optional")
	}
	tracker := startFakeTracker(t)
	payload := []byte("live sam torrent payload")
	src := filepath.Join(t.TempDir(), "live.txt")
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	endpoints := func() Endpoints {
		return Endpoints{
			SAM:          "127.0.0.1:17656",
			Proxy:        tracker.URL,
			SAMEnabled:   true,
			ProxyEnabled: true,
		}
	}

	seedRoot := t.TempDir()
	seed := New(filepath.Join(seedRoot, "state"), Options{DownloadDir: filepath.Join(seedRoot, "dl"), Endpoints: endpoints})
	torrentPath := filepath.Join(seedRoot, "live.torrent")
	rec, err := seed.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, torrentPath, true)
	if err != nil {
		t.Fatal(err)
	}
	seed.Start()
	t.Cleanup(seed.Stop)

	leecherRoot := t.TempDir()
	leecher := New(filepath.Join(leecherRoot, "state"), Options{DownloadDir: filepath.Join(leecherRoot, "dl"), Endpoints: endpoints})
	magnet := "magnet:?xt=urn:btih:" + rec.InfoHash + "&dn=live.txt&tr=" + url.QueryEscape("http://tracker2.postman.i2p/announce.php")
	if _, err := leecher.AddMagnet(magnet); err != nil {
		t.Fatal(err)
	}
	leecher.Start()
	t.Cleanup(leecher.Stop)

	dest := filepath.Join(leecherRoot, "dl", "live.txt")
	deadline := time.Now().Add(3 * time.Minute)
	for time.Now().Before(deadline) {
		got, err := os.ReadFile(dest)
		list := leecher.List()
		if err == nil && string(got) == string(payload) && len(list) == 1 && list[0].Progress >= 100 {
			if !tracker.sawIP() {
				t.Fatal("announce omitted ip")
			}
			return
		}
		time.Sleep(time.Second)
	}
	t.Fatalf("live download failed: %+v", leecher.List())
}
