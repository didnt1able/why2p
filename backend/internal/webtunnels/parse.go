package webtunnels

import (
	"fmt"
	"html"
	"io"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"

	"i2pd-desktop/backend/internal/tunnels"
)

type Hop struct {
	Label string `json:"label"`
	Role  string `json:"role"`
}

type Tunnel struct {
	Direction   string `json:"direction"`
	ID          string `json:"id"`
	State       string `json:"state"`
	Hops        []Hop  `json:"hops"`
	Bytes       string `json:"bytes,omitempty"`
	Exploratory bool   `json:"exploratory,omitempty"`
}

type Snapshot struct {
	Source   string   `json:"source"`
	Note     string   `json:"note,omitempty"`
	Tunnels  []Tunnel `json:"tunnels"`
	Inbound  int      `json:"inbound"`
	Outbound int      `json:"outbound"`
	Transit  int      `json:"transit"`
}

var (
	listItem = regexp.MustCompile(`(?s)<div class="listitem">(.*?)</div>`)
	tagRE    = regexp.MustCompile(`<[^>]+>`)
	stateRE  = regexp.MustCompile(`class="tunnel ([a-z]+)\"`)
	bytesRE  = regexp.MustCompile(`([0-9]+(?:\.[0-9]+)?\s*(?:KiB|MiB|GiB|B))`)
)

// ParseTunnels reads i2pd's ?page=tunnels HTML.
func ParseTunnels(page string) []Tunnel {
	inbound, outbound := splitDirection(page)
	var out []Tunnel
	out = append(out, parseItems(inbound, "inbound")...)
	out = append(out, parseItems(outbound, "outbound")...)
	return out
}

// ParseTransit reads i2pd's transit tunnels table.
func ParseTransit(page string) []Tunnel {
	rowRE := regexp.MustCompile(`(?s)<tr[^>]*>(.*?)</tr>`)
	var out []Tunnel
	for _, row := range rowRE.FindAllStringSubmatch(page, -1) {
		text := squash(row[1])
		if !strings.Contains(text, "=>") && !strings.Contains(strings.ToLower(text), "amount") {
			// header or empty
		}
		cells := regexp.MustCompile(`(?s)<t[dh][^>]*>(.*?)</t[dh]>`).FindAllStringSubmatch(row[1], -1)
		if len(cells) < 5 {
			continue
		}
		id := strings.TrimSpace(squash(cells[1][1]))
		if _, err := strconv.Atoi(id); err != nil {
			continue
		}
		next := strings.TrimSpace(squash(cells[4][1]))
		amount := strings.TrimSpace(squash(cells[3][1]))
		gateway := strings.TrimSpace(squash(cells[0][1]))
		endpointMark := strings.TrimSpace(squash(cells[2][1]))
		hops := []Hop{}
		if strings.Contains(gateway, "=>") || gateway == "" {
			hops = append(hops, Hop{Label: peerOr(next, "Peer"), Role: "peer"})
		} else {
			hops = append(hops, Hop{Label: peerOr(gateway, "Peer"), Role: "peer"})
		}
		hops = append(hops, Hop{Label: "You", Role: "you"})
		if strings.Contains(endpointMark, "=>") {
			hops = append(hops, Hop{Label: peerOr(next, "Peer"), Role: "peer"})
		}
		if len(hops) < 3 {
			// Endpoint rows only know the previous side. Keep a pass-through shape.
			hops = []Hop{
				{Label: "Peer", Role: "peer"},
				{Label: "You", Role: "you"},
				{Label: peerOr(next, "Peer"), Role: "peer"},
			}
		}
		out = append(out, Tunnel{Direction: "transit", ID: id, State: "established", Hops: hops, Bytes: amount})
	}
	return out
}

func peerOr(label, fallback string) string {
	label = strings.TrimSpace(label)
	if label == "" || label == "=>" || label == "&nbsp;" {
		return fallback
	}
	return label
}

func splitDirection(page string) (inbound, outbound string) {
	lower := strings.ToLower(page)
	inAt := strings.Index(lower, "inbound tunnels")
	outAt := strings.Index(lower, "outbound tunnels")
	if inAt >= 0 && outAt > inAt {
		return page[inAt:outAt], page[outAt:]
	}
	if outAt >= 0 && inAt > outAt {
		return page[inAt:], page[outAt:inAt]
	}
	return page, ""
}

func parseItems(section, direction string) []Tunnel {
	var out []Tunnel
	for _, item := range listItem.FindAllStringSubmatch(section, -1) {
		raw := item[1]
		state := "established"
		if m := stateRE.FindStringSubmatch(raw); len(m) == 2 {
			state = m[1]
		}
		exploratory := strings.Contains(strings.ToLower(raw), "exploratory")
		text := squash(raw)
		bytes := ""
		if m := bytesRE.FindStringSubmatch(text); len(m) == 2 {
			bytes = strings.Join(strings.Fields(m[1]), " ")
		}
		hops, id := hopsFrom(text, direction)
		if len(hops) == 0 {
			continue
		}
		out = append(out, Tunnel{
			Direction:   direction,
			ID:          id,
			State:       state,
			Hops:        hops,
			Bytes:       bytes,
			Exploratory: exploratory,
		})
	}
	return out
}

