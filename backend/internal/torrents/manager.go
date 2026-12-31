package torrents

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type Record struct {
	ID                string   `json:"id"`
	Name              string   `json:"name"`
	InfoHash          string   `json:"infoHash"`
	Size              int64    `json:"size"`
	Progress          float64  `json:"progress"`
	DownSpeed         int64    `json:"downSpeed"`
	UpSpeed           int64    `json:"upSpeed"`
	Ratio             float64  `json:"ratio"`
	Peers             int      `json:"peers"`
	Seeds             int      `json:"seeds"`
	ETA               int64    `json:"eta"`
	Availability      float64  `json:"availability"`
	Tracker           string   `json:"tracker"`
	State             string   `json:"state"`
	Error             string   `json:"error,omitempty"`
	SavePath          string   `json:"savePath"`
	Private           bool     `json:"private"`
	Magnet            string   `json:"magnet,omitempty"`
	MetainfoAvailable bool     `json:"metainfoAvailable"`
	Category          string   `json:"category,omitempty"`
	Tags              []string `json:"tags,omitempty"`
	DownLimit         int64    `json:"downLimit"`
	UpLimit           int64    `json:"upLimit"`
	SeedRatio         float64  `json:"seedRatio"`
	Sequential        bool     `json:"sequential"`
	Added             int64    `json:"added"`
	Downloaded        int64    `json:"downloaded"`
	Uploaded          int64    `json:"uploaded"`
}

type TrackerStat struct {
	URL          string `json:"url"`
	Status       string `json:"status"`
	LastAnnounce int64  `json:"lastAnnounce"`
	NextAnnounce int64  `json:"nextAnnounce"`
	Seeders      int    `json:"seeders"`
	Leechers     int    `json:"leechers"`
	Peers        int    `json:"peers"`
	Error        string `json:"error,omitempty"`
}

type item struct {
	Record
	Trackers      []string      `json:"trackers"`
	Magnet        string        `json:"magnet,omitempty"`
	TorrentFile   string        `json:"torrentFile,omitempty"`
	Have          []bool        `json:"have,omitempty"`
	HaveBits      string        `json:"haveBits,omitempty"`
	HaveCount     int           `json:"haveCount,omitempty"`
	SeedOnly      bool          `json:"seedOnly,omitempty"`
	ConfineRoot   string        `json:"confineRoot,omitempty"`
	Updated       int64         `json:"updated"`
	FilePriority  []string      `json:"filePriority,omitempty"`
	TrackerStats  []TrackerStat `json:"trackerStats,omitempty"`
	ForceAnnounce bool          `json:"-"`
	PieceLength   int64         `json:"pieceLength,omitempty"`
	FileSizes     []int64       `json:"fileSizes,omitempty"`
	pieceWant     []bool        `json:"-"`
	metaCache     *Meta         `json:"-"`
}

type store struct {
	DownloadDir string `json:"downloadDir"`
	PeerID      string `json:"peerId,omitempty"`
	SAMDest     string `json:"samDest,omitempty"`
	Limits      Limits `json:"limits"`
	Torrents    []item `json:"torrents"`
}

type Endpoints struct {
	SAM          string
	Proxy        string
	SAMEnabled   bool
	ProxyEnabled bool
}

type Options struct {
	DownloadDir string
	Endpoints   func() Endpoints
	Dial        func(ctx context.Context, destination string) error
	Announce    func(ctx context.Context, tracker string, q url.Values) ([]string, error)
}

type Manager struct {
	mu          sync.Mutex
	dir         string
	downloadDir string
	items       []*item
	opt         Options
	cancel      context.CancelFunc
	updates     chan struct{}
	ctx         context.Context
	peer        [20]byte
	samDest     string
	session     *Session
	accepting   bool
	swarms      map[string]*swarm
	announced   map[string]time.Time
	completed   map[string]bool
	limits      Limits
	downLim     Limiter
	upLim       Limiter
	wg          sync.WaitGroup
	stopped     bool
	dirty       bool
	lastSave    time.Time
	installing  chan struct{}
	writeMu     sync.Mutex
}

const (
	stateSaveEvery    = 15 * time.Second
	maxConcurrentHash = 2
	persistLoopEvery  = 2 * time.Second
)

func New(dir string, opt Options) *Manager {
	if opt.DownloadDir == "" {
		opt.DownloadDir = DefaultDownloadDir()
	}
	if opt.Announce == nil {
		opt.Announce = func(ctx context.Context, tracker string, q url.Values) ([]string, error) {
			proxy := ""
			if opt.Endpoints != nil {
				ep := opt.Endpoints()
				if ep.ProxyEnabled {
					proxy = ep.Proxy
				}
			}
			return Announce(ctx, proxy, tracker, q)
		}
	}
	var peer [20]byte
	copy(peer[:8], []byte("-ID1000-"))
	_, _ = rand.Read(peer[8:])
	return &Manager{
		dir:         dir,
		downloadDir: opt.DownloadDir,
		opt:         opt,
		updates:     make(chan struct{}, 1),
		peer:        peer,
		swarms:      map[string]*swarm{},
		announced:   map[string]time.Time{},
		completed:   map[string]bool{},
		installing:  make(chan struct{}, maxConcurrentHash),
	}
}

