package api

import (
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"i2pd-desktop/backend/internal/addressbook"
	"i2pd-desktop/backend/internal/browser"
	"i2pd-desktop/backend/internal/config"
	"i2pd-desktop/backend/internal/desktop"
	"i2pd-desktop/backend/internal/destkeys"
	"i2pd-desktop/backend/internal/eepsite"
	"i2pd-desktop/backend/internal/extclients"
	"i2pd-desktop/backend/internal/i2pcontrol"
	"i2pd-desktop/backend/internal/iniconf"
	"i2pd-desktop/backend/internal/interfaces"
	"i2pd-desktop/backend/internal/logs"
	"i2pd-desktop/backend/internal/metrics"
	"i2pd-desktop/backend/internal/natpmp"
	"i2pd-desktop/backend/internal/process"
	"i2pd-desktop/backend/internal/proxy"
	"i2pd-desktop/backend/internal/reachability"
	"i2pd-desktop/backend/internal/torrents"
	"i2pd-desktop/backend/internal/tunnels"
	"i2pd-desktop/backend/internal/updater"
	"i2pd-desktop/backend/internal/webtunnels"
	"i2pd-desktop/backend/internal/xdg"
)

type Server struct {
	Dirs            xdg.Dirs
	Token           string
	WebPassword     string
	WebPasswordHash string
	WebDir          string
	WebMode         bool
	Proc            *process.Manager
	Logs            *logs.Reader
	PACPort         int
	Eepsites        *eepsite.Manager
	Tray            *desktop.Tray
	Torrents        *torrents.Manager
	PortMap         *natpmp.Runner
	Metrics         *metrics.Collector
	Updater         *updater.Client
	Sessions        *sessionStore
	LoginLimit      *loginLimiter
	SetupLimit      *loginLimiter
	TrustedProxies  []string
	ExposeProxies   bool
	readySent       bool

	mu          sync.Mutex
	setupMu     sync.Mutex
	metricsOnce sync.Once
	history     []BandwidthSample
	reachLabel  string
	reachSince  time.Time

	controlMu   sync.Mutex
	control     *i2pcontrol.Client
	controlPort int
	controlPass string

	routerMu    sync.Mutex
	routerCache routerRead

	liveMu    sync.Mutex
	liveCache liveTunnelRead

	clientsMu    sync.Mutex
	clientsCache []extclients.Client
	clientsAt    time.Time

	configMu       sync.Mutex
	configCache    config.RouterConfig
	configPassword string
	configMod      time.Time
	configSize     int64
	configOK       bool
}

type liveTunnelRead struct {
	at      time.Time
	base    string
	running bool
	snap    webtunnels.Snapshot
}

type routerRead struct {
	at          time.Time
	stats       i2pcontrol.RouterStats
	controlOK   bool
	outcome     reachability.Outcome
	live        webtunnels.Snapshot
	running     bool
	consolePort int
	controlPort int
}

type BandwidthSample struct {
	T           int64   `json:"t"`
	InboundBps  float64 `json:"inboundBps"`
	OutboundBps float64 `json:"outboundBps"`
}

type StatusResponse struct {
	Process      process.Snapshot       `json:"process"`
	Router       i2pcontrol.RouterStats `json:"router"`
	Config       config.RouterConfig    `json:"config"`
	ControlOK    bool                   `json:"controlOk"`
	ControlErr   string                 `json:"controlErr,omitempty"`
	WebMode      bool                   `json:"webMode"`
	History      []BandwidthSample      `json:"history"`
	Proxies      map[string]string      `json:"proxies"`
	Paths        map[string]string      `json:"paths"`
	Reachability reachability.Outcome   `json:"reachability"`
	LiveTunnels  webtunnels.Snapshot    `json:"liveTunnels"`
}

