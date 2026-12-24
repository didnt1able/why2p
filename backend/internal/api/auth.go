package api

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"sync"
	"time"
)

const loginBodyLimit = 8 << 10

const sessionCookieName = "why2p_session"

type sessionStore struct {
	mu     sync.Mutex
	tokens map[string]time.Time
}

func newSessionStore() *sessionStore {
	return &sessionStore{tokens: map[string]time.Time{}}
}

func (s *sessionStore) create() string {
	var b [32]byte
	_, _ = rand.Read(b[:])
	token := hex.EncodeToString(b[:])
	s.mu.Lock()
	s.tokens[token] = time.Now().Add(7 * 24 * time.Hour)
	s.mu.Unlock()
	return token
}

func (s *sessionStore) valid(token string) bool {
	if token == "" {
		return false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	exp, ok := s.tokens[token]
	if !ok {
		return false
	}
	if time.Now().After(exp) {
		delete(s.tokens, token)
		return false
	}
	return true
}

func (s *sessionStore) revoke(token string) {
	if token == "" {
		return
	}
	s.mu.Lock()
	delete(s.tokens, token)
	s.mu.Unlock()
}

type loginLimiter struct {
	mu     sync.Mutex
	window time.Duration
	max    int
	hits   map[string][]time.Time
}

func newLoginLimiter() *loginLimiter {
	return &loginLimiter{
		window: 10 * time.Minute,
		max:    8,
		hits:   map[string][]time.Time{},
	}
}

func (l *loginLimiter) allow(ip string) bool {
	now := time.Now()
	l.mu.Lock()
	defer l.mu.Unlock()
	cutoff := now.Add(-l.window)
	kept := l.hits[ip][:0]
	for _, t := range l.hits[ip] {
		if t.After(cutoff) {
			kept = append(kept, t)
		}
	}
	if len(kept) >= l.max {
		l.hits[ip] = kept
		return false
	}
	l.hits[ip] = append(kept, now)
	return true
}

func secretEqual(got, want string) bool {
	if want == "" {
		return false
	}
	a := sha256.Sum256([]byte(got))
	b := sha256.Sum256([]byte(want))
	return subtle.ConstantTimeCompare(a[:], b[:]) == 1
}

func requestIsTLS(r *http.Request) bool {
	if r.TLS != nil {
		return true
	}
	return strings.EqualFold(strings.TrimSpace(r.Header.Get("X-Forwarded-Proto")), "https")
}

func remoteHost(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return strings.Trim(r.RemoteAddr, "[]")
	}
	return strings.Trim(host, "[]")
}

func parseTrustedProxies(spec string) []string {
	var out []string
	for _, part := range strings.Split(spec, ",") {
		part = strings.TrimSpace(part)
		if part != "" {
			out = append(out, part)
		}
	}
	return out
}

func ipInTrustedList(ipStr string, trusted []string) bool {
	ip := net.ParseIP(ipStr)
	if ip == nil {
		return false
	}
	for _, item := range trusted {
		if strings.Contains(item, "/") {
			_, network, err := net.ParseCIDR(item)
			if err == nil && network.Contains(ip) {
				return true
			}
			continue
		}
		if parsed := net.ParseIP(item); parsed != nil && parsed.Equal(ip) {
			return true
		}
	}
	return false
}

func (s *Server) trustedProxies() []string {
	if len(s.TrustedProxies) > 0 {
		return s.TrustedProxies
	}
	return parseTrustedProxies(os.Getenv("WHY2P_TRUSTED_PROXIES"))
}

func (s *Server) clientIP(r *http.Request) string {
	remote := remoteHost(r)
	trusted := s.trustedProxies()
	if len(trusted) == 0 || !ipInTrustedList(remote, trusted) {
		return remote
	}
	xff := strings.TrimSpace(r.Header.Get("X-Forwarded-For"))
	if xff == "" {
		return remote
	}
	parts := strings.Split(xff, ",")
	for i := len(parts) - 1; i >= 0; i-- {
		hop := strings.TrimSpace(parts[i])
		if hop == "" {
			continue
		}
		if host, _, err := net.SplitHostPort(hop); err == nil {
			hop = host
		}
		hop = strings.Trim(hop, "[]")
		if !ipInTrustedList(hop, trusted) {
			return hop
		}
	}
	left := strings.TrimSpace(parts[0])
	if host, _, err := net.SplitHostPort(left); err == nil {
		left = host
	}
	if left != "" {
		return strings.Trim(left, "[]")
	}
	return remote
}

