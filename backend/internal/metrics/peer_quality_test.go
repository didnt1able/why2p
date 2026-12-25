package metrics

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"i2pd-desktop/backend/internal/xdg"
)

const sampleProfile = `lastupdatetimestamp=1700000000
lastunreachabletime=0

[participation]
agreed=142
declined=3
nonreplied=1

[usage]
taken=38
rejected=1
connected=true
`

func TestParsePeerProfileINI(t *testing.T) {
	got := parsePeerProfile(sampleProfile, "a9f3c1d8xxxx", "/tmp/profile-a9f3c1d8xxxx.txt")
	if got.Malformed {
		t.Fatal("valid profile marked malformed")
	}
	if got.Agreed != 142 || got.Declined != 3 || got.NonReplied != 1 {
		t.Fatalf("participation %+v", got)
	}
	if got.Taken != 38 || got.Rejected != 1 || !got.Connected {
		t.Fatalf("usage %+v", got)
	}
	if got.LastUpdate != 1700000000 {
		t.Fatalf("timestamp %d", got.LastUpdate)
	}
}

func TestParsePeerProfileLegacyTimeAndFloatNonReplied(t *testing.T) {
	body := "lastupdatetime=2024-Jan-02 03:04:05\n[participation]\nagreed=4\ndeclined=1\nnonreplied=0.5\n[usage]\nconnected=false\n"
	got := parsePeerProfile(body, "legacyhash", "")
	if got.LastUpdate == 0 {
		t.Fatal("legacy lastupdatetime was not parsed")
	}
	if got.NonReplied != 0.5 {
		t.Fatalf("nonreplied %v", got.NonReplied)
	}
	if got.Connected {
		t.Fatal("connected should be false")
	}
}

func TestParsePeerProfileMalformedAndEmpty(t *testing.T) {
	empty := parsePeerProfile("", "x", "")
	if !empty.Malformed {
		t.Fatal("empty file should be malformed")
	}
	junk := parsePeerProfile("not a profile\nstill junk\n", "x", "")
	if !junk.Malformed {
		t.Fatal("file without keys should be malformed")
	}
	partial := parsePeerProfile("[participation]\nagreed=nope\ndeclined=2\n", "x", "")
	if partial.Malformed || partial.Agreed != 0 || partial.Declined != 2 {
		t.Fatalf("partial %+v", partial)
	}
}

func TestIdentHashFromProfileName(t *testing.T) {
	if got := identHashFromProfileName("profile-abc~def.txt"); got != "abc~def" {
		t.Fatalf("got %q", got)
	}
	if identHashFromProfileName("profile-../etc.txt") != "" {
		t.Fatal("path traversal name accepted")
	}
	if identHashFromProfileName("notes.txt") != "" {
		t.Fatal("non-profile file accepted")
	}
}

func TestScorePeerQualityTiersAndZeroAttempts(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	good := PeerProfile{Agreed: 140, Declined: 3, NonReplied: 1, Taken: 38, Rejected: 1, Connected: true, LastUpdate: now.Unix()}
	score, tier := ScorePeerQuality(good, true, now)
	if tier != "good" || score < 80 {
		t.Fatalf("good peer score=%d tier=%s", score, tier)
	}

	fair := PeerProfile{Agreed: 64, Declined: 9, NonReplied: 6, Taken: 15, Rejected: 3, Connected: true, LastUpdate: now.Unix()}
	score, tier = ScorePeerQuality(fair, true, now)
	if tier != "fair" && tier != "good" {
		t.Fatalf("fair-ish peer score=%d tier=%s", score, tier)
	}
	if score < 60 {
		t.Fatalf("expected at least fair, score=%d", score)
	}

	poor := PeerProfile{Agreed: 9, Declined: 17, NonReplied: 12, Taken: 2, Rejected: 9, Connected: true, LastUpdate: now.Unix()}
	score, tier = ScorePeerQuality(poor, true, now)
	if tier != "poor" || score >= 60 {
		t.Fatalf("poor peer score=%d tier=%s", score, tier)
	}

	zero := PeerProfile{Connected: true, LastUpdate: now.Unix()}
	score, tier = ScorePeerQuality(zero, false, now)
	if score < 0 || score > 100 {
		t.Fatalf("zero-attempt score out of range: %d", score)
	}
	if tier == "unreachable" {
		t.Fatal("zero attempts should not be unreachable without lastunreachabletime")
	}

	unreachable := PeerProfile{
		Agreed: 3, Declined: 6, NonReplied: 28, Taken: 0, Rejected: 4,
		Connected: false, LastUnreachable: now.Unix() - 240, LastUpdate: now.Unix(),
	}
	score, tier = ScorePeerQuality(unreachable, false, now)
	if tier != "unreachable" {
		t.Fatalf("expected unreachable, got %s score=%d", tier, score)
	}

	recovered, tier := ScorePeerQuality(unreachable, true, now)
	if tier == "unreachable" {
		t.Fatalf("live session should clear unreachable, score=%d", recovered)
	}
}

