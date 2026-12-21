package i2pcontrol

import (
	"encoding/json"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestNetStatusText(t *testing.T) {
	if NetStatusText(0) != "OK" {
		t.Fatal(NetStatusText(0))
	}
	if NetStatusText(1) != "Firewalled" {
		t.Fatal(NetStatusText(1))
	}
	if NetStatusText(2) != "Unknown" {
		t.Fatal(NetStatusText(2))
	}
	if NetStatusText(11) != "Symmetric NAT" {
		t.Fatal(NetStatusText(11))
	}
}

func TestRouterInfoRequestKeepsTokenInParams(t *testing.T) {
	c := New("127.0.0.1", 7650, "itoopie")
	c.token = "abc"
	body, _ := json.Marshal(map[string]any{
		"jsonrpc": "2.0",
		"id":      1,
		"method":  "RouterInfo",
		"params":  map[string]any{"Token": c.token, "i2p.router.version": ""},
	})
	var envelope struct {
		Params map[string]any `json:"params"`
	}
	if err := json.Unmarshal(body, &envelope); err != nil {
		t.Fatal(err)
	}
	if envelope.Params["Token"] != "abc" {
		t.Fatalf("Token missing from params: %s", body)
	}
	if _, ok := envelope.Params["token"]; ok {
		t.Fatal("lowercase token must not be sent")
	}
}

func TestRouterInfoAgainstBundledI2PD(t *testing.T) {
	bin := bundledI2PD()
	if bin == "" {
		t.Skip("bundled i2pd not found")
	}
	dir := t.TempDir()
	ctrlPort := freeTCPPort(t)
	conf := filepath.Join(dir, "i2pd.conf")
	logPath := filepath.Join(dir, "i2pd.log")
	data := filepath.Join(dir, "data")
	if err := os.MkdirAll(data, 0o700); err != nil {
		t.Fatal(err)
	}
	cfg := fmt.Sprintf(`log = file
logfile = %s
loglevel = info
daemon = false
ipv4 = true
ipv6 = false
notransit = true
[http]
enabled = false
[httpproxy]
enabled = false
[socksproxy]
enabled = false
[sam]
enabled = false
[bob]
enabled = false
[i2cp]
enabled = false
[i2pcontrol]
enabled = true
address = 127.0.0.1
port = %d
password = itoopie
[upnp]
enabled = false
[reseed]
verify = false
`, logPath, ctrlPort)
	if err := os.WriteFile(conf, []byte(cfg), 0o600); err != nil {
		t.Fatal(err)
	}
	cmd := exec.Command(bin,
		"--datadir="+data,
		"--conf="+conf,
		"--pidfile="+filepath.Join(dir, "i2pd.pid"),
		"--logfile="+logPath,
		"--log=file",
	)
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() {
		_ = cmd.Process.Kill()
		_, _ = cmd.Process.Wait()
	}()

	deadline := time.Now().Add(12 * time.Second)
	for time.Now().Before(deadline) {
		conn, err := net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", ctrlPort), 200*time.Millisecond)
		if err == nil {
			_ = conn.Close()
			break
		}
		time.Sleep(150 * time.Millisecond)
	}

	client := New("127.0.0.1", ctrlPort, "itoopie")
	var stats RouterStats
	var err error
	deadline = time.Now().Add(12 * time.Second)
	for time.Now().Before(deadline) {
		stats, err = client.RouterInfo()
		if err == nil && stats.Version != "" {
			break
		}
		time.Sleep(200 * time.Millisecond)
	}
	if err != nil {
		t.Fatalf("RouterInfo: %v", err)
	}
	if stats.Version == "" {
		t.Fatal("expected router version")
	}
	for i := 0; i < 4; i++ {
		if _, err := client.RouterInfo(); err != nil {
			t.Fatalf("RouterInfo poll: %v", err)
		}
	}
	time.Sleep(200 * time.Millisecond)
	raw, err := os.ReadFile(logPath)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(raw), "unknown request Token") {
		t.Fatalf("i2pd.log still reports unknown request Token:\n%s", raw)
	}
}

func bundledI2PD() string {
	if v := os.Getenv("I2PD_DESKTOP_I2PD"); v != "" {
		if st, err := os.Stat(v); err == nil && !st.IsDir() {
			return v
		}
	}
	candidates := []string{
		filepath.Join("..", "..", "..", "third_party", "i2pd", "i2pd"),
		filepath.Join("..", "..", "third_party", "i2pd", "i2pd"),
	}
	for _, c := range candidates {
		if st, err := os.Stat(c); err == nil && !st.IsDir() {
			abs, _ := filepath.Abs(c)
			return abs
		}
	}
	return ""
}

func freeTCPPort(t *testing.T) int {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	return ln.Addr().(*net.TCPAddr).Port
}
