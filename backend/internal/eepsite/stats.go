package eepsite

import (
	"sync"
	"time"
)

const (
	maxRecentEvents = 500
	minuteWindow    = 24 * 60
	chartBuckets    = 72 // 6 hours of 5-minute buckets
)

// AccessEvent is one recorded request against a local eepsite server.
type AccessEvent struct {
	Time       string `json:"time"`
	Method     string `json:"method"`
	Path       string `json:"path"`
	Status     int    `json:"status"`
	Bytes      int    `json:"bytes"`
	DurationMs int64  `json:"durationMs"`
}

// MinuteBucket is one rolling minute of request and byte totals.
type MinuteBucket struct {
	Unix     int64 `json:"t"`
	Requests int   `json:"requests"`
	Bytes    int64 `json:"bytes"`
	Errors   int   `json:"errors"`
}

// ChartBucket is a 5-minute traffic sample used by the 6-hour overview chart.
type ChartBucket struct {
	Unix     int64  `json:"t"`
	Label    string `json:"label"`
	Requests int    `json:"requests"`
	Bytes    int64  `json:"bytes"`
	Errors   int    `json:"errors"`
}

// SiteStats is the live traffic snapshot for one eepsite.
type SiteStats struct {
	Hits           int            `json:"hits"`
	Bytes          int64          `json:"bytes"`
	Recent         []AccessEvent  `json:"recent"`
	RequestsPerMin float64        `json:"requestsPerMin"`
	Requests24h    int            `json:"requests24h"`
	Bytes24h       int64          `json:"bytes24h"`
	Errors24h      int            `json:"errors24h"`
	ErrorRate      float64        `json:"errorRate"`
	ServedPerSec   float64        `json:"servedPerSec"`
	Sparkline      []int          `json:"sparkline"`
	Chart6h        []ChartBucket  `json:"chart6h"`
	Minutes        []MinuteBucket `json:"minutes,omitempty"`
}

type siteMeter struct {
	hits    int
	bytes   int64
	recent  []AccessEvent
	minutes map[int64]*MinuteBucket
}

var statsMu sync.Mutex
var siteStats = map[string]*siteMeter{}

func meterLocked(id string) *siteMeter {
	st := siteStats[id]
	if st == nil {
		st = &siteMeter{minutes: map[int64]*MinuteBucket{}}
		siteStats[id] = st
	}
	if st.minutes == nil {
		st.minutes = map[int64]*MinuteBucket{}
	}
	return st
}

func recordHit(id, method, path string, status, n int, durationMs int64) {
	now := time.Now()
	statsMu.Lock()
	defer statsMu.Unlock()
	st := meterLocked(id)
	st.hits++
	st.bytes += int64(n)
	st.recent = append(st.recent, AccessEvent{
		Time: now.Format(time.RFC3339), Method: method, Path: path,
		Status: status, Bytes: n, DurationMs: durationMs,
	})
	if len(st.recent) > maxRecentEvents {
		st.recent = st.recent[len(st.recent)-maxRecentEvents:]
	}
	minute := now.Unix() / 60
	b := st.minutes[minute]
	if b == nil {
		b = &MinuteBucket{Unix: minute * 60}
		st.minutes[minute] = b
	}
	b.Requests++
	b.Bytes += int64(n)
	if status >= 400 {
		b.Errors++
	}
	cutoff := minute - minuteWindow
	for k := range st.minutes {
		if k < cutoff {
			delete(st.minutes, k)
		}
	}
}

func snapshotStats(id string) SiteStats {
	statsMu.Lock()
	defer statsMu.Unlock()
	st := siteStats[id]
	if st == nil {
		return emptyStats()
	}
	return buildStatsLocked(st, time.Now())
}

func emptyStats() SiteStats {
	return SiteStats{
		Recent:    []AccessEvent{},
		Sparkline: make([]int, 12),
		Chart6h:   emptyChart(time.Now()),
	}
}

func buildStatsLocked(st *siteMeter, now time.Time) SiteStats {
	out := SiteStats{
		Hits:   st.hits,
		Bytes:  st.bytes,
		Recent: append([]AccessEvent{}, st.recent...),
	}
	minute := now.Unix() / 60
	var req24, err24 int
	var bytes24 int64
	minutes := make([]MinuteBucket, 0, minuteWindow)
	for i := minuteWindow - 1; i >= 0; i-- {
		key := minute - int64(i)
		if b := st.minutes[key]; b != nil {
			minutes = append(minutes, *b)
			req24 += b.Requests
			bytes24 += b.Bytes
			err24 += b.Errors
		}
	}
	out.Minutes = minutes
	out.Requests24h = req24
	out.Bytes24h = bytes24
	out.Errors24h = err24
	if req24 > 0 {
		out.ErrorRate = float64(err24) / float64(req24)
	}

	cutoff := now.Add(-time.Minute)
	recentMin := 0
	var recentBytes int64
	for i := len(st.recent) - 1; i >= 0; i-- {
		ts, err := time.Parse(time.RFC3339, st.recent[i].Time)
		if err != nil || ts.Before(cutoff) {
			break
		}
		recentMin++
		recentBytes += int64(st.recent[i].Bytes)
	}
	out.RequestsPerMin = float64(recentMin)
	out.ServedPerSec = float64(recentBytes) / 60

	spark := make([]int, 12)
	for i := 0; i < 12; i++ {
		key := minute - int64(11-i)
		if b := st.minutes[key]; b != nil {
			spark[i] = b.Requests
		}
	}
	out.Sparkline = spark
	out.Chart6h = chartFromMinutes(st, now)
	return out
}

func emptyChart(now time.Time) []ChartBucket {
	return chartFromMinutes(&siteMeter{minutes: map[int64]*MinuteBucket{}}, now)
}

func chartFromMinutes(st *siteMeter, now time.Time) []ChartBucket {
	end := now.Unix() / 300 * 300
	out := make([]ChartBucket, chartBuckets)
	for i := 0; i < chartBuckets; i++ {
		start := end - int64(chartBuckets-1-i)*300
		bucket := ChartBucket{
			Unix:  start,
			Label: time.Unix(start, 0).Format("15:04"),
		}
		for m := 0; m < 5; m++ {
			key := (start / 60) + int64(m)
			if b := st.minutes[key]; b != nil {
				bucket.Requests += b.Requests
				bucket.Bytes += b.Bytes
				bucket.Errors += b.Errors
			}
		}
		out[i] = bucket
	}
	return out
}

func clearStats(id string) {
	statsMu.Lock()
	defer statsMu.Unlock()
	delete(siteStats, id)
}

func (m *Manager) Stats(id string) SiteStats {
	return snapshotStats(id)
}

func (m *Manager) ClearStats(id string) {
	clearStats(id)
}

// SeedStatsForTest injects a recorded hit so API tests can assert durations.
func SeedStatsForTest(id, method, path string, status, n int, durationMs int64) {
	recordHit(id, method, path, status, n, durationMs)
}
