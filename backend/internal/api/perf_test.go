package api

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"

	"i2pd-desktop/backend/internal/metrics"
	"i2pd-desktop/backend/internal/torrents"
)

func TestPolledEndpointsStayFastWithHeavyState(t *testing.T) {
	s, dirs := testServer(t)
	countries := map[string]string{}
	hashes := make([]string, 0, 8000)
	for i := 0; i < 8000; i++ {
		countries[fmt.Sprintf("198.51.%d.%d", i/256, i%256)] = "DE"
		hashes = append(hashes, fmt.Sprintf("peer-%05d", i))
	}
	raw, _ := json.Marshal(map[string]any{
		"peerHashes":    hashes,
		"peerCountries": countries,
		"peerNames":     map[string]string{"DE": "Germany"},
	})
	if err := os.MkdirAll(dirs.Data, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dirs.Data, "metrics.json"), raw, 0o600); err != nil {
		t.Fatal(err)
	}
	s.Metrics = metrics.New(dirs)
	s.Torrents = torrents.New(dirs.TorrentsDir(), torrents.Options{DownloadDir: filepath.Join(dirs.Data, "dl")})
	if err := s.Torrents.Load(); err != nil {
		t.Fatal(err)
	}

	h := s.Handler()
	authGet := func(path string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		req.Header.Set("Authorization", "Bearer secret")
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		return rr
	}
	if rr := authGet("/v1/status"); rr.Code != http.StatusOK {
		t.Fatalf("status warmup: %d %s", rr.Code, rr.Body.String())
	}
	start := time.Now()
	for i := 0; i < 8; i++ {
		for _, path := range []string{"/v1/status", "/v1/metrics", "/v1/metrics/peers", "/api/torrents"} {
			rr := authGet(path)
			if rr.Code != http.StatusOK {
				t.Fatalf("%s: %d %s", path, rr.Code, rr.Body.String())
			}
		}
	}
	if elapsed := time.Since(start); elapsed > 1500*time.Millisecond {
		t.Fatalf("polled endpoints took %s", elapsed)
	}
}
