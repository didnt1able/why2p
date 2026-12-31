package api

import (
	"encoding/base64"
	"encoding/json"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"i2pd-desktop/backend/internal/backup"
	"i2pd-desktop/backend/internal/catalog"
	"i2pd-desktop/backend/internal/desktop"
	"i2pd-desktop/backend/internal/destkeys"
	"i2pd-desktop/backend/internal/eepsite"
	"i2pd-desktop/backend/internal/routes"
	"i2pd-desktop/backend/internal/tunnels"
)

func (s *Server) registerHub(mux *http.ServeMux) {
	mux.HandleFunc("/v1/desktop/settings", s.auth(s.handleDesktopSettings))
	mux.HandleFunc("/v1/desktop/events", s.auth(s.handleDesktopEvents))
	mux.HandleFunc("/v1/desktop/tray", s.auth(s.handleDesktopTray))
	mux.HandleFunc("/v1/directory", s.auth(s.handleDirectory))
	mux.HandleFunc("/v1/presets/tunnels", s.auth(s.handleTunnelPresets))
	mux.HandleFunc("/v1/presets/performance", s.auth(s.handlePerfPresets))
	mux.HandleFunc("/v1/network/diagnostics", s.auth(s.handleDiagnostics))
	mux.HandleFunc("/v1/network/natpmp", s.auth(s.handleNatPMP))
	mux.HandleFunc("/api/torrents", s.auth(s.handleTorrents))
	mux.HandleFunc("/api/torrents/", s.auth(s.handleTorrents))
	mux.HandleFunc("/v1/backup/export", s.auth(s.handleBackupExport))
	mux.HandleFunc("/v1/backup/restore", s.auth(s.handleBackupRestore))
	mux.HandleFunc("/v1/eepsites/studio", s.auth(s.handleEepsiteStudio))
	mux.HandleFunc("/v1/domain-helper", s.auth(s.handleDomainHelper))
}

func (s *Server) notifyReady() {
	s.mu.Lock()
	if s.readySent {
		s.mu.Unlock()
		return
	}
	s.readySent = true
	s.mu.Unlock()
	if desktop.LoadSettings(s.Dirs.AppSettings()).Notifications {
		desktop.Notify("I2P Desktop", "Router is ready")
	}
	if s.Tray != nil {
		s.Tray.SetStatus("Active")
	}
}

func (s *Server) handleDesktopSettings(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		st := desktop.LoadSettings(s.Dirs.AppSettings())
		st.StartOnLogin = desktop.AutostartEnabled()
		writeJSON(w, http.StatusOK, map[string]any{
			"settings":      st,
			"trayAvailable": s.Tray != nil && s.Tray.Available(),
			"autostartPath": desktop.AutostartPath(),
		})
	case http.MethodPut:
		raw, err := io.ReadAll(r.Body)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		var payload map[string]json.RawMessage
		if err := json.Unmarshal(raw, &payload); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		var st desktop.Settings
		if err := json.Unmarshal(raw, &st); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		current := desktop.LoadSettings(s.Dirs.AppSettings())
		if _, ok := payload["browserId"]; !ok {
			st.BrowserID = current.BrowserID
		}
		if _, ok := payload["ephemeralBrowser"]; !ok {
			st.EphemeralBrowser = current.EphemeralBrowser
		}
		st.BrowserID = strings.TrimSpace(st.BrowserID)
		if err := desktop.SaveSettings(s.Dirs.AppSettings(), st); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		if err := desktop.SetAutostart(st.StartOnLogin, desktop.LaunchCommand()); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		s.syncPortMap()
		writeJSON(w, http.StatusOK, st)
	default:
		writeErr(w, http.StatusMethodNotAllowed, "GET or PUT required")
	}
}

