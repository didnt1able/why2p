package torrents

import (
	"crypto/sha256"
	"encoding/base32"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

const (
	prioSkip   = "skip"
	prioLow    = "low"
	prioNormal = "normal"
	prioHigh   = "high"
)

// FileInfo is one torrent file with live completion and priority.
type FileInfo struct {
	Index     int     `json:"index"`
	Path      string  `json:"path"`
	Size      int64   `json:"size"`
	Completed int64   `json:"completed"`
	Progress  float64 `json:"progress"`
	Priority  string  `json:"priority"`
}

// PeerInfo is one connected I2P peer.
type PeerInfo struct {
	Dest         string  `json:"dest"`
	Client       string  `json:"client"`
	PeerID       string  `json:"peerId"`
	Progress     float64 `json:"progress"`
	Direction    string  `json:"direction"`
	RxBytes      int64   `json:"rxBytes"`
	TxBytes      int64   `json:"txBytes"`
	RxRate       int64   `json:"rxRate"`
	TxRate       int64   `json:"txRate"`
	Choked       bool    `json:"choked"`
	Interested   bool    `json:"interested"`
	AmChoked     bool    `json:"amChoked"`
	AmInterested bool    `json:"amInterested"`
}

// PieceInfo is a compact piece completion summary.
type PieceInfo struct {
	Count             int    `json:"count"`
	PieceLength       int64  `json:"pieceLength"`
	Have              int    `json:"have"`
	Bitfield          string `json:"bitfield"`
	Availability      []int  `json:"availability,omitempty"`
	ActivePieces      []int  `json:"activePieces"`
	DownloadingPieces []int  `json:"downloadingPieces"`
}

// SessionStats is the global torrents footer snapshot.
type SessionStats struct {
	DownSpeed   int64  `json:"downSpeed"`
	UpSpeed     int64  `json:"upSpeed"`
	Peers       int    `json:"peers"`
	Active      int    `json:"active"`
	Total       int    `json:"total"`
	FreeSpace   int64  `json:"freeSpace"`
	DownloadDir string `json:"downloadDir"`
	Limits      Limits `json:"limits"`
}

func defaultPriorities(n int) []string {
	out := make([]string, n)
	for i := range out {
		out[i] = prioNormal
	}
	return out
}

func normalizePriority(raw string) (string, error) {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case prioSkip, "0", "off", "none":
		return prioSkip, nil
	case prioLow, "1":
		return prioLow, nil
	case "", prioNormal, "4":
		return prioNormal, nil
	case prioHigh, "6", "7":
		return prioHigh, nil
	default:
		return "", fmt.Errorf("priority must be skip, low, normal, or high")
	}
}

func (it *item) cacheMeta(meta *Meta) {
	if meta == nil {
		return
	}
	it.metaCache = meta
	it.PieceLength = meta.PieceLength
	it.FileSizes = make([]int64, len(meta.Files))
	for i, file := range meta.Files {
		it.FileSizes[i] = file.Length
	}
	it.rebuildWantLocked()
}

func (it *item) rebuildWantLocked() {
	if it.PieceLength <= 0 || len(it.FileSizes) == 0 || len(it.Have) == 0 {
		it.pieceWant = nil
		return
	}
	meta := it.metaCache
	if meta == nil {
		meta = &Meta{PieceLength: it.PieceLength, Total: it.Size, Pieces: make([][20]byte, len(it.Have))}
		for _, size := range it.FileSizes {
			meta.Files = append(meta.Files, FileEntry{Length: size})
		}
	}
	it.pieceWant = make([]bool, len(it.Have))
	score := make([]int, len(it.Have))
	indexPieces(meta, it.FilePriority, score, it.pieceWant)
}

func (it *item) wantedComplete() bool {
	if len(it.Have) == 0 {
		return false
	}
	if it.PieceLength <= 0 || len(it.FileSizes) == 0 {
		return allHave(it.Have)
	}
	if len(it.pieceWant) != len(it.Have) {
		it.rebuildWantLocked()
	}
	for i, ok := range it.Have {
		if !ok && i < len(it.pieceWant) && it.pieceWant[i] {
			return false
		}
	}
	return true
}

