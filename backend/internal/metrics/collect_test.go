package metrics

import (
	"net"
	"os"
	"path/filepath"
	"testing"

	"i2pd-desktop/backend/internal/xdg"
)

func parseIP(text string) net.IP { return net.ParseIP(text) }

func TestAccumulateAcrossRestart(t *testing.T) {
	total, last := accumulate(0, 0, 100, true)
	if total != 100 || last != 100 {
		t.Fatalf("first sample: %d %d", total, last)
	}
	total, last = accumulate(total, last, 140, true)
	if total != 140 || last != 140 {
		t.Fatalf("delta: %d %d", total, last)
	}
	total, last = accumulate(total, last, 25, false)
	if total != 165 || last != 25 {
		t.Fatalf("restart: %d %d", total, last)
	}
	total, last = accumulate(total, last, 10, true)
	if total != 175 || last != 10 {
		t.Fatalf("counter drop: %d %d", total, last)
	}
}

func TestParseTransportIPs(t *testing.T) {
	body := `
<div class="listitem"> &#8658; eUMJ: 1.34.195.13:43523 &nbsp;  [112:2295]</div>
<div class="listitem"> &#8658; yXrJ: 5.8.34.105:29057 &nbsp;  [403:1049]</div>
<div class="listitem"> &#8658; abcd: [2001:db8::1]:1234 &nbsp;  [1:2]</div>
<div class="listitem"> &#8658; eUMJ: 1.34.195.13:43523 &nbsp;  [112:2295]</div>
`
	got := ParseTransportIPs(body)
	want := map[string]bool{"1.34.195.13": true, "5.8.34.105": true, "2001:db8::1": true}
	if len(got) != 3 {
		t.Fatalf("got %v", got)
	}
	for _, ip := range got {
		if !want[ip] {
			t.Fatalf("unexpected %s in %v", ip, got)
		}
	}
}

func TestProfileConnected(t *testing.T) {
	if profileConnected("connected=false\n") {
		t.Fatal("false profile counted")
	}
	if !profileConnected("lastupdate=1\nconnected=true\n") {
		t.Fatal("true profile missed")
	}
}

func TestCollectorPersistsLifetimePeersAndBytes(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	profileDir := filepath.Join(root, "i2pd", "peerProfiles", "ab")
	if err := os.MkdirAll(profileDir, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(profileDir, "profile-aaa.txt"), []byte("connected=true\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(profileDir, "profile-bbb.txt"), []byte("connected=false\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	c := New(dirs)
	snap := c.Refresh(Input{ReceivedBytes: 1000, SentBytes: 400, ControlOK: true, RouterPID: 9, I2PDData: filepath.Join(root, "i2pd")})
	if !snap.DownloadedAvailable || snap.DownloadedBytes != 1000 || snap.UploadedBytes != 400 || snap.BandwidthBytes != 1400 {
		t.Fatalf("bytes %+v", snap)
	}
	if !snap.LifetimePeersAvailable || snap.LifetimePeers != 1 {
		t.Fatalf("peers %+v", snap)
	}

	c2 := New(dirs)
	snap = c2.Refresh(Input{ReceivedBytes: 50, SentBytes: 20, ControlOK: true, RouterPID: 11, I2PDData: filepath.Join(root, "i2pd")})
	if snap.DownloadedBytes != 1050 || snap.UploadedBytes != 420 {
		t.Fatalf("persisted restart %+v", snap)
	}
	if snap.LifetimePeers != 1 {
		t.Fatalf("persisted peers %+v", snap)
	}

	snap = c2.Refresh(Input{ControlOK: false, I2PDData: filepath.Join(root, "missing")})
	if !snap.DownloadedAvailable || snap.DownloadedBytes != 1050 {
		t.Fatalf("offline persisted bytes %+v", snap)
	}
}

func TestLifetimePeersFallsBackToObservedAddresses(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	raw := []byte(`{"peerCountries":{"1.34.195.13":"TW","5.8.34.105":"DE"},"peerNames":{"TW":"Taiwan","DE":"Germany"}}`)
	if err := os.WriteFile(filepath.Join(dirs.Data, "metrics.json"), raw, 0o600); err != nil {
		t.Fatal(err)
	}
	c := New(dirs)
	snap := c.Refresh(Input{})
	if !snap.LifetimePeersAvailable || snap.LifetimePeers != 2 {
		t.Fatalf("fallback peers %+v", snap)
	}
}

func TestUnavailableWithoutSources(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	_ = os.MkdirAll(dirs.Data, 0o700)
	t.Setenv("I2PD_DESKTOP_GEOIP", filepath.Join(root, "missing.mmdb"))
	c := New(dirs)
	snap := c.Refresh(Input{})
	if snap.DownloadedAvailable || snap.UploadedAvailable || snap.BandwidthAvailable || snap.LifetimePeersAvailable {
		t.Fatalf("expected unavailable metrics, got %+v", snap)
	}
	if snap.CountriesAvailable {
		t.Fatalf("expected countries unavailable, got %+v", snap)
	}
}

func TestLocalCountryLookup(t *testing.T) {
	db := FindDatabase()
	if db == "" {
		t.Skip("local country database is not installed")
	}
	t.Setenv("I2PD_DESKTOP_GEOIP", db)
	g := geoDB{}
	code, name, ok := g.lookup(parseIP("8.8.8.8"))
	if !ok || code != "US" || name == "" {
		t.Fatalf("lookup 8.8.8.8: %v %s %s", ok, code, name)
	}
}
