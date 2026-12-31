package api

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"i2pd-desktop/backend/internal/updater"
)

func sha256Digest(payload []byte) string {
	sum := sha256.Sum256(payload)
	return "sha256:" + hex.EncodeToString(sum[:])
}

func TestUpdateRoutesRequireAuth(t *testing.T) {
	s, _ := testServer(t)
	h := s.Handler()
	req := httptest.NewRequest(http.MethodGet, "/v1/update/status", nil)
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", rr.Code)
	}
}

func TestUpdateCheckAndInstallRefusal(t *testing.T) {
	payload := append([]byte{0x7f, 'E', 'L', 'F'}, []byte("api-asset")...)
	mux := http.NewServeMux()
	var gh *httptest.Server
	mux.HandleFunc("/releases/latest", func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{
			"tag_name":     "v0.2.2",
			"name":         "v0.2.2",
			"html_url":     "https://example.test/release",
			"body":         "notes",
			"published_at": "2026-12-23T00:00:00Z",
			"assets": []map[string]any{{
				"name":                 updater.AssetFileName,
				"browser_download_url": gh.URL + "/asset",
				"size":                 len(payload),
			}},
		})
	})
	mux.HandleFunc("/asset", func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write(payload)
	})
	gh = httptest.NewServer(mux)
	t.Cleanup(gh.Close)

	s, _ := testServer(t)
	s.Updater = updater.New()
	s.Updater.HTTP = gh.Client()
	s.Updater.HTTP.Timeout = 5 * time.Second
	s.Updater.ReleasesURL = gh.URL + "/releases/latest"
	s.Updater.CurrentVersion = "v0.2.1"
	s.Updater.Getenv = func(string) string { return "" }
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/update/check", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("check: %d %s", rr.Code, rr.Body.String())
	}
	var st updater.Status
	if err := json.Unmarshal(rr.Body.Bytes(), &st); err != nil {
		t.Fatal(err)
	}
	if !st.UpdateAvailable || st.LatestVersion != "v0.2.2" {
		t.Fatalf("status = %+v", st)
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/update/install", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusConflict {
		t.Fatalf("install should refuse non-AppImage: %d %s", rr.Code, rr.Body.String())
	}
}

func webUpdateServer(t *testing.T, current, latest string, assets []map[string]any) (*Server, *httptest.Server) {
	t.Helper()
	mux := http.NewServeMux()
	mux.HandleFunc("/releases/latest", func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{
			"tag_name":     latest,
			"name":         latest,
			"html_url":     "https://github.com/didnt1able/why2p/releases/tag/" + latest,
			"body":         "release notes",
			"published_at": "2026-12-23T00:00:00Z",
			"assets":       assets,
		})
	})
	gh := httptest.NewServer(mux)
	t.Cleanup(gh.Close)

	s, _ := testServer(t)
	s.WebMode = true
	s.WebPassword = "correct-horse"
	s.Updater = updater.New()
	s.Updater.HTTP = gh.Client()
	s.Updater.HTTP.Timeout = 5 * time.Second
	s.Updater.ReleasesURL = gh.URL + "/releases/latest"
	s.Updater.CurrentVersion = current
	s.Updater.Getenv = func(string) string { return "" }
	return s, gh
}

func decodeUpdateStatus(t *testing.T, rr *httptest.ResponseRecorder) updater.Status {
	t.Helper()
	var st updater.Status
	if err := json.Unmarshal(rr.Body.Bytes(), &st); err != nil {
		t.Fatal(err)
	}
	return st
}

func TestWebModeUpdateCheckUpToDate(t *testing.T) {
	s, _ := webUpdateServer(t, "v0.4.1", "v0.4.1", nil)
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/update/check", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("check: %d %s", rr.Code, rr.Body.String())
	}
	st := decodeUpdateStatus(t, rr)
	if st.State != updater.StateUpToDate || st.UpdateAvailable {
		t.Fatalf("expected up_to_date, got %+v", st)
	}
	if st.CanSelfUpdate {
		t.Fatal("web mode must report canSelfUpdate false")
	}
	if st.CurrentVersion != "v0.4.1" || st.LatestVersion != "v0.4.1" {
		t.Fatalf("versions = %+v", st)
	}
	if st.Error != "" {
		t.Fatalf("unexpected error: %s", st.Error)
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/update/status", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("status: %d %s", rr.Code, rr.Body.String())
	}
	st = decodeUpdateStatus(t, rr)
	if st.State != updater.StateUpToDate || st.CurrentVersion != "v0.4.1" || st.CanSelfUpdate {
		t.Fatalf("cached status = %+v", st)
	}
}

