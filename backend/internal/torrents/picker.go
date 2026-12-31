package torrents

// picker.go keeps piece selection off the O(N log N) sort that used to run
// under the swarm mutex on every fill(). Scores, wanted flags, and rarity
// counts stay cached and are updated incrementally.

func (sw *swarm) ensurePieceCacheLocked() {
	if sw.meta == nil {
		return
	}
	n := len(sw.meta.Pieces)
	if sw.cacheReady && len(sw.pieceScore) == n && len(sw.pieceWant) == n && len(sw.peerAvail) == n {
		return
	}
	sw.rebuildPieceCacheLocked()
}

func (sw *swarm) rebuildPieceCacheLocked() {
	if sw.meta == nil {
		sw.pieceScore = nil
		sw.pieceWant = nil
		sw.peerAvail = nil
		sw.wantedLeft = 0
		sw.haveCount = 0
		sw.availSum = 0
		sw.cacheReady = false
		return
	}
	n := len(sw.meta.Pieces)
	sw.pieceScore = make([]int, n)
	sw.pieceWant = make([]bool, n)
	indexPieces(sw.meta, sw.priority, sw.pieceScore, sw.pieceWant)
	if len(sw.have) != n {
		have := make([]bool, n)
		copy(have, sw.have)
		sw.have = have
	}
	sw.haveCount = 0
	sw.wantedLeft = 0
	for i := 0; i < n; i++ {
		if sw.have[i] {
			sw.haveCount++
		} else if sw.pieceWant[i] {
			sw.wantedLeft++
		}
	}
	sw.rebuildAvailLocked()
	sw.rebuildActiveLocked()
	sw.rebuildWantedMissingLocked()
	sw.cacheReady = true
}

func indexPieces(meta *Meta, priorities []string, score []int, want []bool) {
	n := len(meta.Pieces)
	if len(priorities) == 0 || len(meta.Files) == 0 {
		for i := 0; i < n; i++ {
			score[i] = 2
			want[i] = true
		}
		return
	}
	fileIdx := 0
	var offset int64
	for i := 0; i < n; i++ {
		start := int64(i) * meta.PieceLength
		end := start + int64(pieceLength(meta, i))
		for fileIdx < len(meta.Files) && offset+meta.Files[fileIdx].Length <= start {
			offset += meta.Files[fileIdx].Length
			fileIdx++
		}
		best := 0
		wanted := false
		anyFile := false
		off := offset
		for j := fileIdx; j < len(meta.Files); j++ {
			fileEnd := off + meta.Files[j].Length
			if off >= end {
				break
			}
			if fileEnd > start && off < end {
				anyFile = true
				prio := prioNormal
				if j < len(priorities) && priorities[j] != "" {
					prio = priorities[j]
				}
				s := 2
				switch prio {
				case prioSkip:
					s = 0
				case prioLow:
					s = 1
				case prioHigh:
					s = 3
				}
				if s > best {
					best = s
				}
				if prio != prioSkip {
					wanted = true
				}
			}
			off = fileEnd
		}
		if !anyFile {
			wanted = true
		}
		score[i] = best
		want[i] = wanted
	}
}

func (sw *swarm) rebuildAvailLocked() {
	n := 0
	if sw.meta != nil {
		n = len(sw.meta.Pieces)
	}
	sw.peerAvail = make([]int, n)
	sw.availSum = 0
	for peer := range sw.peers {
		sw.addPeerAvailabilityLocked(peer, 1)
		sw.refreshPeerHaveLocked(peer)
	}
	sw.recomputeAvailSumLocked()
}

func (sw *swarm) recomputeAvailSumLocked() {
	n := len(sw.peerAvail)
	sum := 0
	for i := 0; i < n; i++ {
		v := sw.peerAvail[i]
		if i < len(sw.have) && sw.have[i] {
			v++
		}
		sum += v
	}
	sw.availSum = sum
}

