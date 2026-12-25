package torrents

import (
	"crypto/sha1"
	"encoding/binary"
	"encoding/hex"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"sort"
	"sync"
	"time"
)

const (
	maxPeers       = 16
	maxPending     = 8
	announceEvery  = 90 * time.Second
	announceRetry  = 20 * time.Second
	requestTimeout = 30 * time.Second
)

type swarm struct {
	m    *Manager
	id   string
	hash [20]byte

	mu         sync.Mutex
	meta       *Meta
	info       []byte
	store      *storage
	have       []bool
	got        [][]bool
	asked      [][]bool
	peers      map[*peerState]struct{}
	known      []string
	dialing    map[string]bool
	metaBuf    [][]byte
	metaSize   int
	down       int64
	up         int64
	lastDown   int64
	lastUp     int64
	lastRate   time.Time
	stopped    bool
	priority   []string
	sequential bool
	downLim    Limiter
	upLim      Limiter
}

type peerState struct {
	conn         net.Conn
	dest         string
	peerID       [20]byte
	incoming     bool
	metaID       int
	bitfield     []bool
	rawBits      []byte
	choked       bool
	amChoked     bool
	interested   bool
	amInterested bool
	pending      int
	requestedM   map[int]bool
	down         int64
	up           int64
	lastDown     int64
	lastUp       int64
	downRate     int64
	upRate       int64
	lastRate     time.Time
}

type blockKey struct {
	index int
	begin int
}

func (m *Manager) swarmFor(id string) *swarm {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.swarms[id]
}

func (m *Manager) ensureSwarms() {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.stopped {
		return
	}
	if m.swarms == nil {
		m.swarms = map[string]*swarm{}
	}
	live := map[string]bool{}
	for _, it := range m.items {
		live[it.ID] = true
		if _, ok := m.swarms[it.ID]; ok {
			continue
		}
		sw := &swarm{
			m:        m,
			id:       it.ID,
			peers:    map[*peerState]struct{}{},
			dialing:  map[string]bool{},
			lastRate: time.Now(),
		}
		raw, err := hex.DecodeString(it.InfoHash)
		if err == nil && len(raw) == 20 {
			copy(sw.hash[:], raw)
		}
		m.swarms[it.ID] = sw
		m.wg.Add(1)
		go func() {
			defer m.wg.Done()
			sw.bootstrap()
		}()
	}
	for id, sw := range m.swarms {
		if !live[id] {
			sw.close()
			delete(m.swarms, id)
		}
	}
}

func (sw *swarm) bootstrap() {
	if !sw.m.acquireInstall() {
		return
	}
	defer sw.m.releaseInstall()
	sw.m.mu.Lock()
	it := sw.m.byID(sw.id)
	if it == nil {
		sw.m.mu.Unlock()
		return
	}
	path := it.TorrentFile
	sw.m.mu.Unlock()
	if path == "" {
		return
	}
	blob, err := os.ReadFile(path)
	if err != nil {
		return
	}
	meta, err := Parse(blob)
	if err != nil {
		sw.m.setError(sw.id, err.Error())
		return
	}
	info, err := InfoBytes(blob)
	if err != nil {
		sw.m.setError(sw.id, err.Error())
		return
	}
	sw.m.mu.Lock()
	it = sw.m.byID(sw.id)
	if it == nil {
		sw.m.mu.Unlock()
		return
	}
	save := it.SavePath
	have := append([]bool(nil), it.Have...)
	seedOnly := it.SeedOnly
	prio := append([]string(nil), it.FilePriority...)
	seq := it.Sequential
	down := it.DownLimit
	up := it.UpLimit
	sw.m.mu.Unlock()
	sw.setPriorities(prio)
	sw.setSequential(seq)
	sw.setRateLimits(down, up)
	sw.install(meta, info, save, have, !seedOnly)
}