func DefaultDownloadDir() string {
	if v := strings.TrimSpace(os.Getenv("WHY2P_DOWNLOADS_DIR")); v != "" {
		return v
	}
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		return "I2P-Torrents"
	}
	return filepath.Join(home, "Downloads", "I2P-Torrents")
}

func (m *Manager) Updates() <-chan struct{} { return m.updates }

func (m *Manager) DownloadDir() string {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.downloadDir
}

func (m *Manager) Load() error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := os.MkdirAll(m.dir, 0o700); err != nil {
		return err
	}
	raw, err := os.ReadFile(m.statePath())
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	var st store
	if err := json.Unmarshal(raw, &st); err != nil {
		return err
	}
	if st.DownloadDir != "" {
		m.downloadDir = st.DownloadDir
	}
	if st.PeerID != "" {
		if raw, err := hex.DecodeString(st.PeerID); err == nil && len(raw) == 20 {
			copy(m.peer[:], raw)
		}
	}
	m.samDest = st.SAMDest
	m.limits = st.Limits
	m.applyLimitersLocked()
	m.items = nil
	for i := range st.Torrents {
		item := st.Torrents[i]
		if item.Added == 0 {
			item.Added = item.Updated
		}
		if item.Category == "" {
			item.Category = "Uncategorized"
		}
		if item.ConfineRoot == "" {
			item.ConfineRoot = m.migrateConfineRootLocked(&item)
		}
		item.restoreHave()
		m.items = append(m.items, &item)
	}
	return nil
}

func (m *Manager) Start() {
	m.mu.Lock()
	if m.cancel != nil {
		m.mu.Unlock()
		return
	}
	ctx, cancel := context.WithCancel(context.Background())
	m.cancel = cancel
	m.ctx = ctx
	m.stopped = false
	m.wg.Add(2)
	m.mu.Unlock()
	_ = os.MkdirAll(m.DownloadDir(), 0o755)
	go func() {
		defer m.wg.Done()
		m.loop(ctx)
	}()
	go func() {
		defer m.wg.Done()
		m.persistLoop(ctx)
	}()
}

func (m *Manager) Stop() {
	m.mu.Lock()
	if m.cancel != nil {
		m.cancel()
		m.cancel = nil
	}
	m.stopped = true
	sess := m.session
	m.session = nil
	m.accepting = false
	swarms := make([]*swarm, 0, len(m.swarms))
	for _, sw := range m.swarms {
		swarms = append(swarms, sw)
	}
	m.swarms = map[string]*swarm{}
	m.mu.Unlock()
	if sess != nil {
		_ = sess.Close()
	}
	for _, sw := range swarms {
		sw.close()
	}
	done := make(chan struct{})
	go func() {
		m.wg.Wait()
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
	}
	_ = m.saveNow()
}

func (m *Manager) persistLoop(ctx context.Context) {
	tick := time.NewTicker(persistLoopEvery)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			m.flushIfDue()
		}
	}
}

func (m *Manager) acquireInstall() bool {
	if m.installing == nil {
		return true
	}
	select {
	case m.installing <- struct{}{}:
		m.mu.Lock()
		stopped := m.stopped
		m.mu.Unlock()
		if stopped {
			m.releaseInstall()
			return false
		}
		return true
	case <-time.After(30 * time.Second):
		return true
	}
}

func (m *Manager) releaseInstall() {
	if m.installing == nil {
		return
	}
	select {
	case <-m.installing:
	default:
	}
}

func (m *Manager) spawn(fn func()) bool {
	m.mu.Lock()
	if m.stopped || m.cancel == nil {
		m.mu.Unlock()
		return false
	}
	m.wg.Add(1)
	m.mu.Unlock()
	go func() {
		defer m.wg.Done()
		fn()
	}()
	return true
}

func (m *Manager) List() []Record {
	m.mu.Lock()
	type pair struct {
		rec Record
		sw  *swarm
	}
	rows := make([]pair, 0, len(m.items))
	for _, it := range m.items {
		rows = append(rows, pair{rec: it.public(), sw: m.swarms[it.ID]})
	}
	m.mu.Unlock()
	out := make([]Record, 0, len(rows))
	for _, row := range rows {
		rec := row.rec
		if row.sw != nil {
			seeds, avail, peers := row.sw.liveCounts()
			if peers > 0 {
				rec.Peers = peers
			}
			rec.Seeds = seeds
			rec.Availability = avail
		}
		out = append(out, rec)
	}
	return out
}