func (sw *swarm) addPeerAvailabilityLocked(peer *peerState, sign int) {
	if peer == nil || len(peer.bitfield) == 0 || len(sw.peerAvail) == 0 {
		return
	}
	n := len(sw.peerAvail)
	if peer.bitfield.len() < n {
		n = peer.bitfield.len()
	}
	for i := 0; i < n; i++ {
		if peer.bitfield.has(i) {
			sw.peerAvail[i] += sign
		}
	}
}

func (sw *swarm) refreshPeerHaveLocked(peer *peerState) {
	if peer == nil {
		return
	}
	got := 0
	complete := len(peer.bitfield) > 0
	n := 0
	if sw.meta != nil {
		n = len(sw.meta.Pieces)
	}
	if n == 0 || peer.bitfield.len() < n {
		complete = false
	}
	limit := n
	if limit <= 0 {
		limit = peer.bitfield.len()
	}
	for i := 0; i < limit; i++ {
		if peer.bitfield.has(i) {
			got++
		} else {
			complete = false
		}
	}
	peer.haveCount = got
	peer.complete = complete && n > 0 && got >= n
}

func (sw *swarm) notePeerHaveLocked(peer *peerState, index int) {
	if peer == nil || index < 0 {
		return
	}
	if index < len(sw.peerAvail) {
		sw.peerAvail[index]++
		sw.availSum++
	}
	peer.haveCount++
	if sw.meta != nil && peer.haveCount >= len(sw.meta.Pieces) && peer.bitfield.len() >= len(sw.meta.Pieces) {
		peer.complete = true
	}
}

func (sw *swarm) availabilityValueLocked(index int) int {
	v := 0
	if index >= 0 && index < len(sw.peerAvail) {
		v = sw.peerAvail[index]
	}
	if index >= 0 && index < len(sw.have) && sw.have[index] {
		v++
	}
	return v
}

func (sw *swarm) availabilitySnapshotLocked() []int {
	sw.ensurePieceCacheLocked()
	n := len(sw.peerAvail)
	out := make([]int, n)
	for i := 0; i < n; i++ {
		out[i] = sw.availabilityValueLocked(i)
	}
	return out
}

func (sw *swarm) rebuildActiveLocked() {
	sw.active = map[int]struct{}{}
	n := len(sw.have)
	for i := 0; i < n; i++ {
		if sw.have[i] {
			continue
		}
		if sw.pieceActiveLocked(i) {
			sw.active[i] = struct{}{}
		}
	}
}

func (sw *swarm) pieceActiveLocked(index int) bool {
	if index < len(sw.asked) {
		for _, asked := range sw.asked[index] {
			if asked {
				return true
			}
		}
	}
	if index < len(sw.got) {
		for _, got := range sw.got[index] {
			if got {
				return true
			}
		}
	}
	return false
}

func (sw *swarm) markPieceActiveLocked(index int) {
	if sw.active == nil {
		sw.active = map[int]struct{}{}
	}
	sw.active[index] = struct{}{}
}

func (sw *swarm) clearPieceActiveLocked(index int) {
	if sw.active != nil {
		delete(sw.active, index)
	}
}

func (sw *swarm) activePiecesSnapshotLocked() []int {
	if len(sw.active) == 0 {
		return []int{}
	}
	out := make([]int, 0, len(sw.active))
	for i := range sw.active {
		out = append(out, i)
	}
	// Small set: insertion-style sort keeps the API stable without touching N pieces.
	for i := 1; i < len(out); i++ {
		j := i
		for j > 0 && out[j] < out[j-1] {
			out[j], out[j-1] = out[j-1], out[j]
			j--
		}
	}
	return out
}

func (sw *swarm) pieceHasWorkLocked(index int) bool {
	if index < 0 || index >= len(sw.got) {
		return false
	}
	for slot, done := range sw.got[index] {
		if done {
			continue
		}
		if index < len(sw.asked) && slot < len(sw.asked[index]) && sw.asked[index][slot] {
			continue
		}
		return true
	}
	return false
}

func (sw *swarm) peerHasPieceLocked(peer *peerState, index int) bool {
	if peer == nil || peer.bitfield == nil {
		return true
	}
	return peer.bitfield.has(index)
}

