package natpmp

import (
	"context"
	"encoding/binary"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestSubnetAndRouteGateway(t *testing.T) {
	if got := SubnetGateway("10.2.0.2", 24); got != "10.2.0.1" {
		t.Fatalf("subnet gateway = %s", got)
	}
	text := "default via 10.2.0.1 dev proton0\n10.2.0.0/24 dev proton0 proto kernel scope link src 10.2.0.2\n"
	if got := ParseRouteGateway(text); got != "10.2.0.1" {
		t.Fatalf("route gateway = %s", got)
	}
	if got := ParseRouteGateway("10.2.0.0/24 dev proton0 proto kernel scope link src 10.2.0.2\n"); got != "" {
		t.Fatalf("link route should not invent a via, got %s", got)
	}
}

func TestBindIPv4FallsBackToConfiguredAddress(t *testing.T) {
	if got := BindIPv4("", "", "10.2.0.2"); got != "10.2.0.2" {
		t.Fatalf("bind address = %s", got)
	}
	if got := MapInterface("proton0", "eth0"); got != "proton0" {
		t.Fatalf("map interface = %s", got)
	}
}

func TestPointToPointGatewayUsesDotOne(t *testing.T) {
	if got := SubnetGateway("10.2.0.2", 32); got == "10.2.0.1" {
		t.Fatal("a /32 subnet gateway must not be treated as the VPN peer")
	}
	if got := FallbackGateway("10.2.0.2", 32); got != "10.2.0.1" {
		t.Fatalf("/32 fallback = %s", got)
	}
	if got := DotOneGateway("10.2.0.2"); got != "10.2.0.1" {
		t.Fatalf("dot-one gateway = %s", got)
	}
	link := "default dev proton0 scope link\n10.2.0.2 dev proton0 proto kernel scope link src 10.2.0.2\n"
	if got := ChooseGateway([]string{link}, "10.2.0.2", 32); got != "10.2.0.1" {
		t.Fatalf("wireguard gateway = %s", got)
	}
	mixed := "default via 192.168.1.1 dev eth0\ndefault dev proton0 scope link table 100\n"
	if got := ChooseGateway([]string{RoutesForDev(mixed, "proton0")}, "10.2.0.2", 32); got != "10.2.0.1" {
		t.Fatalf("policy route gateway = %s", got)
	}
	if got := ChooseGateway([]string{"default via 10.8.0.1 dev wg0\n"}, "10.8.0.2", 32); got != "10.8.0.1" {
		t.Fatalf("via gateway = %s", got)
	}
}

func TestMockServerMapsExternalIPAndPorts(t *testing.T) {
	pc, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer pc.Close()
	go serveMock(t, pc, net.IPv4(203, 0, 113, 8), 18888)
	_, port, err := net.SplitHostPort(pc.LocalAddr().String())
	if err != nil {
		t.Fatal(err)
	}
	var p int
	for _, c := range port {
		p = p*10 + int(c-'0')
	}
	client := &Client{Gateway: "127.0.0.1", LocalIP: "127.0.0.1", Port: p, Timeout: 2 * time.Second}
	got, err := client.Sync(context.Background(), 60)
	if err != nil {
		t.Fatal(err)
	}
	if got.ExternalIP.String() != "203.0.113.8" {
		t.Fatalf("external = %s", got.ExternalIP)
	}
	if got.UDPPort != 18888 || got.TCPPort != 18888 {
		t.Fatalf("ports udp=%d tcp=%d", got.UDPPort, got.TCPPort)
	}
	if got.LocalIP != "127.0.0.1" {
		t.Fatalf("local = %s", got.LocalIP)
	}
}

func TestMappedPortUsesPublicPort(t *testing.T) {
	pc, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer pc.Close()
	go func() {
		buf := make([]byte, 64)
		for {
			n, addr, err := pc.ReadFrom(buf)
			if err != nil {
				return
			}
			if n < 2 {
				continue
			}
			switch buf[1] {
			case opExternal:
				resp := make([]byte, 12)
				resp[1] = 128
				copy(resp[8:12], net.IPv4(151, 243, 141, 9).To4())
				_, _ = pc.WriteTo(resp, addr)
			case opUDP, opTCP:
				if binary.BigEndian.Uint16(buf[4:6]) != 0 || binary.BigEndian.Uint16(buf[6:8]) != 0 {
					t.Errorf("request ports were not 0/0")
				}
				resp := make([]byte, 16)
				resp[1] = buf[1] + 128
				binary.BigEndian.PutUint16(resp[8:10], 38660)
				binary.BigEndian.PutUint16(resp[10:12], 38660)
				binary.BigEndian.PutUint32(resp[12:16], 60)
				_, _ = pc.WriteTo(resp, addr)
			}
		}
	}()
	_, port, err := net.SplitHostPort(pc.LocalAddr().String())
	if err != nil {
		t.Fatal(err)
	}
	var p int
	for _, c := range port {
		p = p*10 + int(c-'0')
	}
	client := &Client{Gateway: "127.0.0.1", LocalIP: "127.0.0.1", Port: p, Timeout: 2 * time.Second}
	got, err := client.Sync(context.Background(), 60)
	if err != nil {
		t.Fatal(err)
	}
	if got.TCPPort != 38660 || got.UDPPort != 38660 {
		t.Fatalf("mapped ports udp=%d tcp=%d", got.UDPPort, got.TCPPort)
	}
	if got.ExternalIP.String() != "151.243.141.9" {
		t.Fatalf("external = %s", got.ExternalIP)
	}
}

func TestApplyFileUpdatesOnce(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "i2pd.conf")
	if err := os.WriteFile(path, []byte("ipv4 = true\nnat = false\nport = 38660\nhost = 151.243.141.9\nbandwidth = L\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	changed, err := ApplyFile(path, "203.0.113.8", 59821)
	if err != nil || !changed {
		t.Fatalf("changed=%v err=%v", changed, err)
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	text := string(raw)
	for _, want := range []string{"host = 203.0.113.8", "port = 59821", "nat = true", "bandwidth = L"} {
		if !containsLine(text, want) {
			t.Fatalf("missing %q in\n%s", want, text)
		}
	}
	changed, err = ApplyFile(path, "203.0.113.8", 59821)
	if err != nil || changed {
		t.Fatalf("second apply changed=%v err=%v", changed, err)
	}
	if err := os.WriteFile(path, []byte("host = 203.0.113.8\nport = 59821\nnat = false\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	changed, err = ApplyFile(path, "203.0.113.8", 59821)
	if err != nil || !changed {
		t.Fatalf("nat=false should sync, changed=%v err=%v", changed, err)
	}
	raw, err = os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if !containsLine(string(raw), "nat = true") {
		t.Fatalf("nat stayed false:\n%s", raw)
	}
}

func TestRunnerStopsWhenDisabled(t *testing.T) {
	started := make(chan struct{})
	r := NewRunner(func(ctx context.Context, gateway, local string, internal uint16) (Mapping, error) {
		select {
		case <-started:
		default:
			close(started)
		}
		<-ctx.Done()
		return Mapping{}, ctx.Err()
	}, func(Mapping) (bool, error) { return false, nil })
	r.Configure(true, "10.2.0.1", "10.2.0.2", 12345)
	select {
	case <-started:
	case <-time.After(time.Second):
		t.Fatal("sync did not start")
	}
	done := make(chan struct{})
	go func() {
		r.Configure(false, "", "", 0)
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(500 * time.Millisecond):
		t.Fatal("disabling NAT-PMP did not stop the loop")
	}
	if r.Status().Enabled || r.Status().Running {
		t.Fatalf("status = %+v", r.Status())
	}
}

func serveMock(t *testing.T, pc net.PacketConn, public net.IP, mapped uint16) {
	t.Helper()
	buf := make([]byte, 64)
	for {
		n, addr, err := pc.ReadFrom(buf)
		if err != nil {
			return
		}
		if n < 2 || buf[0] != 0 {
			continue
		}
		if addr.(*net.UDPAddr).IP.String() != "127.0.0.1" {
			t.Errorf("packet source = %s, want the bound local address", addr)
		}
		switch buf[1] {
		case opExternal:
			resp := make([]byte, 12)
			resp[1] = 128
			binary.BigEndian.PutUint32(resp[4:8], 1)
			copy(resp[8:12], public.To4())
			_, _ = pc.WriteTo(resp, addr)
		case opUDP, opTCP:
			if n < 12 {
				t.Errorf("short map request (%d)", n)
				continue
			}
			priv := binary.BigEndian.Uint16(buf[4:6])
			pub := binary.BigEndian.Uint16(buf[6:8])
			if priv != 0 || pub != 0 {
				t.Errorf("map request ports priv=%d pub=%d, want 0/0", priv, pub)
			}
			if binary.BigEndian.Uint32(buf[8:12]) != 60 {
				t.Errorf("lifetime = %d", binary.BigEndian.Uint32(buf[8:12]))
			}
			resp := make([]byte, 16)
			resp[1] = buf[1] + 128
			binary.BigEndian.PutUint32(resp[4:8], 1)
			binary.BigEndian.PutUint16(resp[8:10], mapped)
			binary.BigEndian.PutUint16(resp[10:12], mapped)
			binary.BigEndian.PutUint32(resp[12:16], 60)
			_, _ = pc.WriteTo(resp, addr)
		}
	}
}

func containsLine(text, want string) bool {
	for _, line := range splitLines(text) {
		if line == want {
			return true
		}
	}
	return false
}

func splitLines(text string) []string {
	out := []string{}
	line := ""
	for _, r := range text {
		if r == '\n' {
			if line != "" {
				out = append(out, line)
			}
			line = ""
			continue
		}
		line += string(r)
	}
	if line != "" {
		out = append(out, line)
	}
	return out
}