func (sw *swarm) install(meta *Meta, info []byte, save string, have []bool, create bool) {
	seedOnly := false
	sw.m.mu.Lock()
	if it := sw.m.byID(sw.id); it != nil {
		seedOnly = it.SeedOnly
		if seedOnly {
			save = it.SavePath
			if allHave(it.Have) {
				have = append([]bool(nil), it.Have...)
			}
		}
	}
	confineRoot := sw.m.downloadDir
	if it := sw.m.byID(sw.id); it != nil {
		confineRoot = sw.m.confineRootLocked(it)
	} else {
		confineRoot = storageConfineRoot(save, sw.m.downloadDir, seedOnly)
	}
	sw.m.mu.Unlock()
	store, err := openStorage(meta, save, create && !seedOnly, seedOnly, confineRoot)
	if err != nil {
		sw.m.setError(sw.id, err.Error())
		return
	}
	if len(have) != len(meta.Pieces) {
		have = make([]bool, len(meta.Pieces))
	}
	got := make([][]bool, len(meta.Pieces))
	asked := make([][]bool, len(meta.Pieces))
	verify := !(seedOnly && allHave(have))
	for i := range meta.Pieces {
		n := pieceLength(meta, i)
		blocks := (n + blockSize - 1) / blockSize
		got[i] = make([]bool, blocks)
		asked[i] = make([]bool, blocks)
		if have[i] {
			for b := range got[i] {
				got[i][b] = true
			}
			continue
		}
		if !verify {
			continue
		}
		data, err := store.ReadAt(int64(i)*meta.PieceLength, n)
		if err == nil && checkPiece(meta, i, data) {
			have[i] = true
			for b := range got[i] {
				got[i][b] = true
			}
		}
	}
	sw.mu.Lock()
	if sw.store != nil {
		sw.store.Close()
	}
	sw.meta = meta
	sw.info = append([]byte(nil), info...)
	sw.store = store
	sw.have = have
	sw.got = got
	sw.asked = asked
	if len(sw.priority) != len(meta.Files) {
		sw.priority = defaultPriorities(len(meta.Files))
	}
	sw.mu.Unlock()
	sw.mu.Lock()
	peers := make([]*peerState, 0, len(sw.peers))
	for peer := range sw.peers {
		peers = append(peers, peer)
	}
	sw.mu.Unlock()
	sw.mu.Lock()
	for _, peer := range peers {
		if peer.bitfield == nil && len(peer.rawBits) > 0 {
			peer.bitfield = parseBitfield(peer.rawBits, len(meta.Pieces))
		}
	}
	sw.mu.Unlock()
	for _, peer := range peers {
		_ = writeMessage(peer.conn, msgInterested, nil)
		sw.fill(peer)
		sw.requestMeta(peer)
	}
	sw.m.applyMeta(sw.id, meta, have)
}

func (sw *swarm) close() {
	sw.mu.Lock()
	sw.stopped = true
	for peer := range sw.peers {
		_ = peer.conn.Close()
	}
	if sw.store != nil {
		sw.store.Close()
		sw.store = nil
	}
	sw.mu.Unlock()
}

func (sw *swarm) addKnown(peers []string) {
	sw.mu.Lock()
	defer sw.mu.Unlock()
	seen := map[string]bool{}
	for _, p := range sw.known {
		seen[p] = true
	}
	for _, p := range peers {
		if p == "" || seen[p] {
			continue
		}
		seen[p] = true
		sw.known = append(sw.known, p)
	}
}

func (sw *swarm) step(sess *Session) {
	sw.mu.Lock()
	if sw.stopped {
		sw.mu.Unlock()
		return
	}
	known := append([]string(nil), sw.known...)
	connected := map[string]bool{}
	for peer := range sw.peers {
		connected[peer.dest] = true
	}
	count := len(sw.peers)
	sw.mu.Unlock()
	if sess == nil {
		return
	}
	self := sess.Destination()
	for _, dest := range known {
		if count >= maxPeers {
			break
		}
		if dest == self || dest == self+".i2p" || connected[dest] {
			continue
		}
		sw.mu.Lock()
		if sw.dialing[dest] || sw.stopped {
			sw.mu.Unlock()
			continue
		}
		sw.dialing[dest] = true
		sw.mu.Unlock()
		count++
		if !sw.m.spawn(func() { sw.dial(sess, dest) }) {
			sw.mu.Lock()
			delete(sw.dialing, dest)
			sw.mu.Unlock()
		}
	}
	sw.mu.Lock()
	peers := make([]*peerState, 0, len(sw.peers))
	for peer := range sw.peers {
		peers = append(peers, peer)
	}
	sw.mu.Unlock()
	for _, peer := range peers {
		sw.fill(peer)
		sw.requestMeta(peer)
	}
	sw.publishRates()
}

