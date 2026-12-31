package metrics

import (
	"encoding/json"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"

	"i2pd-desktop/backend/internal/xdg"
)

const (
	profileScanEvery      = 30 * time.Second
	transportScanEvery    = 8 * time.Second
	consoleFetchTimeout   = 1500 * time.Millisecond
	metricsPersistEvery   = 15 * time.Second
	maxPeerCountries      = 4096
	maxPeerIdentCountries = 4096
	maxPeerHashes         = 8192
)

var (
	ipv4Peer = regexp.MustCompile(`(?:\d{1,3}\.){3}\d{1,3}`)
	ipv6Peer = regexp.MustCompile(`\[([0-9a-fA-F:.]+)\]:\d+`)
)

type CountryCount struct {
	Code   string  `json:"code"`
	Name   string  `json:"name"`
	Count  int     `json:"count"`
	Lat    float64 `json:"lat,omitempty"`
	Lon    float64 `json:"lon,omitempty"`
	Mapped bool    `json:"mapped"`
}

type Snapshot struct {
	DownloadedBytes          int64             `json:"downloadedBytes"`
	DownloadedAvailable      bool              `json:"downloadedAvailable"`
	UploadedBytes            int64             `json:"uploadedBytes"`
	UploadedAvailable        bool              `json:"uploadedAvailable"`
	BandwidthBytes           int64             `json:"bandwidthBytes"`
	BandwidthAvailable       bool              `json:"bandwidthAvailable"`
	LifetimePeers            int               `json:"lifetimePeers"`
	LifetimePeersAvailable   bool              `json:"lifetimePeersAvailable"`
	CountriesAvailable       bool              `json:"countriesAvailable"`
	CountriesReason          string            `json:"countriesReason,omitempty"`
	CountryTotal             int               `json:"countryTotal"`
	Countries                []CountryCount    `json:"countries"`
	ActivePeers              int               `json:"activePeers"`
	ActivePeersAvailable     bool              `json:"activePeersAvailable"`
	ActiveCountriesAvailable bool              `json:"activeCountriesAvailable"`
	ActiveCountriesReason    string            `json:"activeCountriesReason,omitempty"`
	ActiveCountryTotal       int               `json:"activeCountryTotal"`
	ActiveCountries          []CountryCount    `json:"activeCountries"`
	ObservedAddresses        int               `json:"observedAddresses"`
	GeoDatabase              bool              `json:"geoDatabase"`
	Attribution              string            `json:"attribution"`
	Sources                  map[string]string `json:"sources"`

	DownloadBps                 float64          `json:"downloadBps"`
	UploadBps                   float64          `json:"uploadBps"`
	BandwidthHistoryAvailable   bool             `json:"bandwidthHistoryAvailable"`
	BandwidthHistoryReason      string           `json:"bandwidthHistoryReason,omitempty"`
	BandwidthHistory1h          []BandwidthPoint `json:"bandwidthHistory1h"`
	BandwidthHistory24h         []BandwidthPoint `json:"bandwidthHistory24h"`
	BandwidthHistory7d          []BandwidthPoint `json:"bandwidthHistory7d"`
	BandwidthHistorySpanSeconds int64            `json:"bandwidthHistorySpanSeconds"`

	TrafficSplitAvailable bool   `json:"trafficSplitAvailable"`
	TrafficSplitReason    string `json:"trafficSplitReason,omitempty"`
	TrafficWindowSeconds  int64  `json:"trafficWindowSeconds"`
	TrafficWindowLabel    string `json:"trafficWindowLabel,omitempty"`
	OwnBytes              int64  `json:"ownBytes"`
	TransitBytes          int64  `json:"transitBytes"`
	OwnPercent            int    `json:"ownPercent"`
	TransitPercent        int    `json:"transitPercent"`

	TunnelHealthAvailable bool         `json:"tunnelHealthAvailable"`
	TunnelHealthReason    string       `json:"tunnelHealthReason,omitempty"`
	TunnelSuccessRate     int          `json:"tunnelSuccessRate"`
	TunnelHealthLabel     string       `json:"tunnelHealthLabel,omitempty"`
	TunnelSuccessTrend    []TrendPoint `json:"tunnelSuccessTrend"`
	InboundTunnels        int          `json:"inboundTunnels"`
	OutboundTunnels       int          `json:"outboundTunnels"`
	TransitTunnels        int          `json:"transitTunnels"`

	TransportMixAvailable bool   `json:"transportMixAvailable"`
	TransportMixReason    string `json:"transportMixReason,omitempty"`
	ConnectedPeers        int    `json:"connectedPeers"`
	NTCP2Peers            int    `json:"ntcp2Peers"`
	SSU2Peers             int    `json:"ssu2Peers"`
	IPv4Peers             int    `json:"ipv4Peers"`
	IPv6Peers             int    `json:"ipv6Peers"`

	UptimeAvailable           bool    `json:"uptimeAvailable"`
	UptimeMs                  int64   `json:"uptimeMs"`
	LongestUptimeMs           int64   `json:"longestUptimeMs"`
	LongestUptimeAvailable    bool    `json:"longestUptimeAvailable"`
	KnownRouters              int     `json:"knownRouters"`
	KnownRoutersAvailable     bool    `json:"knownRoutersAvailable"`
	Floodfills                int     `json:"floodfills"`
	FloodfillsAvailable       bool    `json:"floodfillsAvailable"`
	ReachableOK               bool    `json:"reachableOk"`
	ReachableLabel            string  `json:"reachableLabel,omitempty"`
	ReachableOKPercent        float64 `json:"reachableOkPercent"`
	ReachableHistoryAvailable bool    `json:"reachableHistoryAvailable"`
	ReachableHistoryReason    string  `json:"reachableHistoryReason,omitempty"`
	ReachableHistorySeconds   int64   `json:"reachableHistorySeconds"`
	ReachableHistoryLabel     string  `json:"reachableHistoryLabel,omitempty"`

	PeerQuality PeerQualitySummary `json:"peerQuality"`
}

