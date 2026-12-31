package metrics

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"i2pd-desktop/backend/internal/xdg"
)

func TestRefreshBoundsPeerMapsAndHistory(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	countries := map[string]string{}
	idents := map[string]string{}
	hashes := make([]string, 0, 12000)
	for i := 0; i < 12000; i++ {
		countries[fmt.Sprintf("203.0.%d.%d", i/256, i%256)] = "US"
		idents[fmt.Sprintf("ident-%05d", i)] = "US"
		hashes = append(hashes, fmt.Sprintf("hash-%05d", i))
	}
	raw, err := json.Marshal(persisted{
		PeerHashes:         hashes,
		PeerCountries:      countries,
		PeerIdentCountries: idents,
		PeerNames:          map[string]string{"US": "United States"},
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dirs.Data, "metrics.json"), raw, 0o600); err != nil {
		t.Fatal(err)
	}
	now := time.Now()
	samples := make([]historySample, 0, 16126)
	for i := 0; i < 16126; i++ {
		samples = append(samples, historySample{
			T:           now.Add(-time.Duration(16126-i) * 15 * time.Second).Unix(),
			InboundBps:  1000,
			OutboundBps: 500,
			Received:    uint64(i * 10),
			Sent:        uint64(i * 4),
			ReachOK:     true,
		})
	}
	hist, err := json.Marshal(historyState{Samples: samples, LongestUptimeMs: 1000})
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dirs.Data, historyFileName), hist, 0o600); err != nil {
		t.Fatal(err)
	}

	c := New(dirs)
	start := time.Now()
	snap := c.Refresh(Input{ReceivedBytes: 10, SentBytes: 4, ControlOK: true, RouterPID: 3})
	if elapsed := time.Since(start); elapsed > 250*time.Millisecond {
		t.Fatalf("Refresh took %s with bounded maps", elapsed)
	}
	if snap.LifetimePeers < 12000 {
		t.Fatalf("lifetime peers lost: %d", snap.LifetimePeers)
	}
	if snap.ObservedAddresses < 12000 {
		t.Fatalf("observed addresses lost: %d", snap.ObservedAddresses)
	}
	if len(c.state.PeerCountries) > maxPeerCountries {
		t.Fatalf("peerCountries = %d", len(c.state.PeerCountries))
	}
	if len(c.state.PeerIdentCountries) > maxPeerIdentCountries {
		t.Fatalf("peerIdentCountries = %d", len(c.state.PeerIdentCountries))
	}
	if len(c.state.PeerHashes) > maxPeerHashes {
		t.Fatalf("peerHashes = %d", len(c.state.PeerHashes))
	}
	if len(c.history.Samples) >= 16126 {
		t.Fatalf("history was not compacted: %d", len(c.history.Samples))
	}
	if !snap.BandwidthHistoryAvailable {
		t.Fatalf("history charts missing: %+v", snap)
	}

	start = time.Now()
	for i := 0; i < 20; i++ {
		_ = c.Refresh(Input{ReceivedBytes: 10, SentBytes: 4, ControlOK: true, RouterPID: 3})
	}
	if elapsed := time.Since(start); elapsed > 200*time.Millisecond {
		t.Fatalf("repeated Refresh took %s", elapsed)
	}
}

func TestPersistHonorsIntervalAndNoteLiveSkipsSnapshot(t *testing.T) {
	root := t.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	c := New(dirs)
	in := Input{ReceivedBytes: 10, SentBytes: 4, ControlOK: true, RouterPID: 1}
	_ = c.Refresh(in)
	path := filepath.Join(dirs.Data, "metrics.json")
	first, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	time.Sleep(20 * time.Millisecond)
	_ = c.Refresh(Input{ReceivedBytes: 20, SentBytes: 8, ControlOK: true, RouterPID: 1})
	second, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if second.ModTime().After(first.ModTime()) {
		t.Fatal("metrics.json was rewritten before the persist interval")
	}
	c.NoteLive(Input{ReceivedBytes: 30, SentBytes: 9, ControlOK: true, RouterPID: 1, InboundBps: 5})
	if _, ok := c.CachedSnapshot(); !ok {
		t.Fatal("NoteLive should leave the previous metrics snapshot cached")
	}
}

func BenchmarkCollectorRefreshLargeHistory(b *testing.B) {
	root := b.TempDir()
	dirs := xdg.Dirs{Data: filepath.Join(root, "data")}
	_ = os.MkdirAll(dirs.Data, 0o700)
	c := New(dirs)
	now := time.Now()
	for i := 0; i < 4000; i++ {
		c.history.Samples = append(c.history.Samples, historySample{
			T: now.Add(-time.Duration(4000-i) * 15 * time.Second).Unix(), InboundBps: 1, OutboundBps: 1, Received: uint64(i), Sent: uint64(i),
		})
	}
	c.historyLoaded = true
	c.loaded = true
	in := Input{ReceivedBytes: 100, SentBytes: 40, ControlOK: true, RouterPID: 1}
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		_ = c.Refresh(in)
	}
}