func unsafeMethod(method string) bool {
	switch method {
	case http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete:
		return true
	default:
		return false
	}
}

func requestHost(r *http.Request) string {
	host := r.Host
	if host == "" {
		host = r.URL.Host
	}
	return host
}

func originAllowed(r *http.Request) bool {
	origin := strings.TrimSpace(r.Header.Get("Origin"))
	if origin != "" {
		u, err := url.Parse(origin)
		if err != nil || u.Host == "" {
			return false
		}
		return strings.EqualFold(u.Host, requestHost(r))
	}
	switch strings.ToLower(strings.TrimSpace(r.Header.Get("Sec-Fetch-Site"))) {
	case "same-origin", "none":
		return true
	default:
		return false
	}
}

func (s *Server) bearerAuthenticated(r *http.Request) bool {
	return secretEqual(s.bearerToken(r), s.Token)
}

func (s *Server) cookieAuthenticated(r *http.Request) bool {
	return s.sessions().valid(s.sessionToken(r))
}

func (s *Server) sessions() *sessionStore {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.Sessions == nil {
		s.Sessions = newSessionStore()
	}
	return s.Sessions
}

func (s *Server) limiter() *loginLimiter {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.LoginLimit == nil {
		s.LoginLimit = newLoginLimiter()
	}
	return s.LoginLimit
}

func (s *Server) setupLimiter() *loginLimiter {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.SetupLimit == nil {
		s.SetupLimit = newLoginLimiter()
	}
	return s.SetupLimit
}

func (s *Server) bearerToken(r *http.Request) string {
	got := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
	if got == "" {
		got = r.URL.Query().Get("token")
	}
	return got
}

func (s *Server) sessionToken(r *http.Request) string {
	c, err := r.Cookie(sessionCookieName)
	if err != nil {
		return ""
	}
	return c.Value
}

func (s *Server) authenticated(r *http.Request) bool {
	if s.bearerAuthenticated(r) {
		return true
	}
	return s.cookieAuthenticated(r)
}

func (s *Server) authRequired() bool {
	if s.needsSetup() {
		return true
	}
	if s.WebPassword != "" || s.webPasswordHash() != "" {
		return true
	}
	return s.Token != ""
}

func (s *Server) needsSetup() bool {
	if !s.WebMode {
		return false
	}
	if strings.TrimSpace(s.WebPassword) != "" {
		return false
	}
	return s.webPasswordHash() == ""
}

func (s *Server) webPasswordHash() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.WebPasswordHash
}

func (s *Server) passwordAccepted(password string) bool {
	if s.WebPassword != "" {
		return secretEqual(password, s.WebPassword)
	}
	if hash := s.webPasswordHash(); hash != "" {
		return webPasswordMatchesHash(hash, password)
	}
	if !s.WebMode && s.Token != "" {
		return secretEqual(password, s.Token)
	}
	return false
}

func requestHasBrowserOrigin(r *http.Request) bool {
	return strings.TrimSpace(r.Header.Get("Origin")) != "" || strings.TrimSpace(r.Header.Get("Sec-Fetch-Site")) != ""
}

func (s *Server) rejectCrossOriginAuth(w http.ResponseWriter, r *http.Request) bool {
	if requestHasBrowserOrigin(r) && !originAllowed(r) {
		writeErr(w, http.StatusForbidden, "cross-origin request rejected")
		return true
	}
	return false
}

func (s *Server) issueSession(w http.ResponseWriter, r *http.Request) {
	token := s.sessions().create()
	http.SetCookie(w, &http.Cookie{
		Name:     sessionCookieName,
		Value:    token,
		Path:     "/",
		HttpOnly: true,
		SameSite: http.SameSiteLaxMode,
		Secure:   requestIsTLS(r),
		MaxAge:   7 * 24 * 3600,
	})
}