func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/health", s.handleHealth)
	mux.HandleFunc("/v1/health", s.handleHealth)
	mux.HandleFunc("/v1/auth/status", s.handleAuthStatus)
	mux.HandleFunc("/v1/auth/login", s.handleAuthLogin)
	mux.HandleFunc("/v1/auth/logout", s.handleAuthLogout)
	mux.HandleFunc("/v1/auth/setup", s.handleAuthSetup)
	mux.HandleFunc("/proxy.pac", s.handlePAC)
	mux.HandleFunc("/v1/status", s.auth(s.handleStatus))
	mux.HandleFunc("/v1/metrics", s.auth(s.handleMetrics))
	mux.HandleFunc("/v1/metrics/peers", s.auth(s.handleMetricsPeers))
	mux.HandleFunc("/v1/metrics/peers/clear-stale", s.auth(s.handleMetricsPeersClearStale))

	mux.HandleFunc("/v1/router/start", s.auth(s.handleStart))
	mux.HandleFunc("/v1/router/stop", s.auth(s.handleStop))
	mux.HandleFunc("/v1/router/restart", s.auth(s.handleRestart))
	mux.HandleFunc("/v1/router/shutdown-graceful", s.auth(s.handleGraceful))
	mux.HandleFunc("/v1/router/reseed", s.auth(s.handleReseed))
	mux.HandleFunc("/v1/interfaces", s.auth(s.handleInterfaces))
	mux.HandleFunc("/v1/config", s.auth(s.handleConfig))
	mux.HandleFunc("/v1/config/raw", s.auth(s.handleConfigRaw))
	mux.HandleFunc("/v1/config/interface", s.auth(s.handleInterfaceApply))
	mux.HandleFunc("/v1/tunnels", s.auth(s.handleTunnels))
	mux.HandleFunc("/v1/tunnels/live", s.auth(s.handleLiveTunnels))
	mux.HandleFunc("/v1/tunnels/raw", s.auth(s.handleTunnelsRaw))
	mux.HandleFunc("/v1/addressbook", s.auth(s.handleAddressbook))
	mux.HandleFunc("/v1/addressbook/subscriptions", s.auth(s.handleSubscriptions))
	mux.HandleFunc("/v1/logs", s.auth(s.handleLogs))
	mux.HandleFunc("/v1/logs/stream", s.auth(s.handleLogsStream))
	mux.HandleFunc("/v1/logs/clear", s.auth(s.handleLogsClear))
	mux.HandleFunc("/v1/logs/export", s.auth(s.handleLogsExport))
	mux.HandleFunc("/v1/browsers", s.auth(s.handleBrowsers))
	mux.HandleFunc("/v1/browsers/custom", s.auth(s.handleCustomBrowsers))
	mux.HandleFunc("/v1/browser/launch", s.auth(s.handleBrowserLaunch))
	mux.HandleFunc("/v1/proxy/health", s.auth(s.handleProxyHealth))
	mux.HandleFunc("/v1/paths", s.auth(s.handlePaths))
	mux.HandleFunc("/v1/open-dir", s.auth(s.handleOpenDir))
	mux.HandleFunc("/v1/keys", s.auth(s.handleKeys))
	mux.HandleFunc("/v1/keys/import", s.auth(s.handleKeyImport))
	mux.HandleFunc("/v1/keys/export", s.auth(s.handleKeyExport))
	mux.HandleFunc("/v1/keys/backup", s.auth(s.handleKeyBackup))
	mux.HandleFunc("/v1/keys/download", s.auth(s.handleKeyDownload))
	mux.HandleFunc("/v1/eepsites", s.auth(s.handleEepsites))
	mux.HandleFunc("/v1/eepsites/start", s.auth(s.handleEepsiteStart))
	mux.HandleFunc("/v1/eepsites/stop", s.auth(s.handleEepsiteStop))
	mux.HandleFunc("/v1/eepsites/files", s.auth(s.handleEepsiteFiles))
	mux.HandleFunc("/v1/eepsites/open", s.auth(s.handleEepsiteOpen))
	mux.HandleFunc("/v1/eepsites/live", s.auth(s.handleEepsiteLive))
	mux.HandleFunc("/v1/eepsites/health", s.auth(s.handleEepsiteHealth))
	mux.HandleFunc("/v1/eepsites/rebuild", s.auth(s.handleEepsiteRebuild))
	mux.HandleFunc("/v1/eepsites/deploy", s.auth(s.handleEepsiteDeploy))
	mux.HandleFunc("/v1/eepsites/vanity", s.auth(s.handleEepsiteVanity))
	mux.HandleFunc("/v1/eepsites/logs/clear", s.auth(s.handleEepsiteLogsClear))
	mux.HandleFunc("/v1/update/check", s.auth(s.handleUpdateCheck))
	mux.HandleFunc("/v1/update/status", s.auth(s.handleUpdateStatus))
	mux.HandleFunc("/v1/update/install", s.auth(s.handleUpdateInstall))
	mux.HandleFunc("/v1/update/restart", s.auth(s.handleUpdateRestart))
	s.registerHub(mux)
	return withGzip(s.withWebUI(mux))
}

