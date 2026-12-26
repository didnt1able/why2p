package api

import (
	"fmt"
	"io"
	"net/http"
	"time"

	"i2pd-desktop/backend/internal/config"
	"i2pd-desktop/backend/internal/i2pcontrol"
	"i2pd-desktop/backend/internal/reachability"
	"i2pd-desktop/backend/internal/tunnels"
	"i2pd-desktop/backend/internal/webtunnels"
)

const routerReadCacheFor = 750 * time.Millisecond

func (s *Server) readRouter(cfg config.RouterConfig) (i2pcontrol.RouterStats, bool, reachability.Outcome, webtunnels.Snapshot) {
	running := s.Proc != nil && s.Proc.Running()
	s.routerMu.Lock()
	defer s.routerMu.Unlock()
	if time.Since(s.routerCache.at) < routerReadCacheFor &&
		s.routerCache.running == running &&
		s.routerCache.consolePort == cfg.WebConsole.Port &&
		s.routerCache.controlPort == cfg.I2PControl.Port {
		return s.routerCache.stats, s.routerCache.controlOK, s.routerCache.outcome, s.routerCache.live
	}
	stats, controlOK, out, live := s.readRouterUncached(cfg, running)
	s.routerCache = routerRead{
		at:          time.Now(),
		stats:       stats,
		controlOK:   controlOK,
		outcome:     out,
		live:        live,
		running:     running,
		consolePort: cfg.WebConsole.Port,
		controlPort: cfg.I2PControl.Port,
	}
	return stats, controlOK, out, live
}

func (s *Server) readRouterUncached(cfg config.RouterConfig, running bool) (i2pcontrol.RouterStats, bool, reachability.Outcome, webtunnels.Snapshot) {
	var stats i2pcontrol.RouterStats
	controlOK := false
	if running {
		got, err := s.controlClient(cfg).RouterInfo()
		if err == nil {
			stats = got
			controlOK = true
		}
	}
	consoleText := ""
	base := consoleBase(cfg)
	var home string
	if running && base != "" {
		home = fetchText(base)
		if home != "" {
			st := reachability.ParseConsole(home)
			if st.HasV4 {
				consoleText = st.V4
				if st.Testing {
					consoleText += " (Testing)"
				}
				if st.Error != "" {
					consoleText += " - " + st.Error
				}
			}
		}
	}
	in := reachability.Input{
		Running:         running,
		ControlOK:       controlOK,
		Code:            stats.NetStatus,
		Console:         consoleText,
		UptimeMs:        stats.UptimeMs,
		Port:            cfg.Port,
		IfName:          cfg.IfName,
		UPnP:            cfg.UPNP,
		OutboundTunnels: stats.OutboundTunnels,
		InboundTunnels:  stats.InboundTunnels,
	}
	prelim := reachability.Explain(in)
	in.InState = s.touchReach(prelim.Label)
	out := reachability.Explain(in)
	if controlOK {
		stats.NetStatusText = out.Label
	}
	return stats, controlOK, out, s.liveTunnels(cfg, running, base)
}

func (s *Server) touchReach(label string) time.Duration {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now()
	if s.reachLabel != label || s.reachSince.IsZero() {
		s.reachLabel = label
		s.reachSince = now
		return 0
	}
	return now.Sub(s.reachSince)
}

const liveTunnelsCacheFor = 2 * time.Second

func (s *Server) liveTunnels(cfg config.RouterConfig, running bool, base string) webtunnels.Snapshot {
	s.liveMu.Lock()
	if time.Since(s.liveCache.at) < liveTunnelsCacheFor && s.liveCache.base == base && s.liveCache.running == running {
		snap := s.liveCache.snap
		s.liveMu.Unlock()
		return snap
	}
	s.liveMu.Unlock()

	snap := s.liveTunnelsUncached(running, base)
	s.liveMu.Lock()
	s.liveCache = liveTunnelRead{at: time.Now(), base: base, running: running, snap: snap}
	s.liveMu.Unlock()
	return snap
}

func (s *Server) liveTunnelsUncached(running bool, base string) webtunnels.Snapshot {
	if running && base != "" {
		page, transit, err := webtunnels.FetchPages(base)
		if err == nil {
			list := webtunnels.ParseTunnels(page)
			list = append(list, webtunnels.ParseTransit(transit)...)
			note := ""
			if len(list) == 0 {
				note = "No tunnels are built yet."
			}
			return webtunnels.Summarize(list, "webconsole", note)
		}
	}
	list, _ := tunnels.Load(s.Dirs.TunnelsConf())
	return webtunnels.Fallback(list)
}

func consoleBase(cfg config.RouterConfig) string {
	if !cfg.WebConsole.Enabled {
		return ""
	}
	host := cfg.WebConsole.Address
	if host == "" {
		host = "127.0.0.1"
	}
	port := cfg.WebConsole.Port
	if port == 0 {
		port = 7070
	}
	return fmt.Sprintf("http://%s:%d/", host, port)
}

var consoleHTTP = &http.Client{Timeout: 1200 * time.Millisecond}

func fetchText(url string) string {
	resp, err := consoleHTTP.Get(url)
	if err != nil {
		return ""
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return ""
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return ""
	}
	return string(body)
}

func (s *Server) handleLiveTunnels(w http.ResponseWriter, r *http.Request) {
	cfg := s.loadConfig()
	writeJSON(w, http.StatusOK, s.liveTunnels(cfg, s.Proc != nil && s.Proc.Running(), consoleBase(cfg)))
}
