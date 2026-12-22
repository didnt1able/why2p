package torrents

import (
	"context"
	"errors"
	"net"
	"strings"
)

// ErrClearnet is returned when a tracker or peer would leave I2P.
var ErrClearnet = errors.New("clearnet destination rejected")

// ValidateTracker allows only http(s) URLs whose host is an .i2p name.
func ValidateTracker(raw string) error {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return errors.New("tracker URL is empty")
	}
	u, err := parseURL(raw)
	if err != nil {
		return err
	}
	if u.scheme != "http" && u.scheme != "https" {
		return ErrClearnet
	}
	host := strings.TrimSuffix(strings.ToLower(u.host), ".")
	if net.ParseIP(host) != nil || !strings.HasSuffix(host, ".i2p") {
		return ErrClearnet
	}
	return nil
}

// ValidatePeer allows .i2p names and I2P destination strings. IP addresses are rejected.
func ValidatePeer(addr string) error {
	addr = strings.TrimSpace(addr)
	if addr == "" {
		return errors.New("peer address is empty")
	}
	host := addr
	if h, _, err := net.SplitHostPort(addr); err == nil {
		host = h
	}
	host = strings.Trim(host, "[]")
	if ip := net.ParseIP(host); ip != nil {
		return ErrClearnet
	}
	low := strings.ToLower(host)
	if strings.HasSuffix(low, ".i2p") {
		return nil
	}
	if looksLikeDestination(host) {
		return nil
	}
	return ErrClearnet
}

// GuardedDial refuses every non-loopback TCP/UDP dial so tracker and SAM
// traffic cannot fall back onto the clearnet.
func GuardedDial(ctx context.Context, network, addr string) (net.Conn, error) {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return nil, err
	}
	ip := net.ParseIP(strings.Trim(host, "[]"))
	if ip == nil || !ip.IsLoopback() {
		return nil, ErrClearnet
	}
	var d net.Dialer
	return d.DialContext(ctx, network, addr)
}

func ContactPeers(ctx context.Context, peers []string, dial func(string) error) error {
	var first error
	for _, peer := range peers {
		if err := ValidatePeer(peer); err != nil {
			continue
		}
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if err := dial(peer); err != nil && first == nil {
			first = err
		}
	}
	return first
}

func looksLikeDestination(host string) bool {
	if len(host) < 100 || strings.Contains(host, ".") {
		return false
	}
	for _, r := range host {
		switch {
		case r >= 'a' && r <= 'z', r >= 'A' && r <= 'Z', r >= '0' && r <= '9', r == '+', r == '/', r == '=', r == '~', r == '-':
		default:
			return false
		}
	}
	return true
}

type urlParts struct {
	scheme string
	host   string
}

func parseURL(raw string) (urlParts, error) {
	i := strings.Index(raw, "://")
	if i <= 0 {
		return urlParts{}, ErrClearnet
	}
	rest := raw[i+3:]
	if at := strings.LastIndex(rest, "@"); at >= 0 {
		rest = rest[at+1:]
	}
	host := rest
	if slash := strings.IndexAny(host, "/?#"); slash >= 0 {
		host = host[:slash]
	}
	if h, _, err := net.SplitHostPort(host); err == nil {
		host = h
	}
	return urlParts{scheme: strings.ToLower(raw[:i]), host: host}, nil
}
