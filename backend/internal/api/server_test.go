package api

import (
	"bytes"
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"i2pd-desktop/backend/internal/config"
	"i2pd-desktop/backend/internal/destkeys"
	"i2pd-desktop/backend/internal/eepsite"
	"i2pd-desktop/backend/internal/iniconf"
	"i2pd-desktop/backend/internal/logs"
	"i2pd-desktop/backend/internal/process"
	"i2pd-desktop/backend/internal/xdg"
)

func disableDefaultRouterPorts(t *testing.T, confPath string) {
	t.Helper()
	f, err := iniconf.Load(confPath)
	if err != nil {
		t.Fatal(err)
	}
	for _, section := range []string{"http", "httpproxy", "socksproxy", "sam", "i2pcontrol", "i2cp", "bob"} {
		f.Set(section, "enabled", "false")
	}
	if err := f.Save(confPath); err != nil {
		t.Fatal(err)
	}
}

func testServer(t *testing.T) (*Server, xdg.Dirs) {
	t.Helper()
	root := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(root, "config"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(root, "data"))
	t.Setenv("XDG_CACHE_HOME", filepath.Join(root, "cache"))
	t.Setenv("WHY2P_DATA_DIR", "")
	t.Setenv("WHY2P_DOWNLOADS_DIR", "")
	dirs, err := xdg.Resolve()
	if err != nil {
		t.Fatal(err)
	}
	if err := config.EnsureFiles(dirs); err != nil {
		t.Fatal(err)
	}
	disableDefaultRouterPorts(t, dirs.I2PDConf())
	bin := filepath.Join(root, "i2pd")
	script := "#!/bin/bash\ntrap '' HUP\ntrap '' USR1\ntrap 'exit 0' TERM INT\nif [[ \"$1\" == \"--version\" ]]; then echo fake; exit 0; fi\necho fake i2pd started\nwhile true; do sleep 0.2; done\n"
	if err := os.WriteFile(bin, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	proc := process.New(bin, dirs.I2PDData(), dirs.I2PDConf(), dirs.TunnelsConf(), dirs.I2PDData(), dirs.I2PDLog(), dirs.PIDFile())
	sites := eepsite.New(dirs.EepsitesConf(), dirs.EepsitesDir(), dirs.I2PDData(), dirs.TunnelsConf(), nil)
	_ = sites.Load()
	return &Server{Dirs: dirs, Token: "secret", Proc: proc, Logs: logs.New(dirs.I2PDLog()), PACPort: 18080, Eepsites: sites}, dirs
}

func TestAuthAndInterfaces(t *testing.T) {
	s, _ := testServer(t)
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/interfaces", nil)
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", rr.Code)
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/interfaces", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("interfaces: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodGet, "/proxy.pac", nil)
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("PROXY 127.0.0.1:")) {
		t.Fatalf("pac: %d %s", rr.Code, rr.Body.String())
	}
	if bytes.Contains(rr.Body.Bytes(), []byte(`return "DIRECT"`)) && !bytes.Contains(rr.Body.Bytes(), []byte("localhost")) {
		t.Fatalf("pac leaked DIRECT for non-loopback hosts: %s", rr.Body.String())
	}
}

func TestConfigAndTunnelsAPI(t *testing.T) {
	s, _ := testServer(t)
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/config", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("config get: %s", rr.Body.String())
	}

	body, _ := json.Marshal(map[string]any{
		"name": "site", "type": "http", "host": "127.0.0.1", "port": "8080", "keys": "site.dat",
	})
	req = httptest.NewRequest(http.MethodPost, "/v1/tunnels", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("tunnel add: %s", rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/router/start", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("start: %s", rr.Body.String())
	}
	req = httptest.NewRequest(http.MethodGet, "/v1/status", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("status: %s", rr.Body.String())
	}
	req = httptest.NewRequest(http.MethodPost, "/v1/router/stop", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("stop: %s", rr.Body.String())
	}
}