type Input struct {
	ReceivedBytes     float64
	SentBytes         float64
	TransitBytes      float64
	InboundBps        float64
	OutboundBps       float64
	TransitBps        float64
	ControlOK         bool
	RouterPID         int
	ConsolePort       int
	ConsoleOn         bool
	I2PDData          string
	UptimeMs          int64
	KnownPeers        int
	Floodfills        int
	InboundTunnels    int
	OutboundTunnels   int
	TransitTunnels    int
	TunnelSuccessRate int
	NetStatus         int
	NetStatusText     string
}

type persisted struct {
	ReceivedTotal      uint64            `json:"receivedTotal"`
	SentTotal          uint64            `json:"sentTotal"`
	LastReceived       uint64            `json:"lastReceived"`
	LastSent           uint64            `json:"lastSent"`
	LastPID            int               `json:"lastPid"`
	BytesSeen          bool              `json:"bytesSeen"`
	LifetimePeers      int               `json:"lifetimePeers,omitempty"`
	CountryObserved    int               `json:"countryObserved,omitempty"`
	CountryCounts      map[string]int    `json:"countryCounts,omitempty"`
	PeerHashes         []string          `json:"peerHashes"`
	PeerCountries      map[string]string `json:"peerCountries"`
	PeerNames          map[string]string `json:"peerNames"`
	PeerIdentCountries map[string]string `json:"peerIdentCountries,omitempty"`
}

type Collector struct {
	dirs xdg.Dirs
	path string
	geo  geoDB

	mu              sync.Mutex
	state           persisted
	loaded          bool
	lastProfileScan time.Time
	lastTransport   time.Time
	profilesOK      bool
	profilesSeen    bool

	history        historyState
	historyLoaded  bool
	lastSample     time.Time
	activeSessions []TransportSession
	transportsOK   bool
	transportsSeen bool
	live           Input

	lastPeerQualityScan time.Time
	peerProfiles        []scannedProfile
	peerProfilesSeen    bool
	profileFileCache    map[string]cachedProfileFile
	profileScanBusy     bool
	qualityCache        PeerQualitySnapshot
	qualityCacheLimit   int
	qualityCacheAt      time.Time
	qualityCacheOK      bool
	qualityCacheStamp   uint64

	metricsDirty    bool
	historyDirty    bool
	lastMetricsSave time.Time
	lastHistorySave time.Time
	cachedSnap      Snapshot
	cachedSnapAt    time.Time
	cachedSnapOK    bool
	persistMu       sync.Mutex
}

func New(dirs xdg.Dirs) *Collector {
	return &Collector{
		dirs: dirs,
		path: filepath.Join(dirs.Data, "metrics.json"),
		state: persisted{
			PeerCountries:      map[string]string{},
			PeerNames:          map[string]string{},
			PeerIdentCountries: map[string]string{},
			CountryCounts:      map[string]int{},
		},
	}
}

