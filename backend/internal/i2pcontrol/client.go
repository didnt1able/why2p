package i2pcontrol

import (
	"bytes"
	"crypto/tls"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"sync"
	"time"
)

type Client struct {
	BaseURL  string
	Password string
	http     *http.Client
	mu       sync.Mutex
	token    string
}

type RouterStats struct {
	Version            string  `json:"version"`
	RouterStatus       string  `json:"routerStatus"`
	Ready              bool    `json:"ready"`
	NetStatus          int     `json:"netStatus"`
	NetStatusText      string  `json:"netStatusText"`
	NetStatusV6        int     `json:"netStatusV6"`
	UptimeMs           int64   `json:"uptimeMs"`
	InboundBps         float64 `json:"inboundBps"`
	OutboundBps        float64 `json:"outboundBps"`
	InboundBps15s      float64 `json:"inboundBps15s"`
	OutboundBps15s     float64 `json:"outboundBps15s"`
	TransitBps15s      float64 `json:"transitBps15s"`
	KnownPeers         int     `json:"knownPeers"`
	ActivePeers        int     `json:"activePeers"`
	Floodfills         int     `json:"floodfills"`
	LeaseSets          int     `json:"leasesets"`
	Participating      int     `json:"participatingTunnels"`
	InboundTunnels     int     `json:"inboundTunnels"`
	OutboundTunnels    int     `json:"outboundTunnels"`
	TunnelSuccessRate  int     `json:"tunnelSuccessRate"`
	TunnelTotalSuccess int     `json:"tunnelTotalSuccessRate"`
	ReceivedBytes      float64 `json:"receivedBytes"`
	SentBytes          float64 `json:"sentBytes"`
	TransitBytes       float64 `json:"transitBytes"`
	Error              int     `json:"error"`
}

func New(host string, port int, password string) *Client {
	return &Client{
		BaseURL:  fmt.Sprintf("https://%s:%d/", host, port),
		Password: password,
		http: &http.Client{
			Timeout: 4 * time.Second,
			Transport: &http.Transport{
				TLSClientConfig: &tls.Config{InsecureSkipVerify: true}, // localhost self-signed i2pd cert
			},
		},
	}
}

func (c *Client) Authenticate() error {
	res, err := c.call("Authenticate", map[string]any{"API": 1, "Password": c.Password})
	if err != nil {
		return err
	}
	token, _ := res["Token"].(string)
	if token == "" {
		return fmt.Errorf("i2pcontrol: empty token")
	}
	c.mu.Lock()
	c.token = token
	c.mu.Unlock()
	return nil
}

func (c *Client) RouterInfo() (RouterStats, error) {
	if err := c.ensureToken(); err != nil {
		return RouterStats{}, err
	}
	keys := []string{
		"i2p.router.version",
		"i2p.router.status",
		"i2p.router.net.status",
		"i2p.router.net.status.v6",
		"i2p.router.uptime",
		"i2p.router.net.bw.inbound.1s",
		"i2p.router.net.bw.outbound.1s",
		"i2p.router.net.bw.inbound.15s",
		"i2p.router.net.bw.outbound.15s",
		"i2p.router.net.bw.transit.15s",
		"i2p.router.netdb.knownpeers",
		"i2p.router.netdb.activepeers",
		"i2p.router.netdb.floodfills",
		"i2p.router.netdb.leasesets",
		"i2p.router.net.tunnels.participating",
		"i2p.router.net.tunnels.inbound",
		"i2p.router.net.tunnels.outbound",
		"i2p.router.net.tunnels.successrate",
		"i2p.router.net.tunnels.totalsuccessrate",
		"i2p.router.net.total.received.bytes",
		"i2p.router.net.total.sent.bytes",
		"i2p.router.net.total.transit.bytes",
		"i2p.router.net.error",
	}
	params := map[string]any{}
	for _, k := range keys {
		params[k] = ""
	}
	// i2pd authenticates every method except Authenticate from params["Token"]
	// with exact casing. Token must stay in params; the bundled router skips it
	// as a RouterInfo key so polling does not log "unknown request Token".
	c.mu.Lock()
	params["Token"] = c.token
	c.mu.Unlock()
	res, err := c.call("RouterInfo", params)
	if err != nil {
		c.mu.Lock()
		c.token = ""
		c.mu.Unlock()
		return RouterStats{}, err
	}
	st := RouterStats{
		Version:            asString(res["i2p.router.version"]),
		RouterStatus:       asString(res["i2p.router.status"]),
		NetStatus:          asInt(res["i2p.router.net.status"]),
		NetStatusV6:        asInt(res["i2p.router.net.status.v6"]),
		UptimeMs:           asInt64(res["i2p.router.uptime"]),
		InboundBps:         asFloat(res["i2p.router.net.bw.inbound.1s"]),
		OutboundBps:        asFloat(res["i2p.router.net.bw.outbound.1s"]),
		InboundBps15s:      asFloat(res["i2p.router.net.bw.inbound.15s"]),
		OutboundBps15s:     asFloat(res["i2p.router.net.bw.outbound.15s"]),
		TransitBps15s:      asFloat(res["i2p.router.net.bw.transit.15s"]),
		KnownPeers:         asInt(res["i2p.router.netdb.knownpeers"]),
		ActivePeers:        asInt(res["i2p.router.netdb.activepeers"]),
		Floodfills:         asInt(res["i2p.router.netdb.floodfills"]),
		LeaseSets:          asInt(res["i2p.router.netdb.leasesets"]),
		Participating:      asInt(res["i2p.router.net.tunnels.participating"]),
		InboundTunnels:     asInt(res["i2p.router.net.tunnels.inbound"]),
		OutboundTunnels:    asInt(res["i2p.router.net.tunnels.outbound"]),
		TunnelSuccessRate:  asInt(res["i2p.router.net.tunnels.successrate"]),
		TunnelTotalSuccess: asInt(res["i2p.router.net.tunnels.totalsuccessrate"]),
		ReceivedBytes:      asFloat(res["i2p.router.net.total.received.bytes"]),
		SentBytes:          asFloat(res["i2p.router.net.total.sent.bytes"]),
		TransitBytes:       asFloat(res["i2p.router.net.total.transit.bytes"]),
		Error:              asInt(res["i2p.router.net.error"]),
	}
	st.Ready = st.RouterStatus == "1" || st.RouterStatus == "OK" || st.KnownPeers > 0
	st.NetStatusText = NetStatusText(st.NetStatus)
	return st, nil
}

