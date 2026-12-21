package routes

import (
	"bufio"
	"encoding/hex"
	"fmt"
	"net"
	"os"
	"strconv"
	"strings"
)

type Report struct {
	IfName         string   `json:"ifname"`
	IPv4           string   `json:"ipv4"`
	DefaultIfName  string   `json:"defaultIfname"`
	IsDefaultRoute bool     `json:"isDefaultRoute"`
	Warning        string   `json:"warning,omitempty"`
	Commands       []string `json:"commands,omitempty"`
}

func Diagnose(ifname, routeFile string) (Report, error) {
	if routeFile == "" {
		routeFile = "/proc/net/route"
	}
	rep := Report{IfName: ifname}
	if ifname == "" {
		rep.IsDefaultRoute = true
		return rep, nil
	}
	def, err := DefaultInterface(routeFile)
	if err != nil {
		return rep, err
	}
	rep.DefaultIfName = def
	rep.IPv4 = firstIPv4(ifname)
	rep.IsDefaultRoute = def == "" || def == ifname
	if !rep.IsDefaultRoute {
		table := "100"
		src := rep.IPv4
		if src == "" {
			src = "<ipv4>"
		}
		rep.Warning = fmt.Sprintf("%s is not the default route (currently %s). Add policy routing so return traffic leaves through the same interface.", ifname, emptyDash(def))
		rep.Commands = []string{
			fmt.Sprintf("sudo ip rule add from %s table %s", src, table),
			fmt.Sprintf("sudo ip route add default dev %s table %s", ifname, table),
		}
	}
	return rep, nil
}

func DefaultInterface(routeFile string) (string, error) {
	f, err := os.Open(routeFile)
	if err != nil {
		return "", err
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	if sc.Scan() {
		// header
	}
	for sc.Scan() {
		fields := strings.Fields(sc.Text())
		if len(fields) < 3 {
			continue
		}
		dest, err := parseHexIPv4(fields[1])
		if err != nil {
			continue
		}
		if dest.Equal(net.IPv4zero) {
			return fields[0], nil
		}
	}
	return "", sc.Err()
}

func parseHexIPv4(h string) (net.IP, error) {
	raw, err := hex.DecodeString(h)
	if err != nil || len(raw) != 4 {
		return nil, fmt.Errorf("bad route address")
	}
	return net.IPv4(raw[3], raw[2], raw[1], raw[0]), nil
}

func firstIPv4(ifname string) string {
	iface, err := net.InterfaceByName(ifname)
	if err != nil {
		return ""
	}
	addrs, err := iface.Addrs()
	if err != nil {
		return ""
	}
	for _, a := range addrs {
		ip, _, err := net.ParseCIDR(a.String())
		if err != nil {
			continue
		}
		if v4 := ip.To4(); v4 != nil {
			return v4.String()
		}
	}
	return ""
}

func emptyDash(s string) string {
	if s == "" {
		return "unknown"
	}
	return s
}

func ParseTableID(s string) int {
	n, _ := strconv.Atoi(s)
	return n
}
