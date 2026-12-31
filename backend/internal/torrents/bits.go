package torrents

// bitset stores one bit per piece or block. Peer bitfields used to be []bool,
// which cost a byte per piece per peer on large torrents.
type bitset []byte

func newBitset(n int) bitset {
	if n <= 0 {
		return nil
	}
	return make(bitset, (n+7)/8)
}

func bitsetFromBools(bits []bool) bitset {
	out := newBitset(len(bits))
	for i, ok := range bits {
		if ok {
			out.set(i)
		}
	}
	return out
}

func (b bitset) len() int {
	return len(b) * 8
}

func (b bitset) has(i int) bool {
	if i < 0 || i/8 >= len(b) {
		return false
	}
	return b[i/8]&(1<<(7-uint(i%8))) != 0
}

func (b bitset) set(i int) {
	if i < 0 || i/8 >= len(b) {
		return
	}
	b[i/8] |= 1 << (7 - uint(i%8))
}

func (b bitset) clear(i int) {
	if i < 0 || i/8 >= len(b) {
		return
	}
	b[i/8] &^= 1 << (7 - uint(i%8))
}

func (b bitset) count(n int) int {
	got := 0
	for i := 0; i < n; i++ {
		if b.has(i) {
			got++
		}
	}
	return got
}

func (b bitset) bools(n int) []bool {
	out := make([]bool, n)
	for i := 0; i < n; i++ {
		out[i] = b.has(i)
	}
	return out
}