func (s *Server) auth(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if s.needsSetup() {
			writeErr(w, http.StatusForbidden, "setup required")
			return
		}
		if s.bearerAuthenticated(r) {
			next(w, r)
			return
		}
		if !s.cookieAuthenticated(r) {
			writeErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		if unsafeMethod(r.Method) && !originAllowed(r) {
			writeErr(w, http.StatusForbidden, "cross-origin request rejected")
			return
		}
		next(w, r)
	}
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handlePAC(w http.ResponseWriter, r *http.Request) {
	if s.needsSetup() {
		writeErr(w, http.StatusForbidden, "setup required")
		return
	}
	cfg := s.loadConfig()
	w.Header().Set("Content-Type", "application/x-ns-proxy-autoconfig")
	_, _ = io.WriteString(w, proxy.PAC(cfg.HTTPProxy.Port))
}

func (s *Server) handleStatus(w http.ResponseWriter, r *http.Request) {
	cfg := s.loadConfig()
	resp := StatusResponse{
		Process: s.Proc.Snapshot(),
		Config:  cfg,
		History: s.copyHistory(),
		WebMode: s.WebMode,
		Proxies: map[string]string{
			"http":       fmt.Sprintf("127.0.0.1:%d", cfg.HTTPProxy.Port),
			"socks":      fmt.Sprintf("127.0.0.1:%d", cfg.SOCKSProxy.Port),
			"sam":        fmt.Sprintf("127.0.0.1:%d", cfg.SAM.Port),
			"i2cp":       fmt.Sprintf("127.0.0.1:%d", cfg.I2CP.Port),
			"bob":        fmt.Sprintf("127.0.0.1:%d", cfg.BOB.Port),
			"i2pcontrol": fmt.Sprintf("127.0.0.1:%d", cfg.I2PControl.Port),
			"console":    fmt.Sprintf("http://127.0.0.1:%d/", cfg.WebConsole.Port),
			"pac":        fmt.Sprintf("http://127.0.0.1:%d/proxy.pac", s.PACPort),
		},
		Paths: s.paths(),
	}
	stats, controlOK, outcome, live := s.readRouter(cfg)
	resp.Reachability = outcome
	resp.LiveTunnels = live
	resp.Router.NetStatusText = outcome.Label
	if s.Proc.Running() {
		if !controlOK {
			resp.ControlErr = "i2pcontrol unreachable"
		} else {
			resp.ControlOK = true
			resp.Router = stats
			resp.Router.NetStatusText = outcome.Label
			s.pushHistory(stats.InboundBps, stats.OutboundBps)
			resp.History = s.copyHistory()
			if stats.Ready {
				s.notifyReady()
			}
		}
	}
	s.noteMetrics(cfg, stats, resp.ControlOK)
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) handleStart(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if err := s.Proc.Start(); err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, s.Proc.Snapshot())
}

