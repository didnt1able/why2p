package natpmp

import (
	"errors"
	"strconv"
	"strings"

	"i2pd-desktop/backend/internal/iniconf"
)

var errNoGateway = errors.New("could not determine the NAT-PMP gateway")

// ApplyFile writes host, port, and nat=false when any of them differ.
// An unchanged file is left untouched and changed is false.
func ApplyFile(path, host string, port int) (bool, error) {
	host = strings.TrimSpace(host)
	if host == "" || port <= 0 || port > 65535 {
		return false, errors.New("NAT-PMP returned an empty address or port")
	}
	if ip := netIP(host); ip == "" {
		return false, errors.New("NAT-PMP external address is not IPv4")
	}
	f, err := iniconf.Load(path)
	if err != nil {
		return false, err
	}
	portText := strconv.Itoa(port)
	if f.Get("", "host") == host && f.Get("", "port") == portText && strings.EqualFold(f.Get("", "nat"), "false") {
		return false, nil
	}
	f.Set("", "host", host)
	f.Set("", "port", portText)
	f.Set("", "nat", "false")
	if err := f.Save(path); err != nil {
		return false, err
	}
	return true, nil
}

func netIP(host string) string {
	ip := strings.TrimSpace(host)
	parsed := parse4(ip)
	if parsed == "" {
		return ""
	}
	return parsed
}
