package metrics

import (
	"net"
	"regexp"
	"sort"
	"strings"
)

// TransportSession is one established peer from the local i2pd transports page.
// The IP stays inside the backend; API snapshots expose only protocol, family,
// and country aggregates. Peer-quality rows may also include the IdentHash
// abbreviation and session RX/TX bytes.
type TransportSession struct {
	IP          string
	Protocol    string
	Family      string
	IdentAbbrev string
	RxBytes     int64
	TxBytes     int64
}

var (
	transportHeader = regexp.MustCompile(`(?i)\b(NTCP2|SSU2)(v6)?\b`)
	identAbbrevRe   = regexp.MustCompile(`(?:^|[\s⇒])([A-Za-z0-9~-]{4}):\s+`)
	sessionBytesRe  = regexp.MustCompile(`\[(\d+):(\d+)\]`)
)

// ParseTransportSessions reads established NTCP2/SSU2 sessions from i2pd's
// local ?page=transports HTML. IPv4 and IPv6 peers are listed in separate
// protocol sections.
func ParseTransportSessions(body string) []TransportSession {
	protocol := ""
	family := ""
	seen := map[string]struct{}{}
	var out []TransportSession
	for _, raw := range strings.Split(body, "\n") {
		line := strings.TrimSpace(stripTags(raw))
		if line == "" {
			continue
		}
		if match := transportHeader.FindStringSubmatch(line); match != nil && looksLikeTransportHeader(line) {
			protocol = strings.ToUpper(match[1])
			if match[2] != "" {
				family = "ipv6"
			} else {
				family = "ipv4"
			}
			continue
		}
		if protocol == "" {
			continue
		}
		ipText := sessionIP(line)
		if ipText == "" {
			continue
		}
		ip := net.ParseIP(ipText)
		if ip == nil {
			continue
		}
		key := protocol + "|" + ip.String()
		if _, ok := seen[key]; ok {
			continue
		}
		seen[key] = struct{}{}
		fam := family
		if ip.To4() == nil {
			fam = "ipv6"
		} else if fam == "" {
			fam = "ipv4"
		}
		rx, tx := sessionByteCounts(line)
		out = append(out, TransportSession{
			IP:          ip.String(),
			Protocol:    protocol,
			Family:      fam,
			IdentAbbrev: sessionIdentAbbrev(line),
			RxBytes:     rx,
			TxBytes:     tx,
		})
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Protocol != out[j].Protocol {
			return out[i].Protocol < out[j].Protocol
		}
		return out[i].IP < out[j].IP
	})
	return out
}

func looksLikeTransportHeader(line string) bool {
	upper := strings.ToUpper(line)
	if strings.Contains(upper, "SESSION") {
		return false
	}
	return strings.Contains(upper, "NTCP2") || strings.Contains(upper, "SSU2")
}

func sessionIdentAbbrev(line string) string {
	if match := identAbbrevRe.FindStringSubmatch(line); len(match) > 1 {
		return match[1]
	}
	return ""
}

func sessionByteCounts(line string) (rx, tx int64) {
	match := sessionBytesRe.FindStringSubmatch(line)
	if len(match) < 3 {
		return 0, 0
	}
	// i2pd prints [SentBytes:ReceivedBytes].
	tx = parseInt64(match[1])
	rx = parseInt64(match[2])
	return rx, tx
}

func parseInt64(text string) int64 {
	var n int64
	for _, c := range text {
		if c < '0' || c > '9' {
			return n
		}
		n = n*10 + int64(c-'0')
	}
	return n
}

func sessionIP(line string) string {
	if match := ipv6Peer.FindStringSubmatch(line); len(match) > 1 {
		return match[1]
	}
	if match := ipv4Peer.FindString(line); match != "" {
		return match
	}
	return ""
}

func stripTags(s string) string {
	var b strings.Builder
	inTag := false
	for _, r := range s {
		switch {
		case r == '<':
			inTag = true
		case r == '>':
			inTag = false
		case !inTag:
			b.WriteRune(r)
		}
	}
	return b.String()
}

func uniqueSessionIPs(sessions []TransportSession) []string {
	seen := map[string]struct{}{}
	var out []string
	for _, session := range sessions {
		if _, ok := seen[session.IP]; ok {
			continue
		}
		seen[session.IP] = struct{}{}
		out = append(out, session.IP)
	}
	sort.Strings(out)
	return out
}
