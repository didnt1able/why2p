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

	c.Flush()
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

func TestParseTransportSessions(t *testing.T) {
	body := `
<pre>
Transports:
 NTCP2 ( 2 )
 ⇒ eUMJ: 1.34.195.13:43523   [112:2295]
    yXrJ: 5.8.34.105:29057 ⇒  [403:1049]
 NTCP2v6 ( 1 )
    abcd: [2001:db8::1]:1234   [1:2]
 SSU2 ( 1 )
 ⇒ qrst: 8.8.8.8:12345   [9:8]
 SSU2: Sessions are not available
</pre>
`
	got := ParseTransportSessions(body)
	if len(got) != 4 {
		t.Fatalf("sessions %+v", got)
	}
	byIP := map[string]TransportSession{}
	for _, session := range got {
		byIP[session.IP] = session
	}
	if byIP["1.34.195.13"].Protocol != "NTCP2" || byIP["1.34.195.13"].Family != "ipv4" {
		t.Fatalf("ntcp2 v4 %+v", byIP["1.34.195.13"])
	}
	if byIP["2001:db8::1"].Protocol != "NTCP2" || byIP["2001:db8::1"].Family != "ipv6" {
		t.Fatalf("ntcp2 v6 %+v", byIP["2001:db8::1"])
	}
	if byIP["8.8.8.8"].Protocol != "SSU2" || byIP["8.8.8.8"].Family != "ipv4" {
		t.Fatalf("ssu2 %+v", byIP["8.8.8.8"])
	}
}

func TestHistoryPersistsBandwidthUptimeAndReachability(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	c := New(dirs)
	in := Input{
		ReceivedBytes: 1000, SentBytes: 400, TransitBytes: 100,
		InboundBps: 2048, OutboundBps: 1024, TransitBps: 256,
		ControlOK: true, RouterPID: 9, UptimeMs: 120000,
		KnownPeers: 80, Floodfills: 12, InboundTunnels: 4, OutboundTunnels: 5,
		TransitTunnels: 9, TunnelSuccessRate: 88, NetStatus: 0, NetStatusText: "OK",
	}
	snap := c.Refresh(in)
	if snap.BandwidthHistoryAvailable {
		t.Fatalf("one sample should not claim a chart yet: %+v", snap)
	}
	if !snap.TunnelHealthAvailable || snap.TunnelSuccessRate != 88 || snap.TransitTunnels != 9 {
		t.Fatalf("tunnel health %+v", snap)
	}
	if !snap.UptimeAvailable || snap.UptimeMs != 120000 || snap.LongestUptimeMs != 120000 {
		t.Fatalf("uptime %+v", snap)
	}

	c.lastSample = c.lastSample.Add(-sampleEvery)
	in.ReceivedBytes = 1600
	in.SentBytes = 700
	in.TransitBytes = 180
	in.UptimeMs = 180000
	in.InboundBps = 4096
	snap = c.Refresh(in)
	if !snap.BandwidthHistoryAvailable || len(snap.BandwidthHistory1h) < 2 {
		t.Fatalf("history %+v", snap.BandwidthHistory1h)
	}
	if len(snap.BandwidthHistory24h) < 2 || len(snap.BandwidthHistory7d) < 2 {
		t.Fatalf("early 24h/7d charts should keep raw samples, 24h=%d 7d=%d", len(snap.BandwidthHistory24h), len(snap.BandwidthHistory7d))
	}
	if !snap.TrafficSplitAvailable || snap.OwnBytes != 900 || snap.TransitBytes != 80 {
		t.Fatalf("split own=%d transit=%d available=%v reason=%s", snap.OwnBytes, snap.TransitBytes, snap.TrafficSplitAvailable, snap.TrafficSplitReason)
	}
	if snap.OwnPercent+snap.TransitPercent != 100 {
		t.Fatalf("percents %d %d", snap.OwnPercent, snap.TransitPercent)
	}
	if !snap.ReachableHistoryAvailable || snap.ReachableOKPercent != 100 {
		t.Fatalf("reachable %+v", snap)
	}

	c.Flush()
	c2 := New(dirs)
	in.ControlOK = false
	in.UptimeMs = 0
	snap = c2.Refresh(in)
	if snap.LongestUptimeMs != 180000 || !snap.LongestUptimeAvailable {
		t.Fatalf("persisted longest %+v", snap)
	}
	if len(snap.BandwidthHistory1h) < 2 {
		t.Fatalf("persisted bandwidth history %+v", snap.BandwidthHistory1h)
	}
	if snap.TunnelHealthAvailable {
		t.Fatalf("offline tunnel health should be unavailable: %+v", snap)
	}
}

func TestActiveCountriesAndTransportMixFromSessions(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	raw := []byte(`{"peerHashes":["aaa","bbb","ccc"],"peerCountries":{"1.34.195.13":"TW","5.8.34.105":"DE","8.8.8.8":"US"},"peerNames":{"TW":"Taiwan","DE":"Germany","US":"United States"}}`)
	if err := os.WriteFile(filepath.Join(dirs.Data, "metrics.json"), raw, 0o600); err != nil {
		t.Fatal(err)
	}
	c := New(dirs)
	c.Refresh(Input{})
	c.transportsSeen = true
	c.transportsOK = true
	c.activeSessions = []TransportSession{
		{IP: "1.34.195.13", Protocol: "NTCP2", Family: "ipv4"},
		{IP: "5.8.34.105", Protocol: "NTCP2", Family: "ipv4"},
		{IP: "8.8.8.8", Protocol: "SSU2", Family: "ipv4"},
		{IP: "2001:db8::1", Protocol: "SSU2", Family: "ipv6"},
	}
	c.state.PeerCountries["2001:db8::1"] = "DE"
	c.state.PeerNames["DE"] = "Germany"
	c.live = Input{ConsoleOn: true, ControlOK: true}
	snap := c.snapshotLocked()
	if !snap.ActivePeersAvailable || snap.ActivePeers != 4 {
		t.Fatalf("active peers %+v", snap)
	}
	if !snap.TransportMixAvailable || snap.ConnectedPeers != 4 || snap.NTCP2Peers != 2 || snap.SSU2Peers != 2 {
		t.Fatalf("mix %+v", snap)
	}
	if snap.IPv4Peers != 3 || snap.IPv6Peers != 1 {
		t.Fatalf("families v4=%d v6=%d", snap.IPv4Peers, snap.IPv6Peers)
	}
	if snap.LifetimePeers != 3 {
		t.Fatalf("lifetime peers should stay at persisted addresses, got %d", snap.LifetimePeers)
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
