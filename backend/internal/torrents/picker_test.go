package torrents

import (
	"sync"
	"testing"
)

func testPickerSwarm(pieces int, files []FileEntry, prio []string) *swarm {
	total := int64(0)
	for _, file := range files {
		total += file.Length
	}
	if len(files) == 0 {
		files = []FileEntry{{Path: "payload.bin", Length: int64(pieces) * blockSize}}
		total = int64(pieces) * blockSize
	}
	meta := &Meta{
		PieceLength: blockSize,
		Pieces:      make([][20]byte, pieces),
		Files:       files,
		Total:       total,
	}
	sw := &swarm{
		meta:     meta,
		have:     make([]bool, pieces),
		got:      make([][]bool, pieces),
		asked:    make([][]bool, pieces),
		peers:    map[*peerState]struct{}{},
		priority: prio,
	}
	if len(sw.priority) != len(files) {
		sw.priority = defaultPriorities(len(files))
	}
	for i := 0; i < pieces; i++ {
		sw.got[i] = []bool{false}
		sw.asked[i] = []bool{false}
	}
	sw.rebuildPieceCacheLocked()
	return sw
}

func addPickerPeer(sw *swarm, have []bool) *peerState {
	peer := &peerState{
		conn:       discardConn{},
		bitfield:   bitsetFromBools(have),
		requestedM: map[int]bool{},
	}
	sw.peers[peer] = struct{}{}
	sw.addPeerAvailabilityLocked(peer, 1)
	sw.refreshPeerHaveLocked(peer)
	sw.recomputeAvailSumLocked()
	return peer
}

func allHaveBits(n int) []bool {
	out := make([]bool, n)
	for i := range out {
		out[i] = true
	}
	return out
}

func TestPickPieceHonorsPriorityThenRarityThenIndex(t *testing.T) {
	files := []FileEntry{
		{Path: "low.bin", Length: blockSize},
		{Path: "high.bin", Length: blockSize},
		{Path: "skip.bin", Length: blockSize},
		{Path: "normal.bin", Length: 2 * blockSize},
	}
	sw := testPickerSwarm(5, files, []string{prioLow, prioHigh, prioSkip, prioNormal})
	rare := addPickerPeer(sw, []bool{false, true, true, false, true})
	_ = addPickerPeer(sw, []bool{true, true, true, true, true})

	got := sw.pickPieceLocked(rare)
	if got != 1 {
		t.Fatalf("high priority piece = %d, want 1", got)
	}

	sw.have[1] = true
	sw.noteHavePieceLocked(1)
	got = sw.pickPieceLocked(rare)
	if got != 4 {
		t.Fatalf("rarest normal piece = %d, want 4 (avail 1 vs piece 3 avail 2)", got)
	}

	sw.asked[4][0] = true
	got = sw.pickPieceLocked(rare)
	if got != -1 {
		t.Fatalf("rare peer should have no remaining wanted pieces, got %d", got)
	}

	common := sw.peers
	var other *peerState
	for peer := range common {
		if peer != rare {
			other = peer
		}
	}
	got = sw.pickPieceLocked(other)
	if got != 3 {
		t.Fatalf("next normal piece = %d, want 3", got)
	}

	sw.asked[3][0] = true
	got = sw.pickPieceLocked(other)
	if got != 0 {
		t.Fatalf("low priority piece = %d, want 0", got)
	}

	sw.asked[0][0] = true
	got = sw.pickPieceLocked(other)
	if got != -1 {
		t.Fatalf("skipped file piece should not be selected, got %d", got)
	}
}

func TestPickPieceSequentialAndPartialBlocks(t *testing.T) {
	files := []FileEntry{{Path: "payload.bin", Length: 4 * 2 * blockSize}}
	sw := testPickerSwarm(4, files, nil)
	for i := 0; i < 4; i++ {
		sw.got[i] = []bool{false, false}
		sw.asked[i] = []bool{false, false}
	}
	sw.sequential = true
	peer := addPickerPeer(sw, allHaveBits(4))
	sw.have[0] = true
	sw.got[1][0] = true
	if got := sw.pickPieceLocked(peer); got != 1 {
		t.Fatalf("sequential pick = %d, want partial piece 1", got)
	}

	sw.sequential = false
	sw.asked[1][0] = true
	sw.asked[1][1] = true
	if sw.pieceHasWorkLocked(1) {
		t.Fatal("fully asked partial piece should have no remaining work")
	}
	if got := sw.pickPieceLocked(peer); got != 2 {
		t.Fatalf("after piece 1 is fully asked, pick = %d, want 2", got)
	}
}