func (c *Client) Reseed() error {
	return c.manager("Reseed")
}

func (c *Client) Shutdown() error {
	return c.manager("Shutdown")
}

func (c *Client) ShutdownGraceful() error {
	return c.manager("ShutdownGraceful")
}

func (c *Client) manager(action string) error {
	if err := c.ensureToken(); err != nil {
		return err
	}
	c.mu.Lock()
	token := c.token
	c.mu.Unlock()
	_, err := c.call("RouterManager", map[string]any{"Token": token, action: true})
	return err
}

func (c *Client) ensureToken() error {
	c.mu.Lock()
	ok := c.token != ""
	c.mu.Unlock()
	if ok {
		return nil
	}
	return c.Authenticate()
}

func (c *Client) call(method string, params map[string]any) (map[string]any, error) {
	body, _ := json.Marshal(map[string]any{
		"jsonrpc": "2.0",
		"id":      1,
		"method":  method,
		"params":  params,
	})
	req, err := http.NewRequest(http.MethodPost, c.BaseURL, bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := c.http.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	raw, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, err
	}
	var envelope struct {
		Result map[string]any `json:"result"`
		Error  *struct {
			Code    int    `json:"code"`
			Message string `json:"message"`
		} `json:"error"`
	}
	if err := json.Unmarshal(raw, &envelope); err != nil {
		return nil, fmt.Errorf("i2pcontrol decode: %w (%s)", err, truncate(string(raw), 180))
	}
	if envelope.Error != nil {
		return nil, fmt.Errorf("i2pcontrol: %s", envelope.Error.Message)
	}
	if envelope.Result == nil {
		return map[string]any{}, nil
	}
	return envelope.Result, nil
}

// NetStatusText names bundled i2pd's RouterStatus enum.
// 0 OK, 1 Firewalled, 2 Unknown, 3 Proxy, 4 Mesh, 5 Stan.
// Code 2 is the peer-test state the web console prints as "Unknown" or
// "Unknown (Testing)". The reachability package turns that into a Testing
// outcome so the UI does not stop at the word Unknown.
// Codes above 5 are not emitted by this i2pd; they keep the Java I2P names
// so an unexpected number is still a readable status.
func NetStatusText(code int) string {
	switch code {
	case 0:
		return "OK"
	case 1:
		return "Firewalled"
	case 2:
		return "Unknown"
	case 3:
		return "Proxy"
	case 4:
		return "Mesh"
	case 5:
		return "Stan"
	case 6:
		return "Firewalled with inbound TCP"
	case 7:
		return "Firewalled with UDP disabled"
	case 8:
		return "I2CP error"
	case 9:
		return "Clock skew"
	case 10:
		return "Private TCP address"
	case 11:
		return "Symmetric NAT"
	case 12:
		return "UDP port in use"
	case 13:
		return "No active peers"
	case 14:
		return "UDP disabled and TCP unset"
	default:
		return fmt.Sprintf("Status %d", code)
	}
}

func asString(v any) string {
	switch t := v.(type) {
	case string:
		return t
	case float64:
		return strconv.FormatFloat(t, 'f', -1, 64)
	case json.Number:
		return t.String()
	case nil:
		return ""
	default:
		return fmt.Sprint(t)
	}
}

func asInt(v any) int { return int(asInt64(v)) }

func asInt64(v any) int64 {
	switch t := v.(type) {
	case float64:
		return int64(t)
	case string:
		n, _ := strconv.ParseInt(t, 10, 64)
		return n
	case json.Number:
		n, _ := t.Int64()
		return n
	default:
		return 0
	}
}

func asFloat(v any) float64 {
	switch t := v.(type) {
	case float64:
		return t
	case string:
		n, _ := strconv.ParseFloat(t, 64)
		return n
	default:
		return 0
	}
}

func truncate(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n]
}
