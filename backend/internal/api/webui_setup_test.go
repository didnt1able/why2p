package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
)

func setupServer(t *testing.T) (*Server, string) {
	t.Helper()
	s, dirs := testServer(t)
	s.WebMode = true
	s.WebDir = t.TempDir()
	s.WebPassword = ""
	s.WebPasswordHash = ""
	return s, dirs.Data
}

func postJSON(h http.Handler, path, body, origin, host string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
	if origin != "" {
		req.Header.Set("Origin", origin)
	}
	if host != "" {
		req.Host = host
	}
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	return rr
}

func TestFirstLaunchNeedsSetupWhenNoEnvOrHash(t *testing.T) {
	s, dataDir := setupServer(t)
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/auth/status", nil)
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("status: %d %s", rr.Code, rr.Body.String())
	}
	var status map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &status); err != nil {
		t.Fatal(err)
	}
	if status["needsSetup"] != true || status["authenticated"] != false || status["authRequired"] != true {
		t.Fatalf("expected first-launch setup status, got %v", status)
	}
	if _, err := os.Stat(WebPasswordHashPath(dataDir)); !os.IsNotExist(err) {
		t.Fatalf("hash file should not exist yet: %v", err)
	}
}

func TestAPILockedUntilSetup(t *testing.T) {
	s, _ := setupServer(t)
	h := s.Handler()

	for _, path := range []string{"/v1/interfaces", "/v1/status", "/proxy.pac"} {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		if rr.Code != http.StatusForbidden {
			t.Fatalf("%s should be locked before setup, got %d %s", path, rr.Code, rr.Body.String())
		}
	}

	req := httptest.NewRequest(http.MethodGet, "/v1/interfaces", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusForbidden {
		t.Fatalf("bearer should stay locked before setup, got %d", rr.Code)
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/health", nil)
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("health should stay open: %d", rr.Code)
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/auth/login", strings.NewReader(`{"password":"whatever1"}`))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusForbidden {
		t.Fatalf("login before setup: %d %s", rr.Code, rr.Body.String())
	}
}

func TestAuthSetupSingleUsePersistsAndLogsIn(t *testing.T) {
	s, dataDir := setupServer(t)
	h := s.Handler()

	short := postJSON(h, "/v1/auth/setup", `{"password":"short"}`, "http://why2p.example", "why2p.example")
	if short.Code != http.StatusBadRequest {
		t.Fatalf("short password: %d %s", short.Code, short.Body.String())
	}

	cross := postJSON(h, "/v1/auth/setup", `{"password":"correct-horse"}`, "http://evil.example", "why2p.example")
	if cross.Code != http.StatusForbidden {
		t.Fatalf("cross-origin setup: %d %s", cross.Code, cross.Body.String())
	}

	ok := postJSON(h, "/v1/auth/setup", `{"password":"correct-horse"}`, "http://why2p.example", "why2p.example")
	if ok.Code != http.StatusOK {
		t.Fatalf("setup: %d %s", ok.Code, ok.Body.String())
	}
	cookies := ok.Result().Cookies()
	if len(cookies) == 0 || cookies[0].Name != sessionCookieName || !cookies[0].HttpOnly {
		t.Fatalf("setup should create a session cookie: %v", cookies)
	}

	info, err := os.Stat(WebPasswordHashPath(dataDir))
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm() != 0o600 {
		t.Fatalf("hash file mode = %o", info.Mode().Perm())
	}
	raw, err := os.ReadFile(WebPasswordHashPath(dataDir))
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(raw, []byte("correct-horse")) {
		t.Fatal("hash file must not contain the plaintext password")
	}
	if !looksLikeBcryptHash(strings.TrimSpace(string(raw))) {
		t.Fatalf("expected bcrypt hash, got %q", raw)
	}

	req := httptest.NewRequest(http.MethodGet, "/v1/auth/status", nil)
	req.AddCookie(cookies[0])
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	var status map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &status); err != nil {
		t.Fatal(err)
	}
	if status["needsSetup"] != false || status["authenticated"] != true {
		t.Fatalf("status after setup: %v", status)
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/interfaces", nil)
	req.AddCookie(cookies[0])
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("session after setup: %d %s", rr.Code, rr.Body.String())
	}

	again := postJSON(h, "/v1/auth/setup", `{"password":"another-password"}`, "http://why2p.example", "why2p.example")
	if again.Code != http.StatusConflict {
		t.Fatalf("second setup should conflict, got %d %s", again.Code, again.Body.String())
	}
}

func TestAuthSetupRaceIsSingleUse(t *testing.T) {
	s, _ := setupServer(t)
	h := s.Handler()
	var wg sync.WaitGroup
	codes := make([]int, 8)
	for i := 0; i < 8; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			rr := postJSON(h, "/v1/auth/setup", `{"password":"correct-horse"}`, "http://why2p.example", "why2p.example")
			codes[i] = rr.Code
		}(i)
	}
	wg.Wait()
	ok, conflict := 0, 0
	for _, code := range codes {
		switch code {
		case http.StatusOK:
			ok++
		case http.StatusConflict:
			conflict++
		default:
			t.Fatalf("unexpected setup race status %d in %v", code, codes)
		}
	}
	if ok != 1 || conflict != 7 {
		t.Fatalf("expected one winner, got ok=%d conflict=%d codes=%v", ok, conflict, codes)
	}
}

