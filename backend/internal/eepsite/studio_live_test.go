package eepsite

import (
	"bytes"
	"io"
	"mime/multipart"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"i2pd-desktop/backend/internal/addressbook"
)

func testManager(t *testing.T) *Manager {
	t.Helper()
	root := t.TempDir()
	keys := filepath.Join(root, "keys")
	sites := filepath.Join(root, "sites")
	tun := filepath.Join(root, "tunnels.conf")
	cfg := filepath.Join(root, "eepsites.json")
	if err := os.WriteFile(tun, []byte(""), 0o600); err != nil {
		t.Fatal(err)
	}
	return New(cfg, sites, keys, tun, nil)
}

func TestDurationBucketsAndHistory(t *testing.T) {
	m := testManager(t)
	site, err := m.Create(CreateRequest{Name: "Stats Site", Mode: "static", GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()

	resp, err := http.Get(site.LocalURL + "index.html")
	if err != nil {
		t.Fatal(err)
	}
	_, _ = io.Copy(io.Discard, resp.Body)
	_ = resp.Body.Close()

	missing, err := http.Get(site.LocalURL + "no-such-file")
	if err != nil {
		t.Fatal(err)
	}
	_ = missing.Body.Close()

	st := m.Stats(site.ID)
	if st.Hits < 2 || len(st.Recent) < 2 {
		t.Fatalf("stats = %+v", st)
	}
	if st.Recent[0].DurationMs < 0 {
		t.Fatalf("duration missing: %+v", st.Recent[0])
	}
	if len(st.Sparkline) != 12 {
		t.Fatalf("sparkline = %v", st.Sparkline)
	}
	if len(st.Chart6h) != 72 {
		t.Fatalf("chart buckets = %d", len(st.Chart6h))
	}
	if st.Requests24h < 2 || st.Errors24h < 1 {
		t.Fatalf("24h totals = %+v", st)
	}
	if st.RequestsPerMin < 1 {
		t.Fatalf("requests/min = %v", st.RequestsPerMin)
	}

	for i := 0; i < 520; i++ {
		recordHit(site.ID, "GET", "/x", 200, 10, 3)
	}
	st = m.Stats(site.ID)
	if len(st.Recent) != 500 {
		t.Fatalf("history cap = %d", len(st.Recent))
	}
}

func TestCustom404ReadOnlyRateLimitAndHeaders(t *testing.T) {
	m := testManager(t)
	site, err := m.Create(CreateRequest{Name: "Secure Site", Mode: "static", GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()

	if err := m.WriteFile(site.ID, "missing.html", "<h1>gone</h1>"); err != nil {
		t.Fatal(err)
	}
	listing := true
	readOnly := true
	limit := 2
	headers := true
	page := "missing.html"
	updated, err := m.Update(UpdateRequest{
		ID: site.ID, DirectoryListing: &listing, Custom404: &page,
		ReadOnly: &readOnly, RateLimit: &limit, SecurityHeaders: &headers,
	})
	if err != nil {
		t.Fatal(err)
	}
	if !updated.DirectoryListing || updated.Custom404 != "missing.html" || !updated.ReadOnly || updated.RateLimit != 2 || !updated.SecurityHeaders {
		t.Fatalf("updated = %+v", updated)
	}

	resp, err := http.Get(updated.LocalURL + "nope")
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	if resp.StatusCode != 404 || !strings.Contains(string(body), "gone") {
		t.Fatalf("custom 404: %d %s", resp.StatusCode, body)
	}
	if resp.Header.Get("X-Content-Type-Options") != "nosniff" || resp.Header.Get("X-Frame-Options") != "DENY" {
		t.Fatalf("headers = %v", resp.Header)
	}

	req, _ := http.NewRequest(http.MethodPost, updated.LocalURL, strings.NewReader("x"))
	posted, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	_ = posted.Body.Close()
	if posted.StatusCode != http.StatusMethodNotAllowed {
		t.Fatalf("read-only status = %d", posted.StatusCode)
	}

	limited, err := http.Get(updated.LocalURL + "index.html")
	if err != nil {
		t.Fatal(err)
	}
	_ = limited.Body.Close()
	if limited.StatusCode != http.StatusTooManyRequests {
		t.Fatalf("rate limit status = %d", limited.StatusCode)
	}
}

func TestHopAndListingPersistence(t *testing.T) {
	m := testManager(t)
	site, err := m.Create(CreateRequest{
		Name: "Hop Site", Mode: "static", GenerateKey: true, Start: true,
		InboundLength: "2", OutboundLength: "4", InboundQuantity: "3", OutboundQuantity: "2",
	})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()

	inLen, outQty := "5", "6"
	listing := true
	updated, err := m.Update(UpdateRequest{ID: site.ID, InboundLength: &inLen, OutboundQuantity: &outQty, DirectoryListing: &listing})
	if err != nil {
		t.Fatal(err)
	}
	if updated.InboundLength != "5" || updated.OutboundQuantity != "6" || !updated.DirectoryListing {
		t.Fatalf("updated = %+v", updated)
	}

	reloaded := New(m.configPath, m.sitesRoot, m.keysDir, m.tunnelsPath, nil)
	if err := reloaded.Load(); err != nil {
		t.Fatal(err)
	}
	list := reloaded.List()
	if len(list) != 1 || list[0].InboundLength != "5" || list[0].OutboundQuantity != "6" || !list[0].DirectoryListing {
		t.Fatalf("persisted = %+v", list)
	}
}

func TestMultipartAndPathDeploy(t *testing.T) {
	m := testManager(t)
	site, err := m.Create(CreateRequest{Name: "Deploy Site", Mode: "static", GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()

	var buf bytes.Buffer
	mw := multipart.NewWriter(&buf)
	_ = mw.WriteField("path", "notes/hello.txt")
	part, err := mw.CreateFormFile("file", "hello.txt")
	if err != nil {
		t.Fatal(err)
	}
	_, _ = part.Write([]byte("hello deploy"))
	_ = mw.Close()
	req, _ := http.NewRequest(http.MethodPost, "http://example/deploy", &buf)
	req.Header.Set("Content-Type", mw.FormDataContentType())
	if err := req.ParseMultipartForm(1 << 20); err != nil {
		t.Fatal(err)
	}
	n, err := m.DeployMultipart(site.ID, req.MultipartForm)
	if err != nil || n != 1 {
		t.Fatalf("multipart deploy: n=%d err=%v", n, err)
	}
	raw, err := os.ReadFile(filepath.Join(site.Root, "notes", "hello.txt"))
	if err != nil || string(raw) != "hello deploy" {
		t.Fatalf("deployed file: %s %v", raw, err)
	}

	src := filepath.Join(t.TempDir(), "drop.css")
	if err := os.WriteFile(src, []byte("body{}"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := m.DeployPaths(site.ID, []string{src}, ""); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(site.Root, "drop.css")); err != nil {
		t.Fatal(err)
	}
}

func TestVanityResolutionCheck(t *testing.T) {
	m := testManager(t)
	site, err := m.Create(CreateRequest{Name: "Vanity Site", Mode: "static", GenerateKey: true, Start: true, VanityHost: "vanity"})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()

	root := t.TempDir()
	hosts := filepath.Join(root, "hosts.txt")
	ab := filepath.Join(root, "addressbook")
	if err := os.MkdirAll(ab, 0o700); err != nil {
		t.Fatal(err)
	}
	miss := CheckVanity(hosts, ab, "vanity.i2p", site.Destination, site.B32, "")
	if miss.Match || miss.Resolved {
		t.Fatalf("expected unresolved: %+v", miss)
	}
	if err := addressbook.AddLocal(ab, "vanity.i2p", site.Destination); err != nil {
		t.Fatal(err)
	}
	hit := CheckVanity(hosts, ab, "vanity", site.Destination, site.B32, "")
	if !hit.Match || !hit.Resolved {
		t.Fatalf("expected match: %+v", hit)
	}
}

func TestTunnelHealthAndRebuild(t *testing.T) {
	m := testManager(t)
	site, err := m.Create(CreateRequest{Name: "Health Site", Mode: "static", GenerateKey: true, Start: true})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()
	health, err := m.Health(site.ID, LiveHint{Ready: true, Source: "config"})
	if err != nil {
		t.Fatal(err)
	}
	if health.Status != "built" || health.Name != "eepsite-health-site" || !health.LocalServerLive {
		t.Fatalf("health = %+v", health)
	}
	rebuilt, err := m.Rebuild(site.ID)
	if err != nil {
		t.Fatal(err)
	}
	if !rebuilt.Running {
		t.Fatal("rebuild should leave the site running")
	}
	if _, err := m.Stop(site.ID); err != nil {
		t.Fatal(err)
	}
	health, err = m.Health(site.ID, LiveHint{})
	if err != nil {
		t.Fatal(err)
	}
	if health.Status != "stopped" {
		t.Fatalf("stopped health = %+v", health)
	}
	_ = time.Second
}
