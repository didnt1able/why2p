package torrents

import (
	"bufio"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"net"
	"strings"
	"sync"
	"time"
)

// Session is one SAMv3 streaming session. The control socket stays open for
// the life of the session so the destination remains reachable for seeding.
type Session struct {
	samAddr string
	id      string
	priv    string
	pub     string

	mu      sync.Mutex
	control net.Conn
	closed  bool
}

type samConn struct {
	net.Conn
	r *bufio.Reader
}

func (c *samConn) Read(p []byte) (int, error) { return c.r.Read(p) }

type cancelConn struct {
	net.Conn
	stop func()
	once sync.Once
}

func (c *cancelConn) Close() error {
	c.once.Do(c.stop)
	return c.Conn.Close()
}

func closeOnCancel(ctx context.Context, conn net.Conn) func() {
	if ctx == nil || ctx.Done() == nil {
		return func() {}
	}
	done := make(chan struct{})
	go func() {
		select {
		case <-ctx.Done():
			_ = conn.Close()
		case <-done:
		}
	}()
	var once sync.Once
	return func() {
		once.Do(func() { close(done) })
	}
}

// OpenSession creates a loopback SAMv3 STREAM session. priv may be a saved
// private destination; empty creates a transient destination.
func OpenSession(ctx context.Context, samAddr, priv string) (*Session, error) {
	if err := checkSAMAddr(samAddr); err != nil {
		return nil, err
	}
	conn, reader, err := samDial(ctx, samAddr)
	if err != nil {
		return nil, err
	}
	id := samID()
	destArg := "TRANSIENT"
	if strings.TrimSpace(priv) != "" {
		destArg = strings.TrimSpace(priv)
	}
	line, err := samCommandTimeout(conn, reader, fmt.Sprintf("SESSION CREATE STYLE=STREAM ID=%s DESTINATION=%s SIGNATURE_TYPE=7\n", id, destArg), 45*time.Second)
	if err != nil || !samOK(line, "SESSION STATUS") {
		_ = conn.Close()
		conn, reader, err = samDial(ctx, samAddr)
		if err != nil {
			return nil, err
		}
		id = samID()
		line, err = samCommandTimeout(conn, reader, fmt.Sprintf("SESSION CREATE STYLE=STREAM ID=%s DESTINATION=%s\n", id, destArg), 45*time.Second)
		if err != nil {
			_ = conn.Close()
			return nil, err
		}
		if !samOK(line, "SESSION STATUS") {
			_ = conn.Close()
			return nil, fmt.Errorf("sam: %s", strings.TrimSpace(line))
		}
	}
	privDest := samField(line, "DESTINATION")
	if privDest == "" {
		_ = conn.Close()
		return nil, fmt.Errorf("sam: session destination missing")
	}
	// The session socket stays open and idle for the life of the destination.
	_ = conn.SetDeadline(time.Time{})
	pub, err := PublicDestination(privDest)
	if err != nil {
		_ = conn.Close()
		return nil, err
	}
	return &Session{samAddr: samAddr, id: id, priv: privDest, pub: pub, control: conn}, nil
}

func (s *Session) Destination() string {
	if s == nil {
		return ""
	}
	return s.pub
}

func (s *Session) PrivateDestination() string {
	if s == nil {
		return ""
	}
	return s.priv
}

