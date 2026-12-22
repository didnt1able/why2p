package torrents

import (
	"context"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"time"
)

// Announce fetches peers for an .i2p tracker through the local I2P HTTP proxy.
func Announce(ctx context.Context, proxyURL, tracker string, q url.Values) ([]string, error) {
	if err := ValidateTracker(tracker); err != nil {
		return nil, err
	}
	proxy, err := url.Parse(proxyURL)
	if err != nil || proxy.Hostname() == "" {
		return nil, fmt.Errorf("HTTP proxy is not configured")
	}
	if ip := net.ParseIP(proxy.Hostname()); ip == nil || !ip.IsLoopback() {
		return nil, ErrClearnet
	}
	transport := &http.Transport{
		Proxy: http.ProxyURL(proxy),
		DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
			return GuardedDial(ctx, network, addr)
		},
	}
	client := &http.Client{Transport: transport, Timeout: 90 * time.Second}
	u, err := url.Parse(tracker)
	if err != nil {
		return nil, err
	}
	u.RawQuery = q.Encode()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return nil, err
	}
	if resp.StatusCode >= 300 {
		return nil, fmt.Errorf("tracker %s", resp.Status)
	}
	return parsePeers(body)
}

func parsePeers(body []byte) ([]string, error) {
	v, err := Unmarshal(body)
	if err != nil {
		return nil, err
	}
	root, ok := v.(map[string]any)
	if !ok {
		return nil, fmt.Errorf("tracker reply is not a dictionary")
	}
	if reason := asString(root["failure reason"]); reason != "" {
		return nil, fmt.Errorf("%s", reason)
	}
	switch peers := root["peers"].(type) {
	case string:
		return nil, ErrClearnet
	case []any:
		var out []string
		for _, item := range peers {
			m, ok := item.(map[string]any)
			if !ok {
				continue
			}
			ip := asString(m["ip"])
			if ip == "" {
				ip = asString(m["peer id"])
			}
			if err := ValidatePeer(ip); err != nil {
				continue
			}
			out = append(out, ip)
		}
		return out, nil
	default:
		return nil, nil
	}
}