func TestWebModeUpdateCheckAvailableWithoutAppImage(t *testing.T) {
	s, _ := webUpdateServer(t, "v0.4.1", "v0.4.2", []map[string]any{})
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/update/check", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("check: %d %s", rr.Code, rr.Body.String())
	}
	st := decodeUpdateStatus(t, rr)
	if st.State != updater.StateAvailable || !st.UpdateAvailable {
		t.Fatalf("expected available, got %+v", st)
	}
	if st.CanSelfUpdate {
		t.Fatal("web mode must report canSelfUpdate false")
	}
	if st.Error != "" {
		t.Fatalf("missing AppImage must not be an error in web mode: %+v", st)
	}
	if st.LatestVersion != "v0.4.2" || st.ReleaseURL == "" || st.ReleaseNotes == "" || st.PublishedAt == "" || st.ReleaseName == "" {
		t.Fatalf("missing release metadata: %+v", st)
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/update/status", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	st = decodeUpdateStatus(t, rr)
	if st.State != updater.StateAvailable || st.LatestVersion != "v0.4.2" || st.CanSelfUpdate || st.Error != "" {
		t.Fatalf("cached status = %+v", st)
	}
}

func TestWebModeUpdateInstallAndRestartRejected(t *testing.T) {
	s, _ := webUpdateServer(t, "v0.4.1", "v0.4.2", nil)
	h := s.Handler()

	req := httptest.NewRequest(http.MethodPost, "/v1/update/install", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusBadRequest {
		t.Fatalf("install: %d %s", rr.Code, rr.Body.String())
	}
	if !strings.Contains(rr.Body.String(), "container") {
		t.Fatalf("install error should mention containers: %s", rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/update/restart", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusBadRequest {
		t.Fatalf("restart: %d %s", rr.Code, rr.Body.String())
	}
	if !strings.Contains(rr.Body.String(), "container") {
		t.Fatalf("restart error should mention containers: %s", rr.Body.String())
	}
}

func TestUpdateInstallAndRestartHooks(t *testing.T) {
	payload := append([]byte{0x7f, 'E', 'L', 'F'}, []byte("replacement")...)
	mux := http.NewServeMux()
	var gh *httptest.Server
	mux.HandleFunc("/releases/latest", func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{
			"tag_name": "v0.2.2",
			"name":     "v0.2.2",
			"html_url": "https://example.test/release",
			"assets": []map[string]any{{
				"name":                 updater.AssetFileName,
				"browser_download_url": gh.URL + "/asset",
				"size":                 len(payload),
				"digest":               sha256Digest(payload),
			}},
		})
	})
	mux.HandleFunc("/asset", func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write(payload)
	})
	gh = httptest.NewServer(mux)
	t.Cleanup(gh.Close)

	dir := t.TempDir()
	app := filepath.Join(dir, updater.AssetFileName)
	if err := os.WriteFile(app, []byte("old"), 0o755); err != nil {
		t.Fatal(err)
	}

	s, _ := testServer(t)
	exited := make(chan struct{}, 1)
	s.Updater = updater.New()
	s.Updater.HTTP = gh.Client()
	s.Updater.HTTP.Timeout = 5 * time.Second
	s.Updater.ReleasesURL = gh.URL + "/releases/latest"
	s.Updater.CurrentVersion = "v0.2.1"
	s.Updater.Getenv = func(key string) string {
		if key == "APPIMAGE" {
			return app
		}
		return ""
	}
	s.Updater.StartAppImage = func(path string) error { return nil }
	s.Updater.Exit = func(int) { exited <- struct{}{} }
	s.Updater.StopRouter = func() error { return nil }
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/update/check", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("check: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/update/install", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusAccepted {
		t.Fatalf("install: %d %s", rr.Code, rr.Body.String())
	}

	deadline := time.Now().Add(3 * time.Second)
	var st updater.Status
	for time.Now().Before(deadline) {
		req = httptest.NewRequest(http.MethodGet, "/v1/update/status", nil)
		req.Header.Set("Authorization", "Bearer secret")
		rr = httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		_ = json.Unmarshal(rr.Body.Bytes(), &st)
		if st.State == updater.StateReadyToRestart {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if st.State != updater.StateReadyToRestart {
		t.Fatalf("state = %+v", st)
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/update/restart", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("restart: %d %s", rr.Code, rr.Body.String())
	}
	select {
	case <-exited:
	case <-time.After(2 * time.Second):
		t.Fatal("restart did not invoke exit hook")
	}
}
