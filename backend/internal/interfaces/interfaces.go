package interfaces

import (
	"net"
	"sort"
)

type Address struct {
	IP     string `json:"ip"`
	Family string `json:"family"`
}

type Interface struct {
	Name         string    `json:"name"`
	Index        int       `json:"index"`
	Up           bool      `json:"up"`
	Loopback     bool      `json:"loopback"`
	PointToPoint bool      `json:"pointToPoint"`
	Multicast    bool      `json:"multicast"`
	Broadcast    bool      `json:"broadcast"`
	MTU          int       `json:"mtu"`
	Addresses    []Address `json:"addresses"`
}

func List() ([]Interface, error) {
	ifaces, err := net.Interfaces()
	if err != nil {
		return nil, err
	}
	out := make([]Interface, 0, len(ifaces))
	for _, iface := range ifaces {
		item := Interface{
			Name:         iface.Name,
			Index:        iface.Index,
			Up:           iface.Flags&net.FlagUp != 0,
			Loopback:     iface.Flags&net.FlagLoopback != 0,
			PointToPoint: iface.Flags&net.FlagPointToPoint != 0,
			Multicast:    iface.Flags&net.FlagMulticast != 0,
			Broadcast:    iface.Flags&net.FlagBroadcast != 0,
			MTU:          iface.MTU,
			Addresses:    []Address{},
		}
		addrs, err := iface.Addrs()
		if err == nil {
			for _, a := range addrs {
				ip := addrIP(a)
				if ip == nil {
					continue
				}
				family := "ipv6"
				if ip.To4() != nil {
					family = "ipv4"
				}
				item.Addresses = append(item.Addresses, Address{IP: ip.String(), Family: family})
			}
		}
		out = append(out, item)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out, nil
}

func addrIP(a net.Addr) net.IP {
	switch v := a.(type) {
	case *net.IPNet:
		return v.IP
	case *net.IPAddr:
		return v.IP
	default:
		host, _, err := net.SplitHostPort(a.String())
		if err != nil {
			return net.ParseIP(a.String())
		}
		return net.ParseIP(host)
	}
}
