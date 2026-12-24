package eepsite

import (
	"bytes"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type rateWindow struct {
	mu   sync.Mutex
	hits []time.Time
}

func (m *Manager) allowRequest(id string, perMin int) bool {
	if perMin <= 0 {
		return true
	}
	m.mu.Lock()
	if m.limits == nil {
		m.limits = map[string]*rateWindow{}
	}
	win := m.limits[id]
	if win == nil {
		win = &rateWindow{}
		m.limits[id] = win
	}
	m.mu.Unlock()

	now := time.Now()
	cutoff := now.Add(-time.Minute)
	win.mu.Lock()
	defer win.mu.Unlock()
	kept := win.hits[:0]
	for _, t := range win.hits {
		if t.After(cutoff) {
			kept = append(kept, t)
		}
	}
	win.hits = kept
	if len(win.hits) >= perMin {
		return false
	}
	win.hits = append(win.hits, now)
	return true
}

func applySecurityHeaders(h http.Header) {
	h.Set("X-Content-Type-Options", "nosniff")
	h.Set("Referrer-Policy", "no-referrer")
	h.Set("X-Frame-Options", "DENY")
}

type captureWriter struct {
	http.ResponseWriter
	status      int
	bytes       int
	wroteHeader bool
	buf         bytes.Buffer
	capture     bool
}

func (c *captureWriter) WriteHeader(code int) {
	if c.wroteHeader {
		return
	}
	c.wroteHeader = true
	c.status = code
	if !c.capture {
		c.ResponseWriter.WriteHeader(code)
	}
}

func (c *captureWriter) Write(b []byte) (int, error) {
	if !c.wroteHeader {
		c.WriteHeader(http.StatusOK)
	}
	c.bytes += len(b)
	if c.capture {
		return c.buf.Write(b)
	}
	return c.ResponseWriter.Write(b)
}

func (m *Manager) wrapSiteHandler(site Site, inner http.Handler) http.Handler {
	id := site.ID
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		w.Header().Del("Server")
		if site.SecurityHeaders {
			applySecurityHeaders(w.Header())
		}

		finish := func(status, n int) {
			recordHit(id, r.Method, r.URL.Path, status, n, time.Since(start).Milliseconds())
		}

		if !m.allowRequest(id, site.RateLimit) {
			http.Error(w, "rate limit exceeded", http.StatusTooManyRequests)
			finish(http.StatusTooManyRequests, 0)
			return
		}
		if site.ReadOnly && r.Method != http.MethodGet && r.Method != http.MethodHead {
			http.Error(w, "read-only eepsite", http.StatusMethodNotAllowed)
			finish(http.StatusMethodNotAllowed, 0)
			return
		}

		capture := site.Custom404 != ""
		rec := &captureWriter{ResponseWriter: &stripServer{ResponseWriter: w}, status: 200, capture: capture}
		inner.ServeHTTP(rec, r)
		w.Header().Del("Server")

		status := rec.status
		n := rec.bytes
		if capture && status == http.StatusNotFound {
			if served, size := serveCustom404(w, r, site); served {
				status = http.StatusNotFound
				n = size
				finish(status, n)
				return
			}
		}
		if capture {
			if !rec.wroteHeader {
				rec.WriteHeader(http.StatusOK)
			}
			w.WriteHeader(status)
			if rec.buf.Len() > 0 && r.Method != http.MethodHead {
				_, _ = w.Write(rec.buf.Bytes())
			}
		}
		finish(status, n)
	})
}

func serveCustom404(w http.ResponseWriter, r *http.Request, site Site) (bool, int) {
	rel := strings.TrimSpace(site.Custom404)
	if rel == "" || site.Root == "" {
		return false, 0
	}
	full, err := safeJoin(site.Root, rel)
	if err != nil {
		return false, 0
	}
	raw, err := os.ReadFile(full)
	if err != nil {
		return false, 0
	}
	if site.SecurityHeaders {
		applySecurityHeaders(w.Header())
	}
	w.Header().Del("Server")
	ctype := "text/plain; charset=utf-8"
	switch strings.ToLower(filepath.Ext(full)) {
	case ".html", ".htm":
		ctype = "text/html; charset=utf-8"
	case ".css":
		ctype = "text/css; charset=utf-8"
	}
	w.Header().Set("Content-Type", ctype)
	w.WriteHeader(http.StatusNotFound)
	if r.Method != http.MethodHead {
		_, _ = w.Write(raw)
	}
	return true, len(raw)
}