func (sw *swarm) dial(sess *Session, dest string) {
	defer func() {
		sw.mu.Lock()
		delete(sw.dialing, dest)
		sw.mu.Unlock()
	}()
	conn, err := sess.Dial(sw.m.context(), dest)
	if err != nil {
		return
	}
	sw.runPeer(conn, dest, false, nil)
}

func (sw *swarm) runPeer(conn net.Conn, dest string, incoming bool, hs *handshake) {
	defer conn.Close()
	sw.mu.Lock()
	stopped := sw.stopped
	hash := sw.hash
	sw.mu.Unlock()
	if stopped {
		return
	}
	peerID := sw.m.peerID()
	if !incoming {
		if err := writeHandshake(conn, hash, peerID); err != nil {
			return
		}
		got, err := readHandshake(conn)
		if err != nil {
			return
		}
		hs = &got
	}
	if hs == nil || hs.InfoHash != hash {
		return
	}
	peer := &peerState{conn: conn, dest: dest, choked: true, amChoked: true, requestedM: map[int]bool{}, lastRate: time.Now()}
	if hs != nil {
		peer.peerID = hs.PeerID
		peer.incoming = incoming
	}
	sw.mu.Lock()
	if sw.stopped || len(sw.peers) >= maxPeers {
		sw.mu.Unlock()
		return
	}
	sw.peers[peer] = struct{}{}
	infoLen := len(sw.info)
	have := append([]bool(nil), sw.have...)
	need := sw.needsLocked()
	sw.mu.Unlock()
	defer sw.dropPeer(peer)

	if hs.Extended {
		_ = writeExtHandshake(conn, infoLen)
	}
	_ = writeBitfield(conn, have)
	if need {
		peer.amInterested = true
		_ = writeMessage(conn, msgInterested, nil)
	}
	for {
		id, payload, keepalive, err := readMessage(conn)
		if err != nil {
			return
		}
		if keepalive {
			continue
		}
		if err := sw.handleMessage(peer, id, payload); err != nil {
			return
		}
		sw.fill(peer)
		sw.requestMeta(peer)
	}
}

func (sw *swarm) dropPeer(peer *peerState) {
	sw.mu.Lock()
	delete(sw.peers, peer)
	sw.mu.Unlock()
	_ = peer.conn.Close()
}

func (sw *swarm) needsLocked() bool {
	if sw.meta == nil {
		return true
	}
	for i, ok := range sw.have {
		if !ok && pieceWanted(sw.meta, sw.priority, i) {
			return true
		}
	}
	return false
}

func (sw *swarm) setPriorities(prio []string) {
	sw.mu.Lock()
	sw.priority = append([]string(nil), prio...)
	sw.mu.Unlock()
}

func (sw *swarm) setSequential(on bool) {
	sw.mu.Lock()
	sw.sequential = on
	sw.mu.Unlock()
}

func (sw *swarm) setRateLimits(down, up int64) {
	sw.downLim.SetRate(down)
	sw.upLim.SetRate(up)
}

func (sw *swarm) applyHave(have []bool) {
	sw.mu.Lock()
	defer sw.mu.Unlock()
	if sw.meta == nil {
		return
	}
	if len(have) != len(sw.meta.Pieces) {
		return
	}
	sw.have = append([]bool(nil), have...)
	for i := range sw.have {
		n := pieceLength(sw.meta, i)
		blocks := (n + blockSize - 1) / blockSize
		if i >= len(sw.got) {
			continue
		}
		if len(sw.got[i]) != blocks {
			sw.got[i] = make([]bool, blocks)
			sw.asked[i] = make([]bool, blocks)
		}
		for b := range sw.got[i] {
			sw.got[i][b] = sw.have[i]
			if i < len(sw.asked) && b < len(sw.asked[i]) {
				sw.asked[i][b] = sw.have[i]
			}
		}
	}
}

