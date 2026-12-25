package metrics

import (
	"fmt"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

// PeerQualitySummary is the pool-level view shown on the Metrics tab.
type PeerQualitySummary struct {
	Available            bool    `json:"available"`
	Reason               string  `json:"reason,omitempty"`
	Score                int     `json:"score"`
	Rating               string  `json:"rating,omitempty"`
	ProfiledPeers        int     `json:"profiledPeers"`
	ActiveSessions       int     `json:"activeSessions"`
	GoodCount            int     `json:"goodCount"`
	FairCount            int     `json:"fairCount"`
	PoorCount            int     `json:"poorCount"`
	UnreachableCount     int     `json:"unreachableCount"`
	GoodPercent          int     `json:"goodPercent"`
	FairPercent          int     `json:"fairPercent"`
	PoorPercent          int     `json:"poorPercent"`
	UnreachablePercent   int     `json:"unreachablePercent"`
	TunnelAgreed         int     `json:"tunnelAgreed"`
	TunnelDeclined       int     `json:"tunnelDeclined"`
	TunnelNonReplied     float64 `json:"tunnelNonReplied"`
	TunnelAcceptanceRate float64 `json:"tunnelAcceptanceRate"`
	StaleProfiles        int     `json:"staleProfiles"`
	ReturnedPeers        int     `json:"returnedPeers"`
	Truncated            bool    `json:"truncated"`
}

// PeerQualityPeer is one profiled router merged with a live transport session.
type PeerQualityPeer struct {
	IdentHash            string  `json:"identHash"`
	IdentShort           string  `json:"identShort"`
	Country              string  `json:"country,omitempty"`
	CountryName          string  `json:"countryName,omitempty"`
	Transport            string  `json:"transport,omitempty"`
	Score                int     `json:"score"`
	Tier                 string  `json:"tier"`
	Agreed               int     `json:"agreed"`
	Declined             int     `json:"declined"`
	NonReplied           float64 `json:"nonReplied"`
	TunnelAcceptanceRate float64 `json:"tunnelAcceptanceRate"`
	Taken                int     `json:"taken"`
	Rejected             int     `json:"rejected"`
	Connected            bool    `json:"connected"`
	Active               bool    `json:"active"`
	RxBytes              int64   `json:"rxBytes"`
	TxBytes              int64   `json:"txBytes"`
	LastUnreachable      int64   `json:"lastUnreachable,omitempty"`
	LastUpdate           int64   `json:"lastUpdate,omitempty"`
	Stale                bool    `json:"stale"`
}

// PeerQualitySnapshot is the dedicated peers payload.
type PeerQualitySnapshot struct {
	PeerQualitySummary
	Peers []PeerQualityPeer `json:"peers"`
}

// ClearStaleResult reports how many expired profile files were removed.
type ClearStaleResult struct {
	Removed int `json:"removed"`
	Kept    int `json:"kept"`
}

func tunnelAttempts(agreed, declined int, nonReplied float64) float64 {
	return float64(agreed) + float64(declined) + nonReplied
}

func tunnelAcceptanceRate(agreed, declined int, nonReplied float64) float64 {
	total := tunnelAttempts(agreed, declined, nonReplied)
	if total <= 0 {
		return 0
	}
	return float64(agreed) / total
}

func recentlyUnreachable(profile PeerProfile, live bool, now time.Time) bool {
	if live || profile.LastUnreachable <= 0 {
		return false
	}
	age := now.Unix() - profile.LastUnreachable
	return age >= 0 && age <= int64(peerUnreachableWindow.Seconds())
}

// ScorePeerQuality turns observed profile and session signals into a 0–100 score and tier.
func ScorePeerQuality(profile PeerProfile, live bool, now time.Time) (int, string) {
	attempts := tunnelAttempts(profile.Agreed, profile.Declined, profile.NonReplied)
	participation := 50.0
	if attempts <= 0 {
		if live {
			participation = 72
		} else if profile.Connected {
			participation = 62
		}
	} else {
		accept := float64(profile.Agreed) / attempts
		timeoutShare := profile.NonReplied / attempts
		participation = accept*100 - timeoutShare*18
	}

	reliability := 32.0
	if profile.Connected {
		reliability += 24
	}
	if live {
		reliability += 22
	}
	if profile.Taken > 0 {
		rejectShare := float64(profile.Rejected) / float64(profile.Taken)
		if rejectShare > 1 {
			rejectShare = 1
		}
		reliability += 22 * (1 - rejectShare)
	} else {
		reliability += 10
	}
	if profile.LastUnreachable > 0 {
		age := now.Unix() - profile.LastUnreachable
		switch {
		case recentlyUnreachable(profile, live, now):
			reliability = math.Min(reliability, 18)
		case age >= 0 && age < 6*3600:
			reliability -= 10
		}
	}

	score := 0.62*participation + 0.38*reliability
	if score < 0 {
		score = 0
	}
	if score > 100 {
		score = 100
	}
	rounded := int(math.Round(score))

	if recentlyUnreachable(profile, live, now) {
		if rounded > 39 {
			rounded = 39
		}
		return rounded, "unreachable"
	}
	switch {
	case rounded >= 80:
		return rounded, "good"
	case rounded >= 60:
		return rounded, "fair"
	default:
		return rounded, "poor"
	}
}

func poolRating(score int) string {
	switch {
	case score >= 75:
		return "Good"
	case score >= 50:
		return "Fair"
	default:
		return "Poor"
	}
}

func identShort(hash string) string {
	if len(hash) <= 10 {
		return hash
	}
	return hash[:4] + "…" + hash[len(hash)-4:]
}

func matchSession(hash string, sessions []TransportSession) *TransportSession {
	if hash == "" {
		return nil
	}
	var found *TransportSession
	matches := 0
	for i := range sessions {
		abbrev := sessions[i].IdentAbbrev
		if abbrev == "" {
			continue
		}
		if strings.HasPrefix(hash, abbrev) {
			matches++
			found = &sessions[i]
		}
	}
	if matches == 1 {
		return found
	}
	if matches > 1 {
		// Prefer a unique 4-character i2pd abbreviation; collisions stay unmatched
		// unless the full hash equals the abbreviation (short test hashes).
		for i := range sessions {
			if sessions[i].IdentAbbrev != "" && sessions[i].IdentAbbrev == hash {
				return &sessions[i]
			}
		}
	}
	return nil
}

func (c *Collector) scanPeerQualityLocked(dataDir string) {
	if dataDir == "" {
		return
	}
	if !c.lastPeerQualityScan.IsZero() && time.Since(c.lastPeerQualityScan) < profileScanEvery {
		return
	}
	c.lastPeerQualityScan = time.Now()
	c.mu.Unlock()
	scanned, err := scanPeerProfileFiles(dataDir)
	c.mu.Lock()
	if err != nil {
		c.peerProfiles = nil
		c.peerProfilesSeen = true
		return
	}
	c.peerProfilesSeen = true
	c.peerProfiles = scanned
}

func (c *Collector) peerQualityLocked(now time.Time, limit int) PeerQualitySnapshot {
	if limit <= 0 || limit > peerQualityPeerCap {
		limit = peerQualityPeerCap
	}
	snap := PeerQualitySnapshot{
		Peers: []PeerQualityPeer{},
	}
	active := 0
	seenIP := map[string]struct{}{}
	for _, session := range c.activeSessions {
		if session.IP == "" {
			continue
		}
		if _, ok := seenIP[session.IP]; ok {
			continue
		}
		seenIP[session.IP] = struct{}{}
		active++
	}
	snap.ActiveSessions = active

	if !c.peerProfilesSeen && len(c.peerProfiles) == 0 {
		snap.Available = true
		snap.Reason = "Peer profiles appear after i2pd builds tunnels and writes peerProfiles/."
		return snap
	}

	peers := make([]PeerQualityPeer, 0, len(c.peerProfiles))
	var scoreSum int
	for _, item := range c.peerProfiles {
		profile := item.profile
		session := matchSession(profile.IdentHash, c.activeSessions)
		live := session != nil
		score, tier := ScorePeerQuality(profile, live, now)
		stale := profileIsStale(profile, item.modTime, now)
		peer := PeerQualityPeer{
			IdentHash:            profile.IdentHash,
			IdentShort:           identShort(profile.IdentHash),
			Score:                score,
			Tier:                 tier,
			Agreed:               profile.Agreed,
			Declined:             profile.Declined,
			NonReplied:           profile.NonReplied,
			TunnelAcceptanceRate: tunnelAcceptanceRate(profile.Agreed, profile.Declined, profile.NonReplied),
			Taken:                profile.Taken,
			Rejected:             profile.Rejected,
			Connected:            profile.Connected || live,
			Active:               live,
			LastUnreachable:      profile.LastUnreachable,
			LastUpdate:           profile.LastUpdate,
			Stale:                stale,
		}
		if session != nil {
			peer.Transport = session.Protocol
			peer.RxBytes = session.RxBytes
			peer.TxBytes = session.TxBytes
			if code := c.state.PeerCountries[session.IP]; code != "" {
				peer.Country = code
				peer.CountryName = c.countryNameLocked(code)
				c.rememberIdentCountryLocked(profile.IdentHash, code)
			}
		}
		if peer.Country == "" {
			if code := c.state.PeerIdentCountries[profile.IdentHash]; code != "" {
				peer.Country = code
				peer.CountryName = c.countryNameLocked(code)
			}
		}
		peers = append(peers, peer)
		scoreSum += score
		snap.TunnelAgreed += profile.Agreed
		snap.TunnelDeclined += profile.Declined
		snap.TunnelNonReplied += profile.NonReplied
		if stale {
			snap.StaleProfiles++
		}
		switch tier {
		case "good":
			snap.GoodCount++
		case "fair":
			snap.FairCount++
		case "unreachable":
			snap.UnreachableCount++
		default:
			snap.PoorCount++
		}
	}

	sort.Slice(peers, func(i, j int) bool {
		if peers[i].Score != peers[j].Score {
			return peers[i].Score > peers[j].Score
		}
		return peers[i].IdentHash < peers[j].IdentHash
	})

	snap.Available = true
	snap.ProfiledPeers = len(peers)
	if snap.ProfiledPeers == 0 {
		snap.Reason = "Peer profiles appear after i2pd builds tunnels and writes peerProfiles/."
		snap.Rating = ""
		return snap
	}
	snap.Score = int(math.Round(float64(scoreSum) / float64(snap.ProfiledPeers)))
	snap.Rating = poolRating(snap.Score)
	snap.TunnelAcceptanceRate = tunnelAcceptanceRate(snap.TunnelAgreed, snap.TunnelDeclined, snap.TunnelNonReplied)
	fillTierPercents(&snap.PeerQualitySummary)

	if len(peers) > limit {
		snap.Truncated = true
		peers = peers[:limit]
	}
	snap.ReturnedPeers = len(peers)
	snap.Peers = peers
	return snap
}

func fillTierPercents(sum *PeerQualitySummary) {
	total := sum.ProfiledPeers
	if total <= 0 {
		return
	}
	sum.GoodPercent = int(math.Round(float64(sum.GoodCount) * 100 / float64(total)))
	sum.FairPercent = int(math.Round(float64(sum.FairCount) * 100 / float64(total)))
	sum.PoorPercent = int(math.Round(float64(sum.PoorCount) * 100 / float64(total)))
	sum.UnreachablePercent = 100 - sum.GoodPercent - sum.FairPercent - sum.PoorPercent
	if sum.UnreachablePercent < 0 {
		sum.UnreachablePercent = 0
	}
}

func (c *Collector) countryNameLocked(code string) string {
	if name := c.state.PeerNames[code]; name != "" {
		return name
	}
	if name := countryNames[code]; name != "" {
		return name
	}
	return code
}

func (c *Collector) rememberIdentCountryLocked(ident, code string) {
	if ident == "" || code == "" {
		return
	}
	if c.state.PeerIdentCountries == nil {
		c.state.PeerIdentCountries = map[string]string{}
	}
	if _, exists := c.state.PeerIdentCountries[ident]; !exists && len(c.state.PeerIdentCountries) >= maxPeerIdentCountries {
		c.pruneIdentCountriesLocked()
	}
	c.state.PeerIdentCountries[ident] = code
	c.metricsDirty = true
}

// PeerQuality returns the current peer-quality snapshot, scanning disk if needed.
// Scans are cached for profileScanEvery so the desktop poll loop cannot force a
// full peerProfiles walk on every request and stall the metrics mutex.
func (c *Collector) PeerQuality(dataDir string, limit int) PeerQualitySnapshot {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.loadLocked()
	if dataDir != "" {
		c.scanPeerQualityLocked(dataDir)
	}
	return c.peerQualityLocked(time.Now(), limit)
}

// ClearStaleProfiles deletes expired profile-*.txt files confined to peerProfiles/.
func (c *Collector) ClearStaleProfiles(dataDir string) (ClearStaleResult, error) {
	result, err := clearStaleProfiles(dataDir, time.Now())
	if err != nil {
		return result, err
	}
	c.mu.Lock()
	c.lastPeerQualityScan = time.Time{}
	c.lastProfileScan = time.Time{}
	c.mu.Unlock()
	return result, nil
}

func peerProfilesRoot(dataDir string) (string, error) {
	if strings.TrimSpace(dataDir) == "" {
		return "", fmt.Errorf("i2pd data directory is missing")
	}
	root := filepath.Join(dataDir, "peerProfiles")
	absRoot, err := filepath.Abs(root)
	if err != nil {
		return "", err
	}
	return absRoot, nil
}

func confinedProfilePath(root, candidate string) (string, error) {
	absRoot, err := filepath.Abs(root)
	if err != nil {
		return "", err
	}
	absCandidate, err := filepath.Abs(candidate)
	if err != nil {
		return "", err
	}
	rel, err := filepath.Rel(absRoot, absCandidate)
	if err != nil {
		return "", err
	}
	if rel == "." || strings.HasPrefix(rel, "..") || filepath.IsAbs(rel) {
		return "", fmt.Errorf("path escapes peerProfiles")
	}
	if strings.Contains(rel, "..") {
		return "", fmt.Errorf("path escapes peerProfiles")
	}
	return absCandidate, nil
}

func clearStaleProfiles(dataDir string, now time.Time) (ClearStaleResult, error) {
	var result ClearStaleResult
	root, err := peerProfilesRoot(dataDir)
	if err != nil {
		return result, err
	}
	info, err := os.Lstat(root)
	if err != nil {
		if os.IsNotExist(err) {
			return result, nil
		}
		return result, err
	}
	if info.Mode()&os.ModeSymlink != 0 {
		return result, fmt.Errorf("peerProfiles must be a real directory")
	}
	if !info.IsDir() {
		return result, fmt.Errorf("peerProfiles is not a directory")
	}

	entries, err := os.ReadDir(root)
	if err != nil {
		return result, err
	}
	for _, dir := range entries {
		if !dir.IsDir() || !safeProfileDirName(dir.Name()) {
			continue
		}
		dirPath := filepath.Join(root, dir.Name())
		if _, err := confinedProfilePath(root, dirPath); err != nil {
			continue
		}
		files, err := os.ReadDir(dirPath)
		if err != nil {
			continue
		}
		for _, file := range files {
			if file.IsDir() {
				continue
			}
			hash := identHashFromProfileName(file.Name())
			if hash == "" {
				result.Kept++
				continue
			}
			path := filepath.Join(dirPath, file.Name())
			confined, err := confinedProfilePath(root, path)
			if err != nil {
				continue
			}
			fi, err := os.Lstat(confined)
			if err != nil {
				continue
			}
			if fi.Mode()&os.ModeSymlink != 0 {
				result.Kept++
				continue
			}
			raw, err := os.ReadFile(confined)
			if err != nil {
				result.Kept++
				continue
			}
			profile := parsePeerProfile(string(raw), hash, confined)
			if !profileIsStale(profile, fi.ModTime(), now) {
				result.Kept++
				continue
			}
			if err := os.Remove(confined); err != nil {
				result.Kept++
				continue
			}
			result.Removed++
		}
	}
	return result, nil
}