func (m *Manager) SetDownloadDir(path string) error {
	if strings.TrimSpace(path) == "" {
		return errors.New("download directory is empty")
	}
	if err := os.MkdirAll(path, 0o755); err != nil {
		return err
	}
	m.mu.Lock()
	m.downloadDir = path
	raw, err := m.encodeStateLocked()
	m.mu.Unlock()
	if err == nil {
		err = m.writeState(raw)
	}
	m.ping()
	return err
}

func (m *Manager) AddBytes(data []byte) (Record, error) {
	meta, err := Parse(data)
	if err != nil {
		return Record{}, err
	}
	if err := m.requireI2PTrackers(meta.Trackers()); err != nil {
		return Record{}, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if existing := m.byHash(meta.InfoHash); existing != nil {
		return existing.public(), nil
	}
	if err := os.MkdirAll(m.dir, 0o700); err != nil {
		return Record{}, err
	}
	id := hex.EncodeToString(meta.InfoHash[:6])
	torrentPath := filepath.Join(m.dir, id+".torrent")
	if err := os.WriteFile(torrentPath, data, 0o600); err != nil {
		return Record{}, err
	}
	if err := os.MkdirAll(m.downloadDir, 0o755); err != nil {
		return Record{}, err
	}
	savePath, err := confinedInside(m.downloadDir, filepath.Join(m.downloadDir, safeName(meta.Name)))
	if err != nil {
		return Record{}, err
	}
	it := &item{
		Record: Record{
			ID:       id,
			Name:     meta.Name,
			InfoHash: hex.EncodeToString(meta.InfoHash[:]),
			Size:     meta.Total,
			Tracker:  meta.Trackers()[0],
			State:    "downloading",
			SavePath: savePath,
			Private:  meta.Private,
			Category: "Uncategorized",
			Added:    time.Now().Unix(),
			ETA:      -1,
		},
		Trackers:     meta.Trackers(),
		TorrentFile:  torrentPath,
		Have:         make([]bool, len(meta.Pieces)),
		FilePriority: defaultPriorities(len(meta.Files)),
		ConfineRoot:  m.downloadDir,
		Updated:      time.Now().Unix(),
	}
	it.cacheMeta(meta)
	m.items = append(m.items, it)
	if err := m.saveLocked(); err != nil {
		return Record{}, err
	}
	m.ping()
	return it.public(), nil
}

func (m *Manager) AddMagnet(uri string) (Record, error) {
	hash, name, trackers, err := parseMagnet(uri)
	if err != nil {
		return Record{}, err
	}
	if err := m.requireI2PTrackers(trackers); err != nil {
		return Record{}, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if existing := m.byHash(hash); existing != nil {
		return existing.public(), nil
	}
	if err := os.MkdirAll(m.downloadDir, 0o755); err != nil {
		return Record{}, err
	}
	id := hex.EncodeToString(hash[:6])
	display := name
	if display == "" {
		display = id
	}
	savePath, err := confinedInside(m.downloadDir, filepath.Join(m.downloadDir, safeName(display)))
	if err != nil {
		return Record{}, err
	}
	it := &item{
		Record: Record{
			ID:       id,
			Name:     display,
			InfoHash: hex.EncodeToString(hash[:]),
			Tracker:  trackers[0],
			State:    "checking",
			SavePath: savePath,
			Private:  true,
			Category: "Uncategorized",
			Added:    time.Now().Unix(),
			ETA:      -1,
		},
		Trackers:    trackers,
		Magnet:      uri,
		ConfineRoot: m.downloadDir,
		Updated:     time.Now().Unix(),
	}
	m.items = append(m.items, it)
	if err := m.saveLocked(); err != nil {
		return Record{}, err
	}
	m.ping()
	return it.public(), nil
}

func (m *Manager) Create(root string, trackers []string, out string, seed bool) (Record, error) {
	raw, hash, err := Build(root, trackers, 0)
	if err != nil {
		return Record{}, err
	}
	if out == "" {
		out = root + ".torrent"
	}
	if err := os.MkdirAll(filepath.Dir(out), 0o755); err != nil && filepath.Dir(out) != "." {
		return Record{}, err
	}
	if err := os.WriteFile(out, raw, 0o644); err != nil {
		return Record{}, err
	}
	if !seed {
		return m.AddBytes(raw)
	}
	return m.addSeed(root, raw, hash)
}

func (m *Manager) addSeed(root string, raw []byte, hash [20]byte) (Record, error) {
	meta, err := Parse(raw)
	if err != nil {
		return Record{}, err
	}
	if err := m.requireI2PTrackers(meta.Trackers()); err != nil {
		return Record{}, err
	}
	have := make([]bool, len(meta.Pieces))
	for i := range have {
		have[i] = true
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := os.MkdirAll(m.dir, 0o700); err != nil {
		return Record{}, err
	}
	id := hex.EncodeToString(meta.InfoHash[:6])
	torrentPath := filepath.Join(m.dir, id+".torrent")
	if err := os.WriteFile(torrentPath, raw, 0o600); err != nil {
		return Record{}, err
	}
	if existing := m.byHash(hash); existing != nil {
		existing.Name = meta.Name
		existing.Size = meta.Total
		existing.Tracker = meta.Trackers()[0]
		existing.State = "seeding"
		existing.Progress = 100
		existing.SavePath = root
		existing.Private = meta.Private
		existing.Error = ""
		existing.Trackers = meta.Trackers()
		existing.TorrentFile = torrentPath
		existing.Have = have
		existing.Downloaded = meta.Total
		existing.SeedOnly = true
		existing.ConfineRoot = storageConfineRoot(root, "", true)
		existing.Category = firstNonEmpty(existing.Category, "Uncategorized")
		if existing.Added == 0 {
			existing.Added = time.Now().Unix()
		}
		existing.FilePriority = defaultPriorities(len(meta.Files))
		existing.cacheMeta(meta)
		existing.Updated = time.Now().Unix()
		existing.recompute()
		if sw := m.swarms[existing.ID]; sw != nil {
			delete(m.swarms, existing.ID)
			sw.close()
		}
		if err := m.saveLocked(); err != nil {
			return Record{}, err
		}
		m.ping()
		return existing.public(), nil
	}
	it := &item{
		Record: Record{
			ID:         id,
			Name:       meta.Name,
			InfoHash:   hex.EncodeToString(meta.InfoHash[:]),
			Size:       meta.Total,
			Progress:   100,
			Tracker:    meta.Trackers()[0],
			State:      "seeding",
			SavePath:   root,
			Private:    meta.Private,
			Category:   "Uncategorized",
			Added:      time.Now().Unix(),
			ETA:        -1,
			Downloaded: meta.Total,
		},
		Trackers:     meta.Trackers(),
		TorrentFile:  torrentPath,
		Have:         have,
		SeedOnly:     true,
		FilePriority: defaultPriorities(len(meta.Files)),
		ConfineRoot:  storageConfineRoot(root, "", true),
		Updated:      time.Now().Unix(),
	}
	it.cacheMeta(meta)
	it.recompute()
	m.items = append(m.items, it)
	if err := m.saveLocked(); err != nil {
		return Record{}, err
	}
	m.ping()
	return it.public(), nil
}

func (m *Manager) Pause(id string) error  { return m.setState(id, "paused") }
func (m *Manager) Resume(id string) error { return m.setState(id, "downloading") }

func (m *Manager) Remove(id string, deleteFiles bool) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	var keep []*item
	var gone *item
	for _, it := range m.items {
		if it.ID == id {
			gone = it
			continue
		}
		keep = append(keep, it)
	}
	if gone == nil {
		return fmt.Errorf("torrent not found")
	}
	var deleteTarget string
	if deleteFiles && !gone.SeedOnly && gone.SavePath != "" && gone.SavePath != m.downloadDir {
		target, err := confinedInside(m.confineRootLocked(gone), gone.SavePath)
		if err != nil {
			return fmt.Errorf("refusing to delete files outside the torrent download directory: %w", err)
		}
		deleteTarget = target
	}
	m.items = keep
	if gone.TorrentFile != "" {
		_ = os.Remove(gone.TorrentFile)
	}
	if deleteTarget != "" {
		if err := os.RemoveAll(deleteTarget); err != nil {
			m.items = append(m.items, gone)
			return err
		}
	}
	m.ping()
	return m.saveLocked()
}

func (m *Manager) confineRootLocked(it *item) string {
	if it == nil {
		return m.downloadDir
	}
	if it.SeedOnly {
		return storageConfineRoot(it.SavePath, "", true)
	}
	if strings.TrimSpace(it.ConfineRoot) != "" {
		return it.ConfineRoot
	}
	return m.downloadDir
}

func (m *Manager) migrateConfineRootLocked(it *item) string {
	if it == nil {
		return m.downloadDir
	}
	if it.SeedOnly {
		return storageConfineRoot(it.SavePath, "", true)
	}
	if strings.TrimSpace(it.ConfineRoot) != "" {
		return it.ConfineRoot
	}
	if _, err := confinedInside(m.downloadDir, it.SavePath); err == nil {
		return m.downloadDir
	}
	if it.SavePath != "" && it.SavePath == filepath.Clean(it.SavePath) && !strings.Contains(it.SavePath, "..") {
		dir := filepath.Dir(it.SavePath)
		if dir != "" && dir != "." && dir != string(filepath.Separator) {
			return dir
		}
	}
	return m.downloadDir
}

func (m *Manager) setState(id, state string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		return fmt.Errorf("torrent not found")
	}
	if state == "downloading" && it.Progress >= 100 {
		state = "seeding"
	}
	it.State = state
	it.Error = ""
	it.Updated = time.Now().Unix()
	m.ping()
	return m.saveLocked()
}

func (m *Manager) loop(ctx context.Context) {
	tick := time.NewTicker(time.Second)
	defer tick.Stop()
	m.tick(ctx)
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			m.tick(ctx)
		}
	}
}

