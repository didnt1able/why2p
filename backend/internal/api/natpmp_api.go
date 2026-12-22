package api

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"time"

	"i2pd-desktop/backend/internal/desktop"
	"i2pd-desktop/backend/internal/natpmp"
)

func (s *Server) handleNatPMP(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, http.StatusOK, s.natpmpStatus())
	case http.MethodPost:
		if s.PortMap == nil {
			writeErr(w, http.StatusServiceUnavailable, "NAT-PMP is unavailable")
			return
		}
		var body struct {
			Gateway *string `json:"gateway"`
		}
		if r.Body != nil {
			_ = json.NewDecoder(r.Body).Decode(&body)
		}
		if body.Gateway != nil {
			st := desktop.LoadSettings(s.Dirs.AppSettings())
			st.NatPMPGateway = strings.TrimSpace(*body.Gateway)
			if err := desktop.SaveSettings(s.Dirs.AppSettings(), st); err != nil {
				writeErr(w, http.StatusInternalServerError, err.Error())
				return
			}
		}
		s.syncPortMap()
		status := s.natpmpStatus()
		if !status["enabled"].(bool) {
			writeErr(w, http.StatusBadRequest, "NAT-PMP is off")
			return
		}
		gw, _ := status["gateway"].(string)
		if gw == "" {
			gw, _ = status["gatewayUsed"].(string)
		}
		local, _ := status["localIp"].(string)
		internal, _ := status["internalPort"].(int)
		next, err := s.PortMap.SyncOnce(r.Context(), gw, local, uint16(internal))
		if err != nil {
			writeJSON(w, http.StatusOK, s.natpmpStatus())
			return
		}
		_ = next
		writeJSON(w, http.StatusOK, s.natpmpStatus())
	default:
		writeErr(w, http.StatusMethodNotAllowed, "GET or POST required")
	}
}

// SyncPortMap starts or stops the renewal loop from the saved desktop settings.
func (s *Server) SyncPortMap() { s.syncPortMap() }

func (s *Server) natpmpStatus() map[string]any {
	st := desktop.LoadSettings(s.Dirs.AppSettings())
	cfg := s.loadConfig()
	gw, local, internal := s.PortMapTarget()
	out := map[string]any{
		"enabled":      st.NatPMP,
		"gateway":      st.NatPMPGateway,
		"gatewayUsed":  gw,
		"host":         cfg.Host,
		"port":         cfg.Port,
		"nat":          cfg.NAT,
		"internalPort": int(internal),
		"localIp":      local,
		"lastSync":     "",
		"error":        "",
	}
	if s.PortMap != nil {
		live := s.PortMap.Status()
		out["running"] = live.Running
		out["externalIp"] = live.ExternalIP
		out["tcpPort"] = live.TCPPort
		out["udpPort"] = live.UDPPort
		out["error"] = live.Error
		if !live.LastSync.IsZero() {
			out["lastSync"] = live.LastSync.UTC().Format(time.RFC3339)
		}
		if live.Gateway != "" {
			out["gatewayUsed"] = live.Gateway
		}
		if live.LocalIP != "" {
			out["localIp"] = live.LocalIP
		}
	}
	return out
}

// PortMapTarget resolves the NAT-PMP gateway, the VPN bind address, and the router port.
func (s *Server) PortMapTarget() (string, string, uint16) {
	st := desktop.LoadSettings(s.Dirs.AppSettings())
	cfg := s.loadConfig()
	local := natpmp.BindIPv4(cfg.IfName4, cfg.IfName, cfg.Address4)
	gw := strings.TrimSpace(st.NatPMPGateway)
	if gw == "" {
		detected, err := natpmp.DetectGateway(natpmp.MapInterface(cfg.IfName4, cfg.IfName), local)
		if err == nil {
			gw = detected
		}
	}
	return gw, local, uint16(routerPort(cfg.Port))
}

func (s *Server) syncPortMap() {
	if s.PortMap == nil {
		return
	}
	st := desktop.LoadSettings(s.Dirs.AppSettings())
	if !st.NatPMP {
		s.PortMap.Configure(false, "", "", 0)
		return
	}
	gw, local, internal := s.PortMapTarget()
	s.PortMap.Configure(true, gw, local, internal)
}

func routerPort(raw string) int {
	n, err := strconv.Atoi(raw)
	if err != nil || n < 0 || n > 65535 {
		return 0
	}
	return n
}