func (s *Server) handleStop(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	_ = s.Proc.Stop(8 * time.Second)
	writeJSON(w, http.StatusOK, s.Proc.Snapshot())
}

func (s *Server) handleRestart(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if err := s.Proc.Restart(); err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, s.Proc.Snapshot())
}

func (s *Server) handleGraceful(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	cfg := s.loadConfig()
	if s.Proc.Running() {
		_ = s.controlClient(cfg).ShutdownGraceful()
		deadline := time.Now().Add(12 * time.Second)
		for time.Now().Before(deadline) && s.Proc.Running() {
			time.Sleep(300 * time.Millisecond)
		}
	}
	_ = s.Proc.Stop(8 * time.Second)
	writeJSON(w, http.StatusOK, s.Proc.Snapshot())
}

func (s *Server) handleReseed(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	cfg := s.loadConfig()
	if err := s.controlClient(cfg).Reseed(); err != nil {
		writeErr(w, http.StatusBadGateway, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleInterfaces(w http.ResponseWriter, r *http.Request) {
	list, err := interfaces.List()
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"interfaces": list})
}

func (s *Server) handleConfig(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, http.StatusOK, s.loadConfig())
	case http.MethodPut:
		var cfg config.RouterConfig
		if err := json.NewDecoder(r.Body).Decode(&cfg); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if err := s.saveConfig(cfg, true); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, s.loadConfig())
	default:
		writeErr(w, http.StatusMethodNotAllowed, "GET or PUT required")
	}
}

func (s *Server) handleConfigRaw(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		b, err := os.ReadFile(s.Dirs.I2PDConf())
		if err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"text": string(b)})
	case http.MethodPut:
		var body struct {
			Text    string `json:"text"`
			Restart bool   `json:"restart"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		parsed := iniconf.Parse(body.Text)
		if parsed.Get("httpproxy", "port") == "" && parsed.Get("", "ipv4") == "" && len(parsed.Global) == 0 && len(parsed.Sections) == 0 {
			writeErr(w, http.StatusBadRequest, "config appears empty or invalid")
			return
		}
		if err := os.WriteFile(s.Dirs.I2PDConf(), []byte(body.Text), 0o600); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		s.invalidateConfigCache()
		_ = s.hardenBinds()
		if body.Restart && s.Proc.Running() {
			_ = s.Proc.Restart()
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "GET or PUT required")
	}
}

func (s *Server) handleInterfaceApply(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	var body struct {
		IfName   string `json:"ifname"`
		IfName4  string `json:"ifname4"`
		IfName6  string `json:"ifname6"`
		Address4 string `json:"address4"`
		Address6 string `json:"address6"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	f, err := iniconf.Load(s.Dirs.I2PDConf())
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	config.ApplyInterface(f, body.IfName, body.IfName4, body.IfName6, body.Address4, body.Address6)
	if err := f.Save(s.Dirs.I2PDConf()); err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	s.invalidateConfigCache()
	if s.Proc.Running() {
		if err := s.Proc.Restart(); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
	}
	writeJSON(w, http.StatusOK, s.loadConfig())
}

