package api

import (
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"strings"
	"time"

	"i2pd-desktop/backend/internal/extclients"
	"i2pd-desktop/backend/internal/listenport"
	"i2pd-desktop/backend/internal/torrents"
)

func (s *Server) handleTorrents(w http.ResponseWriter, r *http.Request) {
	if s.Torrents == nil {
		writeJSON(w, http.StatusOK, map[string]any{"torrents": []any{}})
		return
	}
	path := strings.Trim(strings.TrimPrefix(r.URL.Path, "/api/torrents"), "/")
	switch {
	case path == "" && r.Method == http.MethodGet:
		s.writeTorrentList(w)
	case path == "events" && r.Method == http.MethodGet:
		s.torrentEvents(w, r)
	case path == "add" && r.Method == http.MethodPost:
		s.torrentAdd(w, r)
	case path == "create" && r.Method == http.MethodPost:
		s.torrentCreate(w, r)
	case path == "pause" && r.Method == http.MethodPost:
		s.torrentAction(w, r, s.Torrents.Pause)
	case path == "resume" && r.Method == http.MethodPost:
		s.torrentAction(w, r, s.Torrents.Resume)
	case path == "remove" && r.Method == http.MethodPost:
		id := r.URL.Query().Get("id")
		deleteFiles := r.URL.Query().Get("deleteFiles") == "true" || r.URL.Query().Get("deleteFiles") == "1"
		if err := s.Torrents.Remove(id, deleteFiles); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		s.writeTorrentList(w)
	case path == "folder" && r.Method == http.MethodPost:
		var body struct {
			Path string `json:"path"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if err := s.Torrents.SetDownloadDir(body.Path); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		s.writeTorrentList(w)
	case path == "open" && r.Method == http.MethodPost:
		id := r.URL.Query().Get("id")
		var path string
		for _, item := range s.Torrents.List() {
			if item.ID == id {
				path = item.SavePath
			}
		}
		if path == "" {
			writeErr(w, http.StatusNotFound, "torrent not found")
			return
		}
		if st, err := os.Stat(path); err == nil && !st.IsDir() {
			path = dirOf(path)
		}
		_ = exec.Command("xdg-open", path).Start()
		writeJSON(w, http.StatusOK, map[string]any{"path": path})
	case path == "pick" && r.Method == http.MethodPost:
		kind := r.URL.Query().Get("kind")
		picked, err := pickPath(kind, r.URL.Query().Get("name"))
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"path": picked})
	case path == "magnet" && r.Method == http.MethodGet:
		id := r.URL.Query().Get("id")
		uri, err := s.Torrents.MagnetURI(id)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"magnet": uri})
	case path == "export" && r.Method == http.MethodPost:
		var body struct {
			ID   string `json:"id"`
			Path string `json:"path"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		saved, err := s.Torrents.ExportTorrent(body.ID, body.Path)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"path": saved})
	case path == "sam" && r.Method == http.MethodGet:
		writeJSON(w, http.StatusOK, s.samStatus())
	case path == "sam/enable" && r.Method == http.MethodPost:
		cfg := s.loadConfig()
		cfg.SAM.Enabled = true
		if cfg.SAM.Port == 0 {
			cfg.SAM.Port = 7656
		}
		if err := s.saveConfig(cfg, false); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		s.restartIfRunning()
		writeJSON(w, http.StatusOK, s.samStatus())
	case path == "clients" && r.Method == http.MethodGet:
		home, _ := os.UserHomeDir()
		writeJSON(w, http.StatusOK, map[string]any{
			"clients": extclients.Detect(home),
			"presets": torrents.TrackerPresets,
			"sam":     s.samStatus(),
		})
	case path == "clients/qbittorrent/apply" && r.Method == http.MethodPost:
		home, _ := os.UserHomeDir()
		paths, err := applyQBittorrent(home)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"paths": paths, "message": "Applied qBittorrent I2P-only config"})
	case path == "clients/launch" && r.Method == http.MethodPost:
		var body struct {
			ID string `json:"id"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		home, _ := os.UserHomeDir()
		for _, client := range extclients.Detect(home) {
			if client.ID != body.ID {
				continue
			}
			if !client.Installed {
				writeErr(w, http.StatusBadRequest, client.Name+" is not installed")
				return
			}
			if err := extclients.Launch(client.Launch); err != nil {
				writeErr(w, http.StatusInternalServerError, err.Error())
				return
			}
			writeJSON(w, http.StatusOK, map[string]any{"ok": true})
			return
		}
		writeErr(w, http.StatusNotFound, "unknown client")
	default:
		writeErr(w, http.StatusNotFound, "unknown torrents route")
	}
}

func (s *Server) writeTorrentList(w http.ResponseWriter) {
	sam := s.samStatus()
	writeJSON(w, http.StatusOK, map[string]any{
		"torrents":    s.Torrents.List(),
		"downloadDir": s.Torrents.DownloadDir(),
		"sam":         sam,
		"presets":     torrents.TrackerPresets,
	})
}

func (s *Server) torrentEvents(w http.ResponseWriter, r *http.Request) {
	flusher, ok := w.(http.Flusher)
	if !ok {
		writeErr(w, http.StatusInternalServerError, "stream unavailable")
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	send := func() {
		payload, _ := json.Marshal(map[string]any{"torrents": s.Torrents.List()})
		fmt.Fprintf(w, "data: %s\n\n", payload)
		flusher.Flush()
	}
	send()
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	updates := s.Torrents.Updates()
	for {
		select {
		case <-r.Context().Done():
			return
		case <-updates:
			send()
		case <-ticker.C:
			send()
		}
	}
}

func (s *Server) torrentAdd(w http.ResponseWriter, r *http.Request) {
	ct := r.Header.Get("Content-Type")
	if strings.Contains(ct, "multipart/form-data") {
		r.Body = http.MaxBytesReader(w, r.Body, 4<<20)
		if err := r.ParseMultipartForm(4 << 20); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		file, _, err := r.FormFile("torrent")
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		defer file.Close()
		data, err := io.ReadAll(file)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		rec, err := s.Torrents.AddBytes(data)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, rec)
		return
	}
	var body struct {
		Magnet string `json:"magnet"`
		Path   string `json:"path"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	if body.Magnet != "" {
		rec, err := s.Torrents.AddMagnet(body.Magnet)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, rec)
		return
	}
	if body.Path == "" {
		writeErr(w, http.StatusBadRequest, "magnet or torrent path is required")
		return
	}
	data, err := os.ReadFile(body.Path)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	rec, err := s.Torrents.AddBytes(data)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, rec)
}