func (sw *swarm) pieceOrderLocked(peer *peerState) []int {
	n := len(sw.have)
	order := make([]int, 0, n)
	for i := 0; i < n; i++ {
		order = append(order, i)
	}
	if sw.sequential {
		return order
	}
	avail := sw.availabilityLocked()
	sortPieces(order, avail, sw.meta, sw.priority)
	return order
}

func sortPieces(order []int, avail []int, meta *Meta, prio []string) {
	sort.Slice(order, func(i, j int) bool {
		a, b := order[i], order[j]
		sa, sb := piecePriorityScore(meta, prio, a), piecePriorityScore(meta, prio, b)
		if sa != sb {
			return sa > sb
		}
		aa, ab := 0, 0
		if a < len(avail) {
			aa = avail[a]
		}
		if b < len(avail) {
			ab = avail[b]
		}
		if aa != ab {
			return aa < ab
		}
		return a < b
	})
}

func (sw *swarm) activePiecesLocked() []int {
	n := len(sw.have)
	if n == 0 {
		return []int{}
	}
	out := make([]int, 0)
	for i := 0; i < n; i++ {
		if sw.have[i] {
			continue
		}
		active := false
		if i < len(sw.asked) {
			for _, asked := range sw.asked[i] {
				if asked {
					active = true
					break
				}
			}
		}
		if !active && i < len(sw.got) {
			for _, got := range sw.got[i] {
				if got {
					active = true
					break
				}
			}
		}
		if active {
			out = append(out, i)
		}
	}
	return out
}

func (sw *swarm) availabilityLocked() []int {
	if sw.meta == nil {
		return nil
	}
	out := make([]int, len(sw.meta.Pieces))
	for i, ok := range sw.have {
		if ok {
			out[i] = 1
		}
	}
	for peer := range sw.peers {
		for i, ok := range peer.bitfield {
			if ok && i < len(out) {
				out[i]++
			}
		}
	}
	return out
}

func (sw *swarm) peerInfos() []PeerInfo {
	sw.mu.Lock()
	defer sw.mu.Unlock()
	now := time.Now()
	out := make([]PeerInfo, 0, len(sw.peers))
	for peer := range sw.peers {
		elapsed := now.Sub(peer.lastRate).Seconds()
		if elapsed <= 0 {
			elapsed = 1
		}
		if peer.lastRate.IsZero() {
			peer.lastRate = now
			peer.lastDown = peer.down
			peer.lastUp = peer.up
		} else if elapsed >= 0.5 {
			peer.downRate = int64(float64(peer.down-peer.lastDown) / elapsed)
			peer.upRate = int64(float64(peer.up-peer.lastUp) / elapsed)
			peer.lastDown = peer.down
			peer.lastUp = peer.up
			peer.lastRate = now
		}
		progress := 0.0
		if n := len(peer.bitfield); n > 0 {
			got := 0
			for _, ok := range peer.bitfield {
				if ok {
					got++
				}
			}
			progress = float64(got) * 100 / float64(n)
		}
		dir := "out"
		if peer.incoming {
			dir = "in"
		}
		out = append(out, PeerInfo{
			Dest:         destB32(peer.dest),
			Client:       peerClientName(peer.peerID),
			PeerID:       fmt.Sprintf("%x", peer.peerID[:]),
			Progress:     progress,
			Direction:    dir,
			RxBytes:      peer.down,
			TxBytes:      peer.up,
			RxRate:       peer.downRate,
			TxRate:       peer.upRate,
			Choked:       peer.choked,
			Interested:   peer.interested,
			AmChoked:     peer.amChoked,
			AmInterested: peer.amInterested,
		})
	}
	return out
}

func (sw *swarm) liveCounts() (seeds int, availability float64, peers int) {
	sw.mu.Lock()
	defer sw.mu.Unlock()
	peers = len(sw.peers)
	n := 0
	if sw.meta != nil {
		n = len(sw.meta.Pieces)
	}
	if n == 0 {
		return 0, 0, peers
	}
	avail := sw.availabilityLocked()
	sum := 0
	for _, v := range avail {
		sum += v
	}
	availability = float64(sum) / float64(n)
	for peer := range sw.peers {
		if len(peer.bitfield) == 0 {
			continue
		}
		complete := true
		for i := 0; i < n && i < len(peer.bitfield); i++ {
			if !peer.bitfield[i] {
				complete = false
				break
			}
		}
		if complete && len(peer.bitfield) >= n {
			seeds++
		}
	}
	return seeds, availability, peers
}