func (m *Manager) tick(ctx context.Context) {
	if ctx.Err() != nil {
		return
	}
	m.ensureSession(ctx)
	m.ensureSwarms()
	m.mu.Lock()
	sess := m.session
	var jobs []announceJob
	active := map[string]bool{}
	for _, it := range m.items {
		if it.State == "paused" {
			continue
		}
		active[it.ID] = true
		left := announceLeft(it)
		last := m.announced[it.ID]
		if it.ForceAnnounce {
			last = time.Time{}
		}
		jobs = append(jobs, announceJob{
			id:         it.ID,
			trackers:   append([]string(nil), it.Trackers...),
			hash:       it.InfoHash,
			size:       it.Size,
			got:        it.Downloaded,
			uploaded:   it.Uploaded,
			left:       left,
			complete:   it.Progress >= 100 || it.State == "seeding",
			last:       last,
			doneBefore: m.completed[it.ID],
		})
	}
	m.mu.Unlock()
	for id, sw := range m.snapshotSwarms() {
		if active[id] {
			sw.step(sess)
		}
	}
	for _, job := range jobs {
		if !m.announceDue(job) {
			continue
		}
		peers, tracker, err := m.announce(ctx, job)
		m.mu.Lock()
		it := m.byID(job.id)
		if it == nil || it.State == "paused" {
			m.mu.Unlock()
			continue
		}
		if err != nil {
			it.Error = err.Error()
			it.Tracker = tracker
		} else {
			m.announced[job.id] = time.Now()
			it.ForceAnnounce = false
			it.Error = ""
			it.Tracker = tracker
			if job.complete {
				m.completed[job.id] = true
			}
			var allowed []string
			_ = ContactPeers(ctx, peers, func(dest string) error {
				allowed = append(allowed, dest)
				return nil
			})
			it.Peers = len(allowed)
			sw := m.swarms[job.id]
			m.mu.Unlock()
			if sw != nil {
				sw.addKnown(allowed)
			}
			m.ping()
			continue
		}
		it.Updated = time.Now().Unix()
		m.dirty = true
		m.mu.Unlock()
		m.ping()
	}
}

