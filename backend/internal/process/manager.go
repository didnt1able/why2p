package process

import (
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"sync"
	"syscall"
	"time"

	"i2pd-desktop/backend/internal/iniconf"
)

type State string

const (
	StateStopped  State = "stopped"
	StateStarting State = "starting"
	StateRunning  State = "running"
	StateStopping State = "stopping"
	StateCrashed  State = "crashed"
)

// QuitTimeout is the longest a quit may wait after SIGTERM before SIGKILL.
const QuitTimeout = 2 * time.Second

type Snapshot struct {
	State     State     `json:"state"`
	PID       int       `json:"pid"`
	StartedAt time.Time `json:"startedAt,omitempty"`
	ExitCode  int       `json:"exitCode"`
	LastError string    `json:"lastError,omitempty"`
	Binary    string    `json:"binary"`
	Version   string    `json:"version,omitempty"`
}

type Manager struct {
	mu         sync.Mutex
	binary     string
	dataDir    string
	confPath   string
	tunPath    string
	certsDir   string
	logPath    string
	pidFile    string
	cmd        *exec.Cmd
	adoptedPID int
	state      State
	startedAt  time.Time
	exitCode   int
	lastError  string
	version    string
	waitDone   chan struct{}
}

func New(binary, dataDir, confPath, tunPath, certsDir, logPath, pidFile string) *Manager {
	return &Manager{
		binary:   binary,
		dataDir:  dataDir,
		confPath: confPath,
		tunPath:  tunPath,
		certsDir: certsDir,
		logPath:  logPath,
		pidFile:  pidFile,
		state:    StateStopped,
		exitCode: -1,
	}
}

func FindBinary() string {
	if v := os.Getenv("I2PD_DESKTOP_I2PD"); v != "" {
		return v
	}
	if exe, err := os.Executable(); err == nil {
		candidates := []string{
			filepath.Join(filepath.Dir(exe), "i2pd"),
			filepath.Join(filepath.Dir(exe), "..", "lib", "i2pd", "i2pd"),
		}
		if appdir := os.Getenv("APPDIR"); appdir != "" {
			candidates = append([]string{filepath.Join(appdir, "usr", "bin", "i2pd")}, candidates...)
		}
		for _, c := range candidates {
			if st, err := os.Stat(c); err == nil && !st.IsDir() {
				return c
			}
		}
	}
	if p, err := exec.LookPath("i2pd"); err == nil {
		return p
	}
	return "i2pd"
}

func (m *Manager) Binary() string { return m.binary }

func (m *Manager) ProbeVersion() string {
	cmd := exec.Command(m.binary, "--version")
	out, err := cmd.CombinedOutput()
	if err != nil {
		return ""
	}
	m.mu.Lock()
	m.version = trimVersion(string(out))
	v := m.version
	m.mu.Unlock()
	return v
}

func (m *Manager) Snapshot() Snapshot {
	m.mu.Lock()
	defer m.mu.Unlock()
	pid := m.livePIDLocked()
	return Snapshot{
		State:     m.state,
		PID:       pid,
		StartedAt: m.startedAt,
		ExitCode:  m.exitCode,
		LastError: m.lastError,
		Binary:    m.binary,
		Version:   m.version,
	}
}

func (m *Manager) Start() error {
	m.mu.Lock()
	if m.state == StateRunning || m.state == StateStarting {
		m.mu.Unlock()
		return nil
	}
	if _, err := os.Stat(m.binary); err != nil {
		m.lastError = fmt.Sprintf("i2pd binary not found: %s", m.binary)
		m.state = StateCrashed
		m.mu.Unlock()
		return fmt.Errorf("%s", m.lastError)
	}
	if err := os.MkdirAll(m.dataDir, 0o700); err != nil {
		m.mu.Unlock()
		return err
	}
	if err := os.MkdirAll(filepath.Dir(m.logPath), 0o700); err != nil {
		m.mu.Unlock()
		return err
	}
	if pid := m.livePIDFile(); pid > 0 {
		RaiseProcessOpenFileLimit(pid)
		m.adoptLocked(pid)
		m.mu.Unlock()
		return nil
	}
	if err := m.portConflict(); err != nil {
		m.lastError = err.Error()
		m.state = StateStopped
		m.mu.Unlock()
		return err
	}

	args := []string{
		"--datadir=" + m.dataDir,
		"--conf=" + m.confPath,
		"--tunconf=" + m.tunPath,
		"--certsdir=" + m.certsDir,
		"--pidfile=" + m.pidFile,
		"--logfile=" + m.logPath,
		"--log=file",
	}
	cmd := exec.Command(m.binary, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	logf, err := os.OpenFile(m.logPath, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		m.mu.Unlock()
		return err
	}
	cmd.Stdout = logf
	cmd.Stderr = logf
	m.state = StateStarting
	m.lastError = ""
	m.exitCode = -1
	RaiseOpenFileLimit()
	if err := cmd.Start(); err != nil {
		_ = logf.Close()
		m.state = StateCrashed
		m.lastError = err.Error()
		m.mu.Unlock()
		return err
	}
	m.cmd = cmd
	m.adoptedPID = 0
	m.startedAt = time.Now()
	m.waitDone = make(chan struct{})
	m.state = StateRunning
	m.mu.Unlock()

	go m.reap(cmd, logf)
	return nil
}

func (m *Manager) reap(cmd *exec.Cmd, logf *os.File) {
	err := cmd.Wait()
	_ = logf.Close()
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.cmd != cmd {
		close(m.waitDone)
		return
	}
	code := 0
	if err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			code = ee.ExitCode()
		} else {
			code = -1
			m.lastError = err.Error()
		}
	}
	m.exitCode = code
	if m.state == StateStopping {
		m.state = StateStopped
	} else if code == 0 {
		m.state = StateStopped
	} else {
		m.state = StateCrashed
		if m.lastError == "" {
			m.lastError = fmt.Sprintf("i2pd exited with code %d", code)
		}
	}
	m.cmd = nil
	m.adoptedPID = 0
	close(m.waitDone)
}