func (s *Session) Close() error {
	if s == nil {
		return nil
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.closed = true
	if s.control != nil {
		err := s.control.Close()
		s.control = nil
		return err
	}
	return nil
}

func (s *Session) Alive() bool {
	if s == nil {
		return false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	return !s.closed && s.control != nil
}

// Dial opens an outbound I2P stream to an I2P destination or .i2p name.
func (s *Session) Dial(ctx context.Context, destination string) (net.Conn, error) {
	if s == nil || !s.Alive() {
		return nil, fmt.Errorf("SAMv3 session is closed")
	}
	dest, err := s.resolve(ctx, destination)
	if err != nil {
		return nil, err
	}
	conn, reader, err := samDial(ctx, s.samAddr)
	if err != nil {
		return nil, err
	}
	stop := closeOnCancel(ctx, conn)
	line, err := samCommandTimeout(conn, reader, fmt.Sprintf("STREAM CONNECT ID=%s DESTINATION=%s SILENT=false\n", s.id, dest), 90*time.Second)
	if err != nil {
		stop()
		_ = conn.Close()
		return nil, err
	}
	if !samOK(line, "STREAM STATUS") {
		stop()
		_ = conn.Close()
		return nil, fmt.Errorf("sam: %s", strings.TrimSpace(line))
	}
	_ = conn.SetDeadline(time.Time{})
	return &samConn{Conn: &cancelConn{Conn: conn, stop: stop}, r: reader}, nil
}

// Accept waits for one inbound I2P stream and returns the peer destination.
func (s *Session) Accept(ctx context.Context) (net.Conn, string, error) {
	if s == nil || !s.Alive() {
		return nil, "", fmt.Errorf("SAMv3 session is closed")
	}
	conn, reader, err := samDial(ctx, s.samAddr)
	if err != nil {
		return nil, "", err
	}
	stop := closeOnCancel(ctx, conn)
	if deadline, ok := ctx.Deadline(); ok {
		_ = conn.SetDeadline(deadline)
	} else {
		_ = conn.SetDeadline(time.Now().Add(2 * time.Minute))
	}
	line, err := samCommandTimeout(conn, reader, fmt.Sprintf("STREAM ACCEPT ID=%s SILENT=false\n", s.id), 90*time.Second)
	if err != nil {
		stop()
		_ = conn.Close()
		return nil, "", err
	}
	if !samOK(line, "STREAM STATUS") {
		stop()
		_ = conn.Close()
		return nil, "", fmt.Errorf("sam: %s", strings.TrimSpace(line))
	}
	peer, err := reader.ReadString('\n')
	if err != nil {
		stop()
		_ = conn.Close()
		return nil, "", err
	}
	_ = conn.SetDeadline(time.Time{})
	return &samConn{Conn: &cancelConn{Conn: conn, stop: stop}, r: reader}, strings.TrimSpace(peer), nil
}

func (s *Session) resolve(ctx context.Context, destination string) (string, error) {
	destination = strings.TrimSpace(destination)
	if err := ValidatePeer(destination); err != nil {
		return "", err
	}
	if h, _, err := net.SplitHostPort(destination); err == nil {
		destination = h
	}
	low := strings.ToLower(destination)
	if strings.HasSuffix(low, ".i2p") {
		base := destination[:len(destination)-4]
		if looksLikeDestination(base) {
			return base, nil
		}
		found, err := samLookupFresh(ctx, s.samAddr, destination)
		if err != nil {
			return "", err
		}
		return found, nil
	}
	return destination, nil
}

// DialSAM opens an I2P streaming connection through a loopback SAMv3 bridge.
// The returned connection owns a transient session and closes it with the stream.
func DialSAM(ctx context.Context, samAddr, destination string) (net.Conn, error) {
	sess, err := OpenSession(ctx, samAddr, "")
	if err != nil {
		return nil, err
	}
	conn, err := sess.Dial(ctx, destination)
	if err != nil {
		_ = sess.Close()
		return nil, err
	}
	return &sessionConn{Conn: conn, sess: sess}, nil
}

type sessionConn struct {
	net.Conn
	sess *Session
}

func (c *sessionConn) Close() error {
	err := c.Conn.Close()
	_ = c.sess.Close()
	return err
}

func samLookup(ctx context.Context, samAddr, name string, conn net.Conn, reader *bufio.Reader) (string, error) {
	_ = ctx
	_ = samAddr
	line, err := samCommand(conn, reader, fmt.Sprintf("NAMING LOOKUP NAME=%s\n", name))
	if err != nil {
		return "", err
	}
	if !samOK(line, "NAMING REPLY") {
		return "", fmt.Errorf("sam: %s", strings.TrimSpace(line))
	}
	value := samField(line, "VALUE")
	if value == "" {
		return "", fmt.Errorf("sam: naming lookup returned no destination")
	}
	return value, nil
}

func samLookupFresh(ctx context.Context, samAddr, name string) (string, error) {
	conn, reader, err := samDial(ctx, samAddr)
	if err != nil {
		return "", err
	}
	defer conn.Close()
	return samLookup(ctx, samAddr, name, conn, reader)
}

func samDial(ctx context.Context, samAddr string) (net.Conn, *bufio.Reader, error) {
	if err := checkSAMAddr(samAddr); err != nil {
		return nil, nil, err
	}
	dialer := net.Dialer{Timeout: 8 * time.Second}
	conn, err := dialer.DialContext(ctx, "tcp", samAddr)
	if err != nil {
		return nil, nil, err
	}
	reader := bufio.NewReaderSize(conn, 64*1024)
	_ = conn.SetDeadline(time.Now().Add(8 * time.Second))
	line, err := samCommand(conn, reader, "HELLO VERSION MIN=3.1 MAX=3.1\n")
	if err != nil {
		_ = conn.Close()
		return nil, nil, err
	}
	if !samOK(line, "HELLO REPLY") {
		_ = conn.Close()
		return nil, nil, fmt.Errorf("sam: %s", strings.TrimSpace(line))
	}
	return conn, reader, nil
}

func samCommand(conn net.Conn, reader *bufio.Reader, cmd string) (string, error) {
	return samCommandTimeout(conn, reader, cmd, 20*time.Second)
}

func samCommandTimeout(conn net.Conn, reader *bufio.Reader, cmd string, timeout time.Duration) (string, error) {
	_ = conn.SetDeadline(time.Now().Add(timeout))
	if _, err := conn.Write([]byte(cmd)); err != nil {
		return "", err
	}
	line, err := reader.ReadString('\n')
	if err != nil {
		return "", err
	}
	return line, nil
}

func samOK(line, prefix string) bool {
	return strings.Contains(line, prefix) && strings.Contains(line, "RESULT=OK")
}

func samField(line, key string) string {
	for _, part := range strings.Fields(line) {
		if strings.HasPrefix(part, key+"=") {
			return strings.TrimPrefix(part, key+"=")
		}
	}
	return ""
}

func checkSAMAddr(samAddr string) error {
	host, _, err := net.SplitHostPort(samAddr)
	if err != nil {
		return err
	}
	ip := net.ParseIP(host)
	if ip == nil || !ip.IsLoopback() {
		return fmt.Errorf("SAMv3 address must stay on loopback")
	}
	return nil
}

func samID() string {
	var b [4]byte
	_, _ = rand.Read(b[:])
	return "i2p" + hex.EncodeToString(b[:])
}

// PublicDestination extracts the public destination from a SAM private destination.
func PublicDestination(priv string) (string, error) {
	raw, err := decodeI2PBase64(priv)
	if err != nil {
		return "", err
	}
	if len(raw) < 387 {
		return "", fmt.Errorf("sam: destination is too short")
	}
	certLen := int(raw[385])<<8 | int(raw[386])
	total := 384 + 3 + certLen
	if certLen < 0 || total > len(raw) {
		return "", fmt.Errorf("sam: destination certificate is invalid")
	}
	return encodeI2PBase64(raw[:total]), nil
}

func decodeI2PBase64(s string) ([]byte, error) {
	s = strings.TrimSpace(s)
	replacer := strings.NewReplacer("-", "+", "~", "/")
	s = replacer.Replace(s)
	if m := len(s) % 4; m != 0 {
		s += strings.Repeat("=", 4-m)
	}
	return base64.StdEncoding.DecodeString(s)
}

func encodeI2PBase64(raw []byte) string {
	s := base64.StdEncoding.EncodeToString(raw)
	s = strings.ReplaceAll(s, "+", "-")
	s = strings.ReplaceAll(s, "/", "~")
	return s
}