func (m *Manager) snapshotSwarms() map[string]*swarm {
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make(map[string]*swarm, len(m.swarms))
	for id, sw := range m.swarms {
		out[id] = sw
	}
	return out
}

func (m *Manager) announceDue(job announceJob) bool {
	if job.last.IsZero() {
		return true
	}
	wait := announceEvery
	if job.complete && !job.doneBefore {
		return true
	}
	return time.Since(job.last) >= wait
}

func (m *Manager) ensureSession(ctx context.Context) {
	if m.opt.Endpoints == nil {
		return
	}
	ep := m.opt.Endpoints()
	if !ep.SAMEnabled || ep.SAM == "" {
		return
	}
	m.mu.Lock()
	if m.session != nil && m.session.Alive() {
		m.mu.Unlock()
		return
	}
	priv := m.samDest
	m.mu.Unlock()
	sess, err := OpenSession(ctx, ep.SAM, priv)
	if err != nil {
		return
	}
	m.mu.Lock()
	if m.stopped || m.cancel == nil {
		m.mu.Unlock()
		_ = sess.Close()
		return
	}
	if m.session != nil && m.session.Alive() {
		m.mu.Unlock()
		_ = sess.Close()
		return
	}
	if m.session != nil {
		_ = m.session.Close()
	}
	m.session = sess
	m.samDest = sess.PrivateDestination()
	raw, encErr := m.encodeStateLocked()
	startAccept := !m.accepting
	m.accepting = true
	m.mu.Unlock()
	if encErr == nil {
		_ = m.writeState(raw)
	}
	if startAccept && !m.spawn(m.acceptLoop) {
		m.mu.Lock()
		m.accepting = false
		m.mu.Unlock()
	}
}

func (m *Manager) acceptLoop() {
	for {
		m.mu.Lock()
		sess := m.session
		ctx := m.ctx
		m.mu.Unlock()
		if sess == nil || ctx == nil || ctx.Err() != nil {
			m.mu.Lock()
			m.accepting = false
			m.mu.Unlock()
			return
		}
		conn, dest, err := sess.Accept(ctx)
		if err != nil {
			if ctx.Err() != nil {
				m.mu.Lock()
				m.accepting = false
				m.mu.Unlock()
				return
			}
			time.Sleep(300 * time.Millisecond)
			continue
		}
		if !m.spawn(func() { m.handleIncoming(conn, dest) }) {
			_ = conn.Close()
		}
	}
}

func (m *Manager) handleIncoming(conn net.Conn, dest string) {
	hs, err := readHandshake(conn)
	if err != nil {
		_ = conn.Close()
		return
	}
	m.mu.Lock()
	var sw *swarm
	for _, it := range m.items {
		if it.InfoHash == hex.EncodeToString(hs.InfoHash[:]) && it.State != "paused" {
			sw = m.swarms[it.ID]
			break
		}
	}
	peer := m.peer
	m.mu.Unlock()
	if sw == nil {
		_ = conn.Close()
		return
	}
	if err := writeHandshake(conn, hs.InfoHash, peer); err != nil {
		_ = conn.Close()
		return
	}
	sw.runPeer(conn, dest, true, &hs)
}

