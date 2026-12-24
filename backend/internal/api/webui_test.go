package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestHealthV1Unauthenticated(t *testing.T) {
	s, _ := testServer(t)
	h := s.Handler()
	req := httptest.NewRequest(http.MethodGet, "/v1/health", nil)
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte(`"ok":true`)) {
		t.Fatalf("health: %d %s", rr.Code, rr.Body.String())
	}
}

func TestAuthStatusLoginLogoutAndCookie(t *testing.T) {
	s, _ := testServer(t)
	s.WebMode = true
	s.WebPassword = "correct-horse"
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
	if status["authRequired"] != true || status["authenticated"] != false || status["webMode"] != true || status["needsSetup"] != false {
		t.Fatalf("unexpected status: %v", status)
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/interfaces", nil)
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 before login, got %d", rr.Code)
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/auth/login", strings.NewReader(`{"password":"wrong"}`))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("wrong password: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/auth/login", strings.NewReader(`{"password":"correct-horse"}`))
	req.Header.Set("X-Forwarded-Proto", "https")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("login: %d %s", rr.Code, rr.Body.String())
	}
	cookie := rr.Result().Cookies()
	if len(cookie) == 0 || cookie[0].Name != sessionCookieName {
		t.Fatalf("missing session cookie: %v", cookie)
	}
	if !cookie[0].HttpOnly || cookie[0].Path != "/" || cookie[0].SameSite != http.SameSiteLaxMode || !cookie[0].Secure {
		t.Fatalf("cookie flags: %+v", cookie[0])
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/auth/status", nil)
	req.AddCookie(cookie[0])
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if err := json.Unmarshal(rr.Body.Bytes(), &status); err != nil {
		t.Fatal(err)
	}
	if status["authenticated"] != true {
		t.Fatalf("expected authenticated after login: %v", status)
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/interfaces", nil)
	req.AddCookie(cookie[0])
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("session should authorize API: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodPost, "/v1/auth/logout", nil)
	req.AddCookie(cookie[0])
	req.Header.Set("Origin", "http://example.com")
	req.Host = "example.com"
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("logout: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/interfaces", nil)
	req.AddCookie(cookie[0])
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 after logout, got %d", rr.Code)
	}
}

func TestBearerTokenStillWorksWithWebPassword(t *testing.T) {
	s, _ := testServer(t)
	s.WebMode = true
	s.WebPassword = "correct-horse"
	h := s.Handler()
	req := httptest.NewRequest(http.MethodGet, "/v1/interfaces", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("bearer token: %d %s", rr.Code, rr.Body.String())
	}
}

func TestLoginRateLimit(t *testing.T) {
	s, _ := testServer(t)
	s.WebPassword = "correct-horse"
	s.LoginLimit = newLoginLimiter()
	s.LoginLimit.max = 3
	h := s.Handler()
	var last int
	for i := 0; i < 4; i++ {
		req := httptest.NewRequest(http.MethodPost, "/v1/auth/login", strings.NewReader(`{"password":"nope"}`))
		req.RemoteAddr = "203.0.113.9:4444"
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		last = rr.Code
	}
	if last != http.StatusTooManyRequests {
		t.Fatalf("expected 429 after repeated logins, got %d", last)
	}
}

func TestStaticWebServingAndSPAFallback(t *testing.T) {
	s, _ := testServer(t)
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte("<html>app</html>"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir(filepath.Join(dir, "assets"), 0o755); err != nil {
		t.Fatal(err)
	}
	hashed := "main.dart.abcdef12.js"
	if err := os.WriteFile(filepath.Join(dir, hashed), []byte("console.log(1)"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "assets", "app.wasm"), []byte{0x00, 0x61, 0x73, 0x6d}, 0o644); err != nil {
		t.Fatal(err)
	}
	s.WebDir = dir
	s.WebMode = true
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/", nil)
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("app")) {
		t.Fatalf("index: %d %s", rr.Code, rr.Body.String())
	}
	if rr.Header().Get("Cache-Control") != "no-cache" {
		t.Fatalf("index cache: %s", rr.Header().Get("Cache-Control"))
	}
	if !strings.Contains(rr.Header().Get("Content-Type"), "text/html") {
		t.Fatalf("index mime: %s", rr.Header().Get("Content-Type"))
	}

	req = httptest.NewRequest(http.MethodGet, "/settings", nil)
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("app")) {
		t.Fatalf("spa fallback: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodGet, "/"+hashed, nil)
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("hashed asset: %d", rr.Code)
	}
	if !strings.Contains(rr.Header().Get("Cache-Control"), "immutable") {
		t.Fatalf("hashed cache: %s", rr.Header().Get("Cache-Control"))
	}
	if !strings.Contains(rr.Header().Get("Content-Type"), "javascript") {
		t.Fatalf("js mime: %s", rr.Header().Get("Content-Type"))
	}

	req = httptest.NewRequest(http.MethodGet, "/assets/app.wasm", nil)
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Header().Get("Content-Type") != "application/wasm" {
		t.Fatalf("wasm mime: %s", rr.Header().Get("Content-Type"))
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/health", nil)
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte(`"ok":true`)) {
		t.Fatalf("api still served: %d %s", rr.Code, rr.Body.String())
	}
}

func TestEnsureWebPasswordGuard(t *testing.T) {
	pw, generated := EnsureWebPassword("/web", "127.0.0.1:8080", "", "")
	if generated || pw != "" {
		t.Fatalf("first-launch setup replaced generated passwords: %q %v", pw, generated)
	}
	pw, generated = EnsureWebPassword("/web", "0.0.0.0:8080", "set-password", "")
	if generated || pw != "set-password" {
		t.Fatalf("explicit password should win: %q %v", pw, generated)
	}
	pw, generated = EnsureWebPassword("/web", "0.0.0.0:8080", "", "token")
	if generated || pw != "" {
		t.Fatalf("missing password should stay empty for first-launch setup: %q %v", pw, generated)
	}
	pw, generated = EnsureWebPassword("/web", "0.0.0.0:8080", "", "")
	if generated || pw != "" {
		t.Fatalf("expected no generated password, got %q %v", pw, generated)
	}
	pw, generated = EnsureWebPassword("", "0.0.0.0:8080", "", "")
	if generated || pw != "" {
		t.Fatalf("desktop mode should not generate: %q %v", pw, generated)
	}
}

func TestCookieCSRFAndBearerWrites(t *testing.T) {
	s, _ := testServer(t)
	s.WebMode = true
	s.WebPassword = "correct-horse"
	h := s.Handler()

	login := httptest.NewRequest(http.MethodPost, "/v1/auth/login", strings.NewReader(`{"password":"correct-horse"}`))
	loginRR := httptest.NewRecorder()
	h.ServeHTTP(loginRR, login)
	if loginRR.Code != http.StatusOK {
		t.Fatalf("login: %d %s", loginRR.Code, loginRR.Body.String())
	}
	cookie := loginRR.Result().Cookies()[0]

	cross := httptest.NewRequest(http.MethodPost, "/v1/router/stop", nil)
	cross.AddCookie(cookie)
	cross.Host = "why2p.example"
	cross.Header.Set("Origin", "http://evil.example")
	crossRR := httptest.NewRecorder()
	h.ServeHTTP(crossRR, cross)
	if crossRR.Code != http.StatusForbidden {
		t.Fatalf("cross-origin cookie POST: %d %s", crossRR.Code, crossRR.Body.String())
	}

	same := httptest.NewRequest(http.MethodPost, "/v1/router/stop", nil)
	same.AddCookie(cookie)
	same.Host = "why2p.example"
	same.Header.Set("Origin", "http://why2p.example")
	sameRR := httptest.NewRecorder()
	h.ServeHTTP(sameRR, same)
	if sameRR.Code == http.StatusForbidden || sameRR.Code == http.StatusUnauthorized {
		t.Fatalf("same-origin cookie POST: %d %s", sameRR.Code, sameRR.Body.String())
	}

	bearer := httptest.NewRequest(http.MethodPost, "/v1/router/stop", nil)
	bearer.Header.Set("Authorization", "Bearer secret")
	bearer.Header.Set("Origin", "http://evil.example")
	bearerRR := httptest.NewRecorder()
	h.ServeHTTP(bearerRR, bearer)
	if bearerRR.Code == http.StatusForbidden || bearerRR.Code == http.StatusUnauthorized {
		t.Fatalf("bearer POST: %d %s", bearerRR.Code, bearerRR.Body.String())
	}
}

func TestLoginBodyLimit(t *testing.T) {
	s, _ := testServer(t)
	s.WebPassword = "correct-horse"
	h := s.Handler()
	huge := `{"password":"` + strings.Repeat("a", 9000) + `"}`
	req := httptest.NewRequest(http.MethodPost, "/v1/auth/login", strings.NewReader(huge))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusRequestEntityTooLarge && rr.Code != http.StatusBadRequest {
		t.Fatalf("oversized login: %d %s", rr.Code, rr.Body.String())
	}
}

func TestTrustedProxyClientIP(t *testing.T) {
	s, _ := testServer(t)
	s.TrustedProxies = []string{"192.0.2.10", "10.0.0.0/8"}

	untrusted := httptest.NewRequest(http.MethodGet, "/", nil)
	untrusted.RemoteAddr = "203.0.113.9:4444"
	untrusted.Header.Set("X-Forwarded-For", "198.51.100.7")
	if got := s.clientIP(untrusted); got != "203.0.113.9" {
		t.Fatalf("untrusted remote should ignore XFF, got %s", got)
	}

	trusted := httptest.NewRequest(http.MethodGet, "/", nil)
	trusted.RemoteAddr = "192.0.2.10:443"
	trusted.Header.Set("X-Forwarded-For", "198.51.100.7, 10.0.0.8")
	if got := s.clientIP(trusted); got != "198.51.100.7" {
		t.Fatalf("trusted proxy client IP = %s", got)
	}
}

func TestStaticWebDirDot(t *testing.T) {
	s, _ := testServer(t)
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte("<html>dot-root</html>"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "app.js"), []byte("console.log(1)"), 0o644); err != nil {
		t.Fatal(err)
	}
	wd, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Chdir(dir); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chdir(wd) })

	s.WebDir = "."
	s.WebMode = true
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/", nil)
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("dot-root")) {
		t.Fatalf("web-dir . index: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodGet, "/app.js", nil)
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("console.log")) {
		t.Fatalf("web-dir . asset: %d %s", rr.Code, rr.Body.String())
	}
}

func TestListenAPIAllowsPublicBind(t *testing.T) {
	ln, err := ListenAPI("127.0.0.1:0", true)
	if err != nil {
		t.Fatal(err)
	}
	_ = ln.Close()
}
