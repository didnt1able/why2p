package eepsite

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httputil"
	"net/url"
	"strings"
)

type proxyCtxKey int

const (
	incomingHostKey proxyCtxKey = iota
	incomingPlainKey
)

func (s *Site) originRewrite() bool {
	if s == nil || s.Mode != "proxy" {
		return false
	}
	if s.RewriteOrigin == nil {
		return true
	}
	return *s.RewriteOrigin
}

func boolPtr(v bool) *bool { return &v }

func proxyTarget(site *Site) (*url.URL, error) {
	host := strings.TrimSpace(site.ProxyHost)
	if host == "" {
		host = "127.0.0.1"
	}
	return url.Parse(fmt.Sprintf("http://%s:%d", host, site.ProxyPort))
}

func newProxyHandler(site *Site) (http.Handler, error) {
	target, err := proxyTarget(site)
	if err != nil {
		return nil, err
	}
	proxy := httputil.NewSingleHostReverseProxy(target)
	if !site.originRewrite() {
		return proxy, nil
	}
	original := proxy.Director
	proxy.Director = func(req *http.Request) {
		incomingHost := req.Host
		plain := req.TLS == nil
		original(req)
		req.Host = target.Host
		if origin := req.Header.Get("Origin"); origin != "" {
			req.Header.Set("Origin", "http://"+target.Host)
		}
		if referer := req.Header.Get("Referer"); referer != "" {
			if rewritten, ok := rewriteReferer(referer, incomingHost, target.Host); ok {
				req.Header.Set("Referer", rewritten)
			}
		}
		ctx := context.WithValue(req.Context(), incomingHostKey, incomingHost)
		ctx = context.WithValue(ctx, incomingPlainKey, plain)
		*req = *req.WithContext(ctx)
	}
	proxy.ModifyResponse = func(resp *http.Response) error {
		incomingHost, _ := resp.Request.Context().Value(incomingHostKey).(string)
		plain, _ := resp.Request.Context().Value(incomingPlainKey).(bool)
		if loc := resp.Header.Get("Location"); loc != "" && incomingHost != "" {
			resp.Header.Set("Location", rewriteLocation(loc, target.Host, incomingHost))
		}
		if plain {
			cookies := resp.Header.Values("Set-Cookie")
			if len(cookies) > 0 {
				resp.Header.Del("Set-Cookie")
				for _, c := range cookies {
					resp.Header.Add("Set-Cookie", rewriteSetCookie(c, target.Hostname()))
				}
			}
		}
		return nil
	}
	return proxy, nil
}

func rewriteReferer(referer, incomingHost, targetHost string) (string, bool) {
	u, err := url.Parse(referer)
	if err != nil || u.Host == "" {
		return referer, false
	}
	if !hostMatches(u.Host, incomingHost) {
		return referer, false
	}
	u.Scheme = "http"
	u.Host = targetHost
	return u.String(), true
}

func rewriteLocation(loc, targetHost, incomingHost string) string {
	u, err := url.Parse(loc)
	if err != nil || u.Host == "" {
		return loc
	}
	if !hostMatches(u.Host, targetHost) {
		return loc
	}
	u.Scheme = "http"
	u.Host = incomingHost
	return u.String()
}

func hostMatches(got, want string) bool {
	got = strings.ToLower(strings.TrimSpace(got))
	want = strings.ToLower(strings.TrimSpace(want))
	if got == want {
		return true
	}
	gotHost, _, gotErr := splitHost(got)
	wantHost, _, wantErr := splitHost(want)
	if gotErr != nil || wantErr != nil {
		return false
	}
	return gotHost == wantHost
}

func splitHost(hostport string) (string, string, error) {
	if strings.HasPrefix(hostport, "[") {
		return hostport, "", nil
	}
	if i := strings.LastIndex(hostport, ":"); i >= 0 && !strings.Contains(hostport[i+1:], ":") {
		return hostport[:i], hostport[i+1:], nil
	}
	return hostport, "", nil
}

func rewriteSetCookie(raw, proxyHost string) string {
	parts := strings.Split(raw, ";")
	if len(parts) == 0 {
		return raw
	}
	out := []string{strings.TrimSpace(parts[0])}
	for _, part := range parts[1:] {
		attr := strings.TrimSpace(part)
		if attr == "" {
			continue
		}
		lower := strings.ToLower(attr)
		if lower == "secure" {
			continue
		}
		if strings.HasPrefix(lower, "domain=") {
			dom := strings.TrimPrefix(lower, "domain=")
			dom = strings.TrimPrefix(dom, ".")
			if isLocalCookieDomain(dom, proxyHost) {
				continue
			}
		}
		out = append(out, attr)
	}
	return strings.Join(out, "; ")
}

func isLocalCookieDomain(dom, proxyHost string) bool {
	switch dom {
	case "localhost", "127.0.0.1", "::1", strings.ToLower(proxyHost):
		return true
	}
	return strings.HasPrefix(dom, "127.")
}

// ProxyHandlerForTest exposes the reverse-proxy handler for unit tests.
func ProxyHandlerForTest(site Site) (http.Handler, error) {
	return newProxyHandler(&site)
}
