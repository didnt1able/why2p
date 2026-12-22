package natpmp

import (
	"context"
	"encoding/binary"
	"fmt"
	"net"
	"strconv"
	"time"
)

const (
	DefaultPort     = 5351
	DefaultLifetime = 60
	RenewEvery      = 45 * time.Second
	opExternal      = 0
	opUDP           = 1
	opTCP           = 2
)

// Mapping is one NAT-PMP sync: public address plus the mapped router ports.
type Mapping struct {
	ExternalIP net.IP
	UDPPort    uint16
	TCPPort    uint16
	Lifetime   uint32
	Gateway    string
	LocalIP    string
}

// Client speaks RFC 6886 NAT-PMP over UDP. Port defaults to 5351.
type Client struct {
	Gateway string
	LocalIP string
	Port    int
	Timeout time.Duration
}

func (c *Client) Sync(ctx context.Context, internal uint16, lifetime uint32) (Mapping, error) {
	if lifetime == 0 {
		lifetime = DefaultLifetime
	}
	port := c.Port
	if port == 0 {
		port = DefaultPort
	}
	timeout := c.Timeout
	if timeout == 0 {
		timeout = 3 * time.Second
	}
	raddr, err := net.ResolveUDPAddr("udp4", net.JoinHostPort(c.Gateway, strconv.Itoa(port)))
	if err != nil {
		return Mapping{}, err
	}
	var laddr *net.UDPAddr
	if c.LocalIP != "" {
		ip := net.ParseIP(c.LocalIP).To4()
		if ip == nil {
			return Mapping{}, fmt.Errorf("local address %q is not IPv4", c.LocalIP)
		}
		laddr = &net.UDPAddr{IP: ip}
	}
	conn, err := net.DialUDP("udp4", laddr, raddr)
	if err != nil {
		return Mapping{}, err
	}
	defer conn.Close()
	deadline, ok := ctx.Deadline()
	if !ok {
		deadline = time.Now().Add(timeout)
	}
	_ = conn.SetDeadline(deadline)

	ip, err := externalAddress(conn)
	if err != nil {
		return Mapping{}, err
	}
	udp, udpLife, err := mapPort(conn, opUDP, internal, internal, lifetime)
	if err != nil {
		return Mapping{}, fmt.Errorf("udp map: %w", err)
	}
	tcp, tcpLife, err := mapPort(conn, opTCP, internal, internal, lifetime)
	if err != nil {
		return Mapping{}, fmt.Errorf("tcp map: %w", err)
	}
	life := udpLife
	if tcpLife > 0 && (life == 0 || tcpLife < life) {
		life = tcpLife
	}
	return Mapping{
		ExternalIP: ip,
		UDPPort:    udp,
		TCPPort:    tcp,
		Lifetime:   life,
		Gateway:    c.Gateway,
		LocalIP:    c.LocalIP,
	}, nil
}

func externalAddress(conn *net.UDPConn) (net.IP, error) {
	if _, err := conn.Write([]byte{0, opExternal}); err != nil {
		return nil, err
	}
	buf := make([]byte, 16)
	n, err := conn.Read(buf)
	if err != nil {
		return nil, err
	}
	if n < 12 {
		return nil, fmt.Errorf("short NAT-PMP address reply (%d)", n)
	}
	if err := checkReply(buf[:n], opExternal); err != nil {
		return nil, err
	}
	return net.IPv4(buf[8], buf[9], buf[10], buf[11]), nil
}

func mapPort(conn *net.UDPConn, opcode byte, internal, external uint16, lifetime uint32) (uint16, uint32, error) {
	req := make([]byte, 12)
	req[0] = 0
	req[1] = opcode
	binary.BigEndian.PutUint16(req[4:6], internal)
	binary.BigEndian.PutUint16(req[6:8], external)
	binary.BigEndian.PutUint32(req[8:12], lifetime)
	if _, err := conn.Write(req); err != nil {
		return 0, 0, err
	}
	buf := make([]byte, 32)
	n, err := conn.Read(buf)
	if err != nil {
		return 0, 0, err
	}
	if n < 16 {
		return 0, 0, fmt.Errorf("short NAT-PMP map reply (%d)", n)
	}
	if err := checkReply(buf[:n], opcode); err != nil {
		return 0, 0, err
	}
	mapped := binary.BigEndian.Uint16(buf[10:12])
	life := binary.BigEndian.Uint32(buf[12:16])
	return mapped, life, nil
}

func checkReply(buf []byte, opcode byte) error {
	if buf[0] != 0 {
		return fmt.Errorf("NAT-PMP version %d", buf[0])
	}
	if buf[1] != opcode+128 {
		return fmt.Errorf("NAT-PMP opcode %d", buf[1])
	}
	code := binary.BigEndian.Uint16(buf[2:4])
	if code != 0 {
		return fmt.Errorf("NAT-PMP result %d (%s)", code, resultText(code))
	}
	return nil
}

func resultText(code uint16) string {
	switch code {
	case 1:
		return "unsupported version"
	case 2:
		return "not authorized"
	case 3:
		return "network failure"
	case 4:
		return "out of resources"
	case 5:
		return "unsupported opcode"
	default:
		return "error"
	}
}