func (sw *swarm) handleMessage(peer *peerState, id byte, payload []byte) error {
	switch id {
	case msgChoke:
		peer.choked = true
		peer.pending = 0
	case msgUnchoke:
		peer.choked = false
	case msgInterested:
		peer.interested = true
		peer.amChoked = false
		_ = writeMessage(peer.conn, msgUnchoke, nil)
	case msgNotInterested:
		peer.interested = false
	case msgHave:
		if len(payload) != 4 {
			return fmt.Errorf("bad have")
		}
		index := int(binary.BigEndian.Uint32(payload))
		sw.mu.Lock()
		if peer.bitfield == nil && sw.meta != nil {
			peer.bitfield = make([]bool, len(sw.meta.Pieces))
		}
		if index >= 0 && index < len(peer.bitfield) {
			peer.bitfield[index] = true
		}
		sw.mu.Unlock()
	case msgBitfield:
		sw.mu.Lock()
		n := 0
		if sw.meta != nil {
			n = len(sw.meta.Pieces)
		}
		peer.rawBits = append([]byte(nil), payload...)
		if n > 0 {
			peer.bitfield = parseBitfield(payload, n)
		}
		sw.mu.Unlock()
	case msgRequest:
		index, begin, length, err := parseRequest(payload)
		if err != nil {
			return err
		}
		return sw.serve(peer, index, begin, length)
	case msgPiece:
		index, begin, block, err := parsePiece(payload)
		if err != nil {
			return err
		}
		if peer.pending > 0 {
			peer.pending--
		}
		return sw.gotBlock(peer, index, begin, block)
	case msgExtended:
		return sw.handleExtended(peer, payload)
	}
	return nil
}

func (sw *swarm) serve(peer *peerState, index, begin, length int) error {
	sw.mu.Lock()
	if sw.meta == nil || sw.store == nil || index < 0 || index >= len(sw.have) || !sw.have[index] {
		sw.mu.Unlock()
		return nil
	}
	if begin < 0 || begin+length > pieceLength(sw.meta, index) {
		sw.mu.Unlock()
		return fmt.Errorf("bad piece request")
	}
	off := int64(index)*sw.meta.PieceLength + int64(begin)
	store := sw.store
	sw.mu.Unlock()
	data, err := store.ReadAt(off, length)
	if err != nil {
		return err
	}
	sw.mu.Lock()
	sw.up += int64(len(data))
	peer.up += int64(len(data))
	sw.mu.Unlock()
	sw.m.waitUpload(sw.id, len(data))
	return writePiece(peer.conn, index, begin, data)
}

func (sw *swarm) gotBlock(peer *peerState, index, begin int, block []byte) error {
	sw.mu.Lock()
	if sw.meta == nil || sw.store == nil || index < 0 || index >= len(sw.have) || sw.have[index] {
		sw.mu.Unlock()
		return nil
	}
	if begin < 0 || begin%blockSize != 0 || begin+len(block) > pieceLength(sw.meta, index) {
		sw.mu.Unlock()
		return fmt.Errorf("bad piece block")
	}
	off := int64(index)*sw.meta.PieceLength + int64(begin)
	store := sw.store
	meta := sw.meta
	sw.mu.Unlock()
	sw.m.waitDownload(sw.id, len(block))
	if err := store.WriteAt(off, block); err != nil {
		return err
	}
	sw.mu.Lock()
	defer sw.mu.Unlock()
	if sw.meta == nil || index >= len(sw.got) {
		return nil
	}
	slot := begin / blockSize
	if slot < len(sw.got[index]) {
		sw.got[index][slot] = true
	}
	sw.down += int64(len(block))
	if peer != nil {
		peer.down += int64(len(block))
	}
	complete := true
	for _, ok := range sw.got[index] {
		if !ok {
			complete = false
			break
		}
	}
	if !complete {
		sw.m.noteProgress(sw.id, sw.have, sw.down, sw.up, len(sw.peers))
		return nil
	}
	data, err := sw.store.ReadAt(int64(index)*meta.PieceLength, pieceLength(meta, index))
	if err != nil || !checkPiece(meta, index, data) {
		for i := range sw.got[index] {
			sw.got[index][i] = false
			sw.asked[index][i] = false
		}
		return nil
	}
	sw.have[index] = true
	for peer := range sw.peers {
		_ = writeHave(peer.conn, index)
	}
	sw.m.noteProgress(sw.id, sw.have, sw.down, sw.up, len(sw.peers))
	return nil
}