func hopsFrom(text, direction string) ([]Hop, string) {
	parts := strings.Split(text, "=>")
	var labels []string
	id := ""
	for _, part := range parts {
		token := firstToken(part)
		if token == "" {
			continue
		}
		if strings.Contains(token, ":me") || token == "me" {
			if i := strings.Index(token, ":"); i > 0 {
				id = token[:i]
			}
			labels = append(labels, "You")
			continue
		}
		if _, err := strconv.Atoi(token); err == nil && id == "" {
			id = token
			continue
		}
		labels = append(labels, token)
	}
	if len(labels) == 0 {
		return nil, id
	}
	hops := make([]Hop, 0, len(labels))
	for i, label := range labels {
		role := "participant"
		switch {
		case label == "You":
			role = "you"
		case direction == "inbound" && i == 0:
			role = "gateway"
		case direction == "outbound" && i == len(labels)-1:
			role = "endpoint"
		case direction == "inbound" && i == len(labels)-1 && label == "You":
			role = "you"
		}
		hops = append(hops, Hop{Label: label, Role: role})
	}
	return hops, id
}

func firstToken(part string) string {
	fields := strings.Fields(part)
	for _, f := range fields {
		f = strings.Trim(f, "(),")
		if f == "" || strings.EqualFold(f, "established") || strings.EqualFold(f, "building") ||
			strings.EqualFold(f, "expiring") || strings.EqualFold(f, "failed") || strings.EqualFold(f, "exploratory") ||
			strings.HasSuffix(f, "KiB") || strings.HasSuffix(f, "MiB") || strings.HasSuffix(f, "GiB") || f == "B" {
			continue
		}
		if _, err := strconv.ParseFloat(f, 64); err == nil {
			continue
		}
		return f
	}
	return ""
}

func squash(s string) string {
	s = strings.ReplaceAll(s, "&#8658;", "=>")
	s = strings.ReplaceAll(s, "⇒", "=>")
	s = tagRE.ReplaceAllString(s, " ")
	s = html.UnescapeString(s)
	return strings.Join(strings.Fields(s), " ")
}

// Fallback builds chains from configured tunnel lengths. Hop labels are roles,
// never invented router hashes.
func Fallback(list []tunnels.Tunnel) Snapshot {
	snap := Snapshot{Source: "config", Note: "Web console unavailable. Showing configured tunnel lengths, not live peer ids."}
	for _, t := range list {
		if !t.IsEnabled() {
			continue
		}
		n := atoiDefault(t.InboundLength, 3)
		if n < 1 {
			n = 1
		}
		if n > 6 {
			n = 6
		}
		direction := "outbound"
		switch t.Type {
		case "server", "http", "irc", "udpserver":
			direction = "inbound"
		}
		hops := make([]Hop, 0, n+1)
		if direction == "outbound" {
			hops = append(hops, Hop{Label: "You", Role: "you"})
			for i := 1; i < n; i++ {
				hops = append(hops, Hop{Label: fmt.Sprintf("Hop %d", i), Role: "participant"})
			}
			hops = append(hops, Hop{Label: "Endpoint", Role: "endpoint"})
		} else {
			hops = append(hops, Hop{Label: "Gateway", Role: "gateway"})
			for i := 1; i < n; i++ {
				hops = append(hops, Hop{Label: fmt.Sprintf("Hop %d", i), Role: "participant"})
			}
			hops = append(hops, Hop{Label: "You", Role: "you"})
		}
		snap.Tunnels = append(snap.Tunnels, Tunnel{
			Direction: direction,
			ID:        t.Name,
			State:     "configured",
			Hops:      hops,
		})
	}
	snap.Inbound, snap.Outbound, snap.Transit = counts(snap.Tunnels)
	return snap
}

func Summarize(tunnels []Tunnel, source, note string) Snapshot {
	snap := Snapshot{Source: source, Note: note, Tunnels: tunnels}
	snap.Inbound, snap.Outbound, snap.Transit = counts(tunnels)
	return snap
}

func counts(list []Tunnel) (in, out, transit int) {
	for _, t := range list {
		switch t.Direction {
		case "inbound":
			in++
		case "outbound":
			out++
		case "transit":
			transit++
		}
	}
	return in, out, transit
}

func atoiDefault(s string, def int) int {
	n, err := strconv.Atoi(strings.TrimSpace(s))
	if err != nil || n <= 0 {
		return def
	}
	return n
}

// FetchPages loads the tunnels and transit pages from a local web console.
var consoleHTTP = &http.Client{Timeout: 1500 * time.Millisecond}

func FetchPages(base string) (tunnelsPage, transitPage string, err error) {
	client := consoleHTTP
	tunnelsPage, err = getText(client, strings.TrimRight(base, "/")+"/?page=tunnels")
	if err != nil {
		return "", "", err
	}
	transitPage, _ = getText(client, strings.TrimRight(base, "/")+"/?page=transit_tunnels")
	return tunnelsPage, transitPage, nil
}

func getText(client *http.Client, url string) (string, error) {
	resp, err := client.Get(url)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return "", fmt.Errorf("web console %s", resp.Status)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return "", err
	}
	return string(body), nil
}