func (s *Server) handleDesktopEvents(w http.ResponseWriter, r *http.Request) {
	actions := []string{}
	if s.Tray == nil {
		writeJSON(w, http.StatusOK, map[string]any{"actions": actions, "trayAvailable": false})
		return
	}
	drain := func() {
		for {
			select {
			case a := <-s.Tray.Actions():
				actions = append(actions, a)
			default:
				return
			}
		}
	}
	drain()
	if len(actions) == 0 && r.URL.Query().Get("wait") == "1" {
		timer := time.NewTimer(20 * time.Second)
		defer timer.Stop()
		select {
		case a := <-s.Tray.Actions():
			actions = append(actions, a)
			drain()
		case <-timer.C:
		case <-r.Context().Done():
			return
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{"actions": actions, "trayAvailable": s.Tray.Available()})
}

func (s *Server) handleDesktopTray(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{"available": s.Tray != nil && s.Tray.Available()})
}

func (s *Server) handleDirectory(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{"sites": catalog.Directory()})
}

func (s *Server) handleTunnelPresets(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodPost {
		var body struct {
			ID string `json:"id"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		for _, p := range catalog.TunnelPresets() {
			if p.ID != body.ID {
				continue
			}
			if p.ID == "sam" {
				cfg := s.loadConfig()
				running := s.Proc != nil && s.Proc.Running()
				cfg.SAM.Enabled = !cfg.SAM.Enabled
				if cfg.SAM.Port == 0 {
					cfg.SAM.Port = 7656
				}
				if err := s.saveConfig(cfg, true); err != nil {
					writeErr(w, http.StatusInternalServerError, err.Error())
					return
				}
				verb := "Disabled"
				if cfg.SAM.Enabled {
					verb = "Enabled"
				}
				msg := verb + " SAM"
				if running {
					msg += " and restarted i2pd"
				} else {
					msg += ". i2pd is not running, so this applies on the next start"
				}
				writeJSON(w, http.StatusOK, map[string]any{
					"ok":      true,
					"preset":  p,
					"enabled": cfg.SAM.Enabled,
					"message": msg,
					"sam":     "127.0.0.1:7656",
				})
				return
			}
			list, err := tunnels.Load(s.Dirs.TunnelsConf())
			if err != nil {
				writeErr(w, http.StatusInternalServerError, err.Error())
				return
			}
			enabled := true
			found := false
			for i := range list {
				if list[i].Name != p.Tunnel.Name {
					continue
				}
				found = true
				enabled = !list[i].IsEnabled()
				list[i].SetEnabled(enabled)
				break
			}
			if !found {
				t := p.Tunnel
				t.SetEnabled(true)
				list = append(list, t)
				enabled = true
			}
			if err := tunnels.Save(s.Dirs.TunnelsConf(), list); err != nil {
				writeErr(w, http.StatusBadRequest, err.Error())
				return
			}
			reloaded := s.reloadTunnels()
			writeJSON(w, http.StatusOK, map[string]any{
				"tunnels":  list,
				"preset":   p,
				"enabled":  enabled,
				"reloaded": reloaded,
				"message":  tunnelApplyMessage(p.Tunnel.Name, enabled, reloaded),
			})
			return
		}
		writeErr(w, http.StatusNotFound, "preset not found")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"presets": catalog.TunnelPresets()})
}

func (s *Server) handlePerfPresets(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodPost {
		var body struct {
			ID string `json:"id"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		cfg := s.loadConfig()
		for _, p := range catalog.PerfPresets() {
			if p.ID == body.ID {
				cfg.Bandwidth = p.Bandwidth
				cfg.Share = p.Share
				cfg.NoTransit = p.NoTransit
				cfg.Floodfill = p.Floodfill
				if err := s.saveConfig(cfg, false); err != nil {
					writeErr(w, http.StatusInternalServerError, err.Error())
					return
				}
				list, _ := tunnels.Load(s.Dirs.TunnelsConf())
				for i := range list {
					list[i].InboundLength = p.Hops
					list[i].OutboundLength = p.Hops
					list[i].InboundQuantity = p.Quantity
					list[i].OutboundQuantity = p.Quantity
				}
				if err := tunnels.Save(s.Dirs.TunnelsConf(), list); err != nil {
					writeErr(w, http.StatusBadRequest, err.Error())
					return
				}
				s.restartIfRunning()
				writeJSON(w, http.StatusOK, map[string]any{
					"config":  s.loadConfig(),
					"preset":  p,
					"message": "Applied " + p.Name,
				})
				return
			}
		}
		writeErr(w, http.StatusNotFound, "preset not found")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"presets": catalog.PerfPresets()})
}

