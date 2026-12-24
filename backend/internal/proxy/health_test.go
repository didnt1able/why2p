package proxy

import (
	"net"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestPACRoutesI2P(t *testing.T) {
	pac := PAC(4444)
	if !strings.Contains(pac, "127.0.0.1:4444") {
		t.Fatalf("pac = %s", pac)
	}
	if !strings.Contains(pac, `return "PROXY 127.0.0.1:4444"`) {
		t.Fatalf("expected fail-closed proxy routing, pac = %s", pac)
	}
}

func TestPACFailsClosedForClearnet(t *testing.T) {
	pac := PAC(4444)
	if strings.Contains(pac, `return "DIRECT";`) {
		// DIRECT is allowed only for loopback hosts handled above the default return.
		if !strings.Contains(pac, `host === "localhost"`) || !strings.Contains(pac, `host === "127.0.0.1"`) {
			t.Fatalf("DIRECT is only allowed for loopback, pac = %s", pac)
		}
	}
	if strings.Count(pac, `return "DIRECT"`) != 1 {
		t.Fatalf("expected a single DIRECT return for loopback, pac = %s", pac)
	}
	if strings.Contains(pac, "example.com") {
		t.Fatalf("pac should not special-case clearnet hosts: %s", pac)
	}
	directIdx := strings.Index(pac, `return "DIRECT"`)
	proxyIdx := strings.LastIndex(pac, `return "PROXY 127.0.0.1:4444"`)
	if directIdx < 0 || proxyIdx < 0 || proxyIdx < directIdx {
		t.Fatalf("non-loopback traffic must fall through to the I2P proxy, pac = %s", pac)
	}
}

func TestCheckDoesNotConnectToProxyPorts(t *testing.T) {
	httpLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer httpLn.Close()
	socksLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer socksLn.Close()
	var accepted atomic.Int32
	accept := func(ln net.Listener) {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			accepted.Add(1)
			_ = conn.Close()
		}
	}
	go accept(httpLn)
	go accept(socksLn)
	health := Check(httpLn.Addr().(*net.TCPAddr).Port, socksLn.Addr().(*net.TCPAddr).Port)
	if !health.HTTPProxyOK || !health.SOCKSProxyOK {
		t.Fatalf("health = %+v", health)
	}
	time.Sleep(50 * time.Millisecond)
	if accepted.Load() != 0 {
		t.Fatalf("proxy health opened %d connections", accepted.Load())
	}
}