func (c *Collector) Refresh(in Input) Snapshot {
	c.mu.Lock()
	c.loadLocked()
	c.loadHistoryLocked()
	c.live = in

	if in.ControlOK {
		c.applyBytesLocked(uint64(in.ReceivedBytes), uint64(in.SentBytes), in.RouterPID)
		c.applyTransitLocked(uint64(in.TransitBytes), in.RouterPID)
		c.metricsDirty = true
		if c.recordSampleLocked(in, time.Now()) {
			c.historyDirty = true
		}
	}
	c.scanPeerProfilesLocked(in.I2PDData)
	c.scanTransportsLocked(in)
	c.prunePeerMapsLocked()

	snap := c.snapshotLocked()
	c.cachedSnap = snap
	c.cachedSnapAt = time.Now()
	c.cachedSnapOK = true

	c.mu.Unlock()
	c.flushPersist()
	return snap
}

func (c *Collector) flushPersist() {
	c.persistMu.Lock()
	defer c.persistMu.Unlock()
	c.mu.Lock()
	metricsRaw, historyRaw := c.persistCopiesLocked(time.Now(), false)
	c.mu.Unlock()
	if metricsRaw != nil {
		_ = writeAtomic(c.path, metricsRaw)
	}
	if historyRaw != nil {
		_ = writeAtomic(c.historyPath(), historyRaw)
	}
}

func (c *Collector) CachedSnapshot() (Snapshot, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if !c.cachedSnapOK || time.Since(c.cachedSnapAt) > 750*time.Millisecond {
		return Snapshot{}, false
	}
	return c.cachedSnap, true
}

func (c *Collector) loadLocked() {
	if c.loaded {
		return
	}
	c.loaded = true
	raw, err := os.ReadFile(c.path)
	if err != nil {
		return
	}
	var st persisted
	if json.Unmarshal(raw, &st) != nil {
		return
	}
	if st.PeerCountries == nil {
		st.PeerCountries = map[string]string{}
	}
	if st.PeerNames == nil {
		st.PeerNames = map[string]string{}
	}
	if st.PeerIdentCountries == nil {
		st.PeerIdentCountries = map[string]string{}
	}
	if st.CountryCounts == nil {
		st.CountryCounts = map[string]int{}
	}
	c.state = st
	c.migrateLifetimeLocked()
	c.prunePeerMapsLocked()
	if len(st.PeerHashes) > 0 || c.state.LifetimePeers > 0 {
		c.profilesSeen = true
		c.profilesOK = true
	}
}

func persistDue(last time.Time, now time.Time) bool {
	return last.IsZero() || now.Sub(last) >= metricsPersistEvery
}

func (c *Collector) Flush() {
	c.persistMu.Lock()
	defer c.persistMu.Unlock()
	c.mu.Lock()
	metricsRaw, historyRaw := c.persistCopiesLocked(time.Now(), true)
	c.mu.Unlock()
	if metricsRaw != nil {
		_ = writeAtomic(c.path, metricsRaw)
	}
	if historyRaw != nil {
		_ = writeAtomic(c.historyPath(), historyRaw)
	}
}

func (c *Collector) persistCopiesLocked(now time.Time, force bool) ([]byte, []byte) {
	var metricsRaw, historyRaw []byte
	if c.metricsDirty && (force || persistDue(c.lastMetricsSave, now)) {
		if raw, err := json.Marshal(c.state); err == nil {
			metricsRaw = raw
			c.metricsDirty = false
			c.lastMetricsSave = now
		}
	}
	if c.historyDirty && (force || persistDue(c.lastHistorySave, now)) {
		if raw, err := json.Marshal(c.history); err == nil {
			historyRaw = raw
			c.historyDirty = false
			c.lastHistorySave = now
		}
	}
	return metricsRaw, historyRaw
}

// NoteLive records router counters and history samples without rebuilding the
// Metrics snapshot or walking peerProfiles. /v1/status uses this so the 1.5s
// poll loop does not pay floodfill scan and persist costs.
func (c *Collector) NoteLive(in Input) {
	c.mu.Lock()
	c.loadLocked()
	c.loadHistoryLocked()
	c.live = in
	if in.ControlOK {
		c.applyBytesLocked(uint64(in.ReceivedBytes), uint64(in.SentBytes), in.RouterPID)
		c.applyTransitLocked(uint64(in.TransitBytes), in.RouterPID)
		c.metricsDirty = true
		if c.recordSampleLocked(in, time.Now()) {
			c.historyDirty = true
		}
	}
	c.mu.Unlock()
	c.flushPersist()
}