func firstNonEmpty(values ...string) string {
	for _, v := range values {
		if strings.TrimSpace(v) != "" {
			return v
		}
	}
	return ""
}

func (it *item) refreshLiveStats() {
	if it.DownSpeed > 0 && it.Size > 0 && it.Progress < 100 {
		left := it.Size - it.Downloaded
		if left < 0 {
			left = int64(float64(it.Size) * (100 - it.Progress) / 100)
		}
		it.ETA = left / it.DownSpeed
	} else if it.Progress >= 100 {
		it.ETA = 0
	} else {
		it.ETA = -1
	}
}

func (m *Manager) applyLimitersLocked() {
	m.downLim.SetRate(m.limits.activeDown())
	m.upLim.SetRate(m.limits.activeUp())
}

func (m *Manager) GlobalLimits() Limits {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.limits
}

func (m *Manager) SetGlobalLimits(lim Limits) error {
	if lim.DownLimit < 0 || lim.UpLimit < 0 || lim.AltDownLimit < 0 || lim.AltUpLimit < 0 {
		return fmt.Errorf("speed limits cannot be negative")
	}
	m.mu.Lock()
	m.limits = lim
	m.applyLimitersLocked()
	err := m.saveLocked()
	m.mu.Unlock()
	m.ping()
	return err
}

func (m *Manager) SetAltLimits(on bool) error {
	m.mu.Lock()
	m.limits.AltEnabled = on
	m.applyLimitersLocked()
	err := m.saveLocked()
	m.mu.Unlock()
	m.ping()
	return err
}

func (m *Manager) SessionStats() SessionStats {
	m.mu.Lock()
	defer m.mu.Unlock()
	st := SessionStats{
		DownloadDir: m.downloadDir,
		Limits:      m.limits,
		Total:       len(m.items),
		FreeSpace:   freeSpace(m.downloadDir),
	}
	for _, it := range m.items {
		st.DownSpeed += it.DownSpeed
		st.UpSpeed += it.UpSpeed
		st.Peers += it.Peers
		if it.State != "paused" && it.State != "queued" {
			st.Active++
		}
	}
	return st
}

func freeSpace(path string) int64 {
	if path == "" {
		return 0
	}
	var st syscall.Statfs_t
	if err := syscall.Statfs(path, &st); err != nil {
		return 0
	}
	return int64(st.Bavail) * int64(st.Bsize)
}

func (m *Manager) loadMeta(it *item) (*Meta, error) {
	if it == nil {
		return nil, fmt.Errorf("torrent metadata is not available yet")
	}
	if it.metaCache != nil {
		return it.metaCache, nil
	}
	if strings.TrimSpace(it.TorrentFile) == "" {
		return nil, fmt.Errorf("torrent metadata is not available yet")
	}
	raw, err := os.ReadFile(it.TorrentFile)
	if err != nil {
		return nil, fmt.Errorf("torrent metadata is not available yet")
	}
	return Parse(raw)
}

func (m *Manager) cachedMeta(id string) (*Meta, []bool, []string, error) {
	m.mu.Lock()
	it := m.byID(id)
	if it == nil {
		m.mu.Unlock()
		return nil, nil, nil, fmt.Errorf("torrent not found")
	}
	meta := it.metaCache
	have := append([]bool(nil), it.Have...)
	prio := append([]string(nil), it.FilePriority...)
	path := it.TorrentFile
	sw := m.swarms[id]
	m.mu.Unlock()
	if sw != nil {
		sw.mu.Lock()
		if sw.meta != nil {
			meta = sw.meta
		}
		if len(sw.have) > 0 {
			have = append([]bool(nil), sw.have...)
		}
		sw.mu.Unlock()
	}
	if meta == nil {
		if strings.TrimSpace(path) == "" {
			return nil, have, prio, fmt.Errorf("torrent metadata is not available yet")
		}
		raw, err := os.ReadFile(path)
		if err != nil {
			return nil, have, prio, fmt.Errorf("torrent metadata is not available yet")
		}
		parsed, err := Parse(raw)
		if err != nil {
			return nil, have, prio, err
		}
		meta = parsed
		m.mu.Lock()
		if current := m.byID(id); current != nil && current.metaCache == nil {
			current.cacheMeta(meta)
		}
		m.mu.Unlock()
	}
	return meta, have, prio, nil
}

