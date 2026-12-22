package natpmp

import (
	"net"
	"os/exec"
	"strings"
)

// DotOneGateway replaces the last IPv4 octet with 1. 10.2.0.2 becomes 10.2.0.1.
func DotOneGateway(ip string) string {
	parsed := net.ParseIP(strings.TrimSpace(ip)).To4()
	if parsed == nil {
		return ""
	}
	out := append(net.IP(nil), parsed...)
	out[3] = 1
	return out.String()
}

// FallbackGateway picks a NAT-PMP gateway when the routing table has no via address.
// Point-to-point /32 and /31 links use a.b.c.1, because the subnet address plus one
// would land on the next host instead of the VPN gateway.
func FallbackGateway(ip string, bits int) string {
	if bits >= 31 {
		return DotOneGateway(ip)
	}
	gw := SubnetGateway(ip, bits)
	if gw == "" || gw == strings.TrimSpace(ip) {
		return DotOneGateway(ip)
	}
	return gw
}

// ChooseGateway returns the first via address in the route texts, otherwise the
// fallback derived from the interface IPv4 address.
func ChooseGateway(routeTexts []string, ipv4 string, bits int) string {
	for _, text := range routeTexts {
		if gw := ParseRouteGateway(text); gw != "" {
			return gw
		}
	}
	return FallbackGateway(ipv4, bits)
}

// RoutesForDev keeps route lines that leave through ifname.
func RoutesForDev(output, ifname string) string {
	if strings.TrimSpace(ifname) == "" {
		return output
	}
	var b strings.Builder
	for _, line := range strings.Split(output, "\n") {
		fields := strings.Fields(line)
		for i := 0; i < len(fields)-1; i++ {
			if fields[i] == "dev" && fields[i+1] == ifname {
				b.WriteString(line)
				b.WriteByte('\n')
				break
			}
		}
	}
	return b.String()
}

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

// DetectGateway prefers a via address on ifname. A blank ifname uses the default
// route. Point-to-point VPN links with no via fall back to a.b.c.1.
func DetectGateway(ifname, ipv4 string) (string, error) {
	ifname = strings.TrimSpace(ifname)
	var routes []string
	if ifname != "" {
		if out, err := exec.Command("ip", "-4", "route", "show", "dev", ifname).Output(); err == nil {
			routes = append(routes, string(out))
		}
		if out, err := exec.Command("ip", "-4", "route", "show", "table", "all").Output(); err == nil {
			routes = append(routes, RoutesForDev(string(out), ifname))
		}
	} else if out, err := exec.Command("ip", "-4", "route", "show", "default").Output(); err == nil {
		routes = append(routes, string(out))
	}
	gw := ChooseGateway(routes, ipv4, prefixBits(ifname, ipv4))
	if gw == "" {
		return "", errNoGateway
	}
	return gw, nil
}

// BindIPv4 returns the IPv4 address NAT-PMP should send from. ifname4 wins over
// ifname so the UDP socket stays on the VPN address that policy routing expects.
func BindIPv4(ifname4, ifname, address4 string) string {
	for _, name := range []string{strings.TrimSpace(ifname4), strings.TrimSpace(ifname)} {
		if ip := InterfaceIPv4(name); ip != "" {
			return ip
		}
	}
	return strings.TrimSpace(address4)
}

// InterfaceIPv4 returns the first IPv4 address on ifname.
func InterfaceIPv4(ifname string) string {
	if ifname == "" {
		return ""
	}
	iface, err := net.InterfaceByName(ifname)
	if err != nil {
		return ""
	}
	addrs, err := iface.Addrs()
	if err != nil {
		return ""
	}
	for _, addr := range addrs {
		ipnet, ok := addr.(*net.IPNet)
		if !ok {
			continue
		}
		if v4 := ipnet.IP.To4(); v4 != nil {
			return v4.String()
		}
	}
	return ""
}

// MapInterface is the interface whose routes and address NAT-PMP should use.
func MapInterface(ifname4, ifname string) string {
	if strings.TrimSpace(ifname4) != "" {
		return strings.TrimSpace(ifname4)
	}
	return strings.TrimSpace(ifname)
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
