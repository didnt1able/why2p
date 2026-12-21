package eepsite

import (
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"i2pd-desktop/backend/internal/tunnels"
)

func TestStaticServingAndTraversal(t *testing.T) {
	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "index.html"), []byte("hello-eepsite"), 0o600); err != nil {
		t.Fatal(err)
	}
	secret := filepath.Join(t.TempDir(), "secret.txt")
	if err := os.WriteFile(secret, []byte("nope"), 0o600); err != nil {
		t.Fatal(err)
	}
	h := ServeForTest(root, false)

	req, _ := http.NewRequest(http.MethodGet, "http://127.0.0.1/index.html", nil)
	rr := newRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != 200 || !strings.Contains(rr.Body.String(), "hello-eepsite") {
		t.Fatalf("index: %d %s", rr.Code, rr.Body.String())
	}
	if rr.Header().Get("Server") != "" {
		t.Fatalf("server header leaked: %q", rr.Header().Get("Server"))
	}

	req, _ = http.NewRequest(http.MethodGet, "http://127.0.0.1/../secret.txt", nil)
	rr = newRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code == 200 && strings.Contains(rr.Body.String(), "nope") {
		t.Fatal("path traversal succeeded")
	}

	req, _ = http.NewRequest(http.MethodGet, "http://127.0.0.1/", nil)
	rr = newRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != 200 {
		t.Fatalf("directory index: %d", rr.Code)
	}
}

func TestEepsitePortSyncOnRestore(t *testing.T) {
	root := t.TempDir()
	keys := filepath.Join(root, "keys")
	sites := filepath.Join(root, "sites")
	tun := filepath.Join(root, "tunnels.conf")
	cfg := filepath.Join(root, "eepsites.json")
	if err := os.WriteFile(tun, []byte(""), 0o600); err != nil {
		t.Fatal(err)
	}
	m := New(cfg, sites, keys, tun, nil)
	site, err := m.Create(CreateRequest{Name: "Port Sync", Mode: "static", GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	orig := site.LocalPort
	m.StopAll()

	ln, err := net.Listen("tcp", "127.0.0.1:"+itoa(orig))
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()

	raw, err := os.ReadFile(tun)
	if err != nil {
		t.Fatal(err)
	}
	drift := strings.ReplaceAll(string(raw), "port = "+itoa(orig), "port = 1")
	if err := os.WriteFile(tun, []byte(drift), 0o600); err != nil {
		t.Fatal(err)
	}

	restored := New(cfg, sites, keys, tun, nil)
	if err := restored.Restore(); err != nil {
		t.Fatal(err)
	}
	defer restored.StopAll()
	list := restored.List()
	if len(list) != 1 {
		t.Fatalf("sites = %+v", list)
	}
	if list[0].LocalPort == orig {
		t.Fatalf("expected rebind away from busy port %d", orig)
	}
	saved, err := os.ReadFile(cfg)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(saved), `"localPort": `+itoa(list[0].LocalPort)) {
		t.Fatalf("eepsites.json not updated: %s", saved)
	}
	tuns, err := tunnels.Load(tun)
	if err != nil {
		t.Fatal(err)
	}
	if len(tuns) != 1 || tuns[0].Port != itoa(list[0].LocalPort) {
		t.Fatalf("tunnels.conf port drift: %+v want %d", tuns, list[0].LocalPort)
	}
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	var b [16]byte
	i := len(b)
	for n > 0 {
		i--
		b[i] = byte('0' + n%10)
		n /= 10
	}
	return string(b[i:])
}

func TestEepsiteCRUDAndTunnelWiring(t *testing.T) {
	root := t.TempDir()
	keys := filepath.Join(root, "keys")
	sites := filepath.Join(root, "sites")
	tun := filepath.Join(root, "tunnels.conf")
	cfg := filepath.Join(root, "eepsites.json")
	if err := os.WriteFile(tun, []byte(""), 0o600); err != nil {
		t.Fatal(err)
	}
	m := New(cfg, sites, keys, tun, nil)
	site, err := m.Create(CreateRequest{Name: "Demo Blog", Mode: "static", GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()
	if site.B32 == "" || site.LocalPort == 0 {
		t.Fatalf("site = %+v", site)
	}
	resp, err := http.Get(site.LocalURL)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	if resp.StatusCode != 200 || !strings.Contains(string(body), "Welcome to your eepsite") {
		t.Fatalf("local server: %d %s", resp.StatusCode, body)
	}
	list, err := tunnels.Load(tun)
	if err != nil {
		t.Fatal(err)
	}
	if len(list) != 1 || list[0].Type != "http" || list[0].Keys != site.Keys || list[0].Host != "127.0.0.1" {
		t.Fatalf("tunnels = %+v", list)
	}
	if err := m.WriteFile(site.ID, "index.html", "<h1>edited</h1>"); err != nil {
		t.Fatal(err)
	}
	got, err := m.ReadFile(site.ID, "index.html")
	if err != nil || got != "<h1>edited</h1>" {
		t.Fatalf("edit = %q %v", got, err)
	}
	if _, err := m.ReadFile(site.ID, "../tunnels.conf"); err == nil {
		t.Fatal("expected traversal to fail")
	}
	if _, err := m.Stop(site.ID); err != nil {
		t.Fatal(err)
	}
	list, _ = tunnels.Load(tun)
	if len(list) != 0 {
		t.Fatalf("stopped site still tunneled: %+v", list)
	}
	if err := m.Delete(site.ID); err != nil {
		t.Fatal(err)
	}
	if len(m.List()) != 0 {
		t.Fatal("site still listed")
	}
}

type recorder struct {
	Code   int
	header http.Header
	Body   strings.Builder
}

func newRecorder() *recorder {
	return &recorder{Code: 200, header: make(http.Header)}
}

func (r *recorder) Header() http.Header { return r.header }
func (r *recorder) Write(b []byte) (int, error) {
	return r.Body.Write(b)
}
func (r *recorder) WriteHeader(code int) { r.Code = code }
