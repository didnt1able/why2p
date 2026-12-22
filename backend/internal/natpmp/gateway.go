package natpmp

import (
	"net"
	"os/exec"
	"strings"
)

// ParseRouteGateway reads `ip route` text and returns the first via address.
func ParseRouteGateway(output string) string {
	for _, line := range strings.Split(output, "\n") {
		fields := strings.Fields(line)
		for i := 0; i < len(fields)-1; i++ {
			if fields[i] == "via" {
				ip := net.ParseIP(fields[i+1])
				if ip != nil && ip.To4() != nil {
					return ip.To4().String()
				}
			}
		}
	}
	return ""
}

// SubnetGateway is the .1 host of the IPv4 subnet. 10.2.0.2/24 becomes 10.2.0.1.
// bits <= 0 assumes a /24, which matches a typical VPN tunnel address.
func SubnetGateway(ip string, bits int) string {
	parsed := net.ParseIP(strings.TrimSpace(ip)).To4()
	if parsed == nil {
		return ""
	}
	if bits <= 0 || bits > 32 {
		bits = 24
	}
	network := parsed.Mask(net.CIDRMask(bits, 32))
	if network == nil {
		return ""
	}
	gw := append(net.IP(nil), network...)
	for i := len(gw) - 1; i >= 0; i-- {
		gw[i]++
		if gw[i] != 0 {
			break
		}
	}
	return gw.String()
}

// DetectGateway prefers a route gateway on ifname, then the .1 address of the subnet.
func DetectGateway(ifname, ipv4 string) (string, error) {
	if strings.TrimSpace(ifname) != "" {
		out, err := exec.Command("ip", "-4", "route", "show", "dev", ifname).Output()
		if err == nil {
			if gw := ParseRouteGateway(string(out)); gw != "" {
				return gw, nil
			}
		}
	}
	bits := prefixBits(ifname, ipv4)
	gw := SubnetGateway(ipv4, bits)
	if gw == "" {
		return "", errNoGateway
	}
	return gw, nil
}

func prefixBits(ifname, ipv4 string) int {
	if ifname == "" || ipv4 == "" {
		return 24
	}
	iface, err := net.InterfaceByName(ifname)
	if err != nil {
		return 24
	}
	addrs, err := iface.Addrs()
	if err != nil {
		return 24
	}
	want := net.ParseIP(ipv4).To4()
	for _, addr := range addrs {
		ipnet, ok := addr.(*net.IPNet)
		if !ok || want == nil {
			continue
		}
		if ip4 := ipnet.IP.To4(); ip4 != nil && ip4.Equal(want) {
			ones, _ := ipnet.Mask.Size()
			if ones > 0 {
				return ones
			}
		}
	}
	return 24
}
