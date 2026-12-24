package torrents

import (
	"bufio"
	"context"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestPublicDestinationStripsPrivateKeys(t *testing.T) {
	pub := fakeDestination(1)
	raw, err := decodeI2PBase64(pub)
	if err != nil {
		t.Fatal(err)
	}
	priv := encodeI2PBase64(append(append([]byte(nil), raw...), bytesOf(64)...))
	got, err := PublicDestination(priv)
	if err != nil {
		t.Fatal(err)
	}
	if got != pub {
		t.Fatalf("public destination = %s", got)
	}
}

func TestAnnounceRequiresDestinationAndDownloads(t *testing.T) {
	netw := startFakeSAM(t)
	tracker := startFakeTracker(t)
	payload := []byte("i2p torrent payload for the built-in client")
	src := filepath.Join(t.TempDir(), "note.txt")
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}

	seedRoot := t.TempDir()
	seed := New(filepath.Join(seedRoot, "state"), Options{
		DownloadDir: filepath.Join(seedRoot, "dl"),
		Endpoints:   netw.endpoints(tracker.URL),
	})
	torrentPath := filepath.Join(seedRoot, "note.torrent")
	if _, err := seed.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, torrentPath, true); err != nil {
		t.Fatal(err)
	}
	seed.Start()
	t.Cleanup(seed.Stop)

	leecherRoot := t.TempDir()
	leecher := New(filepath.Join(leecherRoot, "state"), Options{
		DownloadDir: filepath.Join(leecherRoot, "dl"),
		Endpoints:   netw.endpoints(tracker.URL),
	})
	blob, err := os.ReadFile(torrentPath)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := leecher.AddBytes(blob); err != nil {
		t.Fatal(err)
	}
	leecher.Start()
	t.Cleanup(leecher.Stop)

	dest := filepath.Join(leecherRoot, "dl", "note.txt")
	waitFor(t, 20*time.Second, func() bool {
		got, err := os.ReadFile(dest)
		return err == nil && string(got) == string(payload) && leecher.List()[0].Progress >= 100
	})
	if !tracker.sawIP() {
		t.Fatal("tracker announce did not include the I2P destination")
	}
	if leecher.List()[0].State != "seeding" {
		t.Fatalf("leecher state = %s error = %s", leecher.List()[0].State, leecher.List()[0].Error)
	}
}

func TestMagnetFetchesMetadataAndDownloads(t *testing.T) {
	netw := startFakeSAM(t)
	tracker := startFakeTracker(t)
	payload := []byte("magnet metadata and piece download")
	src := filepath.Join(t.TempDir(), "magnet.txt")
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}

	seedRoot := t.TempDir()
	seed := New(filepath.Join(seedRoot, "state"), Options{
		DownloadDir: filepath.Join(seedRoot, "dl"),
		Endpoints:   netw.endpoints(tracker.URL),
	})
	torrentPath := filepath.Join(seedRoot, "magnet.torrent")
	rec, err := seed.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, torrentPath, true)
	if err != nil {
		t.Fatal(err)
	}
	seed.Start()
	t.Cleanup(seed.Stop)

	leecherRoot := t.TempDir()
	leecher := New(filepath.Join(leecherRoot, "state"), Options{
		DownloadDir: filepath.Join(leecherRoot, "dl"),
		Endpoints:   netw.endpoints(tracker.URL),
	})
	magnet := "magnet:?xt=urn:btih:" + rec.InfoHash + "&dn=magnet.txt&tr=" + url.QueryEscape("http://tracker2.postman.i2p/announce.php")
	if _, err := leecher.AddMagnet(magnet); err != nil {
		t.Fatal(err)
	}
	leecher.Start()
	t.Cleanup(leecher.Stop)

	dest := filepath.Join(leecherRoot, "dl", "magnet.txt")
	waitFor(t, 25*time.Second, func() bool {
		got, err := os.ReadFile(dest)
		list := leecher.List()
		return err == nil && string(got) == string(payload) && len(list) == 1 && list[0].Progress >= 100
	})
}

func TestTrackerRejectsAnnounceWithoutIP(t *testing.T) {
	tracker := startFakeTracker(t)
	_, err := Announce(context.Background(), tracker.URL, "http://tracker2.postman.i2p/announce.php", url.Values{
		"info_hash": []string{strings.Repeat("a", 20)},
		"peer_id":   []string{strings.Repeat("b", 20)},
		"port":      []string{"0"},
	})
	if err == nil || !strings.Contains(err.Error(), "Missing key: ip") {
		t.Fatalf("announce without ip = %v", err)
	}
}