func (m *Manager) context() context.Context {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.ctx != nil {
		return m.ctx
	}
	return context.Background()
}

func (m *Manager) peerID() [20]byte {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.peer
}

func (m *Manager) setError(id, msg string) {
	m.mu.Lock()
	if it := m.byID(id); it != nil {
		it.Error = msg
		it.Updated = time.Now().Unix()
		m.dirty = true
	}
	m.mu.Unlock()
	m.ping()
}

func (m *Manager) applyMeta(id string, meta *Meta, have []bool) {
	m.mu.Lock()
	if it := m.byID(id); it != nil {
		it.Name = meta.Name
		it.Size = meta.Total
		it.Private = meta.Private
		if it.SeedOnly && allHave(it.Have) && !allHave(have) {
			have = it.Have
		}
		it.Have = append([]bool(nil), have...)
		if len(it.FilePriority) != len(meta.Files) {
			it.FilePriority = defaultPriorities(len(meta.Files))
		}
		it.cacheMeta(meta)
		if it.SeedOnly {
			it.Downloaded = it.Size
			if it.State != "paused" {
				it.State = "seeding"
			}
		} else if it.State == "checking" {
			it.State = "downloading"
		}
		it.recompute()
		it.refreshLiveStats()
		if it.Progress >= 100 && it.State != "paused" {
			it.State = "seeding"
		}
		m.dirty = true
	}
	raw, encErr := m.encodeStateLocked()
	m.mu.Unlock()
	if encErr == nil {
		if err := m.writeState(raw); err != nil {
			m.mu.Lock()
			m.dirty = true
			m.mu.Unlock()
		}
	}
	m.ping()
}

func (m *Manager) noteProgress(id string, have []bool, down, up int64, peers int) {
	m.noteStats(id, have, down, up, -1, -1, peers)
}

func (m *Manager) noteStats(id string, have []bool, down, up, downSpeed, upSpeed int64, peers int) {
	m.mu.Lock()
	it := m.byID(id)
	if it == nil {
		m.mu.Unlock()
		return
	}
	if len(have) > 0 && it.SeedOnly && allHave(it.Have) && !allHave(have) {
		have = it.Have
	}
	haveUpdated := len(have) > 0
	if haveUpdated {
		it.Have = append([]bool(nil), have...)
	}
	if it.SeedOnly {
		it.Downloaded = it.Size
	} else if down > it.Downloaded {
		it.Downloaded = down
	}
	if up > it.Uploaded {
		it.Uploaded = up
	}
	if downSpeed >= 0 {
		it.DownSpeed = downSpeed
	}
	if upSpeed >= 0 {
		it.UpSpeed = upSpeed
	}
	it.Peers = peers
	if haveUpdated {
		it.recompute()
		if it.wantedComplete() {
			it.Progress = 100
		}
	}
	it.refreshLiveStats()
	if len(it.Have) > 0 && it.Progress >= 100 && it.State != "paused" {
		it.State = "seeding"
	}
	prevState := it.State
	if it.SeedRatio > 0 && it.Progress >= 100 && it.Ratio >= it.SeedRatio && it.State == "seeding" {
		it.State = "paused"
	}
	it.Updated = time.Now().Unix()
	m.dirty = true
	force := it.State != prevState
	var raw []byte
	var encErr error
	if force {
		raw, encErr = m.encodeStateLocked()
	}
	m.mu.Unlock()
	if force && encErr == nil {
		if err := m.writeState(raw); err != nil {
			m.mu.Lock()
			m.dirty = true
			m.mu.Unlock()
		}
	}
	if haveUpdated || downSpeed >= 0 {
		m.ping()
	}
}

type announceJob struct {
	id         string
	trackers   []string
	hash       string
	size       int64
	got        int64
	uploaded   int64
	left       int64
	complete   bool
	last       time.Time
	doneBefore bool
}

