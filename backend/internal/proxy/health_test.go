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
	if !strings.Contains(pac, ".i2p") || !strings.Contains(pac, "127.0.0.1:4444") {
		t.Fatalf("pac = %s", pac)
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
