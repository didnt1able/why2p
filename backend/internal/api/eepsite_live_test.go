package api

import (
	"bytes"
	"encoding/json"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestEepsiteLiveStatsDeployVanityAndKeys(t *testing.T) {
	s, dirs := testServer(t)
	defer s.Eepsites.StopAll()
	h := s.Handler()
	auth := func(req *http.Request) *http.Request {
		req.Header.Set("Authorization", "Bearer secret")
		return req
	}

	body, _ := json.Marshal(map[string]any{"name": "API Studio", "mode": "static", "generateKey": true, "start": true})
	req := auth(httptest.NewRequest(http.MethodPost, "/v1/eepsites", bytes.NewReader(body)))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("create: %s", rr.Body.String())
	}
	var site map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &site); err != nil {
		t.Fatal(err)
	}
	id, _ := site["id"].(string)
	local, _ := site["localUrl"].(string)
	resp, err := http.Get(local)
	if err != nil {
		t.Fatal(err)
	}
	_ = resp.Body.Close()

	req = auth(httptest.NewRequest(http.MethodGet, "/v1/eepsites/live?id="+id, nil))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("durationMs")) {
		t.Fatalf("live: %s", rr.Body.String())
	}

	listing := true
	readOnly := true
	limit := 30
	headers := true
	page := "404.html"
	inLen := "2"
	upd, _ := json.Marshal(map[string]any{
		"id": id, "directoryListing": listing, "custom404": page, "readOnly": readOnly,
		"rateLimit": limit, "securityHeaders": headers, "inboundLength": inLen, "vanityHost": "apistudio.i2p",
	})
	req = auth(httptest.NewRequest(http.MethodPut, "/v1/eepsites", bytes.NewReader(upd)))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte(`"inboundLength":"2"`)) {
		t.Fatalf("update: %s", rr.Body.String())
	}

	var buf bytes.Buffer
	mw := multipart.NewWriter(&buf)
	_ = mw.WriteField("id", id)
	part, _ := mw.CreateFormFile("file", "uploaded.txt")
	_, _ = part.Write([]byte("from multipart"))
	_ = mw.Close()
	req = auth(httptest.NewRequest(http.MethodPost, "/v1/eepsites/deploy?id="+id, &buf))
	req.Header.Set("Content-Type", mw.FormDataContentType())
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("deploy: %s", rr.Body.String())
	}

	req = auth(httptest.NewRequest(http.MethodGet, "/v1/eepsites/vanity?id="+id+"&host=apistudio.i2p", nil))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("vanity: %s", rr.Body.String())
	}

	req = auth(httptest.NewRequest(http.MethodGet, "/v1/eepsites/health?id="+id, nil))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK || !bytes.Contains(rr.Body.Bytes(), []byte("eepsite-api-studio")) {
		t.Fatalf("health: %s", rr.Body.String())
	}

	keys, _ := site["keys"].(string)
	backup := filepath.Join(t.TempDir(), "backup.dat")
	bak, _ := json.Marshal(map[string]string{"name": keys, "path": backup})
	req = auth(httptest.NewRequest(http.MethodPost, "/v1/keys/backup", bytes.NewReader(bak)))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("backup: %s", rr.Body.String())
	}
	if _, err := os.Stat(backup); err != nil {
		t.Fatal(err)
	}

	req = auth(httptest.NewRequest(http.MethodPost, "/v1/eepsites/rebuild?id="+id, nil))
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("rebuild: %s", rr.Body.String())
	}
	_ = dirs
	_ = io.Discard
}
