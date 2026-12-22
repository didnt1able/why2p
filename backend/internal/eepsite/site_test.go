package eepsite

import (
	"fmt"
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

func TestTwoEepsitesRunAndStopIndependently(t *testing.T) {
	root := t.TempDir()
	keys := filepath.Join(root, "keys")
	sites := filepath.Join(root, "sites")
	tun := filepath.Join(root, "tunnels.conf")
	cfg := filepath.Join(root, "eepsites.json")
	if err := os.WriteFile(tun, []byte("[irc-proxy]\ntype = client\nhost = 127.0.0.1\nport = 6668\ndestination = irc.example.i2p\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	m := New(cfg, sites, keys, tun, nil)

	proxyLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer proxyLn.Close()
	go http.Serve(proxyLn, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte("proxy-ok"))
	}))
	proxyPort := proxyLn.Addr().(*net.TCPAddr).Port

	docsRoot := filepath.Join(root, "docs-site")
	if err := os.MkdirAll(docsRoot, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(docsRoot, "index.html"), []byte("docs-ok"), 0o600); err != nil {
		t.Fatal(err)
	}

	chibi, err := m.Create(CreateRequest{Name: "chibisafe", Mode: "proxy", ProxyPort: proxyPort, GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	docs, err := m.Create(CreateRequest{Name: "docs", Mode: "static", Root: docsRoot, GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()

	if chibi.LocalPort == 0 || docs.LocalPort == 0 || chibi.LocalPort == docs.LocalPort {
		t.Fatalf("local ports chibi=%d docs=%d", chibi.LocalPort, docs.LocalPort)
	}
	assertSiteBody(t, chibi.LocalURL, "proxy-ok")
	assertSiteBody(t, docs.LocalURL, "docs-ok")
	assertTunnelPorts(t, tun, map[string]int{
		"eepsite-chibisafe": chibi.LocalPort,
		"eepsite-docs":      docs.LocalPort,
	})
	assertHasTunnel(t, tun, "irc-proxy")

	if _, err := m.Stop(docs.ID); err != nil {
		t.Fatal(err)
	}
	assertSiteBody(t, chibi.LocalURL, "proxy-ok")
	if _, err := http.Get(docs.LocalURL); err == nil {
		t.Fatal("stopped docs server still accepted connections")
	}
	assertTunnelPorts(t, tun, map[string]int{"eepsite-chibisafe": chibi.LocalPort})
	assertMissingTunnel(t, tun, "eepsite-docs")
	assertHasTunnel(t, tun, "irc-proxy")

	if _, err := m.Start(docs.ID); err != nil {
		t.Fatal(err)
	}
	list := m.List()
	var docsPort int
	for _, s := range list {
		if s.ID == docs.ID {
			docsPort = s.LocalPort
			if !s.Running {
				t.Fatal("docs did not restart")
			}
		}
		if s.ID == chibi.ID && !s.Running {
			t.Fatal("starting docs stopped chibisafe")
		}
	}
	assertSiteBody(t, chibi.LocalURL, "proxy-ok")
	assertSiteBody(t, fmt.Sprintf("http://127.0.0.1:%d/", docsPort), "docs-ok")
	assertTunnelPorts(t, tun, map[string]int{
		"eepsite-chibisafe": chibi.LocalPort,
		"eepsite-docs":      docsPort,
	})

	m.StopAll()
	restored := New(cfg, sites, keys, tun, nil)
	if err := restored.Restore(); err != nil {
		t.Fatal(err)
	}
	defer restored.StopAll()
	got := restored.List()
	if len(got) != 2 {
		t.Fatalf("restored sites = %+v", got)
	}
	for _, s := range got {
		if !s.Running {
			t.Fatalf("restored site not running: %+v", s)
		}
		if s.ID == chibi.ID {
			assertSiteBody(t, s.LocalURL, "proxy-ok")
		}
		if s.ID == docs.ID {
			assertSiteBody(t, s.LocalURL, "docs-ok")
		}
	}
	assertTunnelPorts(t, tun, map[string]int{
		"eepsite-chibisafe": portOf(got, chibi.ID),
		"eepsite-docs":      portOf(got, docs.ID),
	})
}

func TestEepsiteCreateWritesDestinationAndBackfillsExistingTunnels(t *testing.T) {
	root := t.TempDir()
	keys := filepath.Join(root, "keys")
	sites := filepath.Join(root, "sites")
	tun := filepath.Join(root, "tunnels.conf")
	cfg := filepath.Join(root, "eepsites.json")
	unrelated := "[irc-proxy]\ntype = client\nhost = 127.0.0.1\nport = 6668\ndestination = irc.example.i2p\nkeys = irc.dat\n"
	if err := os.WriteFile(tun, []byte(unrelated), 0o600); err != nil {
		t.Fatal(err)
	}
	m := New(cfg, sites, keys, tun, nil)
	site, err := m.Create(CreateRequest{Name: "Docs", Mode: "static", GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()
	if site.B32 == "" || !strings.HasSuffix(site.B32, ".b32.i2p") {
		t.Fatalf("site b32 = %q", site.B32)
	}
	list, err := tunnels.Load(tun)
	if err != nil {
		t.Fatal(err)
	}
	got := tunnelByName(t, list, "eepsite-docs")
	assertEepsiteTunnelAddress(t, got, site)
	raw, err := os.ReadFile(tun)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(raw), "destination = "+site.B32) {
		t.Fatalf("tunnels.conf missing destination:\n%s", raw)
	}
	assertUnrelatedTunnel(t, list)

	// Simulate an already-created eepsite whose tunnel was written without
	// address or destination. Restore must fill those fields and leave the
	// unrelated client tunnel alone.
	stripped := strings.ReplaceAll(string(raw), "address = 127.0.0.1\n", "")
	stripped = strings.ReplaceAll(stripped, "destination = "+site.B32+"\n", "")
	if strings.Contains(stripped, "destination = "+site.B32) {
		t.Fatalf("failed to strip destination:\n%s", stripped)
	}
	if err := os.WriteFile(tun, []byte(stripped), 0o600); err != nil {
		t.Fatal(err)
	}
	m.StopAll()
	restored := New(cfg, sites, keys, tun, nil)
	if err := restored.Restore(); err != nil {
		t.Fatal(err)
	}
	defer restored.StopAll()
	list, err = tunnels.Load(tun)
	if err != nil {
		t.Fatal(err)
	}
	got = tunnelByName(t, list, "eepsite-docs")
	assertEepsiteTunnelAddress(t, got, site)
	assertUnrelatedTunnel(t, list)
}

func assertEepsiteTunnelAddress(t *testing.T, tun tunnels.Tunnel, site Site) {
	t.Helper()
	if tun.Address != "127.0.0.1" {
		t.Fatalf("tunnel %s address = %q, want 127.0.0.1", tun.Name, tun.Address)
	}
	if tun.Destination != site.B32 {
		t.Fatalf("tunnel %s destination = %q, want %s", tun.Name, tun.Destination, site.B32)
	}
	if tun.Host != "127.0.0.1" || tun.Type != "http" || tun.Keys != site.Keys {
		t.Fatalf("tunnel = %+v site = %+v", tun, site)
	}
}

func tunnelByName(t *testing.T, list []tunnels.Tunnel, name string) tunnels.Tunnel {
	t.Helper()
	for _, tun := range list {
		if tun.Name == name {
			return tun
		}
	}
	t.Fatalf("missing tunnel %s in %+v", name, list)
	return tunnels.Tunnel{}
}

func assertUnrelatedTunnel(t *testing.T, list []tunnels.Tunnel) {
	t.Helper()
	got := tunnelByName(t, list, "irc-proxy")
	if got.Type != "client" || got.Destination != "irc.example.i2p" || got.Port != "6668" || got.Keys != "irc.dat" {
		t.Fatalf("unrelated tunnel changed: %+v", got)
	}
}

func assertSiteBody(t *testing.T, url, want string) {
	t.Helper()
	resp, err := http.Get(url)
	if err != nil {
		t.Fatalf("GET %s: %v", url, err)
	}
	body, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	if resp.StatusCode != 200 || !strings.Contains(string(body), want) {
		t.Fatalf("GET %s: %d %s", url, resp.StatusCode, body)
	}
}

func assertTunnelPorts(t *testing.T, path string, want map[string]int) {
	t.Helper()
	list, err := tunnels.Load(path)
	if err != nil {
		t.Fatal(err)
	}
	got := map[string]string{}
	for _, tun := range list {
		got[tun.Name] = tun.Port
	}
	for name, port := range want {
		if got[name] != itoa(port) {
			t.Fatalf("tunnel %s port = %q, want %d; tunnels=%+v", name, got[name], port, list)
		}
	}
}

func assertHasTunnel(t *testing.T, path, name string) {
	t.Helper()
	list, err := tunnels.Load(path)
	if err != nil {
		t.Fatal(err)
	}
	for _, tun := range list {
		if tun.Name == name {
			return
		}
	}
	t.Fatalf("missing tunnel %s in %+v", name, list)
}

func assertMissingTunnel(t *testing.T, path, name string) {
	t.Helper()
	list, err := tunnels.Load(path)
	if err != nil {
		t.Fatal(err)
	}
	for _, tun := range list {
		if tun.Name == name {
			t.Fatalf("tunnel %s still present: %+v", name, list)
		}
	}
}

func portOf(sites []Site, id string) int {
	for _, s := range sites {
		if s.ID == id {
			return s.LocalPort
		}
	}
	return 0
}

func TestSecondEepsiteCannotReuseRunningKey(t *testing.T) {
	root := t.TempDir()
	keys := filepath.Join(root, "keys")
	sites := filepath.Join(root, "sites")
	tun := filepath.Join(root, "tunnels.conf")
	cfg := filepath.Join(root, "eepsites.json")
	if err := os.WriteFile(tun, []byte(""), 0o600); err != nil {
		t.Fatal(err)
	}
	m := New(cfg, sites, keys, tun, nil)
	first, err := m.Create(CreateRequest{Name: "alpha", Mode: "static", GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()
	if _, err := m.Create(CreateRequest{Name: "beta", Mode: "static", Keys: first.Keys, GenerateKey: false, Start: true}); err == nil {
		t.Fatal("expected shared destination key to be rejected")
	}
	if len(m.List()) != 1 || !m.List()[0].Running {
		t.Fatalf("first site should stay running: %+v", m.List())
	}
	assertSiteBody(t, first.LocalURL, "Welcome to your eepsite")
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
	assertEepsiteTunnelAddress(t, list[0], site)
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