func decodePasswordBody(w http.ResponseWriter, r *http.Request) (string, bool) {
	r.Body = http.MaxBytesReader(w, r.Body, loginBodyLimit)
	var body struct {
		Password string `json:"password"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		var maxErr *http.MaxBytesError
		if errors.As(err, &maxErr) {
			writeErr(w, http.StatusRequestEntityTooLarge, "request too large")
			return "", false
		}
		writeErr(w, http.StatusBadRequest, err.Error())
		return "", false
	}
	return body.Password, true
}

func (s *Server) handleAuthStatus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	needsSetup := s.needsSetup()
	writeJSON(w, http.StatusOK, map[string]any{
		"authRequired":  s.authRequired(),
		"authenticated": !needsSetup && (s.authenticated(r) || !s.authRequired()),
		"webMode":       s.WebMode,
		"needsSetup":    needsSetup,
	})
}

func (s *Server) handleAuthLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if s.needsSetup() {
		writeErr(w, http.StatusForbidden, "setup required")
		return
	}
	if !s.limiter().allow(s.clientIP(r)) {
		writeErr(w, http.StatusTooManyRequests, "too many login attempts")
		return
	}
	password, ok := decodePasswordBody(w, r)
	if !ok {
		return
	}
	if !s.passwordAccepted(password) {
		writeErr(w, http.StatusUnauthorized, "invalid password")
		return
	}
	s.issueSession(w, r)
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "authenticated": true, "webMode": s.WebMode})
}

func (s *Server) handleAuthSetup(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if s.rejectCrossOriginAuth(w, r) {
		return
	}
	if !s.needsSetup() {
		writeErr(w, http.StatusConflict, "password already configured")
		return
	}
	if !s.setupLimiter().allow(s.clientIP(r)) {
		writeErr(w, http.StatusTooManyRequests, "too many setup attempts")
		return
	}
	password, ok := decodePasswordBody(w, r)
	if !ok {
		return
	}
	if err := validateNewWebPassword(password); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}

	s.setupMu.Lock()
	defer s.setupMu.Unlock()
	if strings.TrimSpace(s.WebPassword) != "" || s.webPasswordHash() != "" || !s.WebMode {
		writeErr(w, http.StatusConflict, "password already configured")
		return
	}
	hash, err := hashWebPassword(password)
	if err != nil {
		writeErr(w, http.StatusInternalServerError, "could not hash password")
		return
	}
	if err := persistWebPasswordHash(s.Dirs.Data, hash); err != nil {
		if loaded, loadErr := LoadWebPasswordHash(s.Dirs.Data); loadErr == nil && loaded != "" {
			s.mu.Lock()
			s.WebPasswordHash = loaded
			s.mu.Unlock()
		}
		if errors.Is(err, errPasswordAlreadySet) {
			writeErr(w, http.StatusConflict, "password already configured")
			return
		}
		writeErr(w, http.StatusInternalServerError, "could not persist password")
		return
	}
	s.mu.Lock()
	s.WebPasswordHash = hash
	s.mu.Unlock()
	s.issueSession(w, r)
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "authenticated": true, "webMode": s.WebMode, "needsSetup": false})
}

func (s *Server) handleAuthLogout(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	s.sessions().revoke(s.sessionToken(r))
	http.SetCookie(w, &http.Cookie{
		Name:     sessionCookieName,
		Value:    "",
		Path:     "/",
		HttpOnly: true,
		SameSite: http.SameSiteLaxMode,
		Secure:   requestIsTLS(r),
		MaxAge:   -1,
	})
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "authenticated": false})
}

func IsLoopbackListen(addr string) bool {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		host = addr
	}
	host = strings.Trim(host, "[]")
	if host == "" || host == "0.0.0.0" || host == "::" {
		return false
	}
	ip := net.ParseIP(host)
	if ip != nil {
		return ip.IsLoopback()
	}
	return host == "localhost"
}

func GenerateWebPassword() string {
	var b [18]byte
	_, _ = rand.Read(b[:])
	return hex.EncodeToString(b[:])
}

// EnsureWebPassword is retained for callers that still check the old helper.
// First-launch WebUI setup replaced generated startup passwords, so this never
// invents a password.
func EnsureWebPassword(webDir, listenAddr, password, providedToken string) (string, bool) {
	return password, false
}

// AnnounceReady prints the desktop handshake, or a token-free WebUI listen line.
func AnnounceReady(w io.Writer, webMode bool, addr, token string) {
	if webMode {
		fmt.Fprintf(w, "WHY2P WebUI listening on %s\n", addr)
		return
	}
	WriteReady(w, addr, token)
}
