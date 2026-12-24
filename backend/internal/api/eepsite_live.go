package api

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"

	"i2pd-desktop/backend/internal/destkeys"
	"i2pd-desktop/backend/internal/eepsite"
)

func (s *Server) handleEepsiteLive(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	sites := s.Eepsites.List()
	id := r.URL.Query().Get("id")
	cfg := s.loadConfig()
	_, _, _, live := s.readRouter(cfg)
	hint := eepsite.LiveHint{Inbound: live.Inbound, Outbound: live.Outbound, Source: live.Source, Ready: s.Proc != nil && s.Proc.Running()}

	summaries := make([]map[string]any, 0, len(sites))
	running, stopped, built := 0, 0, 0
	var rpm float64
	var served float64
	for _, site := range sites {
		st := s.Eepsites.Stats(site.ID)
		health, _ := s.Eepsites.Health(site.ID, hint)
		if site.Running {
			running++
		} else {
			stopped++
		}
		if health.Status == "built" {
			built++
		}
		rpm += st.RequestsPerMin
		served += st.ServedPerSec
		summaries = append(summaries, map[string]any{
			"id":             site.ID,
			"requestsPerMin": st.RequestsPerMin,
			"sparkline":      st.Sparkline,
			"health":         health.Status,
			"hits":           st.Hits,
			"bytes":          st.Bytes,
		})
	}

	payload := map[string]any{
		"sites":       sites,
		"summaries":   summaries,
		"sitesFolder": s.Eepsites.SitesRoot(),
		"totals": map[string]any{
			"running":        running,
			"stopped":        stopped,
			"requestsPerMin": rpm,
			"servedPerSec":   served,
			"builtTunnels":   built,
			"sitesFolder":    s.Eepsites.SitesRoot(),
		},
	}
	if id != "" {
		st := s.Eepsites.Stats(id)
		health, err := s.Eepsites.Health(id, hint)
		if err != nil {
			writeErr(w, http.StatusNotFound, err.Error())
			return
		}
		payload["stats"] = st
		payload["health"] = health
		for _, site := range sites {
			if site.ID == id || site.Slug == id {
				host := site.VanityHost
				if host == "" {
					host = site.Slug
				}
				sam := ""
				if cfg.SAM.Enabled {
					sam = fmt.Sprintf("127.0.0.1:%d", cfg.SAM.Port)
				}
				payload["vanity"] = eepsite.CheckVanity(s.Dirs.HostsFile(), s.Dirs.AddressbookDir(), host, site.Destination, site.B32, sam)
				payload["site"] = site
				break
			}
		}
	}
	writeJSON(w, http.StatusOK, payload)
}

func (s *Server) handleEepsiteHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	cfg := s.loadConfig()
	_, _, _, live := s.readRouter(cfg)
	hint := eepsite.LiveHint{Inbound: live.Inbound, Outbound: live.Outbound, Source: live.Source, Ready: s.Proc != nil && s.Proc.Running()}
	health, err := s.Eepsites.Health(r.URL.Query().Get("id"), hint)
	if err != nil {
		writeErr(w, http.StatusNotFound, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, health)
}

func (s *Server) handleEepsiteRebuild(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	site, err := s.Eepsites.Rebuild(r.URL.Query().Get("id"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, site)
}

func (s *Server) handleEepsiteDeploy(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	id := r.URL.Query().Get("id")
	ct := r.Header.Get("Content-Type")
	if strings.HasPrefix(ct, "multipart/form-data") {
		if err := r.ParseMultipartForm(32 << 20); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if id == "" && r.MultipartForm != nil {
			if vals := r.MultipartForm.Value["id"]; len(vals) > 0 {
				id = vals[0]
			}
		}
		n, err := s.Eepsites.DeployMultipart(id, r.MultipartForm)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true, "files": n})
		return
	}
	var body struct {
		ID    string   `json:"id"`
		Path  string   `json:"path"`
		Paths []string `json:"paths"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	if body.ID == "" {
		body.ID = id
	}
	n, err := s.Eepsites.DeployPaths(body.ID, body.Paths, body.Path)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "files": n})
}

func (s *Server) handleEepsiteVanity(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	id := r.URL.Query().Get("id")
	host := r.URL.Query().Get("host")
	var site eepsite.Site
	found := false
	for _, item := range s.Eepsites.List() {
		if item.ID == id || item.Slug == id {
			site = item
			found = true
			break
		}
	}
	if !found {
		writeErr(w, http.StatusNotFound, "eepsite not found")
		return
	}
	if host == "" {
		host = site.VanityHost
	}
	if host == "" {
		host = site.Slug
	}
	cfg := s.loadConfig()
	sam := ""
	if cfg.SAM.Enabled {
		sam = fmt.Sprintf("127.0.0.1:%d", cfg.SAM.Port)
	}
	writeJSON(w, http.StatusOK, eepsite.CheckVanity(s.Dirs.HostsFile(), s.Dirs.AddressbookDir(), host, site.Destination, site.B32, sam))
}

func (s *Server) handleEepsiteLogsClear(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	s.Eepsites.ClearStats(r.URL.Query().Get("id"))
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleKeyBackup(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	var body struct {
		Name string `json:"name"`
		Path string `json:"path"`
		ID   string `json:"id"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	name := body.Name
	if name == "" && body.ID != "" && s.Eepsites != nil {
		for _, site := range s.Eepsites.List() {
			if site.ID == body.ID {
				name = site.Keys
				break
			}
		}
	}
	info, err := destkeys.Backup(s.Dirs.I2PDData(), name, body.Path)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, info)
}

func (s *Server) handleKeyDownload(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	name, err := destkeys.NormalizeName(r.URL.Query().Get("name"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	path := filepath.Join(s.Dirs.I2PDData(), name)
	raw, err := os.ReadFile(path)
	if err != nil {
		writeErr(w, http.StatusNotFound, err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/octet-stream")
	w.Header().Set("Content-Disposition", "attachment; filename="+name)
	w.WriteHeader(http.StatusOK)
	_, _ = io.Copy(w, strings.NewReader(string(raw)))
}