func TestParseTransportSessionsIdentAndBytes(t *testing.T) {
	body := `
<pre>
Transports:
 NTCP2 ( 1 )
 ⇒ eUMJ: 1.34.195.13:43523   [112:2295]
 SSU2 ( 1 )
    qrst: 8.8.8.8:12345   [9:8]
</pre>
`
	got := ParseTransportSessions(body)
	if len(got) != 2 {
		t.Fatalf("sessions %+v", got)
	}
	byIP := map[string]TransportSession{}
	for _, session := range got {
		byIP[session.IP] = session
	}
	ntcp := byIP["1.34.195.13"]
	if ntcp.IdentAbbrev != "eUMJ" || ntcp.TxBytes != 112 || ntcp.RxBytes != 2295 {
		t.Fatalf("ntcp %+v", ntcp)
	}
	ssu := byIP["8.8.8.8"]
	if ssu.IdentAbbrev != "qrst" || ssu.Protocol != "SSU2" || ssu.RxBytes != 8 || ssu.TxBytes != 9 {
		t.Fatalf("ssu %+v", ssu)
	}
}

func TestPeerQualityMergeAndSummary(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	data := filepath.Join(root, "i2pd")
	writeProfile(t, data, "eUMJhashAAAA", sampleProfile)
	writeProfile(t, data, "poorhashBBBB", "lastupdatetimestamp=1700000000\n[participation]\nagreed=9\ndeclined=17\nnonreplied=12\n[usage]\ntaken=2\nrejected=9\nconnected=true\n")

	c := New(dirs)
	c.Refresh(Input{I2PDData: data, ConsoleOn: true})
	c.transportsSeen = true
	c.activeSessions = []TransportSession{
		{IP: "8.8.8.8", Protocol: "NTCP2", Family: "ipv4", IdentAbbrev: "eUMJ", RxBytes: 4800, TxBytes: 3100},
	}
	c.state.PeerCountries["8.8.8.8"] = "DE"
	c.state.PeerNames["DE"] = "Germany"
	c.lastPeerQualityScan = time.Time{}
	c.lastProfileScan = time.Time{}
	c.mu.Lock()
	c.scanPeerProfilesLocked(data)
	snap := c.peerQualityLocked(time.Unix(1_700_000_100, 0), 50)
	c.mu.Unlock()
	if !snap.Available || snap.ProfiledPeers != 2 {
		t.Fatalf("summary %+v", snap.PeerQualitySummary)
	}
	if snap.ActiveSessions != 1 {
		t.Fatalf("active %d", snap.ActiveSessions)
	}
	var merged PeerQualityPeer
	for _, peer := range snap.Peers {
		if peer.IdentHash == "eUMJhashAAAA" {
			merged = peer
		}
	}
	if !merged.Active || merged.Transport != "NTCP2" || merged.Country != "DE" || merged.RxBytes != 4800 {
		t.Fatalf("merged %+v", merged)
	}
	if snap.Rating == "" || snap.Score < 0 || snap.Score > 100 {
		t.Fatalf("rating %+v", snap.PeerQualitySummary)
	}
}

func TestPeerQualityCachesProfileScan(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	data := filepath.Join(root, "i2pd")
	writeProfile(t, data, "firsthash1111", sampleProfile)

	c := New(dirs)
	first := c.PeerQuality(data, 20)
	if first.ProfiledPeers != 1 {
		t.Fatalf("first scan %+v", first.PeerQualitySummary)
	}

	writeProfile(t, data, "secondhash222", sampleProfile)
	cached := c.PeerQuality(data, 20)
	if cached.ProfiledPeers != 1 {
		t.Fatalf("cached scan should not walk disk again immediately, got %d peers", cached.ProfiledPeers)
	}

	c.mu.Lock()
	c.lastPeerQualityScan = time.Now().Add(-profileScanEvery - time.Second)
	c.lastProfileScan = c.lastPeerQualityScan
	c.mu.Unlock()
	fresh := c.PeerQuality(data, 20)
	if fresh.ProfiledPeers != 2 {
		t.Fatalf("expired cache should rescan, got %d peers", fresh.ProfiledPeers)
	}
}

