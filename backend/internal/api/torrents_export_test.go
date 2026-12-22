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

func TestTorrentMagnetAndExportAPI(t *testing.T) {
	s, _ := testServer(t)
	root := t.TempDir()
	src := filepath.Join(root, "note.txt")
	if err := os.WriteFile(src, []byte("seed me"), 0o644); err != nil {
		t.Fatal(err)
	}
	s.Torrents = torrents.New(filepath.Join(root, "state"), torrents.Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := s.Torrents.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "note.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/api/torrents", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("list: %d %s", rr.Code, rr.Body.String())
	}
	var listed struct {
		Torrents []map[string]any `json:"torrents"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &listed); err != nil {
		t.Fatal(err)
	}
	if len(listed.Torrents) != 1 {
		t.Fatalf("torrents = %+v", listed.Torrents)
	}
	if listed.Torrents[0]["magnet"] == "" || listed.Torrents[0]["metainfoAvailable"] != true {
		t.Fatalf("listed torrent = %+v", listed.Torrents[0])
	}

	req = httptest.NewRequest(http.MethodGet, "/api/torrents/magnet?id="+rec.ID, nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("magnet: %d %s", rr.Code, rr.Body.String())
	}
	var magnet struct {
		Magnet string `json:"magnet"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &magnet); err != nil {
		t.Fatal(err)
	}
	if magnet.Magnet == "" || !bytes.Contains([]byte(magnet.Magnet), []byte(rec.InfoHash)) {
		t.Fatalf("magnet = %q", magnet.Magnet)
	}

	out := filepath.Join(root, "saved.torrent")
	body, _ := json.Marshal(map[string]string{"id": rec.ID, "path": out})
	req = httptest.NewRequest(http.MethodPost, "/api/torrents/export", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer secret")
	req.Header.Set("Content-Type", "application/json")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("export: %d %s", rr.Code, rr.Body.String())
	}
	if _, err := os.Stat(out); err != nil {
		t.Fatal(err)
	}

	pending, err := s.Torrents.AddMagnet("magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=Notes&tr=http://tracker2.postman.i2p/announce.php")
	if err != nil {
		t.Fatal(err)
	}
	body, _ = json.Marshal(map[string]string{"id": pending.ID, "path": filepath.Join(root, "pending.torrent")})
	req = httptest.NewRequest(http.MethodPost, "/api/torrents/export", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer secret")
	req.Header.Set("Content-Type", "application/json")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusBadRequest {
		t.Fatalf("pending export: %d %s", rr.Code, rr.Body.String())
	}
	if !bytes.Contains(rr.Body.Bytes(), []byte("not available yet")) {
		t.Fatalf("pending export body = %s", rr.Body.String())
	}
}