func (m *Manager) announce(ctx context.Context, job announceJob) ([]string, string, error) {
	if len(job.trackers) == 0 {
		return nil, "", errors.New("no I2P trackers")
	}
	raw, err := hex.DecodeString(job.hash)
	if err != nil || len(raw) != 20 {
		return nil, job.trackers[0], errors.New("bad infohash")
	}
	peerID := m.peerID()
	m.mu.Lock()
	dest := ""
	if m.session != nil {
		dest = m.session.Destination()
	}
	m.mu.Unlock()
	if dest == "" {
		return nil, job.trackers[0], errors.New("I2P destination is not ready")
	}
	if !strings.HasSuffix(strings.ToLower(dest), ".i2p") {
		dest += ".i2p"
	}
	q := url.Values{}
	q.Set("info_hash", string(raw))
	q.Set("peer_id", string(peerID[:]))
	q.Set("port", "6881")
	q.Set("uploaded", fmt.Sprintf("%d", job.uploaded))
	q.Set("downloaded", fmt.Sprintf("%d", job.got))
	left := job.left
	if left < 0 {
		left = 0
	}
	q.Set("left", fmt.Sprintf("%d", left))
	q.Set("compact", "0")
	q.Set("numwant", "40")
	q.Set("ip", dest)
	switch {
	case job.complete && !job.doneBefore && !job.last.IsZero():
		q.Set("event", "completed")
	case job.last.IsZero():
		q.Set("event", "started")
	}
	var last error
	var merged []string
	seen := map[string]bool{}
	okTracker := ""
	now := time.Now()
	stats := make([]TrackerStat, 0, len(job.trackers))
	for _, tr := range job.trackers {
		st := TrackerStat{URL: tr, LastAnnounce: now.Unix(), NextAnnounce: now.Add(announceEvery).Unix()}
		if err := ValidateTracker(tr); err != nil {
			st.Status = "error"
			st.Error = err.Error()
			stats = append(stats, st)
			last = err
			continue
		}
		peers, err := m.opt.Announce(ctx, tr, q)
		if err != nil {
			st.Status = "retrying"
			st.Error = err.Error()
			stats = append(stats, st)
			last = err
			continue
		}
		st.Status = "working"
		st.Peers = len(peers)
		stats = append(stats, st)
		if okTracker == "" {
			okTracker = tr
		}
		for _, peer := range peers {
			if peer == "" || seen[peer] {
				continue
			}
			seen[peer] = true
			merged = append(merged, peer)
		}
	}
	m.mu.Lock()
	if it := m.byID(job.id); it != nil {
		it.TrackerStats = stats
	}
	m.mu.Unlock()
	if okTracker != "" {
		return merged, okTracker, nil
	}
	if last == nil {
		last = errors.New("tracker announce failed")
	}
	fail := ""
	if len(job.trackers) > 0 {
		fail = job.trackers[0]
	}
	return nil, fail, last
}

func (m *Manager) requireI2PTrackers(trackers []string) error {
	if len(trackers) == 0 {
		return errors.New("torrent has no announce URL")
	}
	for _, tr := range trackers {
		if err := ValidateTracker(tr); err != nil {
			return err
		}
	}
	return nil
}

func (m *Manager) byID(id string) *item {
	for _, it := range m.items {
		if it.ID == id {
			return it
		}
	}
	return nil
}

func (m *Manager) byHash(sum [20]byte) *item {
	want := hex.EncodeToString(sum[:])
	for _, it := range m.items {
		if it.InfoHash == want {
			return it
		}
	}
	return nil
}

func (m *Manager) saveLocked() error {
	raw, err := m.encodeStateLocked()
	if err != nil {
		return err
	}
	m.mu.Unlock()
	werr := m.writeState(raw)
	m.mu.Lock()
	if werr != nil {
		m.dirty = true
		return werr
	}
	m.dirty = false
	m.lastSave = time.Now()
	return nil
}

func (m *Manager) encodeStateLocked() ([]byte, error) {
	st := store{DownloadDir: m.downloadDir, PeerID: hex.EncodeToString(m.peer[:]), SAMDest: m.samDest, Limits: m.limits}
	for _, it := range m.items {
		cp := *it
		cp.packHave()
		st.Torrents = append(st.Torrents, cp)
	}
	raw, err := json.Marshal(st)
	if err != nil {
		return nil, err
	}
	return raw, nil
}

func (m *Manager) writeState(raw []byte) error {
	m.writeMu.Lock()
	defer m.writeMu.Unlock()
	if err := os.MkdirAll(m.dir, 0o700); err != nil {
		return err
	}
	tmp := m.statePath() + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, m.statePath())
}

func (m *Manager) saveNow() error {
	m.mu.Lock()
	raw, err := m.encodeStateLocked()
	m.mu.Unlock()
	if err != nil {
		return err
	}
	if err := m.writeState(raw); err != nil {
		m.mu.Lock()
		m.dirty = true
		m.mu.Unlock()
		return err
	}
	m.mu.Lock()
	m.dirty = false
	m.lastSave = time.Now()
	m.mu.Unlock()
	return nil
}

func (m *Manager) flushIfDue() {
	m.mu.Lock()
	if !m.dirty || time.Since(m.lastSave) < stateSaveEvery {
		m.mu.Unlock()
		return
	}
	raw, err := m.encodeStateLocked()
	m.mu.Unlock()
	if err == nil {
		_ = m.writeState(raw)
	}
}

func (it *item) packHave() {
	if len(it.Have) == 0 {
		it.HaveBits = ""
		it.HaveCount = 0
		return
	}
	it.HaveBits = encodeBitfield(it.Have)
	it.HaveCount = len(it.Have)
	it.Have = nil
}