func (sw *swarm) pieceBetterLocked(a, b int) bool {
	sa, sb := 0, 0
	if a < len(sw.pieceScore) {
		sa = sw.pieceScore[a]
	}
	if b < len(sw.pieceScore) {
		sb = sw.pieceScore[b]
	}
	if sa != sb {
		return sa > sb
	}
	aa, ab := sw.availabilityValueLocked(a), sw.availabilityValueLocked(b)
	if aa != ab {
		return aa < ab
	}
	return a < b
}

func (sw *swarm) pickPieceLocked(peer *peerState) int {
	got := sw.pickPiecesLocked(peer, 1)
	if len(got) == 0 {
		return -1
	}
	return got[0]
}

func (sw *swarm) pieceEligibleLocked(peer *peerState, index int) bool {
	if index < 0 || index >= len(sw.have) || sw.have[index] {
		return false
	}
	if index < len(sw.pieceWant) && !sw.pieceWant[index] {
		return false
	}
	if !sw.peerHasPieceLocked(peer, index) {
		return false
	}
	return sw.pieceHasWorkLocked(index)
}

func (sw *swarm) pickPiecesLocked(peer *peerState, limit int) []int {
	sw.ensurePieceCacheLocked()
	if limit <= 0 {
		return nil
	}
	n := len(sw.have)
	scan := sw.wantedMissingLocked()
	if sw.sequential {
		out := make([]int, 0, limit)
		for _, i := range scan {
			if len(out) >= limit {
				break
			}
			if sw.pieceEligibleLocked(peer, i) {
				out = append(out, i)
			}
		}
		return out
	}
	best := make([]int, 0, limit)
	for _, i := range scan {
		if i < 0 || i >= n || !sw.pieceEligibleLocked(peer, i) {
			continue
		}
		if len(best) < limit {
			best = append(best, i)
			for j := len(best) - 1; j > 0 && sw.pieceBetterLocked(best[j], best[j-1]); j-- {
				best[j], best[j-1] = best[j-1], best[j]
			}
			continue
		}
		if !sw.pieceBetterLocked(i, best[len(best)-1]) {
			continue
		}
		best[len(best)-1] = i
		for j := len(best) - 1; j > 0 && sw.pieceBetterLocked(best[j], best[j-1]); j-- {
			best[j], best[j-1] = best[j-1], best[j]
		}
	}
	return best
}

func (sw *swarm) wantedMissingLocked() []int {
	if len(sw.wantedMissing) > 0 || sw.wantedLeft == 0 {
		return sw.wantedMissing
	}
	sw.rebuildWantedMissingLocked()
	return sw.wantedMissing
}

func (sw *swarm) rebuildWantedMissingLocked() {
	n := len(sw.have)
	out := make([]int, 0, n)
	for i := 0; i < n; i++ {
		if sw.have[i] {
			continue
		}
		if i < len(sw.pieceWant) && !sw.pieceWant[i] {
			continue
		}
		out = append(out, i)
	}
	sw.wantedMissing = out
}

func (sw *swarm) noteHavePieceLocked(index int) {
	if index < 0 || index >= len(sw.have) {
		return
	}
	if !sw.have[index] {
		sw.have[index] = true
		sw.haveCount++
		if index < len(sw.pieceWant) && sw.pieceWant[index] && sw.wantedLeft > 0 {
			sw.wantedLeft--
		}
		sw.availSum++
		sw.dropWantedMissingLocked(index)
	}
	sw.clearPieceActiveLocked(index)
}

func (sw *swarm) dropWantedMissingLocked(index int) {
	for i, piece := range sw.wantedMissing {
		if piece == index {
			sw.wantedMissing = append(sw.wantedMissing[:i], sw.wantedMissing[i+1:]...)
			return
		}
	}
}

func (sw *swarm) needsLocked() bool {
	if sw.meta == nil {
		return true
	}
	sw.ensurePieceCacheLocked()
	return sw.wantedLeft > 0
}