func (sw *swarm) fill(peer *peerState) {
	if peer.choked || peer.pending >= maxPending {
		return
	}
	sw.mu.Lock()
	defer sw.mu.Unlock()
	if sw.meta == nil || sw.needsLocked() == false {
		return
	}
	order := sw.pieceOrderLocked(peer)
	for _, index := range order {
		if sw.have[index] || !pieceWanted(sw.meta, sw.priority, index) {
			continue
		}
		if peer.bitfield != nil && (index >= len(peer.bitfield) || !peer.bitfield[index]) {
			continue
		}
		for slot, done := range sw.got[index] {
			if done || sw.asked[index][slot] {
				continue
			}
			begin := slot * blockSize
			length := blockSize
			if remain := pieceLength(sw.meta, index) - begin; remain < length {
				length = remain
			}
			if err := writeRequest(peer.conn, index, begin, length); err != nil {
				return
			}
			peer.pending++
			sw.asked[index][slot] = true
			if peer.pending >= maxPending {
				return
			}
		}
	}
}

func (sw *swarm) handleExtended(peer *peerState, payload []byte) error {
	if len(payload) < 1 {
		return fmt.Errorf("bad extension")
	}
	extID := payload[0]
	body := payload[1:]
	if extID == extHandshake {
		metaID, size, err := parseExtHandshake(body)
		if err != nil {
			return err
		}
		peer.metaID = metaID
		if size > 0 {
			sw.mu.Lock()
			if sw.metaSize == 0 {
				sw.metaSize = size
			}
			sw.mu.Unlock()
		}
		return nil
	}
	if extID != extMetadata {
		return nil
	}
	msgType, piece, total, data, err := parseMetadataMessage(body)
	if err != nil {
		return err
	}
	switch msgType {
	case 0:
		return sw.serveMetadata(peer, piece)
	case 1:
		return sw.gotMetadata(piece, total, data)
	default:
		return nil
	}
}

func (sw *swarm) serveMetadata(peer *peerState, piece int) error {
	sw.mu.Lock()
	info := append([]byte(nil), sw.info...)
	sw.mu.Unlock()
	if len(info) == 0 || piece < 0 {
		return nil
	}
	start := piece * metadataSize
	if start >= len(info) {
		return nil
	}
	end := start + metadataSize
	if end > len(info) {
		end = len(info)
	}
	return writeMetadataData(peer.conn, piece, len(info), info[start:end])
}

func (sw *swarm) requestMeta(peer *peerState) {
	if peer.metaID <= 0 {
		return
	}
	sw.mu.Lock()
	if sw.meta != nil || sw.metaSize <= 0 {
		sw.mu.Unlock()
		return
	}
	pieces := (sw.metaSize + metadataSize - 1) / metadataSize
	if sw.metaBuf == nil {
		sw.metaBuf = make([][]byte, pieces)
	}
	next := -1
	for i := 0; i < pieces; i++ {
		if sw.metaBuf[i] == nil && !peer.requestedM[i] {
			next = i
			break
		}
	}
	sw.mu.Unlock()
	if next < 0 {
		return
	}
	peer.requestedM[next] = true
	_ = writeMetadataRequest(peer.conn, peer.metaID, next)
}