func (it *item) restoreHave() {
	if len(it.Have) > 0 {
		it.HaveBits = ""
		it.HaveCount = 0
		return
	}
	if it.HaveBits == "" || it.HaveCount <= 0 {
		return
	}
	it.Have = decodeBitfield(it.HaveBits, it.HaveCount)
	it.HaveBits = ""
	it.HaveCount = 0
}

func (m *Manager) statePath() string { return filepath.Join(m.dir, "state.json") }

func (m *Manager) ping() {
	select {
	case m.updates <- struct{}{}:
	default:
	}
}

func (it *item) public() Record {
	it.recompute()
	rec := it.Record
	rec.Magnet = it.magnetURI()
	rec.MetainfoAvailable = it.metainfoAvailable()
	rec.Downloaded = it.Downloaded
	rec.Uploaded = it.Uploaded
	if rec.Category == "" {
		rec.Category = "Uncategorized"
	}
	if rec.ETA == 0 && rec.Progress < 100 && rec.DownSpeed <= 0 {
		rec.ETA = -1
	}
	return rec
}

func (m *Manager) MagnetURI(id string) (string, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byID(id)
	if it == nil {
		return "", fmt.Errorf("torrent not found")
	}
	uri := it.magnetURI()
	if uri == "" {
		return "", fmt.Errorf("magnet link is not available")
	}
	return uri, nil
}

func (m *Manager) TorrentBytes(id string) ([]byte, string, error) {
	m.mu.Lock()
	it := m.byID(id)
	if it == nil {
		m.mu.Unlock()
		return nil, "", fmt.Errorf("torrent not found")
	}
	path := it.TorrentFile
	name := it.Name
	m.mu.Unlock()
	if strings.TrimSpace(path) == "" {
		return nil, "", fmt.Errorf("torrent metadata is not available yet")
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, "", fmt.Errorf("torrent metadata is not available yet")
	}
	if len(data) == 0 {
		return nil, "", fmt.Errorf("torrent metadata is not available yet")
	}
	return data, name, nil
}

func (m *Manager) ExportTorrent(id, dest string) (string, error) {
	dest = strings.TrimSpace(dest)
	if dest == "" {
		return "", fmt.Errorf("export path is empty")
	}
	data, name, err := m.TorrentBytes(id)
	if err != nil {
		return "", err
	}
	if !strings.HasSuffix(strings.ToLower(dest), ".torrent") {
		dest += ".torrent"
	}
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil && filepath.Dir(dest) != "." {
		return "", err
	}
	if err := os.WriteFile(dest, data, 0o644); err != nil {
		return "", err
	}
	if name == "" {
		name = filepath.Base(dest)
	}
	return dest, nil
}

func SuggestedTorrentFileName(name string) string {
	name = safeName(name)
	if !strings.HasSuffix(strings.ToLower(name), ".torrent") {
		name += ".torrent"
	}
	return name
}

func announceLeft(it *item) int64 {
	if it.Progress >= 100 || it.State == "seeding" {
		return 0
	}
	left := it.Size - it.Downloaded
	if it.Size == 0 {
		return 1
	}
	if left < 0 {
		return 0
	}
	return left
}

func allHave(have []bool) bool {
	if len(have) == 0 {
		return false
	}
	for _, ok := range have {
		if !ok {
			return false
		}
	}
	return true
}

func (it *item) recompute() {
	if n := len(it.Have); n > 0 {
		got := 0
		for _, h := range it.Have {
			if h {
				got++
			}
		}
		it.Progress = float64(got) * 100 / float64(n)
	}
	if it.Downloaded > 0 {
		it.Ratio = float64(it.Uploaded) / float64(it.Downloaded)
	} else if it.Size > 0 && it.Progress >= 100 {
		it.Ratio = float64(it.Uploaded) / float64(it.Size)
	}
}

func parseMagnet(uri string) (hash [20]byte, name string, trackers []string, err error) {
	if !strings.HasPrefix(uri, "magnet:?") {
		err = errors.New("not a magnet link")
		return
	}
	q, qerr := url.ParseQuery(strings.TrimPrefix(uri, "magnet:?"))
	if qerr != nil {
		err = qerr
		return
	}
	xt := q.Get("xt")
	raw := strings.TrimPrefix(xt, "urn:btih:")
	if len(raw) == 40 {
		b, decErr := hex.DecodeString(raw)
		if decErr != nil || len(b) != 20 {
			err = errors.New("bad magnet infohash")
			return
		}
		copy(hash[:], b)
	} else {
		err = errors.New("magnet infohash must be 40 hex characters")
		return
	}
	name = q.Get("dn")
	trackers = q["tr"]
	return
}

func safeName(name string) string {
	name = strings.TrimSpace(name)
	name = strings.Map(func(r rune) rune {
		if r == 0 {
			return -1
		}
		if r == '/' || r == '\\' || r == filepath.Separator {
			return '_'
		}
		return r
	}, name)
	if name == "" || name == "." || name == ".." || isDrivePath(name) {
		return "download"
	}
	base := filepath.Base(name)
	if base != name || base == "." || base == ".." || base == "" {
		return "download"
	}
	return name
}
