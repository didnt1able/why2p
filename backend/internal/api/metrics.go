package api

import (
	"net/http"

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

func (s *Server) refreshMetrics(cfg config.RouterConfig, stats i2pcontrol.RouterStats, controlOK bool) metrics.Snapshot {
	pid := 0
	if s.Proc != nil {
		pid = s.Proc.Snapshot().PID
	}
	return s.collector().Refresh(metrics.Input{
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
	})
}

func (s *Server) handleMetrics(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "GET required")
		return
	}
	cfg := s.loadConfig()
	stats, controlOK, _, _ := s.readRouter(cfg)
	writeJSON(w, http.StatusOK, s.refreshMetrics(cfg, stats, controlOK))
}
