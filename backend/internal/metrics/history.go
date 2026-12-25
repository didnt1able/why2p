package metrics

import (
	"encoding/json"
	"os"
	"path/filepath"
	"time"
)

const (
	sampleEvery     = 15 * time.Second
	historyKeep     = 7 * 24 * time.Hour
	historyFileName = "metrics-history.json"
)

type BandwidthPoint struct {
	T           int64   `json:"t"`
	InboundBps  float64 `json:"inboundBps"`
	OutboundBps float64 `json:"outboundBps"`
}

type TrendPoint struct {
	T     int64 `json:"t"`
	Value int   `json:"value"`
}

type historySample struct {
	T           int64   `json:"t"`
	InboundBps  float64 `json:"in"`
	OutboundBps float64 `json:"out"`
	TransitBps  float64 `json:"tr"`
	Success     int     `json:"ok"`
	UptimeMs    int64   `json:"up"`
	ReachOK     bool    `json:"reach"`
	Received    uint64  `json:"rx"`
	Sent        uint64  `json:"tx"`
	Transit     uint64  `json:"tb"`
}

type historyState struct {
	Samples         []historySample `json:"samples"`
	LongestUptimeMs int64           `json:"longestUptimeMs"`
	TransitTotal    uint64          `json:"transitTotal"`
	LastTransit     uint64          `json:"lastTransit"`
	LastPID         int             `json:"lastPid"`
	TransitSeen     bool            `json:"transitSeen"`
}

func (c *Collector) historyPath() string {
	return filepath.Join(c.dirs.Data, historyFileName)
}

func (c *Collector) loadHistoryLocked() {
	if c.historyLoaded {
		return
	}
	c.historyLoaded = true
	raw, err := os.ReadFile(c.historyPath())
	if err != nil {
		return
	}
	var st historyState
	if json.Unmarshal(raw, &st) != nil {
		return
	}
	c.history = st
	before := len(c.history.Samples)
	c.compactHistoryLocked(time.Now())
	if len(c.history.Samples) != before {
		c.historyDirty = true
	}
}

func (c *Collector) saveHistoryLocked() error {
	raw, err := json.Marshal(c.history)
	if err != nil {
		return err
	}
	path := c.historyPath()
	c.mu.Unlock()
	werr := writeAtomic(path, raw)
	c.mu.Lock()
	return werr
}

func (c *Collector) applyTransitLocked(transit uint64, pid int) {
	same := c.history.TransitSeen && (c.history.LastPID == 0 || pid == 0 || c.history.LastPID == pid)
	c.history.TransitTotal, c.history.LastTransit = accumulate(c.history.TransitTotal, c.history.LastTransit, transit, same || !c.history.TransitSeen)
	c.history.TransitSeen = true
	if pid > 0 {
		c.history.LastPID = pid
	}
}

func (c *Collector) recordSampleLocked(in Input, now time.Time) bool {
	if !in.ControlOK {
		return false
	}
	if in.UptimeMs > c.history.LongestUptimeMs {
		c.history.LongestUptimeMs = in.UptimeMs
		c.historyDirty = true
	}
	if !c.lastSample.IsZero() && now.Sub(c.lastSample) < sampleEvery {
		return false
	}
	c.lastSample = now
	sample := historySample{
		T:           now.Unix(),
		InboundBps:  in.InboundBps,
		OutboundBps: in.OutboundBps,
		TransitBps:  in.TransitBps,
		Success:     in.TunnelSuccessRate,
		UptimeMs:    in.UptimeMs,
		ReachOK:     in.NetStatus == 0,
		Received:    c.state.ReceivedTotal,
		Sent:        c.state.SentTotal,
		Transit:     c.history.TransitTotal,
	}
	c.history.Samples = append(c.history.Samples, sample)
	c.pruneHistoryLocked(now)
	c.compactHistoryLocked(now)
	return true
}

func (c *Collector) pruneHistoryLocked(now time.Time) {
	cutoff := now.Add(-historyKeep).Unix()
	i := 0
	for i < len(c.history.Samples) && c.history.Samples[i].T < cutoff {
		i++
	}
	if i > 0 {
		c.history.Samples = append([]historySample{}, c.history.Samples[i:]...)
	}
}