func (m *Manager) Files(id string) ([]FileInfo, error) {
	meta, have, prio, err := m.cachedMeta(id)
	if err != nil {
		return nil, err
	}
	if len(prio) != len(meta.Files) {
		prio = defaultPriorities(len(meta.Files))
	}
	out := make([]FileInfo, 0, len(meta.Files))
	var offset int64
	for i, file := range meta.Files {
		done := fileCompleted(meta, have, offset, file.Length)
		progress := 0.0
		if file.Length > 0 {
			progress = float64(done) * 100 / float64(file.Length)
		} else {
			progress = 100
		}
		out = append(out, FileInfo{
			Index:     i,
			Path:      file.Path,
			Size:      file.Length,
			Completed: done,
			Progress:  progress,
			Priority:  prio[i],
		})
		offset += file.Length
	}
	return out, nil
}

func fileCompleted(meta *Meta, have []bool, offset, length int64) int64 {
	if meta == nil || length <= 0 {
		return 0
	}
	end := offset + length
	first := int(offset / meta.PieceLength)
	last := int((end - 1) / meta.PieceLength)
	if first < 0 {
		first = 0
	}
	if last >= len(meta.Pieces) {
		last = len(meta.Pieces) - 1
	}
	var done int64
	for i := first; i <= last; i++ {
		start := int64(i) * meta.PieceLength
		stop := start + int64(pieceLength(meta, i))
		if stop <= offset || start >= end {
			continue
		}
		if i < len(have) && have[i] {
			lo := start
			if lo < offset {
				lo = offset
			}
			hi := stop
			if hi > end {
				hi = end
			}
			done += hi - lo
		}
	}
	if done > length {
		return length
	}
	return done
}

func (m *Manager) SetFilePriority(id string, index int, priority string) error {
	prio, err := normalizePriority(priority)
	if err != nil {
		return err
	}
	m.mu.Lock()
	it := m.byID(id)
	if it == nil {
		m.mu.Unlock()
		return fmt.Errorf("torrent not found")
	}
	meta, err := m.loadMeta(it)
	if err != nil {
		m.mu.Unlock()
		return err
	}
	if it.metaCache == nil {
		it.cacheMeta(meta)
	}
	if index < 0 || index >= len(meta.Files) {
		m.mu.Unlock()
		return fmt.Errorf("file index out of range")
	}
	if len(it.FilePriority) != len(meta.Files) {
		it.FilePriority = defaultPriorities(len(meta.Files))
	}
	it.FilePriority[index] = prio
	it.rebuildWantLocked()
	it.Updated = time.Now().Unix()
	sw := m.swarms[id]
	err = m.saveLocked()
	m.mu.Unlock()
	if sw != nil {
		sw.setPriorities(itPriorityCopy(m, id))
	}
	m.ping()
	return err
}

func itPriorityCopy(m *Manager, id string) []string {
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		return nil
	}
	return append([]string(nil), it.FilePriority...)
}

func (m *Manager) Peers(id string) ([]PeerInfo, error) {
	m.mu.Lock()
	it := m.byID(id)
	sw := m.swarms[id]
	m.mu.Unlock()
	if it == nil {
		return nil, fmt.Errorf("torrent not found")
	}
	if sw == nil {
		return []PeerInfo{}, nil
	}
	return sw.peerInfos(), nil
}

func (m *Manager) Trackers(id string) ([]TrackerStat, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		return nil, fmt.Errorf("torrent not found")
	}
	return it.trackerSnapshot(), nil
}

func (it *item) trackerSnapshot() []TrackerStat {
	byURL := map[string]TrackerStat{}
	for _, st := range it.TrackerStats {
		byURL[st.URL] = st
	}
	out := make([]TrackerStat, 0, len(it.Trackers))
	for _, url := range it.Trackers {
		st, ok := byURL[url]
		if !ok {
			st = TrackerStat{URL: url, Status: "idle"}
		}
		if st.URL == "" {
			st.URL = url
		}
		out = append(out, st)
	}
	return out
}

