package reachability

import (
	"fmt"
	"regexp"
	"strings"
	"time"
)

// Bundled i2pd reports RouterContext::RouterStatus through I2PControl.
// Those codes are not the Java I2P 0..14 table:
//
//	0 OK, 1 Firewalled, 2 Unknown, 3 Proxy, 4 Mesh, 5 Stan.
//
// The web console is the cross-check. It prints the same names and appends
// " (Testing)" while a peer test is running and " - Symmetric NAT" (and the
// other router errors) when one is known. Code 2 therefore often means the
// peer test has not confirmed inbound reachability, which the UI calls Testing
// instead of leaving the badge as Unknown.
const (
	CodeOK         = 0
	CodeFirewalled = 1
	CodeUnknown    = 2
	CodeProxy      = 3
	CodeMesh       = 4
	CodeStan       = 5
)

type ConsoleStatus struct {
	V4      string
	V6      string
	Testing bool
	Error   string
	HasV4   bool
}

type Input struct {
	Running         bool
	ControlOK       bool
	Code            int
	Console         string
	UptimeMs        int64
	Port            string
	IfName          string
	UPnP            bool
	OutboundTunnels int
	InboundTunnels  int
	InState         time.Duration
}

type Outcome struct {
	Label       string `json:"label"`
	Explanation string `json:"explanation"`
	Detail      string `json:"detail"`
	Code        int    `json:"code"`
	Testing     bool   `json:"testing"`
	Error       string `json:"error,omitempty"`
	Source      string `json:"source"`
	Port        string `json:"port"`
}

var (
	statusV4 = regexp.MustCompile(`(?i)Network status:</b>\s*([^<]+)`)
	statusV6 = regexp.MustCompile(`(?i)Network status v6:</b>\s*([^<]+)`)
)

// ParseConsole reads the i2pd web console home page.
func ParseConsole(html string) ConsoleStatus {
	var st ConsoleStatus
	if m := statusV4.FindStringSubmatch(html); len(m) == 2 {
		st.HasV4 = true
		st.V4, st.Testing, st.Error = splitConsole(m[1])
	}
	if m := statusV6.FindStringSubmatch(html); len(m) == 2 {
		st.V6, _, _ = splitConsole(m[1])
	}
	return st
}

func splitConsole(raw string) (label string, testing bool, errText string) {
	text := strings.TrimSpace(raw)
	text = strings.Join(strings.Fields(text), " ")
	if i := strings.Index(text, "("); i >= 0 && strings.Contains(strings.ToLower(text), "testing") {
		testing = true
		text = strings.TrimSpace(text[:i])
	}
	if i := strings.Index(text, " - "); i >= 0 {
		errText = strings.TrimSpace(text[i+3:])
		text = strings.TrimSpace(text[:i])
	}
	return text, testing, errText
}

// Explain turns a live router reading into the label and sentence shown in the UI.
func Explain(in Input) Outcome {
	port := strings.TrimSpace(in.Port)
	if port == "" || port == "0" {
		port = "auto"
	}
	out := Outcome{Code: in.Code, Port: port, Detail: durationText(in.InState)}
	if !in.Running {
		out.Label = "Offline"
		out.Source = "process"
		out.Explanation = "The router is not running, so inbound reachability is not being tested."
		out.Detail = ""
		return out
	}

	consoleLabel, testing, errText := splitConsole(in.Console)
	if strings.TrimSpace(in.Console) != "" && !strings.Contains(in.Console, "</b>") {
		consoleLabel, testing, errText = splitConsole(in.Console)
	}
	out.Testing = testing
	out.Error = errText
	switch {
	case in.ControlOK && strings.TrimSpace(in.Console) != "":
		out.Source = "i2pcontrol+webconsole"
	case strings.TrimSpace(in.Console) != "":
		out.Source = "webconsole"
	case in.ControlOK:
		out.Source = "i2pcontrol"
	default:
		out.Source = "none"
	}

	out.Label = displayLabel(in.Code, consoleLabel, errText, testing, in.ControlOK || strings.TrimSpace(in.Console) != "")
	out.Explanation = explanation(out.Label, port, in)
	if hint := contextHint(in); hint != "" && out.Label != "OK" && out.Label != "Offline" {
		out.Explanation = out.Explanation + " " + hint
	}
	return out
}

