package torrents

import (
	"bytes"
	"context"
	"errors"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestRejectClearnetTrackersAndPeers(t *testing.T) {
	for _, raw := range []string{
		"http://tracker.example.com/announce",
		"http://1.2.3.4/announce",
		"https://8.8.8.8/a",
		"udp://tracker2.postman.i2p/announce",
	} {
		if err := ValidateTracker(raw); !errors.Is(err, ErrClearnet) {
			t.Fatalf("%s err = %v", raw, err)
		}
	}
	for _, raw := range []string{
		"http://tracker2.postman.i2p/announce.php",
		"http://w7tpbzncbcocrqtwwm3nezhnnsw4ozadvi2hmvzdhrqzfxfum7wa.b32.i2p/a",
	} {
		if err := ValidateTracker(raw); err != nil {
			t.Fatal(raw, err)
		}
	}
	for _, peer := range []string{"1.2.3.4:6881", "[2001:db8::1]:6881", "example.com:80", "8.8.8.8"} {
		if err := ValidatePeer(peer); !errors.Is(err, ErrClearnet) {
			t.Fatalf("peer %s err = %v", peer, err)
		}
	}
	if err := ValidatePeer("abcdefghijklmnopqrstuvwxyz012345.b32.i2p"); err != nil {
		t.Fatal(err)
	}
	var dialed []string
	err := ContactPeers(context.Background(), []string{"8.8.8.8:6881", "peer.b32.i2p", "example.com"}, func(dest string) error {
		dialed = append(dialed, dest)
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(dialed) != 1 || dialed[0] != "peer.b32.i2p" {
		t.Fatalf("dialed = %v", dialed)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 200*time.Millisecond)
	defer cancel()
	_, err = GuardedDial(ctx, "tcp", "1.2.3.4:80")
	if !errors.Is(err, ErrClearnet) {
		t.Fatalf("guarded dial = %v", err)
	}
}

func TestBuildPrivateTorrent(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "hello.txt"), []byte("hello i2p"), 0o644); err != nil {
		t.Fatal(err)
	}
	raw, hash, err := Build(dir, []string{"http://tracker2.postman.i2p/announce.php"}, 16*1024)
	if err != nil {
		t.Fatal(err)
	}
	if hash == [20]byte{} {
		t.Fatal("empty infohash")
	}
	meta, err := Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	if !meta.Private {
		t.Fatal("private flag was not set")
	}
	if meta.InfoHash != hash {
		t.Fatalf("hash mismatch %x %x", meta.InfoHash, hash)
	}
	if _, _, err := Build(dir, []string{"http://tracker.example/announce"}, 0); !errors.Is(err, ErrClearnet) {
		t.Fatalf("clearnet create err = %v", err)
	}
}

func TestPersistencePauseResumeRemove(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "note.txt")
	if err := os.WriteFile(src, []byte("seed me"), 0o644); err != nil {
		t.Fatal(err)
	}
	dir := filepath.Join(root, "state")
	m := New(dir, Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "note.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	if rec.State != "seeding" || rec.Progress != 100 {
		t.Fatalf("seed record = %+v", rec)
	}
	blob, err := os.ReadFile(filepath.Join(root, "note.torrent"))
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Contains(blob, []byte("private")) {
		t.Fatal("torrent file has no private key")
	}
	if err := m.Pause(rec.ID); err != nil {
		t.Fatal(err)
	}
	again := New(dir, Options{DownloadDir: filepath.Join(root, "other")})
	if err := again.Load(); err != nil {
		t.Fatal(err)
	}
	list := again.List()
	if len(list) != 1 || list[0].State != "paused" || list[0].ID != rec.ID {
		t.Fatalf("reloaded = %+v", list)
	}
	if again.DownloadDir() != filepath.Join(root, "dl") {
		t.Fatalf("download dir = %s", again.DownloadDir())
	}
	if err := again.Resume(rec.ID); err != nil {
		t.Fatal(err)
	}
	if again.List()[0].State != "seeding" {
		t.Fatalf("resume state = %s", again.List()[0].State)
	}
	clearnet, _, err := Build(src, []string{"http://tracker2.postman.i2p/announce.php"}, 16384)
	if err != nil {
		t.Fatal(err)
	}
	parsed, err := Parse(clearnet)
	if err != nil {
		t.Fatal(err)
	}
	parsed.Announce = "http://example.com/announce"
	rewritten, err := Marshal(map[string]any{
		"announce": parsed.Announce,
		"info":     mustInfo(t, clearnet),
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := again.AddBytes(rewritten); !errors.Is(err, ErrClearnet) {
		t.Fatalf("add clearnet = %v", err)
	}
	if _, err := again.AddMagnet("magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&tr=http://evil.example/announce"); !errors.Is(err, ErrClearnet) {
		t.Fatal("magnet clearnet was accepted")
	}
	mag, err := again.AddMagnet("magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=Notes&tr=http://tracker2.postman.i2p/announce.php")
	if err != nil {
		t.Fatal(err)
	}
	if err := again.Remove(mag.ID, true); err != nil {
		t.Fatal(err)
	}
	if err := again.Remove(rec.ID, false); err != nil {
		t.Fatal(err)
	}
	if len(again.List()) != 0 {
		t.Fatalf("left = %+v", again.List())
	}
	loaded := New(dir, Options{})
	if err := loaded.Load(); err != nil {
		t.Fatal(err)
	}
	if len(loaded.List()) != 0 {
		t.Fatal("remove was not persisted")
	}
}

func TestAnnounceDropsCompactClearnetPeers(t *testing.T) {
	body, err := Marshal(map[string]any{
		"interval": int64(1800),
		"peers": []any{
			map[string]any{"ip": "1.2.3.4", "port": int64(6881)},
			map[string]any{"ip": "peer.b32.i2p", "port": int64(0)},
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	peers, err := parsePeers(body)
	if err != nil {
		t.Fatal(err)
	}
	if len(peers) != 1 || peers[0] != "peer.b32.i2p" {
		t.Fatalf("peers = %v", peers)
	}
	compact, err := Marshal(map[string]any{"peers": "compact-v4"})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := parsePeers(compact); !errors.Is(err, ErrClearnet) {
		t.Fatalf("compact = %v", err)
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	go func() {
		c, err := ln.Accept()
		if err != nil {
			return
		}
		defer c.Close()
		buf := make([]byte, 64)
		_, _ = c.Read(buf)
		_, _ = c.Write([]byte("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok"))
	}()
	_, err = Announce(context.Background(), "http://"+ln.Addr().String(), "http://example.com/announce", nil)
	if !errors.Is(err, ErrClearnet) {
		t.Fatalf("announce clearnet = %v", err)
	}
}

func mustInfo(t *testing.T, raw []byte) map[string]any {
	t.Helper()
	v, err := Unmarshal(raw)
	if err != nil {
		t.Fatal(err)
	}
	info, ok := v.(map[string]any)["info"].(map[string]any)
	if !ok {
		t.Fatal("no info")
	}
	return info
}