func (c *Collector) compactHistoryLocked(now time.Time) {
	samples := c.history.Samples
	if len(samples) == 0 {
		return
	}
	hourAgo := now.Add(-time.Hour).Unix()
	dayAgo := now.Add(-24 * time.Hour).Unix()
	out := make([]historySample, 0, len(samples))
	var lastKept historySample
	haveLast := false
	for _, sample := range samples {
		keep := true
		if haveLast {
			switch {
			case sample.T < dayAgo:
				keep = sample.T-lastKept.T >= 300
			case sample.T < hourAgo:
				keep = sample.T-lastKept.T >= 60
			}
		}
		if !keep {
			continue
		}
		out = append(out, sample)
		lastKept = sample
		haveLast = true
	}
	if len(out) > 0 && out[len(out)-1].T != samples[len(samples)-1].T {
		out = append(out, samples[len(samples)-1])
	}
	c.history.Samples = out
}

func samplesSince(samples []historySample, now time.Time, window time.Duration) []historySample {
	cutoff := now.Add(-window).Unix()
	var out []historySample
	for _, sample := range samples {
		if sample.T >= cutoff {
			out = append(out, sample)
		}
	}
	return out
}

func downsampleBandwidth(samples []historySample, bucket time.Duration) []BandwidthPoint {
	if len(samples) == 0 {
		return []BandwidthPoint{}
	}
	if bucket <= sampleEvery {
		out := make([]BandwidthPoint, 0, len(samples))
		for _, sample := range samples {
			out = append(out, BandwidthPoint{T: sample.T, InboundBps: sample.InboundBps, OutboundBps: sample.OutboundBps})
		}
		return out
	}
	step := int64(bucket / time.Second)
	if step < 1 {
		step = 1
	}
	var out []BandwidthPoint
	var bucketStart int64
	var inSum, outSum float64
	var n int
	flush := func(t int64) {
		if n == 0 {
			return
		}
		out = append(out, BandwidthPoint{T: t, InboundBps: inSum / float64(n), OutboundBps: outSum / float64(n)})
		inSum, outSum, n = 0, 0, 0
	}
	for _, sample := range samples {
		start := sample.T - (sample.T % step)
		if n > 0 && start != bucketStart {
			flush(bucketStart)
		}
		bucketStart = start
		inSum += sample.InboundBps
		outSum += sample.OutboundBps
		n++
	}
	flush(bucketStart)
	return out
}

func downsampleTrend(samples []historySample, bucket time.Duration) []TrendPoint {
	if len(samples) == 0 {
		return []TrendPoint{}
	}
	step := int64(bucket / time.Second)
	if step < 1 {
		step = 1
	}
	var out []TrendPoint
	var bucketStart int64
	var sum, n int
	flush := func(t int64) {
		if n == 0 {
			return
		}
		out = append(out, TrendPoint{T: t, Value: sum / n})
		sum, n = 0, 0
	}
	for _, sample := range samples {
		start := sample.T - (sample.T % step)
		if n > 0 && start != bucketStart {
			flush(bucketStart)
		}
		bucketStart = start
		sum += sample.Success
		n++
	}
	flush(bucketStart)
	return out
}

func windowDelta(samples []historySample, pick func(historySample) uint64) (uint64, bool) {
	if len(samples) < 2 {
		return 0, false
	}
	first := pick(samples[0])
	last := pick(samples[len(samples)-1])
	if last < first {
		return last, true
	}
	return last - first, true
}

func reachablePercent(samples []historySample) (float64, int, bool) {
	if len(samples) == 0 {
		return 0, 0, false
	}
	ok := 0
	for _, sample := range samples {
		if sample.ReachOK {
			ok++
		}
	}
	return (float64(ok) / float64(len(samples))) * 100, len(samples), true
}

func historySpanSeconds(samples []historySample) int64 {
	if len(samples) < 2 {
		return 0
	}
	span := samples[len(samples)-1].T - samples[0].T
	if span < 0 {
		return 0
	}
	return span
}

func windowLabel(spanSeconds, wantSeconds int64) string {
	if spanSeconds <= 0 {
		return "Collecting local samples"
	}
	if spanSeconds+60 >= wantSeconds {
		switch wantSeconds {
		case 3600:
			return "Last hour"
		case 86400:
			return "Last 24 hours"
		case 7 * 86400:
			return "Last 7 days"
		}
	}
	return "Since sampling started (" + formatSpan(spanSeconds) + ")"
}

func formatSpan(seconds int64) string {
	if seconds < 60 {
		return itoa(int(seconds)) + "s"
	}
	if seconds < 3600 {
		return itoa(int(seconds/60)) + "m"
	}
	if seconds < 86400 {
		h := seconds / 3600
		m := (seconds % 3600) / 60
		if m == 0 {
			return itoa(int(h)) + "h"
		}
		return itoa(int(h)) + "h " + itoa(int(m)) + "m"
	}
	d := seconds / 86400
	h := (seconds % 86400) / 3600
	if h == 0 {
		return itoa(int(d)) + "d"
	}
	return itoa(int(d)) + "d " + itoa(int(h)) + "h"
}
