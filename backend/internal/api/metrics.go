package api

import (
	"net/http"
	"strconv"

	"i2pd-desktop/backend/internal/config"
	"i2pd-desktop/backend/internal/i2pcontrol"
	"i2pd-desktop/backend/internal/metrics"
)

func (s *Server) collector() *metrics.Collector {
	s.metricsOnce.Do(func() {
		if s.Metrics == nil {
			s.Metrics = metrics.New(s.Dirs)
		}
	})
	return s.Metrics
}

func (s *Server) metricsInput(cfg config.RouterConfig, stats i2pcontrol.RouterStats, controlOK bool) metrics.Input {
	pid := 0
	if s.Proc != nil {
		pid = s.Proc.Snapshot().PID
	}
	return metrics.Input{
		ReceivedBytes:     stats.ReceivedBytes,
		SentBytes:         stats.SentBytes,
		TransitBytes:      stats.TransitBytes,
		InboundBps:        stats.InboundBps,
		OutboundBps:       stats.OutboundBps,
		TransitBps:        stats.TransitBps15s,
		ControlOK:         controlOK && s.Proc != nil && s.Proc.Running(),
		RouterPID:         pid,
		ConsolePort:       cfg.WebConsole.Port,
		ConsoleOn:         cfg.WebConsole.Enabled,
		I2PDData:          s.Dirs.I2PDData(),
		UptimeMs:          stats.UptimeMs,
		KnownPeers:        stats.KnownPeers,
		Floodfills:        stats.Floodfills,
		InboundTunnels:    stats.InboundTunnels,
		OutboundTunnels:   stats.OutboundTunnels,
		TransitTunnels:    stats.Participating,
		TunnelSuccessRate: stats.TunnelSuccessRate,
		NetStatus:         stats.NetStatus,
		NetStatusText:     stats.NetStatusText,
	}
}

func (s *Server) refreshMetrics(cfg config.RouterConfig, stats i2pcontrol.RouterStats, controlOK bool) metrics.Snapshot {
	return s.collector().Refresh(s.metricsInput(cfg, stats, controlOK))
}

func (s *Server) noteMetrics(cfg config.RouterConfig, stats i2pcontrol.RouterStats, controlOK bool) {
	s.collector().NoteLive(s.metricsInput(cfg, stats, controlOK))
}

func (s *Server) handleMetrics(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	if snap, ok := s.collector().CachedSnapshot(); ok {
		writeJSON(w, http.StatusOK, snap)
		return
	}
	cfg := s.loadConfig()
	stats, controlOK, _, _ := s.readRouter(cfg)
	writeJSON(w, http.StatusOK, s.refreshMetrics(cfg, stats, controlOK))
}

func (s *Server) handleMetricsPeers(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	if _, ok := s.collector().CachedSnapshot(); !ok {
		cfg := s.loadConfig()
		stats, controlOK, _, _ := s.readRouter(cfg)
		s.refreshMetrics(cfg, stats, controlOK)
	}
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	writeJSON(w, http.StatusOK, s.collector().PeerQuality(s.Dirs.I2PDData(), limit))
}

func (s *Server) handleMetricsPeersClearStale(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "POST required")
		return
	}
	result, err := s.collector().ClearStaleProfiles(s.Dirs.I2PDData())
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	cfg := s.loadConfig()
	stats, controlOK, _, _ := s.readRouter(cfg)
	s.refreshMetrics(cfg, stats, controlOK)
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"removed": result.Removed,
		"kept":    result.Kept,
	})
}
