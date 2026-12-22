package torrents

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type Record struct {
	ID        string  `json:"id"`
	Name      string  `json:"name"`
	InfoHash  string  `json:"infoHash"`
	Size      int64   `json:"size"`
	Progress  float64 `json:"progress"`
	DownSpeed int64   `json:"downSpeed"`
	UpSpeed   int64   `json:"upSpeed"`
	Ratio     float64 `json:"ratio"`
	Peers     int     `json:"peers"`
	Tracker   string  `json:"tracker"`
	State     string  `json:"state"`
	Error     string  `json:"error,omitempty"`
	SavePath  string  `json:"savePath"`
	Private   bool    `json:"private"`
}

type item struct {
	Record
	Trackers    []string `json:"trackers"`
	Magnet      string   `json:"magnet,omitempty"`
	TorrentFile string   `json:"torrentFile,omitempty"`
	Uploaded    int64    `json:"uploaded"`
	Downloaded  int64    `json:"downloaded"`
	Have        []bool   `json:"have,omitempty"`
	Updated     int64    `json:"updated"`
}

type store struct {
	DownloadDir string `json:"downloadDir"`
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
}

func New(dir string, opt Options) *Manager {
	if opt.DownloadDir == "" {
		opt.DownloadDir = DefaultDownloadDir()
	}
	if opt.Dial == nil {
		opt.Dial = func(ctx context.Context, destination string) error {
			if opt.Endpoints == nil {
				return errors.New("SAMv3 is not configured")
			}
			ep := opt.Endpoints()
			if !ep.SAMEnabled || ep.SAM == "" {
				return errors.New("SAMv3 is disabled")
			}
			conn, err := DialSAM(ctx, ep.SAM, destination)
			if err != nil {
				return err
			}
			conn.Close()
			return nil
		}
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
	return &Manager{
		dir:         dir,
		downloadDir: opt.DownloadDir,
		opt:         opt,
		updates:     make(chan struct{}, 1),
	}
}

func DefaultDownloadDir() string {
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
	m.items = nil
	for i := range st.Torrents {
		item := st.Torrents[i]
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
	m.mu.Unlock()
	go m.loop(ctx)
}

func (m *Manager) Stop() {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.cancel != nil {
		m.cancel()
		m.cancel = nil
	}
}

func (m *Manager) List() []Record {
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make([]Record, 0, len(m.items))
	for _, it := range m.items {
		out = append(out, it.public())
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
	err := m.saveLocked()
	m.mu.Unlock()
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
	it := &item{
		Record: Record{
			ID:       id,
			Name:     meta.Name,
			InfoHash: hex.EncodeToString(meta.InfoHash[:]),
			Size:     meta.Total,
			Tracker:  meta.Trackers()[0],
			State:    "downloading",
			SavePath: filepath.Join(m.downloadDir, safeName(meta.Name)),
			Private:  meta.Private,
		},
		Trackers:    meta.Trackers(),
		TorrentFile: torrentPath,
		Have:        make([]bool, len(meta.Pieces)),
		Updated:     time.Now().Unix(),
	}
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
	id := hex.EncodeToString(hash[:6])
	display := name
	if display == "" {
		display = id
	}
	it := &item{
		Record: Record{
			ID:       id,
			Name:     display,
			InfoHash: hex.EncodeToString(hash[:]),
			Tracker:  trackers[0],
			State:    "checking",
			SavePath: filepath.Join(m.downloadDir, safeName(display)),
			Private:  true,
		},
		Trackers: trackers,
		Magnet:   uri,
		Updated:  time.Now().Unix(),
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
	rec, err := m.AddBytes(raw)
	if err != nil || !seed {
		return rec, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	it := m.byHash(hash)
	if it == nil {
		return rec, nil
	}
	it.State = "seeding"
	it.Progress = 100
	it.SavePath = root
	for i := range it.Have {
		it.Have[i] = true
	}
	if len(it.Have) == 0 {
		meta, _ := Parse(raw)
		if meta != nil {
			it.Have = make([]bool, len(meta.Pieces))
			for i := range it.Have {
				it.Have[i] = true
			}
		}
	}
	it.recompute()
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
	m.items = keep
	if gone.TorrentFile != "" {
		_ = os.Remove(gone.TorrentFile)
	}
	if deleteFiles && gone.SavePath != "" && gone.SavePath != m.downloadDir {
		_ = os.RemoveAll(gone.SavePath)
	}
	m.ping()
	return m.saveLocked()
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
	tick := time.NewTicker(2 * time.Second)
	defer tick.Stop()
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
	m.mu.Lock()
	var jobs []announceJob
	for _, it := range m.items {
		if it.State == "paused" || it.State == "error" {
			continue
		}
		jobs = append(jobs, announceJob{id: it.ID, trackers: append([]string(nil), it.Trackers...), hash: it.InfoHash, size: it.Size, got: it.Downloaded})
	}
	m.mu.Unlock()
	for _, job := range jobs {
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
			if it.State == "checking" {
				it.State = "downloading"
			}
		} else {
			it.Error = ""
			it.Tracker = tracker
			if it.State == "checking" {
				it.State = "downloading"
			}
			var allowed []string
			_ = ContactPeers(ctx, peers, func(dest string) error {
				allowed = append(allowed, dest)
				return nil
			})
			it.Peers = len(allowed)
			if len(allowed) > 0 && m.opt.Dial != nil {
				m.mu.Unlock()
				_ = m.opt.Dial(ctx, allowed[0])
				m.mu.Lock()
				it = m.byID(job.id)
			}
		}
		if it != nil {
			it.recompute()
			_ = m.saveLocked()
		}
		m.mu.Unlock()
		m.ping()
	}
}

type announceJob struct {
	id       string
	trackers []string
	hash     string
	size     int64
	got      int64
}

func (m *Manager) announce(ctx context.Context, job announceJob) ([]string, string, error) {
	if len(job.trackers) == 0 {
		return nil, "", errors.New("no I2P trackers")
	}
	raw, err := hex.DecodeString(job.hash)
	if err != nil || len(raw) != 20 {
		return nil, job.trackers[0], errors.New("bad infohash")
	}
	var peerID [20]byte
	_, _ = rand.Read(peerID[:])
	peerID[0], peerID[1], peerID[2], peerID[3] = '-', 'I', '2', 'P'
	q := url.Values{}
	q.Set("info_hash", string(raw))
	q.Set("peer_id", string(peerID[:]))
	q.Set("port", "6881")
	q.Set("uploaded", "0")
	q.Set("downloaded", fmt.Sprintf("%d", job.got))
	left := job.size - job.got
	if left < 0 {
		left = 0
	}
	q.Set("left", fmt.Sprintf("%d", left))
	q.Set("compact", "0")
	q.Set("event", "started")
	var last error
	for _, tr := range job.trackers {
		if err := ValidateTracker(tr); err != nil {
			last = err
			continue
		}
		peers, err := m.opt.Announce(ctx, tr, q)
		if err != nil {
			last = err
			continue
		}
		return peers, tr, nil
	}
	if last == nil {
		last = errors.New("tracker announce failed")
	}
	return nil, job.trackers[0], last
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
	if err := os.MkdirAll(m.dir, 0o700); err != nil {
		return err
	}
	st := store{DownloadDir: m.downloadDir}
	for _, it := range m.items {
		st.Torrents = append(st.Torrents, *it)
	}
	raw, err := json.MarshalIndent(st, "", "  ")
	if err != nil {
		return err
	}
	tmp := m.statePath() + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, m.statePath())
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
	return it.Record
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
	if name == "" || name == "." || name == ".." {
		return "download"
	}
	name = strings.ReplaceAll(name, string(filepath.Separator), "_")
	return name
}