func (m *Manager) Stop(timeout time.Duration) error {
	m.mu.Lock()
	if (m.cmd == nil || m.cmd.Process == nil) && m.adoptedPID == 0 {
		m.state = StateStopped
		m.mu.Unlock()
		return nil
	}
	cmd := m.cmd
	done := m.waitDone
	m.state = StateStopping
	pid := m.adoptedPID
	if cmd != nil && cmd.Process != nil {
		pid = cmd.Process.Pid
	}
	m.mu.Unlock()

	_ = syscall.Kill(-pid, syscall.SIGTERM)
	if cmd != nil && cmd.Process != nil {
		_ = cmd.Process.Signal(syscall.SIGTERM)
	} else {
		_ = syscall.Kill(pid, syscall.SIGTERM)
	}

	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case <-done:
		return nil
	case <-timer.C:
		_ = syscall.Kill(-pid, syscall.SIGKILL)
		if cmd != nil && cmd.Process != nil {
			_ = cmd.Process.Kill()
		} else {
			_ = syscall.Kill(pid, syscall.SIGKILL)
		}
		select {
		case <-done:
		case <-time.After(400 * time.Millisecond):
		}
		return nil
	}
}

func (m *Manager) livePIDLocked() int {
	if m.cmd != nil && m.cmd.Process != nil && (m.state == StateRunning || m.state == StateStarting || m.state == StateStopping) {
		return m.cmd.Process.Pid
	}
	if m.adoptedPID > 0 && (m.state == StateRunning || m.state == StateStarting || m.state == StateStopping) {
		return m.adoptedPID
	}
	return 0
}

// ReopenLogs asks i2pd to close and reopen its logfile. i2pd 2.50+/3.x handles
// SIGUSR1 for log reopen; SIGHUP reloads tunnels and must not be used here.
func (m *Manager) ReopenLogs() error {
	m.mu.Lock()
	pid := m.livePIDLocked()
	running := m.state == StateRunning || m.state == StateStarting
	m.mu.Unlock()
	if !running || pid <= 1 {
		return nil
	}
	return syscall.Kill(pid, syscall.SIGUSR1)
}

// Reload asks the running i2pd to reread tunnels.conf. The bundled daemon
// handles SIGHUP in its signal loop and drops client tunnels that are no
// longer in the active file.
func (m *Manager) Reload() error {
	m.mu.Lock()
	if m.state != StateRunning && m.state != StateStarting {
		m.mu.Unlock()
		return nil
	}
	pid := m.adoptedPID
	if m.cmd != nil && m.cmd.Process != nil {
		pid = m.cmd.Process.Pid
	}
	m.mu.Unlock()
	if pid <= 1 {
		return nil
	}
	return syscall.Kill(pid, syscall.SIGHUP)
}

func (m *Manager) Restart() error {
	if err := m.Stop(8 * time.Second); err != nil {
		return err
	}
	return m.Start()
}

// ApplyTunnelConfig asks a running i2pd to reread tunnels.conf. A full restart
// is the fallback when the signal fails or the process exits. Reloading keeps
// the other eepsite destinations up; a restart drops every server tunnel until
// the router comes back.
func (m *Manager) ApplyTunnelConfig() error {
	if !m.Running() {
		return nil
	}
	// SIGHUP during startup interrupts i2pd before server tunnels exist.
	// Wait until the local console is accepting connections, then reload.
	if !m.waitUntilReady(15 * time.Second) {
		return m.Restart()
	}
	if err := m.Reload(); err != nil {
		return m.Restart()
	}
	if !m.Running() {
		return m.Start()
	}
	return nil
}

func (m *Manager) waitUntilReady(timeout time.Duration) bool {
	deadline := time.Now().Add(timeout)
	for {
		if !m.Running() {
			return false
		}
		if m.consoleListening() {
			return true
		}
		if time.Now().After(deadline) {
			return false
		}
		time.Sleep(100 * time.Millisecond)
	}
}

func (m *Manager) consoleListening() bool {
	f, err := iniconf.Load(m.confPath)
	if err != nil {
		return false
	}
	for _, item := range []struct{ section, fallback string }{
		{"http", "7070"},
		{"i2pcontrol", "7650"},
	} {
		if f.GetDefault(item.section, "enabled", "true") == "false" {
			continue
		}
		port := f.GetDefault(item.section, "port", item.fallback)
		if port == "" || port == "0" {
			continue
		}
		conn, err := net.DialTimeout("tcp", net.JoinHostPort("127.0.0.1", port), 200*time.Millisecond)
		if err != nil {
			continue
		}
		_ = conn.Close()
		return true
	}
	return false
}

// Adopted reports whether the current i2pd was already running and taken over
// from a pid file rather than started by this manager.
func (m *Manager) Adopted() bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.adoptedPID > 0 && m.state == StateRunning
}

func (m *Manager) Running() bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.state == StateRunning
}

func trimVersion(s string) string {
	s = string([]byte(s))
	for len(s) > 0 && (s[len(s)-1] == '\n' || s[len(s)-1] == '\r') {
		s = s[:len(s)-1]
	}
	return s
}
