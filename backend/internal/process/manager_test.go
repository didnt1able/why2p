package process

import (
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

func writeFakeI2PD(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	path := filepath.Join(dir, "i2pd")
	script := `#!/bin/bash
trap '' HUP
trap '' USR1
trap 'echo stopped >> "$logfile"; exit 0' TERM INT
if [[ "$1" == "--version" ]]; then
  echo "i2pd version 0.0.0-fake"
  exit 0
fi
logfile=""
for arg in "$@"; do
  case "$arg" in
    --logfile=*) logfile="${arg#--logfile=}" ;;
  esac
done
if [[ -n "$logfile" ]]; then
  echo "$(date +%T) info fake i2pd started" >> "$logfile"
fi
while true; do sleep 0.2; done
`
	if err := os.WriteFile(path, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	return path
}

func TestStartStopAndCrash(t *testing.T) {
	bin := writeFakeI2PD(t)
	dir := t.TempDir()
	logPath := filepath.Join(dir, "i2pd.log")
	m := New(bin, dir, filepath.Join(dir, "i2pd.conf"), filepath.Join(dir, "tunnels.conf"), dir, logPath, filepath.Join(dir, "i2pd.pid"))
	if v := m.ProbeVersion(); v == "" {
		t.Fatal("expected version")
	}
	if err := m.Start(); err != nil {
		t.Fatal(err)
	}
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) && !m.Running() {
		time.Sleep(50 * time.Millisecond)
	}
	if !m.Running() {
		t.Fatalf("not running: %+v", m.Snapshot())
	}
	if err := m.Stop(3 * time.Second); err != nil {
		t.Fatal(err)
	}
	if m.Snapshot().State != StateStopped {
		t.Fatalf("state after stop: %s", m.Snapshot().State)
	}

	if err := os.WriteFile(logPath, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := m.Start(); err != nil {
		t.Fatal(err)
	}
	deadline = time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) && !m.Running() {
		time.Sleep(50 * time.Millisecond)
	}
	logDeadline := time.Now().Add(2 * time.Second)
	started := false
	for time.Now().Before(logDeadline) {
		raw, _ := os.ReadFile(logPath)
		if strings.Contains(string(raw), "fake i2pd started") {
			started = true
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if !started {
		t.Fatal("restarted fake i2pd did not become ready")
	}
	if err := m.Reload(); err != nil {
		t.Fatal(err)
	}
	time.Sleep(150 * time.Millisecond)
	if !m.Running() {
		t.Fatalf("SIGHUP stopped i2pd: %+v", m.Snapshot())
	}
	if err := m.ReopenLogs(); err != nil {
		t.Fatal(err)
	}
	time.Sleep(150 * time.Millisecond)
	if !m.Running() {
		t.Fatalf("SIGUSR1 stopped i2pd: %+v", m.Snapshot())
	}
	if err := m.Stop(3 * time.Second); err != nil {
		t.Fatal(err)
	}

	crash := filepath.Join(dir, "crash-i2pd")
	if err := os.WriteFile(crash, []byte("#!/bin/bash\nexit 7\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	m2 := New(crash, dir, filepath.Join(dir, "i2pd.conf"), filepath.Join(dir, "tunnels.conf"), dir, logPath, filepath.Join(dir, "i2pd.pid"))
	if err := m2.Start(); err != nil {
		t.Fatal(err)
	}
	deadline = time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) && m2.Snapshot().State != StateCrashed {
		time.Sleep(50 * time.Millisecond)
	}
	if m2.Snapshot().State != StateCrashed {
		t.Fatalf("expected crash, got %+v", m2.Snapshot())
	}
}

func TestStaleAndLivePIDFile(t *testing.T) {
	bin := writeFakeI2PD(t)
	dir := t.TempDir()
	pidFile := filepath.Join(dir, "i2pd.pid")
	if err := os.WriteFile(pidFile, []byte("999999\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	m := New(bin, dir, filepath.Join(dir, "i2pd.conf"), filepath.Join(dir, "tunnels.conf"), dir, filepath.Join(dir, "i2pd.log"), pidFile)
	if err := m.Start(); err != nil {
		t.Fatal(err)
	}
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) && !m.Running() {
		time.Sleep(50 * time.Millisecond)
	}
	if !m.Running() {
		t.Fatalf("stale pid blocked start: %+v", m.Snapshot())
	}
	live := m.Snapshot().PID
	if err := m.Stop(3 * time.Second); err != nil {
		t.Fatal(err)
	}

	cmdBin := bin
	holder := New(cmdBin, dir, filepath.Join(dir, "i2pd.conf"), filepath.Join(dir, "tunnels.conf"), dir, filepath.Join(dir, "i2pd.log"), pidFile)
	if err := holder.Start(); err != nil {
		t.Fatal(err)
	}
	defer holder.Stop(3 * time.Second)
	deadline = time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) && holder.Snapshot().PID == 0 {
		time.Sleep(50 * time.Millisecond)
	}
	live = holder.Snapshot().PID
	if live == 0 {
		t.Fatal("expected live pid")
	}
	if err := os.WriteFile(pidFile, []byte(itoa(live)+"\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	adopter := New(bin, dir, filepath.Join(dir, "i2pd.conf"), filepath.Join(dir, "tunnels.conf"), dir, filepath.Join(dir, "i2pd.log"), pidFile)
	if err := adopter.Start(); err != nil {
		t.Fatal(err)
	}
	if adopter.Snapshot().PID != live {
		t.Fatalf("expected adopt pid %d, got %+v", live, adopter.Snapshot())
	}
	if err := adopter.Stop(3 * time.Second); err != nil {
		t.Fatal(err)
	}
}

func TestApplyTunnelConfigReloadsWithoutRestart(t *testing.T) {
	dir := t.TempDir()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	port := ln.Addr().(*net.TCPAddr).Port
	_ = ln.Close()

	bin := filepath.Join(dir, "i2pd")
	script := `#!/bin/bash
trap '' HUP
trap '' USR1
trap 'exit 0' TERM INT
if [[ "$1" == "--version" ]]; then
  echo "i2pd version 0.0.0-fake"
  exit 0
fi
conf=""
logfile=""
for arg in "$@"; do
  case "$arg" in
    --conf=*) conf="${arg#--conf=}" ;;
    --logfile=*) logfile="${arg#--logfile=}" ;;
  esac
done
port=$(awk -F= '/^port/ {gsub(/ /,"",$2); print $2; exit}' "$conf")
python3 - "$port" <<'PY' &
import socket, sys
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1])))
s.listen(16)
while True:
    c, _ = s.accept()
    c.close()
PY
echo $! > "$conf.listener"
if [[ -n "$logfile" ]]; then
  echo "fake i2pd started" >> "$logfile"
fi
while true; do sleep 0.2; done
`
	if err := os.WriteFile(bin, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	conf := filepath.Join(dir, "i2pd.conf")
	body := "[http]\nenabled = true\nport = " + itoa(port) + "\n[httpproxy]\nenabled = false\n[socksproxy]\nenabled = false\n[sam]\nenabled = false\n[i2pcontrol]\nenabled = false\n"
	if err := os.WriteFile(conf, []byte(body), 0o600); err != nil {
		t.Fatal(err)
	}
	logPath := filepath.Join(dir, "i2pd.log")
	m := New(bin, dir, conf, filepath.Join(dir, "tunnels.conf"), dir, logPath, filepath.Join(dir, "i2pd.pid"))
	if err := m.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() {
		_ = m.Stop(3 * time.Second)
		if raw, err := os.ReadFile(conf + ".listener"); err == nil {
			if pid, err := strconv.Atoi(strings.TrimSpace(string(raw))); err == nil && pid > 1 {
				if proc, err := os.FindProcess(pid); err == nil {
					_ = proc.Kill()
				}
			}
		}
	}()
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) && !m.consoleListening() {
		time.Sleep(50 * time.Millisecond)
	}
	if !m.consoleListening() {
		t.Fatal("fake console did not start")
	}
	before := m.Snapshot().PID
	if before == 0 {
		t.Fatal("expected pid")
	}
	if err := m.ApplyTunnelConfig(); err != nil {
		t.Fatal(err)
	}
	time.Sleep(200 * time.Millisecond)
	if !m.Running() || m.Snapshot().PID != before {
		t.Fatalf("tunnel reload restarted i2pd: before %d after %+v", before, m.Snapshot())
	}
	raw, _ := os.ReadFile(logPath)
	if strings.Count(string(raw), "fake i2pd started") != 1 {
		t.Fatalf("i2pd started more than once: %s", raw)
	}
}

func TestRaiseOpenFileLimit(t *testing.T) {
	RaiseOpenFileLimit()
	var lim syscall.Rlimit
	if err := syscall.Getrlimit(syscall.RLIMIT_NOFILE, &lim); err != nil {
		t.Fatal(err)
	}
	if lim.Max > 0 && lim.Cur < lim.Max {
		t.Fatalf("soft open-file limit %d is below hard limit %d", lim.Cur, lim.Max)
	}
}

func TestPortConflictDoesNotCrashLoop(t *testing.T) {
	bin := writeFakeI2PD(t)
	dir := t.TempDir()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	port := ln.Addr().(*net.TCPAddr).Port
	conf := filepath.Join(dir, "i2pd.conf")
	body := "daemon = false\n[httpproxy]\nenabled = true\nport = " + itoa(port) + "\n[http]\nenabled = false\n[socksproxy]\nenabled = false\n[sam]\nenabled = false\n[i2pcontrol]\nenabled = false\n"
	if err := os.WriteFile(conf, []byte(body), 0o600); err != nil {
		t.Fatal(err)
	}
	m := New(bin, dir, conf, filepath.Join(dir, "tunnels.conf"), dir, filepath.Join(dir, "i2pd.log"), filepath.Join(dir, "i2pd.pid"))
	if err := m.Start(); err == nil {
		_ = m.Stop(2 * time.Second)
		t.Fatal("expected port conflict")
	}
	if m.Snapshot().State == StateCrashed {
		t.Fatalf("port conflict should not mark crashed: %+v", m.Snapshot())
	}
	if m.Snapshot().LastError == "" {
		t.Fatal("expected lastError for port conflict")
	}
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	var b [16]byte
	i := len(b)
	for n > 0 {
		i--
		b[i] = byte('0' + n%10)
		n /= 10
	}
	return string(b[i:])
}
