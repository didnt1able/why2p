package eepsite

import (
	"bufio"
	"context"
	"fmt"
	"net"
	"strings"
	"time"

	"i2pd-desktop/backend/internal/addressbook"
)

// VanityCheck reports whether a human-readable .i2p host resolves to this site.
type VanityCheck struct {
	Host        string `json:"host"`
	Resolved    bool   `json:"resolved"`
	Match       bool   `json:"match"`
	Source      string `json:"source,omitempty"`
	Destination string `json:"destination,omitempty"`
	Detail      string `json:"detail"`
}

func normalizeI2PHost(host string) string {
	host = strings.ToLower(strings.TrimSpace(host))
	if host == "" {
		return ""
	}
	if !strings.HasSuffix(host, ".i2p") {
		host += ".i2p"
	}
	return host
}

func destMatches(got, dest, b32 string) bool {
	got = strings.TrimSpace(got)
	if got == "" {
		return false
	}
	if dest != "" && got == dest {
		return true
	}
	if b32 != "" && strings.EqualFold(got, b32) {
		return true
	}
	if b32 != "" && strings.HasPrefix(strings.ToLower(b32), strings.ToLower(strings.TrimSuffix(got, ".b32.i2p"))) && strings.Contains(got, ".b32.i2p") {
		return strings.EqualFold(got, b32)
	}
	return false
}

// CheckVanity looks up host in the local addressbook, then optionally via SAM.
func CheckVanity(hostsFile, addressbookDir, host, dest, b32, samAddr string) VanityCheck {
	host = normalizeI2PHost(host)
	out := VanityCheck{Host: host, Detail: "hostname is not registered yet"}
	if host == "" {
		out.Detail = "hostname is required"
		return out
	}
	if entries, err := addressbook.Load(hostsFile, addressbookDir); err == nil {
		for _, e := range entries {
			if e.Host != host {
				continue
			}
			out.Resolved = true
			out.Source = e.Source
			out.Destination = e.Destination
			out.Match = destMatches(e.Destination, dest, b32)
			if out.Match {
				out.Detail = "addressbook resolves this hostname to the site destination"
			} else {
				out.Detail = "addressbook resolves this hostname to a different destination"
			}
			return out
		}
	}
	if samAddr != "" {
		if value, err := samNamingLookup(samAddr, host); err == nil && value != "" {
			out.Resolved = true
			out.Source = "router"
			out.Destination = value
			out.Match = destMatches(value, dest, b32)
			if out.Match {
				out.Detail = "router resolves this hostname to the site destination"
			} else {
				out.Detail = "router resolves this hostname to a different destination"
			}
			return out
		}
	}
	return out
}

func samNamingLookup(samAddr, host string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	dialer := net.Dialer{Timeout: 2 * time.Second}
	conn, err := dialer.DialContext(ctx, "tcp", samAddr)
	if err != nil {
		return "", err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(3 * time.Second))
	reader := bufio.NewReader(conn)
	if _, err := fmt.Fprintf(conn, "HELLO VERSION MIN=3.1 MAX=3.1\n"); err != nil {
		return "", err
	}
	hello, err := reader.ReadString('\n')
	if err != nil {
		return "", err
	}
	if !strings.Contains(hello, "RESULT=OK") {
		return "", fmt.Errorf("sam hello failed")
	}
	if _, err := fmt.Fprintf(conn, "NAMING LOOKUP NAME=%s\n", host); err != nil {
		return "", err
	}
	line, err := reader.ReadString('\n')
	if err != nil {
		return "", err
	}
	if !strings.Contains(line, "RESULT=OK") {
		return "", fmt.Errorf("sam lookup failed")
	}
	for _, field := range strings.Fields(line) {
		if strings.HasPrefix(field, "VALUE=") {
			return strings.TrimPrefix(field, "VALUE="), nil
		}
	}
	return "", fmt.Errorf("sam lookup returned no destination")
}