func TestAddressbookSearchAPI(t *testing.T) {
	s, dirs := testServer(t)
	h := s.Handler()
	if err := os.MkdirAll(dirs.AddressbookDir(), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(dirs.HostsFile(), []byte("reg.i2p=AAAA\nforum.i2p=BBBB\nstats.i2p=CCCC\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	get := func(q string) string {
		t.Helper()
		url := "/v1/addressbook"
		if q != "" {
			url += "?q=" + q
		}
		req := httptest.NewRequest(http.MethodGet, url, nil)
		req.Header.Set("Authorization", "Bearer secret")
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		if rr.Code != http.StatusOK {
			t.Fatalf("search %q: %d %s", q, rr.Code, rr.Body.String())
		}
		return rr.Body.String()
	}

	matched := get("FORUM")
	if !strings.Contains(matched, "forum.i2p") || strings.Contains(matched, "reg.i2p") || strings.Contains(matched, "stats.i2p") {
		t.Fatalf("forum search = %s", matched)
	}
	cleared := get("")
	for _, host := range []string{"reg.i2p", "forum.i2p", "stats.i2p"} {
		if !strings.Contains(cleared, host) {
			t.Fatalf("cleared search missing %s: %s", host, cleared)
		}
	}
}

func TestAddressbookDeleteAPI(t *testing.T) {
	s, dirs := testServer(t)
	h := s.Handler()
	if err := os.MkdirAll(dirs.AddressbookDir(), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(dirs.HostsFile(), []byte("reg.i2p=AAAA\nforum.i2p=BBBB\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dirs.AddressbookDir(), "addresses.csv"), []byte("forum.i2p,BBBB\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	req := httptest.NewRequest(http.MethodDelete, "/v1/addressbook?host=forum.i2p", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("delete: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/addressbook", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("list: %s", rr.Body.String())
	}
	if bytes.Contains(rr.Body.Bytes(), []byte("forum.i2p")) {
		t.Fatalf("deleted host still listed: %s", rr.Body.String())
	}
	if !bytes.Contains(rr.Body.Bytes(), []byte("reg.i2p")) {
		t.Fatalf("remaining host missing: %s", rr.Body.String())
	}
}

func TestKeysAndEepsitesAPI(t *testing.T) {
	s, dirs := testServer(t)
	defer s.Eepsites.StopAll()
	h := s.Handler()

	body, _ := json.Marshal(map[string]string{"name": "blog"})
	req := httptest.NewRequest(http.MethodPost, "/v1/keys", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("generate key: %s", rr.Body.String())
	}
	if !bytes.Contains(rr.Body.Bytes(), []byte(".b32.i2p")) {
		t.Fatalf("missing b32: %s", rr.Body.String())
	}

	body, _ = json.Marshal(map[string]any{"name": "API Site", "mode": "static", "keys": "blog.dat", "start": true})
	req = httptest.NewRequest(http.MethodPost, "/v1/eepsites", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("create site: %s", rr.Body.String())
	}
	var site map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &site); err != nil {
		t.Fatal(err)
	}
	localURL, _ := site["localUrl"].(string)
	if localURL == "" {
		t.Fatalf("missing local url: %s", rr.Body.String())
	}
	resp, err := http.Get(localURL)
	if err != nil {
		t.Fatal(err)
	}
	_ = resp.Body.Close()
	if resp.StatusCode != 200 {
		t.Fatalf("site status %d", resp.StatusCode)
	}

	req = httptest.NewRequest(http.MethodDelete, "/v1/keys?name=blog.dat", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusConflict {
		t.Fatalf("expected key delete safeguard, got %d %s", rr.Code, rr.Body.String())
	}

	id, _ := site["id"].(string)
	req = httptest.NewRequest(http.MethodGet, "/v1/eepsites/files?id="+id+"&path=index.html", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("Welcome to your eepsite")) {
		t.Fatalf("read file: %s", rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodDelete, "/v1/eepsites?id="+id, nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("delete site: %s", rr.Body.String())
	}
	_ = dirs
}

func TestListenLocalRejectsPublicBind(t *testing.T) {
	if _, err := ListenLocal("0.0.0.0:0"); err == nil {
		t.Fatal("expected public bind to fail")
	}
}

func TestHubDirectoryPresetsDiagnosticsAndBackupAPI(t *testing.T) {
	s, dirs := testServer(t)
	h := s.Handler()
	auth := func(req *http.Request) *http.Request {
		req.Header.Set("Authorization", "Bearer secret")
		return req
	}

	req := auth(httptest.NewRequest(http.MethodGet, "/v1/directory", nil))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("stats.i2p")) {
		t.Fatalf("directory: %s", rr.Body.String())
	}

	body, _ := json.Marshal(map[string]string{"id": "irc"})
	req = auth(httptest.NewRequest(http.MethodPost, "/v1/presets/tunnels", bytes.NewReader(body)))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("tunnel preset: %s", rr.Body.String())
	}

	body, _ = json.Marshal(map[string]string{"id": "stealth"})
	req = auth(httptest.NewRequest(http.MethodPost, "/v1/presets/performance", bytes.NewReader(body)))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("perf preset: %s", rr.Body.String())
	}
	raw, _ := os.ReadFile(dirs.I2PDConf())
	if !bytes.Contains(raw, []byte("notransit = true")) {
		t.Fatalf("stealth preset not applied: %s", raw)
	}

	req = auth(httptest.NewRequest(http.MethodGet, "/v1/network/diagnostics", nil))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("route")) {
		t.Fatalf("diagnostics: %s", rr.Body.String())
	}

	backupPath := filepath.Join(t.TempDir(), "roundtrip.i2pd-backup.enc")
	body, _ = json.Marshal(map[string]string{"passphrase": "hub-secret", "path": backupPath})
	req = auth(httptest.NewRequest(http.MethodPost, "/v1/backup/export", bytes.NewReader(body)))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("backup export: %s", rr.Body.String())
	}
	req = auth(httptest.NewRequest(http.MethodPost, "/v1/backup/restore", bytes.NewReader(body)))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("backup restore: %s", rr.Body.String())
	}
}

func TestTunnelPresetApplyTogglesEnabled(t *testing.T) {
	s, dirs := testServer(t)
	h := s.Handler()
	auth := func(req *http.Request) *http.Request {
		req.Header.Set("Authorization", "Bearer secret")
		return req
	}
	post := func(path string, body any) map[string]any {
		t.Helper()
		raw, _ := json.Marshal(body)
		req := auth(httptest.NewRequest(http.MethodPost, path, bytes.NewReader(raw)))
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		if rr.Code != http.StatusOK {
			t.Fatalf("%s: %s", path, rr.Body.String())
		}
		var out map[string]any
		if err := json.Unmarshal(rr.Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
		return out
	}

	post("/v1/router/start", map[string]any{})
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) && !s.Proc.Running() {
		time.Sleep(20 * time.Millisecond)
	}
	if !s.Proc.Running() {
		t.Fatal("router did not start")
	}
	logDeadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(logDeadline) {
		raw, _ := os.ReadFile(dirs.I2PDLog())
		if strings.Contains(string(raw), "fake i2pd started") {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}

	first := post("/v1/presets/tunnels", map[string]string{"id": "irc"})
	if first["enabled"] != true {
		t.Fatalf("first apply: %#v", first)
	}
	if !s.Proc.Running() {
		t.Fatal("tunnel reload stopped i2pd")
	}
	raw, err := os.ReadFile(dirs.TunnelsConf())
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Contains(raw, []byte("\n[irc]\n")) {
		t.Fatalf("enabled tunnel missing:\n%s", raw)
	}

	second := post("/v1/presets/tunnels", map[string]string{"id": "irc"})
	if second["enabled"] != false {
		t.Fatalf("second apply: %#v", second)
	}
	msg, _ := second["message"].(string)
	if msg == "" || !bytes.Contains([]byte(msg), []byte("Disabled irc")) {
		t.Fatalf("message = %q", msg)
	}
	if !s.Proc.Running() {
		t.Fatal("disable reload stopped i2pd")
	}
	raw, _ = os.ReadFile(dirs.TunnelsConf())
	if bytes.Contains(raw, []byte("\n[irc]\n")) {
		t.Fatalf("disabled tunnel still active:\n%s", raw)
	}
	if !bytes.Contains(raw, []byte("i2pd-desktop-disabled:")) {
		t.Fatalf("disabled tunnel was not archived:\n%s", raw)
	}

	putBody, _ := json.Marshal(map[string]any{
		"name": "irc", "type": "client", "port": "6668", "destination": "irc.ilita.i2p", "enabled": true,
	})
	req := auth(httptest.NewRequest(http.MethodPut, "/v1/tunnels", bytes.NewReader(putBody)))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("put enable: %s", rr.Body.String())
	}
	raw, _ = os.ReadFile(dirs.TunnelsConf())
	if !bytes.Contains(raw, []byte("\n[irc]\n")) {
		t.Fatalf("apply did not re-enable irc:\n%s", raw)
	}
	if !s.Proc.Running() {
		t.Fatal("put reload stopped i2pd")
	}
}

func TestTunnelsAPIIncludesB32FromKeys(t *testing.T) {
	s, dirs := testServer(t)
	h := s.Handler()

	info, err := destkeys.Generate(filepath.Join(dirs.I2PDData(), "website.dat"))
	if err != nil {
		t.Fatal(err)
	}
	body, _ := json.Marshal(map[string]any{
		"name": "website", "type": "http", "host": "127.0.0.1", "port": "8080", "keys": "website.dat",
	})
	req := httptest.NewRequest(http.MethodPost, "/v1/tunnels", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("tunnel add: %s", rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/tunnels", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("tunnels get: %s", rr.Body.String())
	}
	if !bytes.Contains(rr.Body.Bytes(), []byte(info.B32)) {
		t.Fatalf("missing real b32 %s: %s", info.B32, rr.Body.String())
	}

	missing, _ := json.Marshal(map[string]any{
		"name": "pending", "type": "http", "host": "127.0.0.1", "port": "8081", "keys": "pending.dat",
	})
	req = httptest.NewRequest(http.MethodPost, "/v1/tunnels", bytes.NewReader(missing))
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("pending tunnel add: %s", rr.Body.String())
	}
	req = httptest.NewRequest(http.MethodGet, "/v1/tunnels", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	var payload struct {
		Tunnels []map[string]any `json:"tunnels"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &payload); err != nil {
		t.Fatal(err)
	}
	for _, tun := range payload.Tunnels {
		if tun["name"] == "pending" {
			if b32, _ := tun["b32"].(string); b32 != "" {
				t.Fatalf("pending tunnel invented b32 %q", b32)
			}
		}
	}
}

func TestMetricsPeersAndClearStale(t *testing.T) {
	s, dirs := testServer(t)
	h := s.Handler()
	profileDir := filepath.Join(dirs.I2PDData(), "peerProfiles", "pa")
	if err := os.MkdirAll(profileDir, 0o700); err != nil {
		t.Fatal(err)
	}
	fresh := "lastupdatetimestamp=" + itoa(time.Now().Unix()) + "\n[participation]\nagreed=20\ndeclined=1\nnonreplied=0\n[usage]\ntaken=4\nrejected=0\nconnected=true\n"
	stale := "lastupdatetimestamp=" + itoa(time.Now().Add(-48*time.Hour).Unix()) + "\n[participation]\nagreed=1\ndeclined=8\nnonreplied=3\n[usage]\nconnected=false\n"
	if err := os.WriteFile(filepath.Join(profileDir, "profile-aaaafresh.txt"), []byte(fresh), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(profileDir, "profile-bbbbstale.txt"), []byte(stale), 0o600); err != nil {
		t.Fatal(err)
	}

	req := httptest.NewRequest(http.MethodGet, "/v1/metrics/peers", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("peers: %d %s", rr.Code, rr.Body.String())
	}
	var payload struct {
		Available     bool `json:"available"`
		ProfiledPeers int  `json:"profiledPeers"`
		StaleProfiles int  `json:"staleProfiles"`
		Peers         []struct {
			IdentHash string `json:"identHash"`
			Tier      string `json:"tier"`
		} `json:"peers"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &payload); err != nil {
		t.Fatal(err)
	}
	if !payload.Available || payload.ProfiledPeers != 2 || payload.StaleProfiles != 1 || len(payload.Peers) != 2 {
		t.Fatalf("peers payload %+v", payload)
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/metrics/peers/clear-stale", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("clear stale: %d %s", rr.Code, rr.Body.String())
	}
	var cleared struct {
		Removed int `json:"removed"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &cleared); err != nil {
		t.Fatal(err)
	}
	if cleared.Removed != 1 {
		t.Fatalf("removed %d", cleared.Removed)
	}
	if _, err := os.Stat(filepath.Join(profileDir, "profile-bbbbstale.txt")); !os.IsNotExist(err) {
		t.Fatal("stale profile still on disk")
	}
	if _, err := os.Stat(filepath.Join(profileDir, "profile-aaaafresh.txt")); err != nil {
		t.Fatal("fresh profile missing")
	}
}

func TestPeerPollsDoNotRescanOnEveryRequest(t *testing.T) {
	s, dirs := testServer(t)
	h := s.Handler()
	profileDir := filepath.Join(dirs.I2PDData(), "peerProfiles", "pa")
	if err := os.MkdirAll(profileDir, 0o700); err != nil {
		t.Fatal(err)
	}
	body := "lastupdatetimestamp=" + itoa(time.Now().Unix()) + "\n[participation]\nagreed=4\ndeclined=1\nnonreplied=0\n[usage]\nconnected=true\n"
	for i := 0; i < 40; i++ {
		name := filepath.Join(profileDir, "profile-hash"+itoa(int64(i))+".txt")
		if err := os.WriteFile(name, []byte(body), 0o600); err != nil {
			t.Fatal(err)
		}
	}

	authGet := func(path string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		req.Header.Set("Authorization", "Bearer secret")
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		return rr
	}
	if rr := authGet("/v1/metrics/peers"); rr.Code != http.StatusOK {
		t.Fatalf("peers: %d %s", rr.Code, rr.Body.String())
	}

	start := time.Now()
	for i := 0; i < 12; i++ {
		if rr := authGet("/v1/status"); rr.Code != http.StatusOK {
			t.Fatalf("status: %d %s", rr.Code, rr.Body.String())
		}
		if rr := authGet("/v1/metrics"); rr.Code != http.StatusOK {
			t.Fatalf("metrics: %d %s", rr.Code, rr.Body.String())
		}
		if rr := authGet("/v1/metrics/peers"); rr.Code != http.StatusOK {
			t.Fatalf("peers: %d %s", rr.Code, rr.Body.String())
		}
		req := httptest.NewRequest(http.MethodGet, "/v1/health", nil)
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		if rr.Code != http.StatusOK {
			t.Fatalf("health: %d", rr.Code)
		}
	}
	if elapsed := time.Since(start); elapsed > 2*time.Second {
		t.Fatalf("cached status/metrics/peers polls took %s", elapsed)
	}
}

func TestReadRouterCachesConsoleFetches(t *testing.T) {
	s, dirs := testServer(t)
	var hits atomic.Int32
	console := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		_, _ = w.Write([]byte("<html>Network status: OK</html>"))
	}))
	defer console.Close()
	_, portText, err := net.SplitHostPort(strings.TrimPrefix(console.URL, "http://"))
	if err != nil {
		t.Fatal(err)
	}
	if err := s.Proc.Start(); err != nil {
		t.Fatal(err)
	}
	defer s.Proc.Stop(2 * time.Second)
	f, err := iniconf.Load(dirs.I2PDConf())
	if err != nil {
		t.Fatal(err)
	}
	f.Set("http", "enabled", "true")
	f.Set("http", "address", "127.0.0.1")
	f.Set("http", "port", portText)
	if err := f.Save(dirs.I2PDConf()); err != nil {
		t.Fatal(err)
	}

	h := s.Handler()
	for _, path := range []string{"/v1/status", "/v1/metrics", "/v1/metrics/peers"} {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		req.Header.Set("Authorization", "Bearer secret")
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		if rr.Code != http.StatusOK {
			t.Fatalf("%s: %d %s", path, rr.Code, rr.Body.String())
		}
	}
	// status/metrics/peers each used to refetch the console independently.
	if got := hits.Load(); got > 4 {
		t.Fatalf("console fetched %d times for one poll cycle", got)
	}
}

func itoa(n int64) string {
	if n == 0 {
		return "0"
	}
	var buf [20]byte
	i := len(buf)
	for n > 0 {
		i--
		buf[i] = byte('0' + n%10)
		n /= 10
	}
	return string(buf[i:])
}
