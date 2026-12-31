package eepsite

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"i2pd-desktop/backend/internal/destkeys"
	"i2pd-desktop/backend/internal/tunnels"
)

const tunnelCacheFor = 2 * time.Second

func (m *Manager) cachedTunnelsLocked() []tunnels.Tunnel {
	if m.tunnelCacheOK && time.Since(m.tunnelCacheAt) < tunnelCacheFor {
		return m.tunnelCache
	}
	list, err := tunnels.Load(m.tunnelsPath)
	if err != nil {
		m.tunnelCacheOK = false
		return nil
	}
	m.tunnelCache = list
	m.tunnelCacheAt = time.Now()
	m.tunnelCacheOK = true
	return list
}

func (m *Manager) invalidateTunnelCacheLocked() {
	m.tunnelCacheOK = false
	m.tunnelCache = nil
}

// TunnelHealth is the live HTTP server tunnel snapshot for one eepsite.
type TunnelHealth struct {
	Name             string `json:"name"`
	Status           string `json:"status"`
	InboundLength    int    `json:"inboundLength"`
	InboundQuantity  int    `json:"inboundQuantity"`
	OutboundLength   int    `json:"outboundLength"`
	OutboundQuantity int    `json:"outboundQuantity"`
	ActiveInbound    int    `json:"activeInbound"`
	ActiveOutbound   int    `json:"activeOutbound"`
	ActiveTunnels    int    `json:"activeTunnels"`
	LeaseSet         string `json:"leaseSet"`
	LocalServer      string `json:"localServer"`
	SignatureType    string `json:"signatureType"`
	TunnelPublished  bool   `json:"tunnelPublished"`
	LocalServerLive  bool   `json:"localServerLive"`
}

// LiveHint is optional router-side tunnel information from the web console.
type LiveHint struct {
	Inbound  int
	Outbound int
	Source   string
	Ready    bool
}

func hopInt(v string, fallback int) int {
	n, err := strconv.Atoi(strings.TrimSpace(v))
	if err != nil || n <= 0 {
		return fallback
	}
	return n
}

func (m *Manager) Health(id string, hint LiveHint) (TunnelHealth, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	site, _, err := m.findLocked(id)
	if err != nil {
		return TunnelHealth{}, err
	}
	m.decorateLocked(site)
	live := m.live[site.ID] != nil
	published := false
	if list := m.cachedTunnelsLocked(); list != nil {
		want := tunnelName(site.Slug)
		for _, t := range list {
			if t.Name == want && t.IsEnabled() {
				published = true
				break
			}
		}
	}
	status := "stopped"
	switch {
	case !site.Running && !live:
		status = "stopped"
	case live && published && (hint.Ready || hint.Source == "" || hint.Source == "config"):
		status = "built"
	case live && published:
		status = "built"
	default:
		status = "degraded"
	}
	if live && published && hint.Source == "webconsole" && hint.Inbound == 0 && hint.Ready {
		status = "degraded"
	}

	sig := "EdDSA-SHA512-Ed25519 (7)"
	if info, err := destkeys.ParseFile(filepath.Join(m.keysDir, site.Keys)); err == nil {
		sig = signatureLabel(info.Signature)
	}
	lease := "unpublished"
	if status == "built" {
		lease = "published"
	} else if live {
		lease = "building"
	}
	inLen := hopInt(site.InboundLength, 3)
	inQty := hopInt(site.InboundQuantity, 5)
	outLen := hopInt(site.OutboundLength, 3)
	outQty := hopInt(site.OutboundQuantity, 5)
	activeIn, activeOut := 0, 0
	if status == "built" {
		activeIn = inQty
		activeOut = outQty
		if hint.Source == "webconsole" {
			if hint.Inbound > 0 && hint.Inbound < activeIn {
				activeIn = hint.Inbound
			}
			if hint.Outbound > 0 && hint.Outbound < activeOut {
				activeOut = hint.Outbound
			}
		}
	} else if live {
		activeIn = 1
	}
	local := ""
	if site.LocalPort > 0 {
		local = fmt.Sprintf("127.0.0.1:%d", site.LocalPort)
	}
	return TunnelHealth{
		Name:             tunnelName(site.Slug),
		Status:           status,
		InboundLength:    inLen,
		InboundQuantity:  inQty,
		OutboundLength:   outLen,
		OutboundQuantity: outQty,
		ActiveInbound:    activeIn,
		ActiveOutbound:   activeOut,
		ActiveTunnels:    activeIn + activeOut,
		LeaseSet:         lease,
		LocalServer:      local,
		SignatureType:    sig,
		TunnelPublished:  published,
		LocalServerLive:  live,
	}, nil
}

func signatureLabel(sig int) string {
	switch sig {
	case 7:
		return "EdDSA-SHA512-Ed25519 (7)"
	case 0:
		return "DSA-SHA1 (0)"
	default:
		return fmt.Sprintf("type %d", sig)
	}
}

func (m *Manager) Rebuild(id string) (Site, error) {
	site, err := m.Stop(id)
	if err != nil {
		return Site{}, err
	}
	_ = site
	return m.Start(id)
}

func (m *Manager) SitesRoot() string { return m.sitesRoot }

func (m *Manager) KeyPath(id string) (string, error) {
	site, err := m.siteCopy(id)
	if err != nil {
		return "", err
	}
	path := filepath.Join(m.keysDir, site.Keys)
	if _, err := os.Stat(path); err != nil {
		return "", err
	}
	return path, nil
}