func (m *Manager) AddTracker(id, raw string) error {
	raw = strings.TrimSpace(raw)
	if err := ValidateTracker(raw); err != nil {
		return err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		return fmt.Errorf("torrent not found")
	}
	for _, existing := range it.Trackers {
		if existing == raw {
			return nil
		}
	}
	it.Trackers = append(it.Trackers, raw)
	if it.Tracker == "" {
		it.Tracker = raw
	}
	it.ForceAnnounce = true
	it.Updated = time.Now().Unix()
	m.ping()
	return m.saveLocked()
}

func (m *Manager) RemoveTracker(id, raw string) error {
	raw = strings.TrimSpace(raw)
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		return fmt.Errorf("torrent not found")
	}
	keep := it.Trackers[:0]
	found := false
	for _, existing := range it.Trackers {
		if existing == raw {
			found = true
			continue
		}
		keep = append(keep, existing)
	}
	if !found {
		return fmt.Errorf("tracker not found")
	}
	it.Trackers = append([]string(nil), keep...)
	stats := it.TrackerStats[:0]
	for _, st := range it.TrackerStats {
		if st.URL != raw {
			stats = append(stats, st)
		}
	}
	it.TrackerStats = append([]TrackerStat(nil), stats...)
	if len(it.Trackers) > 0 {
		it.Tracker = it.Trackers[0]
	} else {
		it.Tracker = ""
	}
	it.Updated = time.Now().Unix()
	m.ping()
	return m.saveLocked()
}

func (m *Manager) Reannounce(id string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		return fmt.Errorf("torrent not found")
	}
	it.ForceAnnounce = true
	delete(m.announced, id)
	m.ping()
	return nil
}

func (m *Manager) Pieces(id string) (PieceInfo, error) {
	return m.pieces(id, true)
}

// PieceSummary is the compact piece payload used by torrent detail polls.
// The per-piece availability vector is omitted because the UI never reads it
// and large torrents would otherwise serialize tens of thousands of integers.
func (m *Manager) PieceSummary(id string) (PieceInfo, error) {
	return m.pieces(id, false)
}

func (m *Manager) pieces(id string, includeAvailability bool) (PieceInfo, error) {
	m.mu.Lock()
	it := m.byID(id)
	sw := m.swarms[id]
	have := []bool(nil)
	if it != nil {
		have = append([]bool(nil), it.Have...)
	}
	m.mu.Unlock()
	if it == nil {
		return PieceInfo{}, fmt.Errorf("torrent not found")
	}
	info := PieceInfo{
		Bitfield:          "",
		ActivePieces:      []int{},
		DownloadingPieces: []int{},
	}
	if sw != nil {
		sw.mu.Lock()
		if sw.meta != nil {
			info.Count = len(sw.meta.Pieces)
			info.PieceLength = sw.meta.PieceLength
		}
		if len(sw.have) > 0 {
			have = sw.have
		}
		if includeAvailability {
			info.Availability = sw.availabilityLocked()
		}
		active := sw.activePiecesLocked()
		info.ActivePieces = active
		info.DownloadingPieces = append([]int(nil), active...)
		info.Have = 0
		for _, ok := range have {
			if ok {
				info.Have++
			}
		}
		info.Bitfield = encodeBitfield(have)
		sw.mu.Unlock()
		return info, nil
	}
	if info.Count == 0 {
		if meta, _, _, err := m.cachedMeta(id); err == nil {
			info.Count = len(meta.Pieces)
			info.PieceLength = meta.PieceLength
			if len(have) != info.Count {
				have = make([]bool, info.Count)
			}
		}
	}
	info.Have = 0
	for _, ok := range have {
		if ok {
			info.Have++
		}
	}
	info.Bitfield = encodeBitfield(have)
	return info, nil
}

func encodeBitfield(have []bool) string {
	if len(have) == 0 {
		return ""
	}
	bits := make([]byte, (len(have)+7)/8)
	for i, ok := range have {
		if ok {
			bits[i/8] |= 1 << (7 - uint(i%8))
		}
	}
	return hex.EncodeToString(bits)
}

