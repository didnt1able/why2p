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
	profileScanEvery    = 8 * time.Second
	transportScanEvery  = 8 * time.Second
	consoleFetchTimeout = 1500 * time.Millisecond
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
	DownloadedBytes        int64             `json:"downloadedBytes"`
	DownloadedAvailable    bool              `json:"downloadedAvailable"`
	UploadedBytes          int64             `json:"uploadedBytes"`
	UploadedAvailable      bool              `json:"uploadedAvailable"`
	BandwidthBytes         int64             `json:"bandwidthBytes"`
	BandwidthAvailable     bool              `json:"bandwidthAvailable"`
	LifetimePeers          int               `json:"lifetimePeers"`
	LifetimePeersAvailable bool              `json:"lifetimePeersAvailable"`
	CountriesAvailable     bool              `json:"countriesAvailable"`
	CountriesReason        string            `json:"countriesReason,omitempty"`
	CountryTotal           int               `json:"countryTotal"`
	Countries              []CountryCount    `json:"countries"`
	ObservedAddresses      int               `json:"observedAddresses"`
	GeoDatabase            bool              `json:"geoDatabase"`
	Attribution            string            `json:"attribution"`
	Sources                map[string]string `json:"sources"`
}

type Input struct {
	ReceivedBytes float64
	SentBytes     float64
	ControlOK     bool
	RouterPID     int
	ConsolePort   int
	ConsoleOn     bool
	I2PDData      string
}

type persisted struct {
	ReceivedTotal uint64            `json:"receivedTotal"`
	SentTotal     uint64            `json:"sentTotal"`
	LastReceived  uint64            `json:"lastReceived"`
	LastSent      uint64            `json:"lastSent"`
	LastPID       int               `json:"lastPid"`
	BytesSeen     bool              `json:"bytesSeen"`
	PeerHashes    []string          `json:"peerHashes"`
	PeerCountries map[string]string `json:"peerCountries"`
	PeerNames     map[string]string `json:"peerNames"`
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
}

func New(dirs xdg.Dirs) *Collector {
	return &Collector{
		dirs: dirs,
		path: filepath.Join(dirs.Data, "metrics.json"),
		state: persisted{
			PeerCountries: map[string]string{},
			PeerNames:     map[string]string{},
		},
	}
}

func (c *Collector) Refresh(in Input) Snapshot {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.loadLocked()

	if in.ControlOK {
		c.applyBytesLocked(uint64(in.ReceivedBytes), uint64(in.SentBytes), in.RouterPID)
	}
	c.scanProfilesLocked(in.I2PDData)
	c.scanTransportsLocked(in)

	if err := c.saveLocked(); err != nil {
		// Persistence failure should not hide the live snapshot.
		_ = err
	}
	return c.snapshotLocked()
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
	c.state = st
	if len(st.PeerHashes) > 0 {
		c.profilesSeen = true
		c.profilesOK = true
	}
}

func (c *Collector) saveLocked() error {
	if err := os.MkdirAll(filepath.Dir(c.path), 0o700); err != nil {
		return err
	}
	raw, err := json.MarshalIndent(c.state, "", "  ")
	if err != nil {
		return err
	}
	tmp := c.path + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, c.path)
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

func (c *Collector) scanProfilesLocked(dataDir string) {
	if dataDir == "" {
		return
	}
	if !c.lastProfileScan.IsZero() && time.Since(c.lastProfileScan) < profileScanEvery {
		return
	}
	c.lastProfileScan = time.Now()
	root := filepath.Join(dataDir, "peerProfiles")
	entries, err := os.ReadDir(root)
	if err != nil {
		return
	}
	c.profilesSeen = true
	c.profilesOK = true
	seen := map[string]struct{}{}
	for _, hash := range c.state.PeerHashes {
		seen[hash] = struct{}{}
	}
	for _, dir := range entries {
		if !dir.IsDir() {
			continue
		}
		files, err := os.ReadDir(filepath.Join(root, dir.Name()))
		if err != nil {
			continue
		}
		for _, file := range files {
			name := file.Name()
			if !strings.HasPrefix(name, "profile-") || !strings.HasSuffix(name, ".txt") {
				continue
			}
			raw, err := os.ReadFile(filepath.Join(root, dir.Name(), name))
			if err != nil {
				continue
			}
			if !profileConnected(string(raw)) {
				continue
			}
			hash := strings.TrimSuffix(strings.TrimPrefix(name, "profile-"), ".txt")
			if hash == "" {
				continue
			}
			seen[hash] = struct{}{}
		}
	}
	hashes := make([]string, 0, len(seen))
	for hash := range seen {
		hashes = append(hashes, hash)
	}
	sort.Strings(hashes)
	c.state.PeerHashes = hashes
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
	body, err := fetchTransports(in.ConsolePort)
	if err != nil {
		return
	}
	for _, ipText := range ParseTransportIPs(body) {
		ip := net.ParseIP(ipText)
		if !publicIP(ip) {
			continue
		}
		key := ip.String()
		if _, exists := c.state.PeerCountries[key]; exists && c.state.PeerCountries[key] != "" && c.state.PeerCountries[key] != "ZZ" {
			continue
		}
		code, name, ok := c.geo.lookup(ip)
		if !ok {
			if c.geo.available() {
				c.state.PeerCountries[key] = "ZZ"
				c.state.PeerNames["ZZ"] = "Unknown"
			} else if _, exists := c.state.PeerCountries[key]; !exists {
				c.state.PeerCountries[key] = ""
			}
			continue
		}
		c.state.PeerCountries[key] = code
		c.state.PeerNames[code] = name
	}
}

func fetchTransports(port int) (string, error) {
	client := &http.Client{Timeout: consoleFetchTimeout}
	resp, err := client.Get("http://127.0.0.1:" + itoa(port) + "/?page=transports")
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
		Countries:   []CountryCount{},
		GeoDatabase: geoOK,
		Attribution: "IP geolocation by DB-IP (https://db-ip.com), used locally.",
		Sources: map[string]string{
			"downloaded": "I2PControl i2p.router.net.total.received.bytes, accumulated across router restarts",
			"uploaded":   "I2PControl i2p.router.net.total.sent.bytes, accumulated across router restarts",
			"bandwidth":  "Sum of persisted downloaded and uploaded router bytes",
			"peers":      "Unique i2pd peerProfiles marked connected=true; until those profiles are written, unique directly connected router addresses observed on the local transports page",
			"countries":  "Direct router addresses from the local i2pd transports page, looked up in a local DB-IP Country Lite database",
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
	if len(c.state.PeerHashes) > 0 {
		snap.LifetimePeersAvailable = true
		snap.LifetimePeers = len(c.state.PeerHashes)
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
	observed := 0
	unresolved := 0
	for _, code := range c.state.PeerCountries {
		observed++
		if code == "" {
			unresolved++
			continue
		}
		counts[code]++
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
	snap.Countries = countries
	total := 0
	for _, item := range countries {
		if item.Code != "ZZ" {
			total++
		}
	}
	snap.CountryTotal = total
	return snap
}
