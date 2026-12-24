package torrents

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestLivePublicSwarmMetadata(t *testing.T) {
	if os.Getenv("I2P_LIVE_SAM") == "" {
		t.Skip("live swarm check is optional")
	}
	root := t.TempDir()
	m := New(filepath.Join(root, "state"), Options{
		DownloadDir: filepath.Join(root, "dl"),
		Endpoints: func() Endpoints {
			return Endpoints{
				SAM:          "127.0.0.1:17656",
				Proxy:        "http://127.0.0.1:14444",
				SAMEnabled:   true,
				ProxyEnabled: true,
			}
		},
	})
	magnet := "magnet:?xt=urn:btih:440bff6b2f4faedf9b3aef9a8392109169be3294&dn=I2P+Update+2.5.1&tr=http%3A%2F%2Ftracker2.postman.i2p%2Fannounce.php"
	if _, err := m.AddMagnet(magnet); err != nil {
		t.Fatal(err)
	}
	m.Start()
	t.Cleanup(m.Stop)
	deadline := time.Now().Add(4 * time.Minute)
	var last Record
	for time.Now().Before(deadline) {
		list := m.List()
		if len(list) == 1 {
			last = list[0]
			if last.Progress > 0 {
				t.Logf("swarm download size=%d progress=%.2f peers=%d state=%s error=%s", last.Size, last.Progress, last.Peers, last.State, last.Error)
				return
			}
		}
		time.Sleep(2 * time.Second)
	}
	t.Fatalf("no metadata from public swarm: %+v", last)
}
