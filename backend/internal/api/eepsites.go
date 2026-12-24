package api

import (
	"encoding/json"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"

	"i2pd-desktop/backend/internal/desktop"
	"i2pd-desktop/backend/internal/destkeys"
	"i2pd-desktop/backend/internal/eepsite"
	"i2pd-desktop/backend/internal/tunnels"
)

func (s *Server) handleKeys(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		list, err := destkeys.List(s.Dirs.I2PDData())
		if err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"keys": list})
	case http.MethodPost:
		var body struct {
			Name string `json:"name"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		name, err := destkeys.NormalizeName(body.Name)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		path := filepath.Join(s.Dirs.I2PDData(), name)
		if _, err := os.Stat(path); err == nil {
			writeErr(w, http.StatusConflict, "key file already exists")
			return
		}
		info, err := destkeys.Generate(path)
		if err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, info)
	case http.MethodDelete:
		name, err := destkeys.NormalizeName(r.URL.Query().Get("name"))
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if s.keyReferenced(name) {
			writeErr(w, http.StatusConflict, "key file is still used by an eepsite or tunnel")
			return
		}
		if err := os.Remove(filepath.Join(s.Dirs.I2PDData(), name)); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "unsupported method")
	}
}

func (s *Server) handleKeyImport(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	var body struct {
		Path string `json:"path"`
		Name string `json:"name"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	info, err := destkeys.Import(s.Dirs.I2PDData(), body.Path, body.Name)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, info)
}

func (s *Server) handleKeyExport(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodPost {
		s.handleKeyBackup(w, r)
		return
	}
	name, err := destkeys.NormalizeName(r.URL.Query().Get("name"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	info, err := destkeys.ParseFile(filepath.Join(s.Dirs.I2PDData(), name))
	if err != nil {
		writeErr(w, http.StatusNotFound, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, info)
}

func (s *Server) keyReferenced(name string) bool {
	if s.Eepsites != nil && s.Eepsites.KeyInUse(name) {
		return true
	}
	list, _ := tunnels.Load(s.Dirs.TunnelsConf())
	for _, t := range list {
		if filepath.Base(t.Keys) == name {
			return true
		}
	}
	return false
}

func (s *Server) handleEepsites(w http.ResponseWriter, r *http.Request) {
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, http.StatusOK, map[string]any{"sites": s.Eepsites.List()})
	case http.MethodPost:
		var req eepsite.CreateRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if !req.Start {
			req.Start = true
		}
		site, err := s.Eepsites.Create(req)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, site)
	case http.MethodPut:
		var req eepsite.UpdateRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if req.ID == "" {
			req.ID = r.URL.Query().Get("id")
		}
		site, err := s.Eepsites.Update(req)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, site)
	case http.MethodDelete:
		if err := s.Eepsites.Delete(r.URL.Query().Get("id")); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "unsupported method")
	}
}

func (s *Server) handleEepsiteStart(w http.ResponseWriter, r *http.Request) {
	s.eepsiteAction(w, r, true)
}

func (s *Server) handleEepsiteStop(w http.ResponseWriter, r *http.Request) {
	s.eepsiteAction(w, r, false)
}

func (s *Server) eepsiteAction(w http.ResponseWriter, r *http.Request, start bool) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	id := r.URL.Query().Get("id")
	var site eepsite.Site
	var err error
	if start {
		site, err = s.Eepsites.Start(id)
	} else {
		site, err = s.Eepsites.Stop(id)
	}
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	if desktop.LoadSettings(s.Dirs.AppSettings()).Notifications {
		if start {
			desktop.Notify("Eepsite started", site.Name)
		} else {
			desktop.Notify("Eepsite stopped", site.Name)
		}
	}
	writeJSON(w, http.StatusOK, site)
}

func (s *Server) handleEepsiteFiles(w http.ResponseWriter, r *http.Request) {
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	id := r.URL.Query().Get("id")
	rel := r.URL.Query().Get("path")
	switch r.Method {
	case http.MethodGet:
		if r.URL.Query().Get("list") == "1" {
			files, err := s.Eepsites.ListFiles(id)
			if err != nil {
				writeErr(w, http.StatusBadRequest, err.Error())
				return
			}
			writeJSON(w, http.StatusOK, map[string]any{"files": files})
			return
		}
		text, err := s.Eepsites.ReadFile(id, rel)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"path": rel, "text": text})
	case http.MethodPut:
		var body struct {
			ID   string `json:"id"`
			Path string `json:"path"`
			Text string `json:"text"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if body.ID == "" {
			body.ID = id
		}
		if body.Path == "" {
			body.Path = rel
		}
		if err := s.Eepsites.WriteFile(body.ID, body.Path, body.Text); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "unsupported method")
	}
}

func (s *Server) handleEepsiteOpen(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	var body struct {
		ID string `json:"id"`
	}
	_ = json.NewDecoder(r.Body).Decode(&body)
	for _, site := range s.Eepsites.List() {
		if site.ID == body.ID {
			path := site.Root
			if path == "" {
				path = s.Dirs.EepsitesDir()
			}
			if !s.WebMode {
				_ = exec.Command("xdg-open", path).Start()
			}
			writeJSON(w, http.StatusOK, map[string]any{"ok": true, "path": path})
			return
		}
	}
	writeErr(w, http.StatusNotFound, "eepsite not found")
}
