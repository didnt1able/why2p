package torrents

import (
	"crypto/sha1"
	"encoding/binary"
	"encoding/hex"
	"fmt"
	"net"
	"os"
	"path/filepath"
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

	mu       sync.Mutex
	meta     *Meta
	info     []byte
	store    *storage
	have     []bool
	got      [][]bool
	asked    [][]bool
	peers    map[*peerState]struct{}
	known    []string
	dialing  map[string]bool
	metaBuf  [][]byte
	metaSize int
	down     int64
	up       int64
	lastDown int64
	lastUp   int64
	lastRate time.Time
	stopped  bool
}

type peerState struct {
	conn       net.Conn
	dest       string
	metaID     int
	bitfield   []bool
	rawBits    []byte
	choked     bool
	pending    int
	requestedM map[int]bool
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
		go sw.bootstrap()
	}
	for id, sw := range m.swarms {
		if !live[id] {
			go sw.close()
			delete(m.swarms, id)
		}
	}
}

func (sw *swarm) bootstrap() {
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
	sw.m.mu.Unlock()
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
	sw.m.mu.Unlock()
	store, err := openStorage(meta, save, create && !seedOnly, seedOnly)
	if err != nil {
		sw.m.setError(sw.id, err.Error())
		return
	}
	if len(have) != len(meta.Pieces) {
		have = make([]bool, len(meta.Pieces))
	}
	got := make([][]bool, len(meta.Pieces))
	asked := make([][]bool, len(meta.Pieces))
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
	sw.mu.Unlock()
	sw.mu.Lock()
	peers := make([]*peerState, 0, len(sw.peers))
	for peer := range sw.peers {
		peers = append(peers, peer)
	}
	sw.mu.Unlock()
	for _, peer := range peers {
		if peer.bitfield == nil && len(peer.rawBits) > 0 {
			peer.bitfield = parseBitfield(peer.rawBits, len(meta.Pieces))
		}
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
		go sw.dial(sess, dest)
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
	peer := &peerState{conn: conn, dest: dest, choked: true, requestedM: map[int]bool{}}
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
	for _, ok := range sw.have {
		if !ok {
			return true
		}
	}
	return false
}

func (sw *swarm) handleMessage(peer *peerState, id byte, payload []byte) error {
	switch id {
	case msgChoke:
		peer.choked = true
		peer.pending = 0
	case msgUnchoke:
		peer.choked = false
	case msgInterested:
		_ = writeMessage(peer.conn, msgUnchoke, nil)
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
		sw.mu.Unlock()
		peer.rawBits = append([]byte(nil), payload...)
		if n > 0 {
			peer.bitfield = parseBitfield(payload, n)
		}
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
		return sw.gotBlock(index, begin, block)
	case msgExtended:
		return sw.handleExtended(peer, payload)
	}
	return nil
}

func (sw *swarm) serve(peer *peerState, index, begin, length int) error {
	sw.mu.Lock()
	defer sw.mu.Unlock()
	if sw.meta == nil || sw.store == nil || index < 0 || index >= len(sw.have) || !sw.have[index] {
		return nil
	}
	if begin < 0 || begin+length > pieceLength(sw.meta, index) {
		return fmt.Errorf("bad piece request")
	}
	off := int64(index)*sw.meta.PieceLength + int64(begin)
	data, err := sw.store.ReadAt(off, length)
	if err != nil {
		return err
	}
	sw.up += int64(len(data))
	return writePiece(peer.conn, index, begin, data)
}

func (sw *swarm) gotBlock(index, begin int, block []byte) error {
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
	for index := range sw.have {
		if sw.have[index] {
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
	save := filepath.Join(saveDir, safeName(meta.Name))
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
	_ = sw.m.saveLocked()
	sw.m.mu.Unlock()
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
