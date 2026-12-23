package torrents

import (
	"sync"
	"time"
)

// Limiter is a token-bucket rate limiter. A rate of 0 means unlimited.
type Limiter struct {
	mu     sync.Mutex
	rate   int64
	tokens float64
	last   time.Time
}

func (l *Limiter) SetRate(bytesPerSec int64) {
	if l == nil {
		return
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	if bytesPerSec < 0 {
		bytesPerSec = 0
	}
	l.rate = bytesPerSec
	if l.tokens > float64(bytesPerSec) && bytesPerSec > 0 {
		l.tokens = float64(bytesPerSec)
	}
}

func (l *Limiter) Rate() int64 {
	if l == nil {
		return 0
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.rate
}

// Wait blocks until n bytes may proceed. Unlimited limiters return immediately.
func (l *Limiter) Wait(n int) {
	if l == nil || n <= 0 {
		return
	}
	for {
		l.mu.Lock()
		rate := l.rate
		if rate <= 0 {
			l.mu.Unlock()
			return
		}
		now := time.Now()
		if l.last.IsZero() {
			l.last = now
			l.tokens = float64(rate)
		}
		elapsed := now.Sub(l.last).Seconds()
		if elapsed > 0 {
			l.tokens += elapsed * float64(rate)
			if l.tokens > float64(rate) {
				l.tokens = float64(rate)
			}
			l.last = now
		}
		if l.tokens >= float64(n) {
			l.tokens -= float64(n)
			l.mu.Unlock()
			return
		}
		need := float64(n) - l.tokens
		wait := time.Duration(need / float64(rate) * float64(time.Second))
		l.mu.Unlock()
		if wait < time.Millisecond {
			wait = time.Millisecond
		}
		if wait > 200*time.Millisecond {
			wait = 200 * time.Millisecond
		}
		time.Sleep(wait)
	}
}

// Limits is the persisted global transfer cap set.
type Limits struct {
	DownLimit    int64 `json:"downLimit"`
	UpLimit      int64 `json:"upLimit"`
	AltDownLimit int64 `json:"altDownLimit"`
	AltUpLimit   int64 `json:"altUpLimit"`
	AltEnabled   bool  `json:"altEnabled"`
}

func (lim Limits) activeDown() int64 {
	if lim.AltEnabled {
		return lim.AltDownLimit
	}
	return lim.DownLimit
}

func (lim Limits) activeUp() int64 {
	if lim.AltEnabled {
		return lim.AltUpLimit
	}
	return lim.UpLimit
}
