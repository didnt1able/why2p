package api

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestBrowsersAndCustomAPI(t *testing.T) {
	s, dirs := testServer(t)
	h := s.Handler()

	req := httptest.NewRequest(http.MethodGet, "/v1/browsers", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("browsers: %d %s", rr.Code, rr.Body.String())
	}

	bin := filepath.Join(t.TempDir(), "custom-browser")
	if err := os.WriteFile(bin, []byte("#!/bin/sh\nexit 0\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	body, _ := json.Marshal(map[string]any{
		"name": "Portable Browser",
		"path": bin,
		"kind": "chromium",
	})
	req = httptest.NewRequest(http.MethodPut, "/v1/browsers/custom", bytes.NewReader(body))
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("save custom: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/browsers", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("browsers after save: %s", rr.Body.String())
	}
	var listed struct {
		Browsers []map[string]any `json:"browsers"`
		Custom   []map[string]any `json:"custom"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &listed); err != nil {
		t.Fatal(err)
	}
	if len(listed.Custom) != 1 {
		t.Fatalf("custom = %+v", listed.Custom)
	}
	found := false
	for _, b := range listed.Browsers {
		if b["id"] == "custom-portable-browser" {
			found = true
			if b["source"] != "custom" {
				t.Fatalf("source = %v", b["source"])
			}
			if b["kind"] != "chromium" {
				t.Fatalf("kind = %v", b["kind"])
			}
		}
	}
	if !found {
		t.Fatalf("custom browser missing from detect: %+v", listed.Browsers)
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/browsers/custom", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("custom get: %s", rr.Body.String())
	}

	if _, err := os.Stat(dirs.CustomBrowsers()); err != nil {
		t.Fatalf("custom file not persisted: %v", err)
	}

	bad, _ := json.Marshal(map[string]any{
		"name": "Nope",
		"path": "relative",
		"kind": "generic",
	})
	req = httptest.NewRequest(http.MethodPut, "/v1/browsers/custom", bytes.NewReader(bad))
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusBadRequest {
		t.Fatalf("expected validation error, got %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodDelete, "/v1/browsers/custom?id=custom-portable-browser", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("delete: %d %s", rr.Code, rr.Body.String())
	}

	req = httptest.NewRequest(http.MethodGet, "/v1/browsers/custom", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rr = httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	var after struct {
		Browsers []map[string]any `json:"browsers"`
	}
	_ = json.Unmarshal(rr.Body.Bytes(), &after)
	if len(after.Browsers) != 0 {
		t.Fatalf("custom remained: %+v", after.Browsers)
	}
}

func TestCustomBrowserAPIRequiresAuth(t *testing.T) {
	s, _ := testServer(t)
	h := s.Handler()
	req := httptest.NewRequest(http.MethodGet, "/v1/browsers/custom", nil)
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", rr.Code)
	}
}