func (s *Server) handleTunnels(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		list, err := tunnels.Load(s.Dirs.TunnelsConf())
		if err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"tunnels": s.withTunnelAddresses(list)})
	case http.MethodPost:
		var t tunnels.Tunnel
		if err := json.NewDecoder(r.Body).Decode(&t); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		list, _ := tunnels.Load(s.Dirs.TunnelsConf())
		list = append(list, t)
		if err := tunnels.Save(s.Dirs.TunnelsConf(), list); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		reloaded := s.reloadTunnels()
		writeJSON(w, http.StatusOK, map[string]any{
			"tunnels":  list,
			"enabled":  t.IsEnabled(),
			"reloaded": reloaded,
			"message":  tunnelApplyMessage(t.Name, t.IsEnabled(), reloaded),
		})
	case http.MethodPut:
		var t tunnels.Tunnel
		if err := json.NewDecoder(r.Body).Decode(&t); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		list, _ := tunnels.Load(s.Dirs.TunnelsConf())
		found := false
		for i := range list {
			if list[i].Name == t.Name {
				list[i] = t
				found = true
				break
			}
		}
		if !found {
			writeErr(w, http.StatusNotFound, "tunnel not found")
			return
		}
		if err := tunnels.Save(s.Dirs.TunnelsConf(), list); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		reloaded := s.reloadTunnels()
		writeJSON(w, http.StatusOK, map[string]any{
			"tunnels":  list,
			"enabled":  t.IsEnabled(),
			"reloaded": reloaded,
			"message":  tunnelApplyMessage(t.Name, t.IsEnabled(), reloaded),
		})
	case http.MethodDelete:
		name := r.URL.Query().Get("name")
		list, _ := tunnels.Load(s.Dirs.TunnelsConf())
		out := make([]tunnels.Tunnel, 0, len(list))
		for _, t := range list {
			if t.Name != name {
				out = append(out, t)
			}
		}
		if err := tunnels.Save(s.Dirs.TunnelsConf(), out); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		s.reloadTunnels()
		writeJSON(w, http.StatusOK, map[string]any{"tunnels": out})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "unsupported method")
	}
}

func (s *Server) handleTunnelsRaw(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		b, err := os.ReadFile(s.Dirs.TunnelsConf())
		if err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"text": string(b)})
	case http.MethodPut:
		var body struct {
			Text    string `json:"text"`
			Restart bool   `json:"restart"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if err := tunnels.ValidateRaw(body.Text); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if err := os.WriteFile(s.Dirs.TunnelsConf(), []byte(body.Text), 0o600); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		if body.Restart {
			s.reloadTunnels()
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "GET or PUT required")
	}
}

func (s *Server) handleAddressbook(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		q := strings.ToLower(r.URL.Query().Get("q"))
		list, err := addressbook.Load(s.Dirs.HostsFile(), s.Dirs.AddressbookDir())
		if err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		if q != "" {
			filtered := make([]addressbook.Entry, 0, len(list))
			for _, e := range list {
				host := strings.ToLower(e.Host)
				dest := strings.ToLower(e.Destination)
				if strings.Contains(host, q) || strings.Contains(dest, q) {
					filtered = append(filtered, e)
				}
			}
			list = filtered
		}
		writeJSON(w, http.StatusOK, map[string]any{"entries": list})
	case http.MethodPost:
		var body struct {
			Host        string `json:"host"`
			Destination string `json:"destination"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if err := addressbook.AddLocal(s.Dirs.AddressbookDir(), body.Host, body.Destination); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	case http.MethodDelete:
		host := r.URL.Query().Get("host")
		if strings.TrimSpace(host) == "" {
			writeErr(w, http.StatusBadRequest, "host is required")
			return
		}
		if err := addressbook.Remove(s.Dirs.HostsFile(), s.Dirs.AddressbookDir(), host); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "unsupported method")
	}
}

