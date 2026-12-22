package api

import (
	"encoding/json"
	"net"
	"net/http"
	"strconv"
	"strings"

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
	out := map[string]any{
		"enabled":      st.NatPMP,
		"gateway":      st.NatPMPGateway,
		"host":         cfg.Host,
		"port":         cfg.Port,
		"nat":          cfg.NAT,
		"internalPort": routerPort(cfg.Port),
		"localIp":      cfg.Address4,
	}
	if s.PortMap != nil {
		live := s.PortMap.Status()
		out["running"] = live.Running
		out["externalIp"] = live.ExternalIP
		out["tcpPort"] = live.TCPPort
		out["udpPort"] = live.UDPPort
		out["lastSync"] = live.LastSync
		out["error"] = live.Error
		if live.Gateway != "" {
			out["gatewayUsed"] = live.Gateway
		}
		if live.LocalIP != "" {
			out["localIp"] = live.LocalIP
		}
	}
	return out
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
	cfg := s.loadConfig()
	local := cfg.Address4
	if local == "" {
		local = interfaceIPv4(cfg.IfName)
	}
	gw := st.NatPMPGateway
	if gw == "" {
		detected, err := natpmp.DetectGateway(cfg.IfName, local)
		if err == nil {
			gw = detected
		}
	}
	s.PortMap.Configure(true, gw, local, uint16(routerPort(cfg.Port)))
}

func routerPort(raw string) int {
	n, err := strconv.Atoi(raw)
	if err != nil || n < 0 || n > 65535 {
		return 0
	}
	return n
}

func interfaceIPv4(ifname string) string {
	if ifname == "" {
		return ""
	}
	iface, err := net.InterfaceByName(ifname)
	if err != nil {
		return ""
	}
	addrs, err := iface.Addrs()
	if err != nil {
		return ""
	}
	for _, addr := range addrs {
		ipnet, ok := addr.(*net.IPNet)
		if !ok {
			continue
		}
		if v4 := ipnet.IP.To4(); v4 != nil {
			return v4.String()
		}
	}
	return ""
}