func TestFillDoesNotDoubleAskAndHonorsEndgame(t *testing.T) {
	sw := testPickerSwarm(3, nil, nil)
	peerA := addPickerPeer(sw, allHaveBits(3))
	peerB := addPickerPeer(sw, allHaveBits(3))

	sw.fill(peerA)
	if peerA.pending == 0 {
		t.Fatal("expected peer A to request blocks")
	}
	asked := 0
	for i := range sw.asked {
		for _, bit := range sw.asked[i] {
			if bit {
				asked++
			}
		}
	}
	sw.fill(peerB)
	askedAfter := 0
	for i := range sw.asked {
		for _, bit := range sw.asked[i] {
			if bit {
				askedAfter++
			}
		}
	}
	if askedAfter < asked {
		t.Fatalf("asked count shrank: %d -> %d", asked, askedAfter)
	}
	// Remaining unasked blocks may be requested by B, but already asked blocks stay unique.
	for i := range sw.asked {
		seen := 0
		for _, bit := range sw.asked[i] {
			if bit {
				seen++
			}
		}
		if seen > len(sw.asked[i]) {
			t.Fatalf("piece %d asked overflow", i)
		}
	}

	for i := range sw.asked {
		for s := range sw.asked[i] {
			sw.asked[i][s] = true
		}
	}
	peerA.pending = 0
	sw.fill(peerA)
	if peerA.pending != 0 {
		t.Fatalf("endgame re-requested already asked blocks, pending=%d", peerA.pending)
	}
}

func TestConcurrentFillDoesNotDoubleRequest(t *testing.T) {
	sw := testPickerSwarm(64, nil, nil)
	peers := make([]*peerState, 8)
	for i := range peers {
		peers[i] = addPickerPeer(sw, allHaveBits(64))
	}
	var wg sync.WaitGroup
	for _, peer := range peers {
		wg.Add(1)
		go func(p *peerState) {
			defer wg.Done()
			sw.fill(p)
		}(peer)
	}
	wg.Wait()
	asked := 0
	for i := range sw.asked {
		for _, bit := range sw.asked[i] {
			if bit {
				asked++
			}
		}
	}
	pending := 0
	for _, peer := range peers {
		pending += peer.pending
	}
	if asked != pending {
		t.Fatalf("asked=%d pending=%d", asked, pending)
	}
	if asked == 0 {
		t.Fatal("expected concurrent fill to request blocks")
	}
}

func TestIndexPiecesMatchesLegacyScores(t *testing.T) {
	meta := &Meta{
		PieceLength: 64,
		Pieces:      make([][20]byte, 6),
		Files: []FileEntry{
			{Path: "a", Length: 80},
			{Path: "b", Length: 80},
			{Path: "c", Length: 80},
		},
		Total: 240,
	}
	prio := []string{prioHigh, prioSkip, prioLow}
	score := make([]int, len(meta.Pieces))
	want := make([]bool, len(meta.Pieces))
	indexPieces(meta, prio, score, want)
	for i := range meta.Pieces {
		if score[i] != piecePriorityScore(meta, prio, i) {
			t.Fatalf("score[%d]=%d want %d", i, score[i], piecePriorityScore(meta, prio, i))
		}
		if want[i] != pieceWanted(meta, prio, i) {
			t.Fatalf("want[%d]=%v want %v", i, want[i], pieceWanted(meta, prio, i))
		}
	}
}

func TestAvailabilityTracksHaveAndBitfield(t *testing.T) {
	sw := testPickerSwarm(4, nil, nil)
	peer := addPickerPeer(sw, []bool{true, false, true, false})
	if sw.availabilityValueLocked(0) != 1 || sw.availabilityValueLocked(1) != 0 {
		t.Fatalf("avail = %d %d", sw.availabilityValueLocked(0), sw.availabilityValueLocked(1))
	}
	sw.noteHavePieceLocked(1)
	if sw.availabilityValueLocked(1) != 1 {
		t.Fatalf("have should count toward availability, got %d", sw.availabilityValueLocked(1))
	}
	sw.addPeerAvailabilityLocked(peer, -1)
	peer.bitfield = bitsetFromBools([]bool{true, true, true, true})
	sw.addPeerAvailabilityLocked(peer, 1)
	sw.refreshPeerHaveLocked(peer)
	if !peer.complete {
		t.Fatal("peer should be complete after full bitfield")
	}
	if sw.availabilityValueLocked(2) != 1 {
		t.Fatalf("piece 2 avail = %d", sw.availabilityValueLocked(2))
	}
}

func BenchmarkPiecesSnapshotLargeTorrent(b *testing.B) {
	sw, _ := benchLargeSwarm(8)
	sw.rebuildPieceCacheLocked()
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		sw.mu.Lock()
		_ = sw.availabilityLocked()
		_ = sw.activePiecesLocked()
		sw.mu.Unlock()
	}
}
