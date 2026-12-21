package eepsite

import (
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

func TestProxyOriginRewriteAllowsLogin(t *testing.T) {
	var allowedOrigin string
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		wantHost := r.Host
		if origin := r.Header.Get("Origin"); origin != "" && origin != allowedOrigin {
			http.Error(w, "Origin not allowed", http.StatusForbidden)
			return
		}
		if r.URL.Path == "/api/login" && r.Method == http.MethodPost {
			if r.Header.Get("Referer") != "" && !strings.HasPrefix(r.Header.Get("Referer"), allowedOrigin) {
				http.Error(w, "Origin not allowed", http.StatusForbidden)
				return
			}
			http.SetCookie(w, &http.Cookie{
				Name:     "session",
				Value:    "ok",
				Path:     "/",
				Secure:   true,
				Domain:   "127.0.0.1",
				HttpOnly: true,
			})
			w.Header().Set("Location", "http://"+wantHost+"/home")
			w.WriteHeader(http.StatusFound)
			_, _ = w.Write([]byte("logged-in"))
			return
		}
		_, _ = w.Write([]byte("upstream:" + r.Host + ":" + r.Header.Get("Origin")))
	}))
	defer upstream.Close()
	allowedOrigin = upstream.URL
	upURL, _ := url.Parse(upstream.URL)
	_, portStr, _ := net.SplitHostPort(upURL.Host)
	port := 0
	for _, c := range portStr {
		port = port*10 + int(c-'0')
	}

	rewrite := true
	h, err := ProxyHandlerForTest(Site{Mode: "proxy", ProxyHost: "127.0.0.1", ProxyPort: port, RewriteOrigin: &rewrite})
	if err != nil {
		t.Fatal(err)
	}
	front := httptest.NewServer(h)
	defer front.Close()

	req, _ := http.NewRequest(http.MethodPost, front.URL+"/api/login", strings.NewReader("user=demo"))
	req.Host = "chibi.b32.i2p"
	req.Header.Set("Origin", "http://chibi.b32.i2p")
	req.Header.Set("Referer", "http://chibi.b32.i2p/login?next=/")
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	client := &http.Client{CheckRedirect: func(req *http.Request, via []*http.Request) error {
		return http.ErrUseLastResponse
	}}
	resp, err := client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	if resp.StatusCode == http.StatusForbidden || strings.Contains(string(body), "Origin not allowed") {
		t.Fatalf("login POST rejected: %d %s", resp.StatusCode, body)
	}
	if resp.StatusCode != http.StatusFound {
		t.Fatalf("login status %d %s", resp.StatusCode, body)
	}
	if loc := resp.Header.Get("Location"); loc != "http://chibi.b32.i2p/home" {
		t.Fatalf("Location = %q", loc)
	}
	cookie := resp.Header.Get("Set-Cookie")
	if !strings.Contains(cookie, "session=ok") {
		t.Fatalf("cookie = %q", cookie)
	}
	if strings.Contains(strings.ToLower(cookie), "secure") {
		t.Fatalf("Secure cookie leaked over HTTP I2P: %q", cookie)
	}
	if strings.Contains(strings.ToLower(cookie), "domain=") {
		t.Fatalf("localhost Domain leaked: %q", cookie)
	}

	off := false
	plain, err := ProxyHandlerForTest(Site{Mode: "proxy", ProxyHost: "127.0.0.1", ProxyPort: port, RewriteOrigin: &off})
	if err != nil {
		t.Fatal(err)
	}
	blocked := httptest.NewServer(plain)
	defer blocked.Close()
	req, _ = http.NewRequest(http.MethodPost, blocked.URL+"/api/login", strings.NewReader("user=demo"))
	req.Host = "chibi.b32.i2p"
	req.Header.Set("Origin", "http://chibi.b32.i2p")
	resp, err = client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	body, _ = io.ReadAll(resp.Body)
	_ = resp.Body.Close()
	if resp.StatusCode != http.StatusForbidden || !strings.Contains(string(body), "Origin not allowed") {
		t.Fatalf("expected origin rejection without rewrite, got %d %s", resp.StatusCode, body)
	}
}

func TestDefaultRewriteOriginWhenOmitted(t *testing.T) {
	site := Site{Mode: "proxy"}
	if !site.originRewrite() {
		t.Fatal("omitted rewriteOrigin should default to true for proxy sites")
	}
}
