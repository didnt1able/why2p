package torrents

import (
	"context"
	"io"
	"net"
	"os"
	"testing"
	"time"
)

func TestLiveSAMSession(t *testing.T) {
	if os.Getenv("I2P_LIVE_SAM") == "" {
		t.Skip("live SAM check is optional")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	a, err := OpenSession(ctx, "127.0.0.1:17656", "")
	if err != nil {
		t.Fatal(err)
	}
	defer a.Close()
	b, err := OpenSession(ctx, "127.0.0.1:17656", "")
	if err != nil {
		t.Fatal(err)
	}
	defer b.Close()
	if len(a.Destination()) < 100 || len(b.Destination()) < 100 {
		t.Fatalf("destination too short")
	}

	accepted := make(chan error, 1)
	go func() {
		start := time.Now()
		conn, dest, err := b.Accept(ctx)
		t.Logf("accept after %s dest=%d err=%v", time.Since(start), len(dest), err)
		if err != nil {
			accepted <- err
			return
		}
		defer conn.Close()
		if dest == "" {
			accepted <- errString("missing peer destination")
			return
		}
		buf := make([]byte, 4)
		if _, err := io.ReadFull(conn, buf); err != nil {
			accepted <- err
			return
		}
		if string(buf) != "ping" {
			accepted <- errString("unexpected payload")
			return
		}
		_, err = conn.Write([]byte("pong"))
		accepted <- err
	}()

	var conn net.Conn
	deadline := time.Now().Add(90 * time.Second)
	for time.Now().Before(deadline) {
		start := time.Now()
		conn, err = a.Dial(ctx, b.Destination())
		t.Logf("dial after %s err=%v", time.Since(start), err)
		if err == nil {
			break
		}
		time.Sleep(3 * time.Second)
	}
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	if _, err := conn.Write([]byte("ping")); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 4)
	_ = conn.SetReadDeadline(time.Now().Add(30 * time.Second))
	if _, err := io.ReadFull(conn, buf); err != nil {
		t.Fatalf("read reply: %v", err)
	}
	if string(buf) != "pong" {
		t.Fatalf("reply = %q", buf)
	}
	if err := <-accepted; err != nil {
		t.Fatal(err)
	}
}

type errString string

func (e errString) Error() string { return string(e) }