func decodeBitfield(raw string, n int) []bool {
	if n <= 0 {
		return nil
	}
	out := make([]bool, n)
	bits, err := hex.DecodeString(raw)
	if err != nil {
		return out
	}
	for i := 0; i < n; i++ {
		if i/8 < len(bits) && bits[i/8]&(1<<(7-uint(i%8))) != 0 {
			out[i] = true
		}
	}
	return out
}

func (m *Manager) Recheck(id string) error {
	m.mu.Lock()
	it := m.byID(id)
	if it == nil {
		m.mu.Unlock()
		return fmt.Errorf("torrent not found")
	}
	prev := it.State
	it.State = "checking"
	it.Error = ""
	sw := m.swarms[id]
	save := it.SavePath
	seedOnly := it.SeedOnly
	path := it.TorrentFile
	m.mu.Unlock()

	restore := func(err error) error {
		m.mu.Lock()
		if it := m.byID(id); it != nil && it.State == "checking" {
			it.State = prev
			if err != nil {
				it.Error = err.Error()
			}
			it.Updated = time.Now().Unix()
			m.dirty = true
		}
		m.mu.Unlock()
		m.ping()
		return err
	}
	if path == "" {
		return restore(fmt.Errorf("torrent metadata is not available yet"))
	}
	blob, err := os.ReadFile(path)
	if err != nil {
		return restore(err)
	}
	meta, err := Parse(blob)
	if err != nil {
		return restore(err)
	}
	m.mu.Lock()
	confineRoot := m.downloadDir
	if current := m.byID(id); current != nil {
		confineRoot = m.confineRootLocked(current)
	}
	m.mu.Unlock()
	store, err := openStorage(meta, save, false, seedOnly, confineRoot)
	if err != nil {
		return restore(err)
	}
	defer store.Close()
	have := make([]bool, len(meta.Pieces))
	for i := range meta.Pieces {
		n := pieceLength(meta, i)
		data, readErr := store.ReadAt(int64(i)*meta.PieceLength, n)
		if readErr == nil && checkPiece(meta, i, data) {
			have[i] = true
		}
	}
	if sw != nil {
		sw.applyHave(have)
	}
	m.mu.Lock()
	it = m.byID(id)
	if it != nil {
		it.Have = have
		it.recompute()
		if it.Progress >= 100 {
			if prev == "paused" {
				it.State = "paused"
			} else {
				it.State = "seeding"
			}
		} else if prev == "paused" {
			it.State = "paused"
		} else {
			it.State = "downloading"
		}
		it.Updated = time.Now().Unix()
		if err := m.saveLocked(); err != nil {
			m.mu.Unlock()
			return err
		}
	}
	m.mu.Unlock()
	m.ping()
	return nil
}

func (m *Manager) SetTorrentLimits(id string, down, up int64, seedRatio float64, sequential bool) error {
	if down < 0 || up < 0 || seedRatio < 0 {
		return fmt.Errorf("limits cannot be negative")
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		return fmt.Errorf("torrent not found")
	}
	it.DownLimit = down
	it.UpLimit = up
	it.SeedRatio = seedRatio
	it.Sequential = sequential
	it.Updated = time.Now().Unix()
	if sw := m.swarms[id]; sw != nil {
		sw.setSequential(sequential)
		sw.setRateLimits(down, up)
	}
	m.ping()
	return m.saveLocked()
}

func (m *Manager) SetCategory(id, category string, tags []string) error {
	category = strings.TrimSpace(category)
	if category == "" {
		category = "Uncategorized"
	}
	clean := make([]string, 0, len(tags))
	seen := map[string]bool{}
	for _, tag := range tags {
		tag = strings.TrimSpace(tag)
		if tag == "" || seen[tag] {
			continue
		}
		seen[tag] = true
		clean = append(clean, tag)
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		return fmt.Errorf("torrent not found")
	}
	it.Category = category
	it.Tags = clean
	it.Updated = time.Now().Unix()
	m.ping()
	return m.saveLocked()
}

func (m *Manager) waitDownload(id string, n int) {
	m.downLim.Wait(n)
	m.mu.Lock()
	it := m.byID(id)
	var lim int64
	if it != nil {
		lim = it.DownLimit
	}
	sw := m.swarms[id]
	m.mu.Unlock()
	if lim > 0 && sw != nil {
		sw.downLim.Wait(n)
	}
}