func displayLabel(code int, console, errText string, testing, haveSignal bool) string {
	blob := strings.ToLower(console + " " + errText)
	switch {
	case strings.Contains(blob, "symmetric"):
		return "Symmetric NAT"
	case strings.Contains(blob, "clock"):
		return "Clock skew"
	case strings.Contains(blob, "hidden"):
		return "Hidden"
	case testing || strings.Contains(blob, "testing"):
		return "Testing"
	case strings.HasPrefix(blob, "ok") || console == "OK":
		return "OK"
	case strings.Contains(blob, "firewall"):
		return "Firewalled"
	case strings.Contains(blob, "proxy"):
		return "Proxy"
	case strings.Contains(blob, "mesh"):
		return "Mesh"
	case console == "Stan" || strings.HasPrefix(blob, "stan"):
		return "Stan"
	}
	if !haveSignal {
		return "Checking"
	}
	switch code {
	case CodeOK:
		return "OK"
	case CodeFirewalled:
		return "Firewalled"
	case CodeUnknown:
		return "Testing"
	case CodeProxy:
		return "Proxy"
	case CodeMesh:
		return "Mesh"
	case CodeStan:
		return "Stan"
	case 11:
		return "Symmetric NAT"
	default:
		if name := extraCode(code); name != "" {
			return name
		}
		if code < 0 {
			return "Checking"
		}
		return fmt.Sprintf("Status %d", code)
	}
}

// extraCode labels values outside i2pd's 0..5 enum. Bundled i2pd does not emit
// these; they match the Java I2P I2PControl names so a numeric code is never
// shown as a bare Unknown.
func extraCode(code int) string {
	switch code {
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
	case 12:
		return "UDP port in use"
	case 13:
		return "No active peers"
	case 14:
		return "UDP disabled and TCP unset"
	default:
		return ""
	}
}

func explanation(label, port string, in Input) string {
	minutes := in.UptimeMs / 60000
	switch label {
	case "OK":
		return fmt.Sprintf("Reachable — peers can connect directly on port %s.", port)
	case "Firewalled":
		return fmt.Sprintf("Firewalled — outbound I2P works via introducers, but inbound port %s isn't directly reachable.", port)
	case "Symmetric NAT":
		return fmt.Sprintf("Symmetric NAT — peers see a different external port for every connection, so inbound port %s is not directly reachable. Outbound I2P and eepsites still work via introducers.", port)
	case "Proxy":
		return fmt.Sprintf("Proxy — this router is reachable only through a proxy path. Direct inbound connections to port %s are not available.", port)
	case "Mesh":
		return "Mesh — reachability is through a mesh overlay rather than a public inbound port."
	case "Stan":
		return "Stan — the router is not publishing its transport address, so peers cannot open a direct inbound connection."
	case "Hidden":
		return fmt.Sprintf("Hidden — the router is not publishing a reachable address for port %s.", port)
	case "Clock skew":
		return "Clock skew — the router clock disagrees with the network, so peer tests cannot complete."
	case "Checking":
		return "i2pd is running, but neither I2PControl nor the web console has reported reachability yet."
	case "Testing":
		if minutes < 3 {
			return fmt.Sprintf("Testing inbound reachability (checking if peers can reach port %s directly; outbound tunnels already work if active).", port)
		}
		return fmt.Sprintf("Still testing after %dm — likely firewalled behind NAT/VPN (no direct inbound connections yet). Outbound I2P and eepsites still work via introducers; forward UDP/TCP port %s if you want direct OK status.", minutes, port)
	default:
		return fmt.Sprintf("%s — inbound reachability for port %s is not confirmed.", label, port)
	}
}

func contextHint(in Input) string {
	var parts []string
	if vpnLike(in.IfName) && !in.UPnP {
		parts = append(parts, fmt.Sprintf("Bound to %s with UPnP off.", in.IfName))
	}
	if in.OutboundTunnels > 0 {
		parts = append(parts, fmt.Sprintf("%d outbound tunnels are up.", in.OutboundTunnels))
	}
	return strings.Join(parts, " ")
}

func vpnLike(ifname string) bool {
	n := strings.ToLower(ifname)
	for _, p := range []string{"proton", "wg", "tun", "tap", "nord", "mullvad", "tailscale", "vpn"} {
		if strings.Contains(n, p) {
			return true
		}
	}
	return false
}

func durationText(d time.Duration) string {
	if d <= 0 {
		return "Just entered this state"
	}
	if d < time.Minute {
		return fmt.Sprintf("In this state for %ds", int(d.Seconds()))
	}
	return fmt.Sprintf("In this state for %dm", int(d.Minutes()))
}
