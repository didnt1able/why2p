package eepsite

import (
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"

	"i2pd-desktop/backend/internal/destkeys"
	"i2pd-desktop/backend/internal/tunnels"
)

const starterHTML = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>My I2P Site</title>
  <style>
    body { font-family: Georgia, serif; max-width: 42rem; margin: 3rem auto; padding: 0 1.25rem; line-height: 1.5; color: #1b2421; }
    h1 { font-weight: 600; }
  </style>
</head>
<body>
  <h1>Welcome to your eepsite</h1>
  <p>Edit this page from I2P Desktop → Eepsites → Edit Site.</p>
</body>
</html>
`

var slugRE = regexp.MustCompile(`^[a-z0-9][a-z0-9-]{0,47}$`)

// Site is a persisted eepsite definition.
type Site struct {
	ID               string  `json:"id"`
	Name             string  `json:"name"`
	Slug             string  `json:"slug"`
	Mode             string  `json:"mode"`
	Root             string  `json:"root"`
	ProxyHost        string  `json:"proxyHost,omitempty"`
	ProxyPort        int     `json:"proxyPort,omitempty"`
	RewriteOrigin    *bool   `json:"rewriteOrigin,omitempty"`
	LocalPort        int     `json:"localPort"`
	Keys             string  `json:"keys"`
	DirectoryListing bool    `json:"directoryListing"`
	Custom404        string  `json:"custom404,omitempty"`
	ReadOnly         bool    `json:"readOnly"`
	RateLimit        int     `json:"rateLimit"`
	SecurityHeaders  bool    `json:"securityHeaders"`
	VanityHost       string  `json:"vanityHost,omitempty"`
	Running          bool    `json:"running"`
	InboundLength    string  `json:"inboundLength,omitempty"`
	OutboundLength   string  `json:"outboundLength,omitempty"`
	InboundQuantity  string  `json:"inboundQuantity,omitempty"`
	OutboundQuantity string  `json:"outboundQuantity,omitempty"`
	B32              string  `json:"b32,omitempty"`
	Destination      string  `json:"destination,omitempty"`
	LocalURL         string  `json:"localUrl,omitempty"`
	Tunnel           string  `json:"tunnel,omitempty"`
	RequestsPerMin   float64 `json:"requestsPerMin,omitempty"`
	Sparkline        []int   `json:"sparkline,omitempty"`
	Health           string  `json:"health,omitempty"`
}

type persisted struct {
	Sites []Site `json:"sites"`
}

type live struct {
	server *http.Server
	ln     net.Listener
}

// Manager owns eepsite HTTP servers and tunnel wiring.
type Manager struct {
	configPath  string
	sitesRoot   string
	keysDir     string
	tunnelsPath string
	restart     func() error

	mu     sync.Mutex
	sites  []Site
	live   map[string]*live
	limits map[string]*rateWindow

	tunnelCache   []tunnels.Tunnel
	tunnelCacheAt time.Time
	tunnelCacheOK bool
}

func New(configPath, sitesRoot, keysDir, tunnelsPath string, restart func() error) *Manager {
	return &Manager{
		configPath:  configPath,
		sitesRoot:   sitesRoot,
		keysDir:     keysDir,
		tunnelsPath: tunnelsPath,
		restart:     restart,
		live:        map[string]*live{},
		limits:      map[string]*rateWindow{},
	}
}

func (m *Manager) SetRestart(fn func() error) {
	m.mu.Lock()
	m.restart = fn
	m.mu.Unlock()
}

func (m *Manager) applyRouterLocked() error {
	if m.restart == nil {
		return nil
	}
	return m.restart()
}

func (m *Manager) Load() error {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.loadLocked()
}

func (m *Manager) loadLocked() error {
	raw, err := os.ReadFile(m.configPath)
	if err != nil {
		if os.IsNotExist(err) {
			m.sites = []Site{}
			return nil
		}
		return err
	}
	var p persisted
	if err := json.Unmarshal(raw, &p); err != nil {
		return err
	}
	m.sites = p.Sites
	if m.sites == nil {
		m.sites = []Site{}
	}
	return nil
}

func (m *Manager) saveLocked() error {
	if err := os.MkdirAll(filepath.Dir(m.configPath), 0o700); err != nil {
		return err
	}
	raw, err := json.MarshalIndent(persisted{Sites: m.sites}, "", "  ")
	if err != nil {
		return err
	}
	tmp := m.configPath + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, m.configPath)
}

// Restore starts sites that were running when the app last exited.
func (m *Manager) Restore() error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := m.loadLocked(); err != nil {
		return err
	}
	changed := false
	for i := range m.sites {
		before := m.sites[i].LocalPort
		m.decorateLocked(&m.sites[i])
		if m.sites[i].Running {
			if err := m.startLocked(&m.sites[i]); err != nil {
				m.sites[i].Running = false
				changed = true
			}
		}
		if m.sites[i].LocalPort != before {
			changed = true
		}
	}
	if changed {
		_ = m.saveLocked()
	}
	if err := m.syncTunnelsLocked(); err != nil {
		return err
	}
	return nil
}

func (m *Manager) List() []Site {
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make([]Site, len(m.sites))
	for i := range m.sites {
		m.decorateLocked(&m.sites[i])
		out[i] = m.sites[i]
		out[i].Running = m.live[m.sites[i].ID] != nil
		st := snapshotStats(out[i].ID)
		out[i].RequestsPerMin = st.RequestsPerMin
		out[i].Sparkline = st.Sparkline
		switch {
		case !out[i].Running:
			out[i].Health = "stopped"
		case m.live[out[i].ID] != nil:
			out[i].Health = "built"
		default:
			out[i].Health = "degraded"
		}
	}
	return out
}

func (m *Manager) decorateLocked(s *Site) {
	s.Tunnel = tunnelName(s.Slug)
	if s.LocalPort > 0 {
		s.LocalURL = fmt.Sprintf("http://127.0.0.1:%d/", s.LocalPort)
	}
	if info, err := destkeys.ParseFile(filepath.Join(m.keysDir, s.Keys)); err == nil {
		s.B32 = info.B32
		s.Destination = info.Destination
	}
	if s.Mode == "proxy" && s.RewriteOrigin == nil {
		s.RewriteOrigin = boolPtr(true)
	}
}

// CreateRequest is the payload for creating an eepsite.
type CreateRequest struct {
	Name             string `json:"name"`
	Mode             string `json:"mode"`
	Root             string `json:"root"`
	ProxyPort        int    `json:"proxyPort"`
	Keys             string `json:"keys"`
	GenerateKey      bool   `json:"generateKey"`
	DirectoryListing bool   `json:"directoryListing"`
	InboundLength    string `json:"inboundLength"`
	OutboundLength   string `json:"outboundLength"`
	InboundQuantity  string `json:"inboundQuantity"`
	OutboundQuantity string `json:"outboundQuantity"`
	Start            bool   `json:"start"`
	Template         string `json:"template"`
	RewriteOrigin    *bool  `json:"rewriteOrigin"`
	Custom404        string `json:"custom404"`
	ReadOnly         bool   `json:"readOnly"`
	RateLimit        int    `json:"rateLimit"`
	SecurityHeaders  *bool  `json:"securityHeaders"`
	VanityHost       string `json:"vanityHost"`
}

// UpdateRequest changes mutable eepsite settings.
type UpdateRequest struct {
	ID               string  `json:"id"`
	RewriteOrigin    *bool   `json:"rewriteOrigin"`
	DirectoryListing *bool   `json:"directoryListing"`
	Custom404        *string `json:"custom404"`
	ReadOnly         *bool   `json:"readOnly"`
	RateLimit        *int    `json:"rateLimit"`
	SecurityHeaders  *bool   `json:"securityHeaders"`
	VanityHost       *string `json:"vanityHost"`
	InboundLength    *string `json:"inboundLength"`
	OutboundLength   *string `json:"outboundLength"`
	InboundQuantity  *string `json:"inboundQuantity"`
	OutboundQuantity *string `json:"outboundQuantity"`
}

func (m *Manager) Create(req CreateRequest) (Site, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := m.loadLocked(); err != nil {
		return Site{}, err
	}
	name := strings.TrimSpace(req.Name)
	if name == "" {
		return Site{}, fmt.Errorf("site name is required")
	}
	slug := slugify(name)
	if !slugRE.MatchString(slug) {
		return Site{}, fmt.Errorf("site name must contain letters or numbers")
	}
	for _, s := range m.sites {
		if s.Slug == slug {
			return Site{}, fmt.Errorf("an eepsite named %s already exists", slug)
		}
	}
	mode := req.Mode
	if mode == "" {
		mode = "static"
	}
	if mode != "static" && mode != "proxy" {
		return Site{}, fmt.Errorf("mode must be static or proxy")
	}

	keys := req.Keys
	if req.GenerateKey || keys == "" {
		norm, err := destkeys.NormalizeName(slug)
		if err != nil {
			return Site{}, err
		}
		keys = norm
		if _, err := os.Stat(filepath.Join(m.keysDir, keys)); err == nil {
			keys = slug + "-site.dat"
		}
		if _, err := destkeys.Generate(filepath.Join(m.keysDir, keys)); err != nil {
			return Site{}, err
		}
	} else {
		norm, err := destkeys.NormalizeName(keys)
		if err != nil {
			return Site{}, err
		}
		keys = norm
		if _, err := destkeys.ParseFile(filepath.Join(m.keysDir, keys)); err != nil {
			return Site{}, fmt.Errorf("key file %s: %w", keys, err)
		}
	}

	root := strings.TrimSpace(req.Root)
	if mode == "static" {
		if root == "" {
			root = filepath.Join(m.sitesRoot, slug)
		}
		if err := os.MkdirAll(root, 0o700); err != nil {
			return Site{}, err
		}
		tmpl := req.Template
		if tmpl == "" {
			tmpl = "minimal"
		}
		if err := ApplyTemplate(root, tmpl); err != nil {
			return Site{}, err
		}
	} else {
		if req.ProxyPort <= 0 || req.ProxyPort > 65535 {
			return Site{}, fmt.Errorf("proxy port is required")
		}
	}

	port, err := freePort()
	if err != nil {
		return Site{}, err
	}
	site := Site{
		ID:               slug,
		Name:             name,
		Slug:             slug,
		Mode:             mode,
		Root:             root,
		ProxyHost:        "127.0.0.1",
		ProxyPort:        req.ProxyPort,
		LocalPort:        port,
		Keys:             keys,
		DirectoryListing: req.DirectoryListing,
		Custom404:        strings.TrimSpace(req.Custom404),
		ReadOnly:         req.ReadOnly,
		RateLimit:        req.RateLimit,
		SecurityHeaders:  true,
		VanityHost:       normalizeI2PHost(req.VanityHost),
		InboundLength:    defaultHop(req.InboundLength, "3"),
		OutboundLength:   defaultHop(req.OutboundLength, "3"),
		InboundQuantity:  defaultHop(req.InboundQuantity, "5"),
		OutboundQuantity: defaultHop(req.OutboundQuantity, "5"),
		Running:          req.Start,
	}
	if req.SecurityHeaders != nil {
		site.SecurityHeaders = *req.SecurityHeaders
	}
	if mode == "proxy" {
		if req.RewriteOrigin == nil {
			site.RewriteOrigin = boolPtr(true)
		} else {
			site.RewriteOrigin = req.RewriteOrigin
		}
	}
	if req.Start {
		if m.keyInUseByOtherLocked(keys, "") {
			return Site{}, fmt.Errorf("key file %s is already used by another running eepsite", keys)
		}
		if err := m.startLocked(&site); err != nil {
			return Site{}, err
		}
		site.Running = true
	}
	m.sites = append(m.sites, site)
	if err := m.saveLocked(); err != nil {
		return Site{}, err
	}
	if err := m.syncTunnelsLocked(); err != nil {
		return Site{}, err
	}
	m.decorateLocked(&site)
	site.Running = m.live[site.ID] != nil
	if err := m.applyRouterLocked(); err != nil {
		return site, err
	}
	return site, nil
}

func (m *Manager) Start(id string) (Site, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	site, idx, err := m.findLocked(id)
	if err != nil {
		return Site{}, err
	}
	if m.live[site.ID] == nil && m.keyInUseByOtherLocked(site.Keys, site.ID) {
		return Site{}, fmt.Errorf("key file %s is already used by another running eepsite", site.Keys)
	}
	if err := m.startLocked(site); err != nil {
		return Site{}, err
	}
	site.Running = true
	m.sites[idx] = *site
	if err := m.saveLocked(); err != nil {
		return Site{}, err
	}
	if err := m.syncTunnelsLocked(); err != nil {
		return Site{}, err
	}
	m.decorateLocked(site)
	site.Running = m.live[site.ID] != nil
	if err := m.applyRouterLocked(); err != nil {
		return *site, err
	}
	return *site, nil
}

func (m *Manager) Update(req UpdateRequest) (Site, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	site, idx, err := m.findLocked(req.ID)
	if err != nil {
		return Site{}, err
	}
	restart := false
	hopsChanged := false
	if req.RewriteOrigin != nil {
		if site.Mode != "proxy" {
			return Site{}, fmt.Errorf("rewriteOrigin is only available for proxy eepsites")
		}
		site.RewriteOrigin = req.RewriteOrigin
		restart = true
	}
	if req.DirectoryListing != nil {
		site.DirectoryListing = *req.DirectoryListing
		restart = true
	}
	if req.Custom404 != nil {
		site.Custom404 = strings.TrimSpace(*req.Custom404)
		restart = true
	}
	if req.ReadOnly != nil {
		site.ReadOnly = *req.ReadOnly
		restart = true
	}
	if req.RateLimit != nil {
		if *req.RateLimit < 0 {
			return Site{}, fmt.Errorf("rate limit must be zero or positive")
		}
		site.RateLimit = *req.RateLimit
		restart = true
	}
	if req.SecurityHeaders != nil {
		site.SecurityHeaders = *req.SecurityHeaders
		restart = true
	}
	if req.VanityHost != nil {
		site.VanityHost = normalizeI2PHost(*req.VanityHost)
	}
	if req.InboundLength != nil {
		site.InboundLength = defaultHop(*req.InboundLength, "3")
		hopsChanged = true
	}
	if req.OutboundLength != nil {
		site.OutboundLength = defaultHop(*req.OutboundLength, "3")
		hopsChanged = true
	}
	if req.InboundQuantity != nil {
		site.InboundQuantity = defaultHop(*req.InboundQuantity, "5")
		hopsChanged = true
	}
	if req.OutboundQuantity != nil {
		site.OutboundQuantity = defaultHop(*req.OutboundQuantity, "5")
		hopsChanged = true
	}
	wasLive := m.live[site.ID] != nil
	if restart && wasLive {
		m.stopLocked(site.ID)
		if err := m.startLocked(site); err != nil {
			return Site{}, err
		}
		site.Running = true
	}
	m.sites[idx] = *site
	if err := m.saveLocked(); err != nil {
		return Site{}, err
	}
	if err := m.syncTunnelsLocked(); err != nil {
		return Site{}, err
	}
	m.decorateLocked(site)
	site.Running = m.live[site.ID] != nil
	if hopsChanged {
		if err := m.applyRouterLocked(); err != nil {
			return *site, err
		}
	}
	return *site, nil
}

func (m *Manager) Stop(id string) (Site, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	site, idx, err := m.findLocked(id)
	if err != nil {
		return Site{}, err
	}
	// Drop the tunnel and ask i2pd to reread it before closing the local
	// server. Closing first leaves i2pd connecting to a port that already
	// refused connections, and a full router restart would also take every
	// other running eepsite offline.
	site.Running = false
	m.sites[idx] = *site
	if err := m.saveLocked(); err != nil {
		return Site{}, err
	}
	if err := m.syncTunnelsLocked(); err != nil {
		return Site{}, err
	}
	applyErr := m.applyRouterLocked()
	m.stopLocked(id)
	m.decorateLocked(site)
	site.Running = false
	if applyErr != nil {
		return *site, applyErr
	}
	return *site, nil
}

func (m *Manager) Delete(id string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	_, idx, err := m.findLocked(id)
	if err != nil {
		return err
	}
	m.sites[idx].Running = false
	if err := m.saveLocked(); err != nil {
		return err
	}
	if err := m.syncTunnelsLocked(); err != nil {
		return err
	}
	applyErr := m.applyRouterLocked()
	m.stopLocked(id)
	clearStats(id)
	delete(m.limits, id)
	m.sites = append(m.sites[:idx], m.sites[idx+1:]...)
	if err := m.saveLocked(); err != nil {
		return err
	}
	if applyErr != nil {
		return applyErr
	}
	return nil
}

func (m *Manager) StopAll() {
	m.mu.Lock()
	defer m.mu.Unlock()
	for id := range m.live {
		m.stopLocked(id)
	}
}

func (m *Manager) KeyInUse(name string) bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	for _, s := range m.sites {
		if s.Keys == name {
			return true
		}
	}
	return false
}

func (m *Manager) ListFiles(id string) ([]string, error) {
	site, err := m.siteCopy(id)
	if err != nil {
		return nil, err
	}
	if site.Mode != "static" {
		return nil, fmt.Errorf("file editing is only available for static sites")
	}
	var out []string
	err = filepath.Walk(site.Root, func(p string, info os.FileInfo, err error) error {
		if err != nil {
			return err
		}
		if info.IsDir() {
			return nil
		}
		rel, err := filepath.Rel(site.Root, p)
		if err != nil {
			return err
		}
		out = append(out, filepath.ToSlash(rel))
		return nil
	})
	return out, err
}

func (m *Manager) ReadFile(id, rel string) (string, error) {
	site, err := m.siteCopy(id)
	if err != nil {
		return "", err
	}
	path, err := safeJoin(site.Root, rel)
	if err != nil {
		return "", err
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	if len(raw) > 1<<20 {
		return "", fmt.Errorf("file is too large to edit")
	}
	return string(raw), nil
}

func (m *Manager) WriteFile(id, rel, content string) error {
	site, err := m.siteCopy(id)
	if err != nil {
		return err
	}
	if site.Mode != "static" {
		return fmt.Errorf("file editing is only available for static sites")
	}
	if len(content) > 1<<20 {
		return fmt.Errorf("file is too large to edit")
	}
	path, err := safeJoin(site.Root, rel)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	return os.WriteFile(path, []byte(content), 0o600)
}

func (m *Manager) siteCopy(id string) (Site, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	site, _, err := m.findLocked(id)
	if err != nil {
		return Site{}, err
	}
	return *site, nil
}

func (m *Manager) findLocked(id string) (*Site, int, error) {
	for i := range m.sites {
		if m.sites[i].ID == id || m.sites[i].Slug == id {
			s := m.sites[i]
			return &s, i, nil
		}
	}
	return nil, -1, fmt.Errorf("eepsite not found")
}

func (m *Manager) startLocked(site *Site) error {
	if m.live[site.ID] != nil {
		return nil
	}
	if site.LocalPort <= 0 {
		port, err := freePort()
		if err != nil {
			return err
		}
		site.LocalPort = port
	}
	ln, err := net.Listen("tcp", fmt.Sprintf("127.0.0.1:%d", site.LocalPort))
	if err != nil {
		port, err2 := freePort()
		if err2 != nil {
			return err
		}
		site.LocalPort = port
		ln, err = net.Listen("tcp", fmt.Sprintf("127.0.0.1:%d", site.LocalPort))
		if err != nil {
			return err
		}
	}
	handler, err := m.handlerFor(*site)
	if err != nil {
		_ = ln.Close()
		return err
	}
	srv := &http.Server{
		Handler:           handler,
		ReadHeaderTimeout: 10 * time.Second,
	}
	m.live[site.ID] = &live{server: srv, ln: ln}
	go func() { _ = srv.Serve(ln) }()
	return nil
}

func (m *Manager) stopLocked(id string) {
	cur := m.live[id]
	if cur == nil {
		return
	}
	_ = cur.server.Close()
	_ = cur.ln.Close()
	delete(m.live, id)
}

func (m *Manager) handlerFor(site Site) (http.Handler, error) {
	if site.RewriteOrigin != nil {
		v := *site.RewriteOrigin
		site.RewriteOrigin = &v
	}
	var inner http.Handler
	if site.Mode == "proxy" {
		proxy, err := newProxyHandler(&site)
		if err != nil {
			return nil, err
		}
		inner = proxy
	} else {
		inner = staticHandler(site)
	}
	return m.wrapSiteHandler(site, inner), nil
}

type stripServer struct{ http.ResponseWriter }

func (w *stripServer) WriteHeader(code int) {
	w.Header().Del("Server")
	w.ResponseWriter.WriteHeader(code)
}

func (w *stripServer) Write(b []byte) (int, error) {
	w.Header().Del("Server")
	return w.ResponseWriter.Write(b)
}

func staticHandler(site Site) http.Handler {
	root := site.Root
	listing := site.DirectoryListing
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rel := path.Clean("/" + r.URL.Path)
		full, err := safeJoin(root, strings.TrimPrefix(rel, "/"))
		if err != nil {
			http.NotFound(w, r)
			return
		}
		info, err := os.Stat(full)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		if info.IsDir() {
			index := filepath.Join(full, "index.html")
			if st, err := os.Stat(index); err == nil && !st.IsDir() {
				serveLocalFile(w, r, index)
				return
			}
			if !listing {
				http.NotFound(w, r)
				return
			}
		}
		serveLocalFile(w, r, full)
	})
}

func serveLocalFile(w http.ResponseWriter, r *http.Request, path string) {
	f, err := os.Open(path)
	if err != nil {
		http.NotFound(w, r)
		return
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil || info.IsDir() {
		http.NotFound(w, r)
		return
	}
	http.ServeContent(w, r, info.Name(), info.ModTime(), f)
}

func safeJoin(root, rel string) (string, error) {
	if root == "" {
		return "", fmt.Errorf("site root is missing")
	}
	rel = strings.TrimSpace(rel)
	if rel == "" || rel == "." {
		rel = "index.html"
	}
	if filepath.IsAbs(rel) || strings.Contains(rel, "..") {
		return "", fmt.Errorf("invalid path")
	}
	cleanRoot, err := filepath.Abs(root)
	if err != nil {
		return "", err
	}
	full, err := filepath.Abs(filepath.Join(cleanRoot, filepath.FromSlash(rel)))
	if err != nil {
		return "", err
	}
	sep := string(os.PathSeparator)
	if full != cleanRoot && !strings.HasPrefix(full, cleanRoot+sep) {
		return "", fmt.Errorf("path escapes site root")
	}
	return full, nil
}

func (m *Manager) syncTunnelsLocked() error {
	list, err := tunnels.Load(m.tunnelsPath)
	if err != nil {
		return err
	}
	keep := make([]tunnels.Tunnel, 0, len(list)+len(m.sites))
	for _, t := range list {
		if !strings.HasPrefix(t.Name, "eepsite-") {
			keep = append(keep, t)
		}
	}
	for _, s := range m.sites {
		// A tunnel is published only while that site's own local server is up.
		// Other running sites stay in the file when one site stops.
		if !s.Running || m.live[s.ID] == nil || s.LocalPort <= 0 {
			continue
		}
		keep = append(keep, m.eepsiteTunnelLocked(s))
	}
	if err := tunnels.Save(m.tunnelsPath, keep); err != nil {
		return err
	}
	m.invalidateTunnelCacheLocked()
	return nil
}

// eepsiteTunnelLocked builds the HTTP server tunnel for a running eepsite.
// host/port/keys are what i2pd uses to forward inbound streams. address and
// destination are written so the section records the loopback bind and the
// site's own .b32.i2p address; i2pd ignores destination on server tunnels and
// loads the destination from the keys file instead.
func (m *Manager) eepsiteTunnelLocked(s Site) tunnels.Tunnel {
	tun := tunnels.Tunnel{
		Name:             tunnelName(s.Slug),
		Type:             "http",
		Address:          "127.0.0.1",
		Host:             "127.0.0.1",
		Port:             fmt.Sprintf("%d", s.LocalPort),
		Keys:             s.Keys,
		InboundLength:    s.InboundLength,
		OutboundLength:   s.OutboundLength,
		InboundQuantity:  s.InboundQuantity,
		OutboundQuantity: s.OutboundQuantity,
		SignatureType:    "7",
	}
	if info, err := destkeys.ParseFile(filepath.Join(m.keysDir, s.Keys)); err == nil {
		tun.Destination = info.B32
	}
	return tun
}

func (m *Manager) keyInUseByOtherLocked(keys, exceptID string) bool {
	if keys == "" {
		return false
	}
	for _, s := range m.sites {
		if s.ID == exceptID || s.Keys != keys {
			continue
		}
		if s.Running || m.live[s.ID] != nil {
			return true
		}
	}
	return false
}

func tunnelName(slug string) string { return "eepsite-" + slug }

func slugify(name string) string {
	name = strings.ToLower(strings.TrimSpace(name))
	var b strings.Builder
	lastDash := false
	for _, r := range name {
		if (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') {
			b.WriteRune(r)
			lastDash = false
			continue
		}
		if !lastDash {
			b.WriteByte('-')
			lastDash = true
		}
	}
	return strings.Trim(b.String(), "-")
}

func defaultHop(v, fallback string) string {
	if strings.TrimSpace(v) == "" {
		return fallback
	}
	return v
}

func freePort() (int, error) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return 0, err
	}
	defer ln.Close()
	return ln.Addr().(*net.TCPAddr).Port, nil
}

// ServeForTest exposes the static handler for unit tests.
func ServeForTest(root string, listing bool) http.Handler {
	return staticHandler(Site{Root: root, DirectoryListing: listing})
}

// CopyFile is a small helper used by import flows.
func CopyFile(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	if err := os.MkdirAll(filepath.Dir(dst), 0o700); err != nil {
		return err
	}
	out, err := os.OpenFile(dst, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	defer out.Close()
	_, err = io.Copy(out, in)
	return err
}