func (s *Server) handleSubscriptions(w http.ResponseWriter, r *http.Request) {
	f, err := iniconf.Load(s.Dirs.I2PDConf())
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, http.StatusOK, map[string]any{
			"defaulturl":    f.Get("addressbook", "defaulturl"),
			"subscriptions": splitCSV(f.Get("addressbook", "subscriptions")),
		})
	case http.MethodPut:
		var body struct {
			DefaultURL    string   `json:"defaulturl"`
			Subscriptions []string `json:"subscriptions"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		if body.DefaultURL != "" {
			f.Set("addressbook", "defaulturl", body.DefaultURL)
		}
		f.Set("addressbook", "subscriptions", strings.Join(body.Subscriptions, ","))
		if err := f.Save(s.Dirs.I2PDConf()); err != nil {
			writeErr(w, http.StatusInternalServerError, err.Error())
			return
		}
		s.invalidateConfigCache()
		s.restartIfRunning()
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "GET or PUT required")
	}
}

func (s *Server) handleLogs(w http.ResponseWriter, r *http.Request) {
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	if limit <= 0 {
		limit = 500
	}
	lines, err := s.Logs.Tail(limit, r.URL.Query().Get("level"), r.URL.Query().Get("q"))
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"lines": lines})
}

func (s *Server) handleLogsStream(w http.ResponseWriter, r *http.Request) {
	flusher, ok := w.(http.Flusher)
	if !ok {
		writeErr(w, http.StatusInternalServerError, "stream unsupported")
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	var offset int64
	if st, err := os.Stat(s.Logs.Path()); err == nil {
		offset = st.Size()
	}
	ticker := time.NewTicker(700 * time.Millisecond)
	defer ticker.Stop()
	for {
		select {
		case <-r.Context().Done():
			return
		case <-ticker.C:
			lines, next, err := logs.Follow(s.Logs.Path(), offset)
			if err != nil {
				return
			}
			offset = next
			for _, line := range lines {
				payload, _ := json.Marshal(logs.Line{Raw: line, Level: logs.DetectLevel(line)})
				fmt.Fprintf(w, "data: %s\n\n", payload)
			}
			flusher.Flush()
		}
	}
}

func (s *Server) handleLogsClear(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	if err := s.Logs.Clear(); err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleLogsExport(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	w.Header().Set("Content-Disposition", "attachment; filename=i2pd.log")
	if err := s.Logs.WriteExport(w); err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
}

func (s *Server) customBrowsers() []browser.CustomBrowser {
	list, err := browser.LoadCustom(s.Dirs.CustomBrowsers())
	if err != nil {
		return nil
	}
	return list
}

func (s *Server) handleBrowsers(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	custom := s.customBrowsers()
	writeJSON(w, http.StatusOK, map[string]any{
		"browsers": browser.DetectWithCustom(custom),
		"custom":   custom,
	})
}

func (s *Server) handleCustomBrowsers(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, http.StatusOK, map[string]any{"browsers": s.customBrowsers()})
	case http.MethodPut, http.MethodPost:
		var body browser.CustomBrowser
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		saved, list, err := browser.UpsertCustom(s.Dirs.CustomBrowsers(), body)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"browser": saved, "browsers": list})
	case http.MethodDelete:
		id := strings.TrimSpace(r.URL.Query().Get("id"))
		if id == "" {
			var body struct {
				ID string `json:"id"`
			}
			_ = json.NewDecoder(r.Body).Decode(&body)
			id = strings.TrimSpace(body.ID)
		}
		list, err := browser.RemoveCustom(s.Dirs.CustomBrowsers(), id)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err.Error())
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"browsers": list})
	default:
		writeErr(w, http.StatusMethodNotAllowed, "GET, PUT, POST, or DELETE required")
	}
}

func (s *Server) handleBrowserLaunch(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	var body struct {
		BrowserID string `json:"browserId"`
		URL       string `json:"url"`
		Ephemeral bool   `json:"ephemeral"`
	}
	_ = json.NewDecoder(r.Body).Decode(&body)
	if s.WebMode {
		writeErr(w, http.StatusBadRequest, "browser launch is unavailable in web mode")
		return
	}
	cfg := s.loadConfig()
	saved := desktop.LoadSettings(s.Dirs.AppSettings())
	err := browser.Launch(browser.LaunchRequest{
		BrowserID:   browser.PreferredID(body.BrowserID, saved.BrowserID),
		ProfileRoot: s.Dirs.BrowserProfile(),
		URL:         body.URL,
		HTTPPort:    cfg.HTTPProxy.Port,
		PACURL:      fmt.Sprintf("http://127.0.0.1:%d/proxy.pac", s.PACPort),
		Ephemeral:   body.Ephemeral,
		Custom:      s.customBrowsers(),
	})
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *Server) handleProxyHealth(w http.ResponseWriter, r *http.Request) {
	cfg := s.loadConfig()
	writeJSON(w, http.StatusOK, proxy.Check(cfg.HTTPProxy.Port, cfg.SOCKSProxy.Port))
}

func (s *Server) handlePaths(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, s.paths())
}

func (s *Server) handleOpenDir(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	var body struct {
		Which string `json:"which"`
	}
	_ = json.NewDecoder(r.Body).Decode(&body)
	path := s.Dirs.Config
	switch body.Which {
	case "data":
		path = s.Dirs.Data
	case "logs":
		path = s.Dirs.Log
	}
	if s.WebMode {
		writeJSON(w, http.StatusOK, map[string]any{"ok": true, "path": path, "opened": false})
		return
	}
	_ = exec.Command("xdg-open", path).Start()
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "path": path})
}

func (s *Server) loadConfig() config.RouterConfig {
	path := s.Dirs.I2PDConf()
	st, statErr := os.Stat(path)
	s.configMu.Lock()
	if statErr == nil && s.configOK && s.configMod.Equal(st.ModTime()) && s.configSize == st.Size() {
		cfg := s.configCache
		s.configMu.Unlock()
		return cfg
	}
	s.configMu.Unlock()

	f, err := iniconf.Load(path)
	if err != nil {
		return config.FromINI(config.DefaultI2PDConf(s.Dirs, "missing"))
	}
	cfg := config.FromINI(f)
	password := strings.TrimSpace(f.Get("i2pcontrol", "password"))
	if statErr == nil {
		s.configMu.Lock()
		s.configCache = cfg
		s.configPassword = password
		s.configMod = st.ModTime()
		s.configSize = st.Size()
		s.configOK = true
		s.configMu.Unlock()
	}
	return cfg
}

func (s *Server) controlPassword() string {
	_ = s.loadConfig()
	s.configMu.Lock()
	password := s.configPassword
	s.configMu.Unlock()
	if password == "" {
		return "itoopie"
	}
	return password
}

func (s *Server) invalidateConfigCache() {
	s.configMu.Lock()
	s.configOK = false
	s.configMu.Unlock()
}

func (s *Server) saveConfig(cfg config.RouterConfig, restart bool) error {
	f, err := iniconf.Load(s.Dirs.I2PDConf())
	if err != nil {
		return err
	}
	config.Apply(f, cfg)
	if err := f.Save(s.Dirs.I2PDConf()); err != nil {
		return err
	}
	s.invalidateConfigCache()
	if err := s.hardenBinds(); err != nil {
		return err
	}
	if restart && s.Proc.Running() {
		return s.Proc.Restart()
	}
	return nil
}

func (s *Server) controlClient(cfg config.RouterConfig) *i2pcontrol.Client {
	password := s.controlPassword()
	port := cfg.I2PControl.Port
	s.controlMu.Lock()
	defer s.controlMu.Unlock()
	if s.control != nil && s.controlPort == port && s.controlPass == password {
		return s.control
	}
	s.control = i2pcontrol.New("127.0.0.1", port, password)
	s.controlPort = port
	s.controlPass = password
	return s.control
}

func (s *Server) restartIfRunning() {
	if s.Proc != nil && s.Proc.Running() {
		_ = s.Proc.Restart()
	}
}

// reloadTunnels asks i2pd to reread tunnels.conf. A full restart is the
// fallback when the process is not in its SIGHUP loop.
func (s *Server) reloadTunnels() bool {
	if s.Proc == nil || !s.Proc.Running() {
		return false
	}
	if err := s.Proc.Reload(); err != nil {
		_ = s.Proc.Restart()
	}
	return true
}

// withTunnelAddresses fills B32 from a destination that is already a .b32.i2p
// host, or from the tunnel's local .dat keys file when that file exists.
func (s *Server) withTunnelAddresses(list []tunnels.Tunnel) []tunnels.Tunnel {
	out := make([]tunnels.Tunnel, len(list))
	copy(out, list)
	for i := range out {
		dest := strings.TrimSpace(out[i].Destination)
		if strings.HasSuffix(strings.ToLower(dest), ".b32.i2p") {
			out[i].B32 = dest
		}
		keys := strings.TrimSpace(out[i].Keys)
		if keys == "" {
			continue
		}
		path := keys
		if name, err := destkeys.NormalizeName(keys); err == nil {
			path = filepath.Join(s.Dirs.I2PDData(), name)
		} else if !filepath.IsAbs(keys) {
			path = tunnels.ResolveKeysPath(s.Dirs.I2PDData(), keys)
		}
		info, err := destkeys.ParseFile(path)
		if err != nil || info.B32 == "" {
			continue
		}
		out[i].B32 = info.B32
		if out[i].SignatureType == "" {
			out[i].SignatureType = strconv.Itoa(info.Signature)
		}
	}
	return out
}

func tunnelApplyMessage(name string, enabled, reloaded bool) string {
	verb := "Disabled"
	if enabled {
		verb = "Enabled"
	}
	if reloaded {
		return fmt.Sprintf("%s %s and reloaded i2pd", verb, name)
	}
	return fmt.Sprintf("%s %s. i2pd is not running, so this applies on the next start", verb, name)
}

func (s *Server) paths() map[string]string {
	return map[string]string{
		"config":  s.Dirs.Config,
		"data":    s.Dirs.Data,
		"log":     s.Dirs.I2PDLog(),
		"i2pd":    s.Dirs.I2PDData(),
		"profile": s.Dirs.BrowserProfile(),
	}
}

func (s *Server) pushHistory(in, out float64) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.history = append(s.history, BandwidthSample{T: time.Now().Unix(), InboundBps: in, OutboundBps: out})
	if len(s.history) > 2400 {
		s.history = s.history[len(s.history)-2400:]
	}
}

func (s *Server) copyHistory() []BandwidthSample {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make([]BandwidthSample, len(s.history))
	copy(out, s.history)
	return out
}

func ListenLocal(addr string) (net.Listener, error) {
	if addr == "" {
		addr = "127.0.0.1:0"
	}
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return nil, err
	}
	if host != "127.0.0.1" && host != "localhost" {
		return nil, fmt.Errorf("API must bind to 127.0.0.1")
	}
	return net.Listen("tcp", addr)
}

func ListenAPI(addr string, allowPublic bool) (net.Listener, error) {
	if !allowPublic {
		return ListenLocal(addr)
	}
	if addr == "" {
		addr = "0.0.0.0:8080"
	}
	return net.Listen("tcp", addr)
}

func (s *Server) hardenBinds() error {
	if s.WebMode {
		return config.HardenContainerBinds(s.Dirs, s.ExposeProxies)
	}
	return config.HardenLocalBinds(s.Dirs)
}

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	_ = json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, code int, msg string) {
	writeJSON(w, code, map[string]string{"error": msg})
}

func splitCSV(s string) []string {
	if strings.TrimSpace(s) == "" {
		return []string{}
	}
	parts := strings.Split(s, ",")
	out := make([]string, 0, len(parts))
	for _, p := range parts {
		p = strings.TrimSpace(p)
		if p != "" {
			out = append(out, p)
		}
	}
	return out
}

func WriteReady(w io.Writer, addr, token string) {
	host, port, _ := net.SplitHostPort(addr)
	payload, _ := json.Marshal(map[string]any{
		"addr":  addr,
		"host":  host,
		"port":  atoi(port),
		"token": token,
		"pac":   "http://" + addr + "/proxy.pac",
	})
	fmt.Fprintf(w, "I2PD_DESKTOP_READY %s\n", payload)
}

func atoi(s string) int {
	n, _ := strconv.Atoi(s)
	return n
}

func CertsDir(dirs xdg.Dirs) string {
	return filepath.Join(dirs.I2PDData(), "certificates")
}
