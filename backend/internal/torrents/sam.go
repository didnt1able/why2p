package torrents

import (
	"bufio"
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"net"
	"strings"
	"time"
)

// DialSAM opens an I2P streaming connection through a loopback SAMv3 bridge.
func DialSAM(ctx context.Context, samAddr, destination string) (net.Conn, error) {
	if err := ValidatePeer(destination); err != nil {
		return nil, err
	}
	host, _, err := net.SplitHostPort(samAddr)
	if err != nil {
		return nil, err
	}
	ip := net.ParseIP(host)
	if ip == nil || !ip.IsLoopback() {
		return nil, fmt.Errorf("SAMv3 address must stay on loopback")
	}
	dialer := net.Dialer{Timeout: 8 * time.Second}
	conn, err := dialer.DialContext(ctx, "tcp", samAddr)
	if err != nil {
		return nil, err
	}
	ok := false
	defer func() {
		if !ok {
			conn.Close()
		}
	}()
	if err := samRound(conn, "HELLO VERSION MIN=3.1 MAX=3.1\n", "HELLO REPLY"); err != nil {
		return nil, err
	}
	id := samID()
	if err := samRound(conn, fmt.Sprintf("SESSION CREATE STYLE=STREAM ID=%s DESTINATION=TRANSIENT\n", id), "SESSION STATUS"); err != nil {
		return nil, err
	}
	if err := samRound(conn, fmt.Sprintf("STREAM CONNECT ID=%s DESTINATION=%s\n", id, destination), "STREAM STATUS"); err != nil {
		return nil, err
	}
	ok = true
	return conn, nil
}

func samRound(conn net.Conn, cmd, prefix string) error {
	_ = conn.SetDeadline(time.Now().Add(8 * time.Second))
	if _, err := conn.Write([]byte(cmd)); err != nil {
		return err
	}
	line, err := bufio.NewReader(conn).ReadString('\n')
	if err != nil {
		return err
	}
	if !strings.Contains(line, prefix) || !strings.Contains(line, "RESULT=OK") {
		return fmt.Errorf("sam: %s", strings.TrimSpace(line))
	}
	return nil
}

func samID() string {
	var b [4]byte
	_, _ = rand.Read(b[:])
	return "i2p" + hex.EncodeToString(b[:])
}