func writeAtomic(path string, raw []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func (c *Collector) saveLocked() error {
	raw, err := json.Marshal(c.state)
	if err != nil {
		return err
	}
	c.metricsDirty = false
	c.lastMetricsSave = time.Now()
	path := c.path
	c.mu.Unlock()
	werr := writeAtomic(path, raw)
	c.mu.Lock()
	return werr
}

func (c *Collector) applyBytesLocked(received, sent uint64, pid int) {
	same := c.state.BytesSeen && (c.state.LastPID == 0 || pid == 0 || c.state.LastPID == pid)
	c.state.ReceivedTotal, c.state.LastReceived = accumulate(c.state.ReceivedTotal, c.state.LastReceived, received, same || !c.state.BytesSeen)
	c.state.SentTotal, c.state.LastSent = accumulate(c.state.SentTotal, c.state.LastSent, sent, same || !c.state.BytesSeen)
	c.state.BytesSeen = true
	if pid > 0 {
		c.state.LastPID = pid
	}
}

func accumulate(total, last, current uint64, continuous bool) (uint64, uint64) {
	if !continuous || current < last {
		return total + current, current
	}
	return total + (current - last), current
}

func (c *Collector) scanPeerProfilesLocked(dataDir string) {
	if dataDir == "" {
		return
	}
	if c.profileScanBusy {
		return
	}
	if !c.lastProfileScan.IsZero() && time.Since(c.lastProfileScan) < profileScanEvery {
		return
	}
	c.profileScanBusy = true
	c.lastProfileScan = time.Now()
	c.lastPeerQualityScan = c.lastProfileScan
	cache := c.profileFileCache
	c.mu.Unlock()
	scanned, nextCache, err := scanPeerProfileFilesCached(dataDir, cache)
	c.mu.Lock()
	c.profileScanBusy = false
	if err != nil {
		c.peerProfilesSeen = true
		c.profilesSeen = true
		return
	}
	c.profileFileCache = nextCache
	c.peerProfiles = scanned
	c.peerProfilesSeen = true
	c.profilesSeen = true
	c.profilesOK = true
	c.qualityCacheOK = false
	c.qualityCacheStamp++
	hashes := connectedProfileHashes(scanned)
	if len(hashes) > c.state.LifetimePeers {
		c.state.LifetimePeers = len(hashes)
	}
	if len(c.state.PeerHashes) > c.state.LifetimePeers {
		c.state.LifetimePeers = len(c.state.PeerHashes)
	}
	c.state.PeerHashes = hashes
	c.metricsDirty = true
}

func profileConnected(body string) bool {
	for _, line := range strings.Split(body, "\n") {
		if strings.TrimSpace(line) == "connected=true" {
			return true
		}
	}
	return false
}

func (c *Collector) scanTransportsLocked(in Input) {
	if !in.ConsoleOn || in.ConsolePort <= 0 {
		return
	}
	if !c.lastTransport.IsZero() && time.Since(c.lastTransport) < transportScanEvery {
		return
	}
	c.lastTransport = time.Now()
	port := in.ConsolePort
	// Drop the collector mutex while talking to the local console so /v1/status
	// and /v1/metrics are not stuck behind a slow transports page.
	c.mu.Unlock()
	body, err := fetchTransports(port)
	c.mu.Lock()
	if err != nil {
		return
	}
	c.transportsSeen = true
	c.transportsOK = true
	sessions := ParseTransportSessions(body)
	if len(sessions) == 0 {
		// Older console markup may omit protocol headers; keep IP-only parsing.
		for _, ipText := range ParseTransportIPs(body) {
			sessions = append(sessions, TransportSession{IP: ipText})
		}
	}
	c.activeSessions = sessions
	c.qualityCacheOK = false
	c.qualityCacheStamp++
	for _, ipText := range uniqueSessionIPs(sessions) {
		c.rememberCountryLocked(ipText)
	}
	for _, ipText := range ParseTransportIPs(body) {
		c.rememberCountryLocked(ipText)
	}
}

func (c *Collector) rememberCountryLocked(ipText string) {
	ip := net.ParseIP(ipText)
	if !publicIP(ip) {
		return
	}
	key := ip.String()
	prev, exists := c.state.PeerCountries[key]
	if exists && prev != "" && prev != "ZZ" {
		return
	}
	code, name, ok := c.geo.lookup(ip)
	if !ok {
		if c.geo.available() {
			c.state.PeerCountries[key] = "ZZ"
			c.state.PeerNames["ZZ"] = "Unknown"
			if !exists {
				c.noteCountryLocked("ZZ")
			}
		} else if !exists {
			c.state.PeerCountries[key] = ""
			c.noteCountryLocked("")
		}
		c.metricsDirty = true
		return
	}
	c.state.PeerCountries[key] = code
	c.state.PeerNames[code] = name
	if !exists || prev == "" || prev == "ZZ" {
		if exists && (prev == "" || prev == "ZZ") && prev != code {
			if c.state.CountryCounts[prev] > 0 {
				c.state.CountryCounts[prev]--
			}
		}
		c.noteCountryLocked(code)
	}
	c.metricsDirty = true
}

func (c *Collector) noteCountryLocked(code string) {
	if c.state.CountryCounts == nil {
		c.state.CountryCounts = map[string]int{}
	}
	c.state.CountryObserved++
	if code != "" {
		c.state.CountryCounts[code]++
	}
}

var transportsHTTP = &http.Client{Timeout: consoleFetchTimeout}

func fetchTransports(port int) (string, error) {
	resp, err := transportsHTTP.Get("http://127.0.0.1:" + itoa(port) + "/?page=transports")
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
	if err != nil {
		return "", err
	}
	return string(raw), nil
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	var buf [12]byte
	i := len(buf)
	for n > 0 {
		i--
		buf[i] = byte('0' + n%10)
		n /= 10
	}
	return string(buf[i:])
}

func ParseTransportIPs(body string) []string {
	seen := map[string]struct{}{}
	var out []string
	add := func(text string) {
		ip := net.ParseIP(text)
		if ip == nil {
			return
		}
		key := ip.String()
		if _, ok := seen[key]; ok {
			return
		}
		seen[key] = struct{}{}
		out = append(out, key)
	}
	for _, match := range ipv4Peer.FindAllString(body, -1) {
		add(match)
	}
	for _, match := range ipv6Peer.FindAllStringSubmatch(body, -1) {
		if len(match) > 1 {
			add(match[1])
		}
	}
	sort.Strings(out)
	return out
}

func (c *Collector) snapshotLocked() Snapshot {
	geoOK := c.geo.available()
	snap := Snapshot{
		Countries:              []CountryCount{},
		ActiveCountries:        []CountryCount{},
		BandwidthHistory1h:     []BandwidthPoint{},
		BandwidthHistory24h:    []BandwidthPoint{},
		BandwidthHistory7d:     []BandwidthPoint{},
		TunnelSuccessTrend:     []TrendPoint{},
		GeoDatabase:            geoOK,
		Attribution:            "IP geolocation by DB-IP (https://db-ip.com), used locally.",
		LongestUptimeMs:        c.history.LongestUptimeMs,
		LongestUptimeAvailable: c.history.LongestUptimeMs > 0,
		Sources: map[string]string{
			"downloaded":       "I2PControl i2p.router.net.total.received.bytes, accumulated across router restarts",
			"uploaded":         "I2PControl i2p.router.net.total.sent.bytes, accumulated across router restarts",
			"bandwidth":        "Sum of persisted downloaded and uploaded router bytes",
			"peers":            "Unique i2pd peerProfiles marked connected=true; until those profiles are written, unique directly connected router addresses observed on the local transports page",
			"countries":        "Direct router addresses from the local i2pd transports page, looked up in a local DB-IP Country Lite database",
			"activeCountries":  "Currently established NTCP2 and SSU2 sessions from the local i2pd transports page, looked up in the local country database",
			"bandwidthHistory": "Local samples of I2PControl inbound and outbound 1s rates, persisted on this machine",
			"trafficSplit":     "Last-window deltas of i2pd received+sent bytes versus i2p.router.net.total.transit.bytes. Received/sent are transport bytes; transit is forwarded tunnel payload, so the split is labeled from those two real counters",
			"tunnelHealth":     "I2PControl tunnel success rate plus inbound, outbound, and participating tunnel counts; trend from local samples",
			"transportMix":     "Established sessions on the local i2pd transports page, counted by NTCP2/SSU2 and IPv4/IPv6",
			"uptime":           "I2PControl router uptime; longest streak persisted locally",
			"netdb":            "I2PControl known peers and floodfill count",
			"reachable":        "Share of local samples where i2pd network status was OK",
			"peerQuality":      "i2pd peerProfiles participation and usage counters, merged with live NTCP2/SSU2 sessions from the local transports page",
		},
	}
	if c.state.BytesSeen {
		snap.DownloadedAvailable = true
		snap.UploadedAvailable = true
		snap.BandwidthAvailable = true
		snap.DownloadedBytes = int64(c.state.ReceivedTotal)
		snap.UploadedBytes = int64(c.state.SentTotal)
		snap.BandwidthBytes = int64(c.state.ReceivedTotal + c.state.SentTotal)
	}
	lifetime := c.state.LifetimePeers
	if lifetime < len(c.state.PeerHashes) {
		lifetime = len(c.state.PeerHashes)
	}
	if lifetime > 0 {
		snap.LifetimePeersAvailable = true
		snap.LifetimePeers = lifetime
	} else if c.state.CountryObserved > 0 {
		snap.LifetimePeersAvailable = true
		snap.LifetimePeers = c.state.CountryObserved
	} else if len(c.state.PeerCountries) > 0 {
		// i2pd writes peer profiles about every 22 minutes and on shutdown.
		// Until then, unique transport addresses are the live local record of connected routers.
		snap.LifetimePeersAvailable = true
		snap.LifetimePeers = len(c.state.PeerCountries)
	} else if c.profilesOK {
		snap.LifetimePeersAvailable = true
		snap.LifetimePeers = 0
	}

	counts := map[string]int{}
	observed := c.state.CountryObserved
	unresolved := 0
	if len(c.state.CountryCounts) > 0 {
		for code, count := range c.state.CountryCounts {
			if code == "" {
				unresolved += count
				continue
			}
			counts[code] += count
		}
		if observed == 0 {
			observed = len(c.state.PeerCountries)
		}
	} else {
		observed = 0
		for _, code := range c.state.PeerCountries {
			observed++
			if code == "" {
				unresolved++
				continue
			}
			counts[code]++
		}
	}
	snap.ObservedAddresses = observed

	switch {
	case !geoOK && len(counts) == 0:
		snap.CountriesAvailable = false
		snap.CountriesReason = "Country lookup is unavailable because the local country database is missing."
	case observed == 0:
		snap.CountriesAvailable = geoOK
		if geoOK {
			snap.CountriesReason = "No router addresses have been observed yet."
		} else {
			snap.CountriesAvailable = false
			snap.CountriesReason = "Country lookup is unavailable because the local country database is missing."
		}
	case unresolved == observed && !geoOK:
		snap.CountriesAvailable = false
		snap.CountriesReason = "Country lookup is unavailable because the local country database is missing."
	default:
		snap.CountriesAvailable = true
		if len(counts) == 0 {
			snap.CountriesReason = "Connected router addresses were found, but none could be mapped to a country."
		}
	}

	snap.Countries = c.countryListLocked(counts)
	snap.CountryTotal = mappedCountryTotal(snap.Countries)
	c.fillActiveCountriesLocked(&snap, geoOK)
	c.fillHistoryLocked(&snap)
	c.fillLiveLocked(&snap)
	quality := c.peerQualityLocked(time.Now(), peerQualityPeerCap)
	snap.PeerQuality = quality.PeerQualitySummary
	return snap
}

func (c *Collector) countryListLocked(counts map[string]int) []CountryCount {
	countries := make([]CountryCount, 0, len(counts))
	for code, count := range counts {
		name := c.state.PeerNames[code]
		if name == "" {
			name = countryNames[code]
		}
		if name == "" {
			name = code
		}
		item := CountryCount{Code: code, Name: name, Count: count}
		if code != "ZZ" {
			if ll, ok := countryCentroids[code]; ok {
				item.Lat = ll[0]
				item.Lon = ll[1]
				item.Mapped = true
			}
		}
		countries = append(countries, item)
	}
	sort.Slice(countries, func(i, j int) bool {
		if countries[i].Count != countries[j].Count {
			return countries[i].Count > countries[j].Count
		}
		return countries[i].Name < countries[j].Name
	})
	return countries
}

func mappedCountryTotal(countries []CountryCount) int {
	total := 0
	for _, item := range countries {
		if item.Code != "ZZ" {
			total++
		}
	}
	return total
}

func (c *Collector) fillActiveCountriesLocked(snap *Snapshot, geoOK bool) {
	if !c.live.ConsoleOn {
		snap.ActiveCountriesReason = "Active peer countries need the local i2pd web console."
		return
	}
	if !c.transportsSeen {
		snap.ActiveCountriesReason = "Waiting for the local i2pd transports page."
		return
	}
	ips := uniqueSessionIPs(c.activeSessions)
	snap.ActivePeersAvailable = true
	snap.ActivePeers = len(ips)
	counts := map[string]int{}
	unresolved := 0
	for _, ipText := range ips {
		code := c.state.PeerCountries[ipText]
		if code == "" {
			unresolved++
			continue
		}
		counts[code]++
	}
	switch {
	case !geoOK:
		snap.ActiveCountriesAvailable = false
		snap.ActiveCountriesReason = "Country lookup is unavailable because the local country database is missing."
	case len(ips) == 0:
		snap.ActiveCountriesAvailable = true
		snap.ActiveCountriesReason = "No routers are connected right now."
	case unresolved == len(ips) && len(counts) == 0:
		snap.ActiveCountriesAvailable = false
		snap.ActiveCountriesReason = "Connected router addresses were found, but none could be mapped to a country."
	default:
		snap.ActiveCountriesAvailable = true
	}
	snap.ActiveCountries = c.countryListLocked(counts)
	snap.ActiveCountryTotal = mappedCountryTotal(snap.ActiveCountries)
}

func (c *Collector) fillHistoryLocked(snap *Snapshot) {
	now := time.Now()
	samples := c.history.Samples
	snap.BandwidthHistorySpanSeconds = historySpanSeconds(samples)
	hour := samplesSince(samples, now, time.Hour)
	day := samplesSince(samples, now, 24*time.Hour)
	week := samplesSince(samples, now, 7*24*time.Hour)
	snap.BandwidthHistory1h = downsampleBandwidth(hour, sampleEvery)
	snap.BandwidthHistory24h = downsampleBandwidth(day, 5*time.Minute)
	if len(snap.BandwidthHistory24h) < 2 {
		snap.BandwidthHistory24h = downsampleBandwidth(day, sampleEvery)
	}
	snap.BandwidthHistory7d = downsampleBandwidth(week, 30*time.Minute)
	if len(snap.BandwidthHistory7d) < 2 {
		snap.BandwidthHistory7d = downsampleBandwidth(week, sampleEvery)
	}
	if len(samples) >= 2 {
		snap.BandwidthHistoryAvailable = true
	} else {
		snap.BandwidthHistoryReason = "Collecting local bandwidth samples from the running router."
	}

	window := day
	want := int64(24 * 3600)
	if historySpanSeconds(samples) < want && len(samples) >= 2 {
		window = samples
	}
	span := historySpanSeconds(window)
	snap.TrafficWindowSeconds = span
	snap.TrafficWindowLabel = windowLabel(span, want)
	own, ownOK := windowDelta(window, func(s historySample) uint64 { return s.Received + s.Sent })
	transit, transitOK := windowDelta(window, func(s historySample) uint64 { return s.Transit })
	if ownOK && transitOK && c.history.TransitSeen {
		snap.TrafficSplitAvailable = true
		snap.OwnBytes = int64(own)
		snap.TransitBytes = int64(transit)
		total := own + transit
		if total > 0 {
			snap.OwnPercent = int((own * 100) / total)
			snap.TransitPercent = 100 - snap.OwnPercent
		}
	} else if !c.state.BytesSeen {
		snap.TrafficSplitReason = "Traffic split needs local router byte counters."
	} else {
		snap.TrafficSplitReason = "Collecting a second local traffic sample before the split can be shown."
	}

	snap.TunnelSuccessTrend = downsampleTrend(day, 15*time.Minute)
	if pct, n, ok := reachablePercent(week); ok {
		snap.ReachableHistoryAvailable = true
		snap.ReachableOKPercent = pct
		snap.ReachableHistorySeconds = historySpanSeconds(week)
		snap.ReachableHistoryLabel = windowLabel(snap.ReachableHistorySeconds, 7*86400)
		_ = n
	} else {
		snap.ReachableHistoryReason = "Reachable history starts after the router reports network status."
	}
}

func (c *Collector) fillLiveLocked(snap *Snapshot) {
	in := c.live
	if in.ControlOK {
		snap.DownloadBps = in.InboundBps
		snap.UploadBps = in.OutboundBps
		snap.TunnelHealthAvailable = true
		snap.TunnelSuccessRate = in.TunnelSuccessRate
		snap.InboundTunnels = in.InboundTunnels
		snap.OutboundTunnels = in.OutboundTunnels
		snap.TransitTunnels = in.TransitTunnels
		switch {
		case in.TunnelSuccessRate >= 70:
			snap.TunnelHealthLabel = "Healthy"
		case in.TunnelSuccessRate > 0:
			snap.TunnelHealthLabel = "Building"
		default:
			snap.TunnelHealthLabel = "Waiting"
		}
		snap.UptimeAvailable = true
		snap.UptimeMs = in.UptimeMs
		snap.KnownRoutersAvailable = true
		snap.KnownRouters = in.KnownPeers
		snap.FloodfillsAvailable = true
		snap.Floodfills = in.Floodfills
		snap.ReachableOK = in.NetStatus == 0
		if in.NetStatusText != "" {
			snap.ReachableLabel = in.NetStatusText
		} else if snap.ReachableOK {
			snap.ReachableLabel = "OK"
		} else {
			snap.ReachableLabel = "Unknown"
		}
	} else {
		snap.TunnelHealthReason = "Tunnel health needs a running router."
	}

	if !in.ConsoleOn {
		snap.TransportMixReason = "Transport mix needs the local i2pd web console."
		return
	}
	if !c.transportsSeen {
		snap.TransportMixReason = "Waiting for the local i2pd transports page."
		return
	}
	ntcp2 := map[string]struct{}{}
	ssu2 := map[string]struct{}{}
	v4 := map[string]struct{}{}
	v6 := map[string]struct{}{}
	all := map[string]struct{}{}
	for _, session := range c.activeSessions {
		if session.IP == "" {
			continue
		}
		all[session.IP] = struct{}{}
		switch session.Protocol {
		case "NTCP2":
			ntcp2[session.IP] = struct{}{}
		case "SSU2":
			ssu2[session.IP] = struct{}{}
		}
		if session.Family == "ipv6" {
			v6[session.IP] = struct{}{}
		} else if session.Family == "ipv4" {
			v4[session.IP] = struct{}{}
		} else if ip := net.ParseIP(session.IP); ip != nil && ip.To4() == nil {
			v6[session.IP] = struct{}{}
		} else {
			v4[session.IP] = struct{}{}
		}
	}
	if len(c.activeSessions) > 0 && len(ntcp2)+len(ssu2) == 0 {
		snap.TransportMixReason = "The local transports page listed peers without NTCP2 or SSU2 session headers."
		snap.ConnectedPeers = len(all)
		snap.IPv4Peers = len(v4)
		snap.IPv6Peers = len(v6)
		return
	}
	snap.TransportMixAvailable = true
	snap.ConnectedPeers = len(all)
	snap.NTCP2Peers = len(ntcp2)
	snap.SSU2Peers = len(ssu2)
	snap.IPv4Peers = len(v4)
	snap.IPv6Peers = len(v6)
	if len(all) == 0 {
		snap.TransportMixReason = "No transport sessions are established yet."
	}
}

func (c *Collector) migrateLifetimeLocked() {
	if c.state.CountryCounts == nil {
		c.state.CountryCounts = map[string]int{}
	}
	if c.state.LifetimePeers < len(c.state.PeerHashes) {
		c.state.LifetimePeers = len(c.state.PeerHashes)
	}
	if c.state.CountryObserved < len(c.state.PeerCountries) {
		c.state.CountryObserved = len(c.state.PeerCountries)
	}
	if len(c.state.CountryCounts) == 0 {
		for _, code := range c.state.PeerCountries {
			if code != "" {
				c.state.CountryCounts[code]++
			}
		}
	}
}

func (c *Collector) prunePeerMapsLocked() {
	c.migrateLifetimeLocked()
	if len(c.state.PeerHashes) > maxPeerHashes {
		c.state.PeerHashes = append([]string(nil), c.state.PeerHashes[:maxPeerHashes]...)
		c.metricsDirty = true
	}
	if len(c.state.PeerCountries) > maxPeerCountries {
		keep := map[string]struct{}{}
		for _, session := range c.activeSessions {
			if session.IP != "" {
				keep[session.IP] = struct{}{}
			}
		}
		next := make(map[string]string, maxPeerCountries)
		for ip, code := range c.state.PeerCountries {
			if _, ok := keep[ip]; ok {
				next[ip] = code
			}
		}
		for ip, code := range c.state.PeerCountries {
			if len(next) >= maxPeerCountries {
				break
			}
			if _, ok := next[ip]; ok {
				continue
			}
			next[ip] = code
		}
		c.state.PeerCountries = next
		c.metricsDirty = true
	}
	c.pruneIdentCountriesLocked()
}

func (c *Collector) pruneIdentCountriesLocked() {
	if len(c.state.PeerIdentCountries) <= maxPeerIdentCountries {
		return
	}
	keep := map[string]struct{}{}
	for _, item := range c.peerProfiles {
		if item.profile.IdentHash != "" {
			keep[item.profile.IdentHash] = struct{}{}
		}
	}
	next := make(map[string]string, maxPeerIdentCountries)
	for ident, code := range c.state.PeerIdentCountries {
		if _, ok := keep[ident]; ok {
			next[ident] = code
		}
	}
	for ident, code := range c.state.PeerIdentCountries {
		if len(next) >= maxPeerIdentCountries {
			break
		}
		if _, ok := next[ident]; ok {
			continue
		}
		next[ident] = code
	}
	c.state.PeerIdentCountries = next
	c.metricsDirty = true
}
