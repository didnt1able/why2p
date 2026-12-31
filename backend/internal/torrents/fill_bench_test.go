package torrents

import (
	"io"
	"net"
	"testing"
	"time"
)

const benchPieceCount = 25000

func benchLargeSwarm(peers int) (*swarm, []*peerState) {
	meta := &Meta{
		PieceLength: blockSize,
		Pieces:      make([][20]byte, benchPieceCount),
		Files:       []FileEntry{{Path: "payload.bin", Length: int64(benchPieceCount) * blockSize}},
		Total:       int64(benchPieceCount) * blockSize,
	}
	sw := &swarm{
		meta:     meta,
		have:     make([]bool, benchPieceCount),
		got:      make([][]bool, benchPieceCount),
		asked:    make([][]bool, benchPieceCount),
		peers:    map[*peerState]struct{}{},
		priority: defaultPriorities(1),
	}
	for i := 0; i < benchPieceCount; i++ {
		sw.got[i] = []bool{false}
		sw.asked[i] = []bool{false}
	}
	out := make([]*peerState, 0, peers)
	for p := 0; p < peers; p++ {
		bits := make([]bool, benchPieceCount)
		for i := 0; i < benchPieceCount; i++ {
			// Sparse availability so rarest-first has real work to do.
			bits[i] = (i+p)%3 != 0
		}
		peer := &peerState{
			conn:       discardConn{},
			bitfield:   bitsetFromBools(bits),
			choked:     false,
			requestedM: map[int]bool{},
		}
		sw.peers[peer] = struct{}{}
		out = append(out, peer)
	}
	return sw, out
}

type discardConn struct{}

func (discardConn) Read([]byte) (int, error)         { return 0, io.EOF }
func (discardConn) Write(p []byte) (int, error)      { return len(p), nil }
func (discardConn) Close() error                     { return nil }
func (discardConn) LocalAddr() net.Addr              { return dummyAddr("local") }
func (discardConn) RemoteAddr() net.Addr             { return dummyAddr("remote") }
func (discardConn) SetDeadline(time.Time) error      { return nil }
func (discardConn) SetReadDeadline(time.Time) error  { return nil }
func (discardConn) SetWriteDeadline(time.Time) error { return nil }

type dummyAddr string

func (d dummyAddr) Network() string { return "discard" }
func (d dummyAddr) String() string  { return string(d) }

func BenchmarkPickPiecesLargeTorrent(b *testing.B) {
	sw, peers := benchLargeSwarm(8)
	sw.rebuildPieceCacheLocked()
	peer := peers[0]
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		sw.mu.Lock()
		_ = sw.pickPiecesLocked(peer, 8)
		sw.mu.Unlock()
	}
}

func BenchmarkSwarmFillLargeTorrent(b *testing.B) {
	sw, peers := benchLargeSwarm(8)
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		for _, peer := range peers {
			peer.pending = 0
			peer.choked = false
		}
		for p := range sw.asked {
			sw.asked[p][0] = false
		}
		for _, peer := range peers {
			sw.fill(peer)
		}
	}
}
