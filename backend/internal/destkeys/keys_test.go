package destkeys

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestGenerateAndParseRoundTrip(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "site.dat")
	info, err := Generate(path)
	if err != nil {
		t.Fatal(err)
	}
	if info.Signature != 7 {
		t.Fatalf("signature type = %d", info.Signature)
	}
	if !strings.HasSuffix(info.B32, ".b32.i2p") || len(strings.TrimSuffix(info.B32, ".b32.i2p")) != 52 {
		t.Fatalf("b32 = %s", info.B32)
	}
	if info.Destination == "" || strings.ContainsAny(info.Destination, "+/") {
		t.Fatalf("destination encoding = %s", info.Destination)
	}
	parsed, err := ParseFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if parsed.B32 != info.B32 || parsed.Destination != info.Destination {
		t.Fatalf("parse mismatch: %+v vs %+v", parsed, info)
	}
	raw, _ := os.ReadFile(path)
	if len(raw) != 679 {
		t.Fatalf("key file length = %d", len(raw))
	}
}

func TestNormalizeName(t *testing.T) {
	got, err := NormalizeName("My Site")
	if err == nil {
		t.Fatalf("expected invalid name, got %s", got)
	}
	got, err = NormalizeName("blog")
	if err != nil || got != "blog.dat" {
		t.Fatalf("normalize = %s %v", got, err)
	}
}

func TestI2PDLoadsGeneratedKey(t *testing.T) {
	bin := findI2PD()
	if bin == "" {
		t.Skip("bundled i2pd binary not found")
	}
	root := t.TempDir()
	data := filepath.Join(root, "data")
	if err := os.MkdirAll(filepath.Join(data, "certificates"), 0o700); err != nil {
		t.Fatal(err)
	}
	copyCerts(t, data)
	keyPath := filepath.Join(data, "generated.dat")
	info, err := Generate(keyPath)
	if err != nil {
		t.Fatal(err)
	}

	conf := filepath.Join(root, "i2pd.conf")
	tun := filepath.Join(root, "tunnels.conf")
	logPath := filepath.Join(root, "i2pd.log")
	if err := os.WriteFile(conf, []byte("daemon = false\nlog = file\nlogfile = "+logPath+"\nloglevel = info\nipv4 = true\nipv6 = false\nnotransit = true\n[http]\nenabled = false\n[httpproxy]\nenabled = false\n[socksproxy]\nenabled = false\n[sam]\nenabled = false\n[bob]\nenabled = false\n[i2cp]\nenabled = false\n[i2pcontrol]\nenabled = false\n[upnp]\nenabled = false\n[reseed]\nverify = false\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(tun, []byte("[generated]\ntype = http\nhost = 127.0.0.1\nport = 18081\nkeys = generated.dat\nsignaturetype = 7\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	cmd := exec.Command(bin,
		"--datadir="+data,
		"--conf="+conf,
		"--tunconf="+tun,
		"--certsdir="+filepath.Join(data, "certificates"),
		"--logfile="+logPath,
		"--log=file",
		"--loglevel=info",
	)
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() {
		_ = cmd.Process.Kill()
		_, _ = cmd.Process.Wait()
	}()

	deadline := time.Now().Add(20 * time.Second)
	var logs string
	for time.Now().Before(deadline) {
		raw, _ := os.ReadFile(logPath)
		logs = string(raw)
		if strings.Contains(logs, "Failed to load keyfile") {
			t.Fatalf("i2pd failed to load generated key:\n%s", logs)
		}
		if strings.Contains(logs, info.B32) && (strings.Contains(logs, "loaded") || strings.Contains(logs, "created") || strings.Contains(logs, "Local address")) {
			return
		}
		time.Sleep(250 * time.Millisecond)
	}
	t.Fatalf("i2pd did not report generated address %s\n%s", info.B32, logs)
}

func findI2PD() string {
	candidates := []string{
		os.Getenv("I2PD_DESKTOP_I2PD"),
		"/agent/repos/tmp-9b62625dc05f88ab/third_party/i2pd/i2pd",
		"/opt/i2pd-bundle/i2pd",
	}
	for _, c := range candidates {
		if c == "" {
			continue
		}
		if st, err := os.Stat(c); err == nil && !st.IsDir() {
			return c
		}
	}
	return ""
}

func copyCerts(t *testing.T, data string) {
	t.Helper()
	src := "/agent/repos/tmp-9b62625dc05f88ab/third_party/i2pd/certificates"
	if _, err := os.Stat(src); err != nil {
		src = "/opt/i2pd-bundle/certificates"
	}
	_ = filepath.Walk(src, func(path string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() {
			return err
		}
		rel, _ := filepath.Rel(src, path)
		dst := filepath.Join(data, "certificates", rel)
		_ = os.MkdirAll(filepath.Dir(dst), 0o700)
		raw, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		return os.WriteFile(dst, raw, 0o600)
	})
}