func waitFor(t *testing.T, d time.Duration, fn func() bool) {
	t.Helper()
	deadline := time.Now().Add(d)
	for time.Now().Before(deadline) {
		if fn() {
			return
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatal("timed out")
}

type fakeTracker struct {
	*httptest.Server
	mu  sync.Mutex
	ips map[string]bool
	saw bool
}

func (f *fakeTracker) sawIP() bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.saw
}

func startFakeTracker(t *testing.T) *fakeTracker {
	t.Helper()
	ft := &fakeTracker{ips: map[string]bool{}}
	ft.Server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		ip := q.Get("ip")
		if ip == "" {
			body, _ := Marshal(map[string]any{"failure reason": "Missing key: ip"})
			_, _ = w.Write(body)
			return
		}
		ft.mu.Lock()
		ft.saw = true
		ft.ips[ip] = true
		var peers []any
		for peer := range ft.ips {
			peers = append(peers, map[string]any{"ip": peer, "port": int64(0)})
		}
		ft.mu.Unlock()
		body, _ := Marshal(map[string]any{"interval": int64(30), "peers": peers})
		_, _ = w.Write(body)
	}))
	t.Cleanup(ft.Close)
	return ft
}

type fakeSAM struct {
	ln       net.Listener
	mu       sync.Mutex
	sessions map[string]*fakeSession
	byDest   map[string]*fakeSession
	next     int
}

type fakeSession struct {
	id   string
	dest string
	wait chan net.Conn
}

func (f *fakeSAM) endpoints(proxy string) func() Endpoints {
	return func() Endpoints {
		return Endpoints{SAM: f.ln.Addr().String(), Proxy: proxy, SAMEnabled: true, ProxyEnabled: true}
	}
}

func startFakeSAM(t *testing.T) *fakeSAM {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	f := &fakeSAM{ln: ln, sessions: map[string]*fakeSession{}, byDest: map[string]*fakeSession{}}
	go f.serve()
	t.Cleanup(func() { _ = ln.Close() })
	return f
}

func (f *fakeSAM) serve() {
	for {
		conn, err := f.ln.Accept()
		if err != nil {
			return
		}
		go f.handle(conn)
	}
}

func (f *fakeSAM) handle(conn net.Conn) {
	reader := bufio.NewReader(conn)
	line, err := reader.ReadString('\n')
	if err != nil || !strings.HasPrefix(line, "HELLO VERSION") {
		_ = conn.Close()
		return
	}
	_, _ = conn.Write([]byte("HELLO REPLY RESULT=OK VERSION=3.1\n"))
	line, err = reader.ReadString('\n')
	if err != nil {
		_ = conn.Close()
		return
	}
	switch {
	case strings.HasPrefix(line, "SESSION CREATE"):
		f.mu.Lock()
		f.next++
		dest := fakeDestination(f.next)
		id := samField(line, "ID")
		sess := &fakeSession{id: id, dest: dest, wait: make(chan net.Conn, 8)}
		f.sessions[id] = sess
		f.byDest[dest] = sess
		f.mu.Unlock()
		_, _ = fmt.Fprintf(conn, "SESSION STATUS RESULT=OK DESTINATION=%s\n", dest)
		_, _ = io.Copy(io.Discard, reader)
		_ = conn.Close()
	case strings.HasPrefix(line, "NAMING LOOKUP"):
		name := samField(line, "NAME")
		_, _ = fmt.Fprintf(conn, "NAMING REPLY RESULT=OK NAME=%s VALUE=%s\n", name, name)
		_ = conn.Close()
	case strings.HasPrefix(line, "STREAM ACCEPT"):
		id := samField(line, "ID")
		f.mu.Lock()
		sess := f.sessions[id]
		f.mu.Unlock()
		if sess == nil {
			_, _ = conn.Write([]byte("STREAM STATUS RESULT=INVALID_ID\n"))
			_ = conn.Close()
			return
		}
		var peer net.Conn
		select {
		case peer = <-sess.wait:
		case <-time.After(20 * time.Second):
			_ = conn.Close()
			return
		}
		_, _ = conn.Write([]byte("STREAM STATUS RESULT=OK\n"))
		_, _ = fmt.Fprintf(conn, "%s\n", sess.dest)
		go splice(conn, peer)
		splice(peer, conn)
	case strings.HasPrefix(line, "STREAM CONNECT"):
		dest := samField(line, "DESTINATION")
		f.mu.Lock()
		sess := f.byDest[dest]
		f.mu.Unlock()
		if sess == nil {
			_, _ = conn.Write([]byte("STREAM STATUS RESULT=CANT_REACH_PEER\n"))
			_ = conn.Close()
			return
		}
		_, _ = conn.Write([]byte("STREAM STATUS RESULT=OK\n"))
		select {
		case sess.wait <- conn:
		case <-time.After(20 * time.Second):
			_ = conn.Close()
		}
	default:
		_ = conn.Close()
	}
}

func splice(dst, src net.Conn) {
	_, _ = io.Copy(dst, src)
	_ = dst.Close()
	_ = src.Close()
}

func fakeDestination(n int) string {
	raw := make([]byte, 387)
	for i := range raw {
		raw[i] = byte(n + i)
	}
	raw[384] = 0
	raw[385] = 0
	raw[386] = 0
	return encodeI2PBase64(raw)
}

func bytesOf(n int) []byte {
	out := make([]byte, n)
	for i := range out {
		out[i] = byte(i + 3)
	}
	return out
}