func (m *Manager) waitUpload(id string, n int) {
	m.upLim.Wait(n)
	m.mu.Lock()
	it := m.byID(id)
	var lim int64
	if it != nil {
		lim = it.UpLimit
	}
	sw := m.swarms[id]
	m.mu.Unlock()
	if lim > 0 && sw != nil {
		sw.upLim.Wait(n)
	}
}

func destB32(dest string) string {
	dest = strings.TrimSpace(dest)
	if dest == "" {
		return dest
	}
	low := strings.ToLower(dest)
	if strings.HasSuffix(low, ".b32.i2p") {
		return dest
	}
	host := dest
	if strings.HasSuffix(low, ".i2p") {
		host = dest[:len(dest)-4]
	}
	raw, err := decodeI2PBase64(host)
	if err != nil || len(raw) < 387 {
		if strings.HasSuffix(low, ".i2p") {
			return dest
		}
		return dest
	}
	sum := sha256.Sum256(raw)
	enc := base32.StdEncoding.WithPadding(base32.NoPadding).EncodeToString(sum[:])
	return strings.ToLower(enc) + ".b32.i2p"
}

func peerClientName(id [20]byte) string {
	if id[0] == '-' && id[7] == '-' {
		code := string(id[1:3])
		ver := string(id[3:7])
		name := azureusClient(code)
		return strings.TrimSpace(name + " " + prettyPeerVersion(ver))
	}
	if id[0] == 'M' && id[1] == '-' {
		return "BitTorrent " + string(id[3:4]) + "." + string(id[4:6])
	}
	text := strings.TrimRight(string(id[:]), "\x00")
	if text == "" {
		return "Unknown"
	}
	return text
}

func azureusClient(code string) string {
	switch code {
	case "qB":
		return "qBittorrent"
	case "TR":
		return "Transmission"
	case "UT":
		return "µTorrent"
	case "LT":
		return "libtorrent"
	case "DE":
		return "Deluge"
	case "BI":
		return "BiglyBT"
	case "AZ":
		return "Vuze"
	case "ID":
		return "I2P Desktop"
	case "WW":
		return "WebTorrent"
	case "QD":
		return "QQDownload"
	case "XL":
		return "Xunlei"
	default:
		return code
	}
}

func prettyPeerVersion(ver string) string {
	ver = strings.TrimLeft(ver, "0")
	if ver == "" {
		return "0"
	}
	if len(ver) == 4 {
		return ver[:1] + "." + ver[1:2] + "." + ver[2:]
	}
	return ver
}

func pieceWanted(meta *Meta, priorities []string, index int) bool {
	if meta == nil || index < 0 || index >= len(meta.Pieces) {
		return false
	}
	if len(priorities) == 0 || len(meta.Files) == 0 {
		return true
	}
	start := int64(index) * meta.PieceLength
	end := start + int64(pieceLength(meta, index))
	var offset int64
	anyWanted := false
	anyFile := false
	for i, file := range meta.Files {
		fileEnd := offset + file.Length
		if fileEnd > start && offset < end {
			anyFile = true
			prio := prioNormal
			if i < len(priorities) && priorities[i] != "" {
				prio = priorities[i]
			}
			if prio != prioSkip {
				anyWanted = true
				break
			}
		}
		offset = fileEnd
	}
	if !anyFile {
		return true
	}
	return anyWanted
}

func piecePriorityScore(meta *Meta, priorities []string, index int) int {
	if meta == nil {
		return 0
	}
	start := int64(index) * meta.PieceLength
	end := start + int64(pieceLength(meta, index))
	best := 0
	var offset int64
	for i, file := range meta.Files {
		fileEnd := offset + file.Length
		if fileEnd > start && offset < end {
			prio := prioNormal
			if i < len(priorities) && priorities[i] != "" {
				prio = priorities[i]
			}
			score := 2
			switch prio {
			case prioSkip:
				score = 0
			case prioLow:
				score = 1
			case prioHigh:
				score = 3
			}
			if score > best {
				best = score
			}
		}
		offset = fileEnd
	}
	return best
}

func savePathJoin(save, rel string) string {
	if rel == "" {
		return save
	}
	return filepath.Join(save, rel)
}