func (s *Server) handleDiagnostics(w http.ResponseWriter, r *http.Request) {
	cfg := s.loadConfig()
	ifname := r.URL.Query().Get("ifname")
	if ifname == "" {
		ifname = cfg.IfName
	}
	rep, err := routes.Diagnose(ifname, "")
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	_, _, outcome, _ := s.readRouter(cfg)
	writeJSON(w, http.StatusOK, map[string]any{
		"route":        rep,
		"netStatus":    outcome.Label,
		"reachability": outcome,
		"port":         cfg.Port,
		"upnp":         cfg.UPNP,
		"nat":          cfg.NAT,
	})
}

func (s *Server) backupSources() backup.Sources {
	return backup.Sources{
		ConfigDir: s.Dirs.Config,
		DataDir:   s.Dirs.Data,
		I2PDDir:   s.Dirs.I2PDData(),
		SitesDir:  s.Dirs.EepsitesDir(),
	}
}

func (s *Server) handleBackupExport(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	var body struct {
		Passphrase string `json:"passphrase"`
		Path       string `json:"path"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	blob, err := backup.Export(s.backupSources(), body.Passphrase)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	if body.Path != "" {
		if err := os.WriteFile(body.Path, blob, 0o600); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true, "path": body.Path, "bytes": len(blob)})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "archive": base64.StdEncoding.EncodeToString(blob), "bytes": len(blob)})
}

func (s *Server) handleBackupRestore(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	var body struct {
		Passphrase string `json:"passphrase"`
		Path       string `json:"path"`
		Archive    string `json:"archive"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	var blob []byte
	var err error
	if body.Path != "" {
		blob, err = os.ReadFile(body.Path)
	} else {
		blob, err = base64.StdEncoding.DecodeString(body.Archive)
	}
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	if err := backup.Restore(blob, body.Passphrase, s.backupSources()); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleEepsiteStudio(w http.ResponseWriter, r *http.Request) {
	if s.Eepsites == nil {
		writeErr(w, http.StatusServiceUnavailable, "eepsite manager unavailable")
		return
	}
	id := r.URL.Query().Get("id")
	switch r.Method {
	case http.MethodGet:
		switch r.URL.Query().Get("view") {
		case "stats":
			writeJSON(w, http.StatusOK, s.Eepsites.Stats(id))
		case "templates":
			writeJSON(w, http.StatusOK, map[string]any{"templates": eepsite.Templates()})
		default:
			tree, err := s.Eepsites.Tree(id)
			if err != nil {
				writeErr(w, http.StatusBadRequest, err.Error())
				return
			}
			writeJSON(w, http.StatusOK, tree)
		}
	case http.MethodPost:
		var body struct {
			ID     string `json:"id"`
			Action string `json:"action"`
			Path   string `json:"path"`
			To     string `json:"to"`
			Source string `json:"source"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if body.ID == "" {
			body.ID = id
		}
		var err error
		switch body.Action {
		case "mkdir":
			err = s.Eepsites.Mkdir(body.ID, body.Path)
		case "rename":
			err = s.Eepsites.Rename(body.ID, body.Path, body.To)
		case "delete":
			err = s.Eepsites.RemovePath(body.ID, body.Path)
		case "import":
			err = s.Eepsites.ImportAsset(body.ID, body.Source, body.Path)
		case "write":
			err = s.Eepsites.WriteFile(body.ID, body.Path, body.To)
		default:
			writeErr(w, http.StatusBadRequest, "unknown studio action")
			return
		}
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "unsupported method")
	}
}

func (s *Server) handleDomainHelper(w http.ResponseWriter, r *http.Request) {
	host := r.URL.Query().Get("host")
	dest := r.URL.Query().Get("destination")
	key := r.URL.Query().Get("key")
	if key != "" {
		name, err := destkeys.NormalizeName(key)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		info, err := destkeys.ParseFile(filepath.Join(s.Dirs.I2PDData(), name))
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		dest = info.Destination
		if host == "" {
			host = info.B32
		}
	}
	if dest == "" {
		writeErr(w, http.StatusBadRequest, "destination is required")
		return
	}
	writeJSON(w, http.StatusOK, eepsite.DomainHelper(host, dest))
}