func (sw *swarm) gotMetadata(piece, total int, data []byte) error {
	sw.mu.Lock()
	if sw.meta != nil {
		sw.mu.Unlock()
		return nil
	}
	if total > 0 {
		sw.metaSize = total
	}
	if sw.metaSize <= 0 || piece < 0 {
		sw.mu.Unlock()
		return nil
	}
	pieces := (sw.metaSize + metadataSize - 1) / metadataSize
	if sw.metaBuf == nil || len(sw.metaBuf) != pieces {
		sw.metaBuf = make([][]byte, pieces)
	}
	if piece >= pieces {
		sw.mu.Unlock()
		return nil
	}
	sw.metaBuf[piece] = append([]byte(nil), data...)
	var info []byte
	done := true
	for _, part := range sw.metaBuf {
		if part == nil {
			done = false
			break
		}
		info = append(info, part...)
	}
	sw.mu.Unlock()
	if !done {
		return nil
	}
	if len(info) > sw.metaSize {
		info = info[:sw.metaSize]
	}
	sum := sha1.Sum(info)
	if sum != sw.hash {
		sw.m.setError(sw.id, "magnet metadata hash mismatch")
		return nil
	}
	sw.m.mu.Lock()
	it := sw.m.byID(sw.id)
	var trackers []string
	saveDir := sw.m.downloadDir
	if it != nil {
		trackers = append([]string(nil), it.Trackers...)
		if root := sw.m.confineRootLocked(it); root != "" {
			saveDir = root
		}
	}
	sw.m.mu.Unlock()
	meta, err := ParseInfo(info, trackers)
	if err != nil {
		sw.m.setError(sw.id, err.Error())
		return nil
	}
	if err := sw.m.requireI2PTrackers(meta.Trackers()); err != nil && len(trackers) == 0 {
		sw.m.setError(sw.id, err.Error())
		return nil
	}
	raw, err := torrentWithInfo(meta, info)
	if err != nil {
		sw.m.setError(sw.id, err.Error())
		return nil
	}
	path := filepath.Join(sw.m.dir, sw.id+".torrent")
	if err := os.WriteFile(path, raw, 0o600); err != nil {
		sw.m.setError(sw.id, err.Error())
		return nil
	}
	save, err := confinedInside(saveDir, filepath.Join(saveDir, safeName(meta.Name)))
	if err != nil {
		sw.m.setError(sw.id, err.Error())
		return nil
	}
	sw.m.mu.Lock()
	if it := sw.m.byID(sw.id); it != nil {
		it.TorrentFile = path
		it.Name = meta.Name
		it.SavePath = save
		it.Size = meta.Total
		it.Private = meta.Private
		it.State = "downloading"
		it.Error = ""
	}
	rawState, encErr := sw.m.encodeStateLocked()
	sw.m.mu.Unlock()
	if encErr == nil {
		_ = sw.m.writeState(rawState)
	}
	sw.install(meta, info, save, nil, true)
	return nil
}

func (sw *swarm) publishRates() {
	sw.mu.Lock()
	now := time.Now()
	elapsed := now.Sub(sw.lastRate).Seconds()
	if elapsed <= 0 {
		elapsed = 1
	}
	downSpeed := int64(float64(sw.down-sw.lastDown) / elapsed)
	upSpeed := int64(float64(sw.up-sw.lastUp) / elapsed)
	sw.lastDown = sw.down
	sw.lastUp = sw.up
	sw.lastRate = now
	peers := len(sw.peers)
	have := append([]bool(nil), sw.have...)
	down, up := sw.down, sw.up
	sw.mu.Unlock()
	sw.m.noteStats(sw.id, have, down, up, downSpeed, upSpeed, peers)
}

func torrentWithInfo(meta *Meta, info []byte) ([]byte, error) {
	root := map[string]any{}
	if meta.Announce != "" {
		root["announce"] = meta.Announce
	}
	if len(meta.AnnounceList) > 0 {
		var list []any
		for _, tr := range meta.AnnounceList {
			list = append(list, []any{tr})
		}
		root["announce-list"] = list
	}
	prefix, err := Marshal(root)
	if err != nil {
		return nil, err
	}
	if len(prefix) < 2 || prefix[len(prefix)-1] != 'e' {
		return nil, fmt.Errorf("bad torrent prefix")
	}
	// Insert the original info dictionary before the final 'e'.
	out := append([]byte(nil), prefix[:len(prefix)-1]...)
	out = append(out, []byte("4:info")...)
	out = append(out, info...)
	out = append(out, 'e')
	return out, nil
}