func TestPeerQualityMissingProfilesIsEmpty(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	_ = os.MkdirAll(dirs.Data, 0o700)
	c := New(dirs)
	snap := c.Refresh(Input{I2PDData: filepath.Join(root, "missing-i2pd")})
	if !snap.PeerQuality.Available {
		t.Fatalf("missing profiles should still be available: %+v", snap.PeerQuality)
	}
	if snap.PeerQuality.ProfiledPeers != 0 {
		t.Fatalf("expected empty pool, got %+v", snap.PeerQuality)
	}
	quality := c.PeerQuality(filepath.Join(root, "missing-i2pd"), 20)
	if len(quality.Peers) != 0 || quality.Reason == "" {
		t.Fatalf("empty payload %+v", quality)
	}
}

func TestClearStaleProfilesPathSafetyAndAge(t *testing.T) {
	root := t.TempDir()
	data := filepath.Join(root, "i2pd")
	now := time.Now()
	fresh := sampleProfileWithTime(now.Unix())
	stale := sampleProfileWithTime(now.Add(-48 * time.Hour).Unix())
	writeProfile(t, data, "freshhash1111", fresh)
	writeProfile(t, data, "stalehash2222", stale)

	outside := filepath.Join(root, "outside.txt")
	if err := os.WriteFile(outside, []byte("keep me"), 0o600); err != nil {
		t.Fatal(err)
	}
	escapeDir := filepath.Join(data, "peerProfiles", "pZ")
	if err := os.MkdirAll(escapeDir, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(escapeDir, "notes.txt"), []byte("not a profile"), 0o600); err != nil {
		t.Fatal(err)
	}

	result, err := clearStaleProfiles(data, now)
	if err != nil {
		t.Fatal(err)
	}
	if result.Removed != 1 {
		t.Fatalf("removed %d kept %d", result.Removed, result.Kept)
	}
	if _, err := os.Stat(filepath.Join(data, "peerProfiles", "pf", "profile-freshhash1111.txt")); err != nil {
		t.Fatal("fresh profile was deleted")
	}
	if _, err := os.Stat(filepath.Join(data, "peerProfiles", "ps", "profile-stalehash2222.txt")); !os.IsNotExist(err) {
		t.Fatal("stale profile still present")
	}
	if _, err := os.Stat(outside); err != nil {
		t.Fatal("file outside peerProfiles was touched")
	}
	if _, err := os.Stat(filepath.Join(escapeDir, "notes.txt")); err != nil {
		t.Fatal("non-profile file was deleted")
	}

	if _, err := confinedProfilePath(filepath.Join(data, "peerProfiles"), filepath.Join(data, "peerProfiles", "..", "outside.txt")); err == nil {
		t.Fatal("expected path confinement failure")
	}
}

func TestClearStaleProfilesRejectsSymlinkEscape(t *testing.T) {
	root := t.TempDir()
	data := filepath.Join(root, "i2pd")
	profiles := filepath.Join(data, "peerProfiles")
	if err := os.MkdirAll(profiles, 0o700); err != nil {
		t.Fatal(err)
	}
	outside := filepath.Join(root, "secret.txt")
	if err := os.WriteFile(outside, []byte("secret"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(root, filepath.Join(profiles, "pX")); err != nil {
		t.Fatal(err)
	}
	result, err := clearStaleProfiles(data, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	if result.Removed != 0 {
		t.Fatalf("symlink dir should not delete anything, removed %d", result.Removed)
	}
	if _, err := os.Stat(outside); err != nil {
		t.Fatal("symlink escape deleted an outside file")
	}
}

func writeProfile(t *testing.T, dataDir, hash, body string) {
	t.Helper()
	dir := filepath.Join(dataDir, "peerProfiles", "p"+hash[:1])
	if err := os.MkdirAll(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "profile-"+hash+".txt"), []byte(body), 0o600); err != nil {
		t.Fatal(err)
	}
}

func sampleProfileWithTime(ts int64) string {
	return "lastupdatetimestamp=" + itoa64(ts) + "\n[participation]\nagreed=10\ndeclined=1\nnonreplied=0\n[usage]\nconnected=true\n"
}

func itoa64(n int64) string {
	if n == 0 {
		return "0"
	}
	neg := n < 0
	if neg {
		n = -n
	}
	var buf [20]byte
	i := len(buf)
	for n > 0 {
		i--
		buf[i] = byte('0' + n%10)
		n /= 10
	}
	if neg {
		i--
		buf[i] = '-'
	}
	return string(buf[i:])
}
