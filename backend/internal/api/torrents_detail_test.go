package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"

	"i2pd-desktop/backend/internal/torrents"
)

func TestTorrentDetailEndpoints(t *testing.T) {
	s, _ := testServer(t)
	root := t.TempDir()
	src := filepath.Join(root, "detail.txt")
	if err := os.WriteFile(src, bytes.Repeat([]byte("detail-bytes-"), 40), 0o644); err != nil {
		t.Fatal(err)
	}
	s.Torrents = torrents.New(filepath.Join(root, "state"), torrents.Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := s.Torrents.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "detail.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	h := s.Handler()

	get := func(path string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodGet, path, nil)
		req.Header.Set("Authorization", "Bearer secret")
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		return rr
	}
	post := func(path string, body any) *httptest.ResponseRecorder {
		raw, _ := json.Marshal(body)
		req := httptest.NewRequest(http.MethodPost, path, bytes.NewReader(raw))
		req.Header.Set("Authorization", "Bearer secret")
		req.Header.Set("Content-Type", "application/json")
		rr := httptest.NewRecorder()
		h.ServeHTTP(rr, req)
		return rr
	}

	rr := get("/api/torrents/files?id=" + rec.ID)
	if rr.Code != http.StatusOK {
		t.Fatalf("files: %d %s", rr.Code, rr.Body.String())
	}
	rr = get("/api/torrents/peers?id=" + rec.ID)
	if rr.Code != http.StatusOK {
		t.Fatalf("peers: %d %s", rr.Code, rr.Body.String())
	}
	rr = get("/api/torrents/trackers?id=" + rec.ID)
	if rr.Code != http.StatusOK {
		t.Fatalf("trackers: %d %s", rr.Code, rr.Body.String())
	}
	rr = get("/api/torrents/pieces?id=" + rec.ID)
	if rr.Code != http.StatusOK {
		t.Fatalf("pieces: %d %s", rr.Code, rr.Body.String())
	}
	var pieces map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &pieces); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{"count", "pieceLength", "have", "bitfield", "activePieces", "downloadingPieces"} {
		if _, ok := pieces[key]; !ok {
			t.Fatalf("pieces payload missing %s: %s", key, rr.Body.String())
		}
	}
	rr = get("/api/torrents/detail?id=" + rec.ID)
	if rr.Code != http.StatusOK {
		t.Fatalf("detail: %d %s", rr.Code, rr.Body.String())
	}
	var detail map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &detail); err != nil {
		t.Fatal(err)
	}
	detailPieces, _ := detail["pieces"].(map[string]any)
	if detailPieces == nil {
		t.Fatalf("detail missing pieces: %s", rr.Body.String())
	}
	if _, ok := detailPieces["availability"]; ok {
		t.Fatalf("detail pieces should omit the unused availability vector: %s", rr.Body.String())
	}

	rr = post("/api/torrents/trackers", map[string]any{"id": rec.ID, "url": "http://evil.example/announce"})
	if rr.Code == http.StatusOK {
		t.Fatal("clearnet tracker add succeeded")
	}
	rr = post("/api/torrents/trackers", map[string]any{"id": rec.ID, "url": "http://tracker2.postman.i2p/announce.php"})
	if rr.Code != http.StatusOK {
		t.Fatalf("add tracker: %d %s", rr.Code, rr.Body.String())
	}
	rr = post("/api/torrents/files", map[string]any{"id": rec.ID, "index": 0, "priority": "high"})
	if rr.Code != http.StatusOK {
		t.Fatalf("file priority: %d %s", rr.Code, rr.Body.String())
	}
	rr = post("/api/torrents/category", map[string]any{"id": rec.ID, "category": "Archives"})
	if rr.Code != http.StatusOK {
		t.Fatalf("category: %d %s", rr.Code, rr.Body.String())
	}
	rr = post("/api/torrents/limits", map[string]any{"downLimit": 4096, "upLimit": 1024, "altEnabled": true})
	if rr.Code != http.StatusOK {
		t.Fatalf("global limits: %d %s", rr.Code, rr.Body.String())
	}
	req := httptest.NewRequest(http.MethodPost, "/api/torrents/recheck?id="+rec.ID, nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("recheck: %d %s", rr.Code, rr.Body.String())
	}
	req = httptest.NewRequest(http.MethodPost, "/api/torrents/reannounce?id="+rec.ID, nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("reannounce: %d %s", rr.Code, rr.Body.String())
	}
}