func (s *Server) torrentCreate(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Path     string   `json:"path"`
		Trackers []string `json:"trackers"`
		Out      string   `json:"out"`
		Start    bool     `json:"start"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	if len(body.Trackers) == 0 {
		body.Trackers = torrents.TrackerPresets
	}
	rec, err := s.Torrents.Create(body.Path, body.Trackers, body.Out, body.Start)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, rec)
}

func (s *Server) torrentAction(w http.ResponseWriter, r *http.Request, fn func(string) error) {
	id := r.URL.Query().Get("id")
	if err := fn(id); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	s.writeTorrentList(w)
}

func (s *Server) samStatus() map[string]any {
	cfg := s.loadConfig()
	samAddr := fmt.Sprintf("127.0.0.1:%d", cfg.SAM.Port)
	proxyAddr := fmt.Sprintf("127.0.0.1:%d", cfg.HTTPProxy.Port)
	return map[string]any{
		"enabled":    cfg.SAM.Enabled,
		"ready":      tcpReady(samAddr),
		"address":    samAddr,
		"proxyReady": cfg.HTTPProxy.Enabled && tcpReady(proxyAddr),
		"proxy":      proxyAddr,
	}
}

func tcpReady(addr string) bool {
	_, portText, err := net.SplitHostPort(addr)
	if err != nil {
		return false
	}
	port := 0
	for _, c := range portText {
		if c < '0' || c > '9' {
			return false
		}
		port = port*10 + int(c-'0')
	}
	return listenport.PortListening(port)
}

func pickPath(kind, name string) (string, error) {
	args := []string{"--file-selection"}
	if kind == "directory" {
		args = append(args, "--directory")
	}
	if kind == "save" {
		args = append(args, "--save", "--confirm-overwrite")
		if strings.TrimSpace(name) != "" {
			args = append(args, "--filename="+name)
		}
	}
	if _, err := exec.LookPath("zenity"); err == nil {
		out, err := exec.Command("zenity", args...).Output()
		if err != nil {
			return "", err
		}
		return strings.TrimSpace(string(out)), nil
	}
	if _, err := exec.LookPath("kdialog"); err == nil {
		flag := "--getopenfilename"
		if kind == "directory" {
			flag = "--getexistingdirectory"
		}
		kargs := []string{flag}
		if kind == "save" {
			kargs = []string{"--getsavefilename"}
			if strings.TrimSpace(name) != "" {
				kargs = append(kargs, name)
			}
		}
		out, err := exec.Command("kdialog", kargs...).Output()
		if err != nil {
			return "", err
		}
		return strings.TrimSpace(string(out)), nil
	}
	return "", fmt.Errorf("no file picker found")
}

func applyQBittorrent(home string) ([]string, error) {
	var paths []string
	for _, path := range extclients.ConfigPaths(home) {
		if st, err := os.Stat(path); err == nil && !st.IsDir() {
			paths = append(paths, path)
		}
	}
	if len(paths) == 0 {
		clients := extclients.Detect(home)
		if len(clients) == 0 || !clients[0].Installed || clients[0].ConfigPath == "" {
			return nil, fmt.Errorf("qBittorrent is not installed")
		}
		paths = []string{clients[0].ConfigPath}
	}
	for _, path := range paths {
		if _, err := extclients.ApplyI2POnly(path, "127.0.0.1", 7656); err != nil {
			return nil, err
		}
	}
	return paths, nil
}

func dirOf(path string) string {
	i := strings.LastIndex(path, "/")
	if i <= 0 {
		return path
	}
	return path[:i]
}
