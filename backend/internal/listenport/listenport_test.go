package listenport

import (
	"net"
	"sync/atomic"
	"testing"
	"time"
)

func TestPortListeningDoesNotAcceptAConnection(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	var accepted atomic.Int32
	go func() {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			accepted.Add(1)
			_ = conn.Close()
		}
	}()
	port := ln.Addr().(*net.TCPAddr).Port
	if !PortListening(port) {
		t.Fatalf("port %d should be listening", port)
	}
	time.Sleep(50 * time.Millisecond)
	if accepted.Load() != 0 {
		t.Fatalf("listen check opened %d connections", accepted.Load())
	}
	_ = ln.Close()
	deadline := time.Now().Add(time.Second)
	for time.Now().Before(deadline) {
		if !PortListening(port) {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatalf("port %d still reported listening after close", port)
}