func TestPersistedHashSurvivesRestart(t *testing.T) {
	s, dataDir := setupServer(t)
	h := s.Handler()
	ok := postJSON(h, "/v1/auth/setup", `{"password":"correct-horse"}`, "", "")
	if ok.Code != http.StatusOK {
		t.Fatalf("setup: %d %s", ok.Code, ok.Body.String())
	}

	restarted, dirs := testServer(t)
	restarted.Dirs.Data = dataDir
	restarted.WebMode = true
	hash, err := LoadWebPasswordHash(dataDir)
	if err != nil {
		t.Fatal(err)
	}
	restarted.WebPasswordHash = hash
	_ = dirs
	rh := restarted.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/auth/status", nil)
	rr := httptest.NewRecorder()
	rh.ServeHTTP(rr, req)
	var status map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &status); err != nil {
		t.Fatal(err)
	}
	if status["needsSetup"] != false || status["authenticated"] != false {
		t.Fatalf("restart status: %v", status)
	}

	login := postJSON(rh, "/v1/auth/login", `{"password":"correct-horse"}`, "", "")
	if login.Code != http.StatusOK {
		t.Fatalf("login with persisted hash: %d %s", login.Code, login.Body.String())
	}
	wrong := postJSON(rh, "/v1/auth/login", `{"password":"wrong-password"}`, "", "")
	if wrong.Code != http.StatusUnauthorized {
		t.Fatalf("wrong password after restart: %d", wrong.Code)
	}
}

func TestWebPasswordEnvOverridesStoredHash(t *testing.T) {
	s, dataDir := setupServer(t)
	hash, err := hashWebPassword("stored-password")
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(WebPasswordHashPath(dataDir), []byte(hash+"\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	s.WebPasswordHash = hash
	s.WebPassword = "env-override-password"
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/auth/status", nil)
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	var status map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &status); err != nil {
		t.Fatal(err)
	}
	if status["needsSetup"] != false {
		t.Fatalf("env password should skip setup: %v", status)
	}

	setup := postJSON(h, "/v1/auth/setup", `{"password":"correct-horse"}`, "", "")
	if setup.Code != http.StatusConflict {
		t.Fatalf("setup with env password: %d %s", setup.Code, setup.Body.String())
	}

	stored := postJSON(h, "/v1/auth/login", `{"password":"stored-password"}`, "", "")
	if stored.Code != http.StatusUnauthorized {
		t.Fatalf("stored hash must not win over env password, got %d", stored.Code)
	}
	env := postJSON(h, "/v1/auth/login", `{"password":"env-override-password"}`, "", "")
	if env.Code != http.StatusOK {
		t.Fatalf("env password login: %d %s", env.Code, env.Body.String())
	}
}

func TestAnnounceReadyHidesWebToken(t *testing.T) {
	var desktop bytes.Buffer
	AnnounceReady(&desktop, false, "127.0.0.1:18080", "super-secret-token")
	if !strings.Contains(desktop.String(), "I2PD_DESKTOP_READY") || !strings.Contains(desktop.String(), "super-secret-token") {
		t.Fatalf("desktop handshake changed: %s", desktop.String())
	}

	var web bytes.Buffer
	AnnounceReady(&web, true, "0.0.0.0:8080", "super-secret-token")
	out := web.String()
	if strings.Contains(out, "super-secret-token") || strings.Contains(out, "I2PD_DESKTOP_READY") {
		t.Fatalf("web mode leaked token: %s", out)
	}
	if !strings.Contains(out, "WHY2P WebUI listening on 0.0.0.0:8080") {
		t.Fatalf("web ready line: %s", out)
	}
}

func TestSetupBodyLimit(t *testing.T) {
	s, _ := setupServer(t)
	h := s.Handler()
	huge := `{"password":"` + strings.Repeat("a", 9000) + `"}`
	rr := postJSON(h, "/v1/auth/setup", huge, "", "")
	if rr.Code != http.StatusRequestEntityTooLarge && rr.Code != http.StatusBadRequest {
		t.Fatalf("oversized setup: %d %s", rr.Code, rr.Body.String())
	}
}

func TestLoadWebPasswordHashMissingAndInvalid(t *testing.T) {
	dir := t.TempDir()
	hash, err := LoadWebPasswordHash(dir)
	if err != nil || hash != "" {
		t.Fatalf("missing hash: %q %v", hash, err)
	}
	if err := os.WriteFile(filepath.Join(dir, webPasswordHashFile), []byte("not-a-hash\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadWebPasswordHash(dir); err == nil {
		t.Fatal("expected invalid hash error")
	}
	if err := os.WriteFile(filepath.Join(dir, webPasswordHashFile), []byte("\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadWebPasswordHash(dir); err == nil {
		t.Fatal("expected empty hash file error")
	}
	if err := os.WriteFile(filepath.Join(dir, webPasswordHashFile), []byte("$2a$10$truncated\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadWebPasswordHash(dir); err == nil {
		t.Fatal("expected truncated bcrypt hash error")
	}
}

func TestClosedSetupDoesNotConsumeLoginLimit(t *testing.T) {
	s, _ := setupServer(t)
	s.LoginLimit = newLoginLimiter()
	s.LoginLimit.max = 1
	s.SetupLimit = newLoginLimiter()
	s.SetupLimit.max = 8
	hash, err := hashWebPassword("correct-horse")
	if err != nil {
		t.Fatal(err)
	}
	s.WebPasswordHash = hash
	h := s.Handler()

	closed := postJSON(h, "/v1/auth/setup", `{"password":"another-password"}`, "", "")
	if closed.Code != http.StatusConflict {
		t.Fatalf("closed setup: %d %s", closed.Code, closed.Body.String())
	}
	login := postJSON(h, "/v1/auth/login", `{"password":"correct-horse"}`, "", "")
	if login.Code != http.StatusOK {
		t.Fatalf("login after closed setup should not be rate limited: %d %s", login.Code, login.Body.String())
	}
}
