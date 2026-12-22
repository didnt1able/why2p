package process

import (
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"i2pd-desktop/backend/internal/iniconf"
	"i2pd-desktop/backend/internal/listenport"
)

func readPIDFile(path string) int {
	raw, err := os.ReadFile(path)
	if err != nil {
		return 0
	}
	n, _ := strconv.Atoi(strings.TrimSpace(string(raw)))
	if n <= 1 {
		return 0
	}
	return n
}

func processAlive(pid int) bool {
	if pid <= 1 {
		return false
	}
	err := syscall.Kill(pid, 0)
	return err == nil || err == syscall.EPERM
}

func looksLikeI2PD(pid int, binary string) bool {
	deadline := time.Now().Add(400 * time.Millisecond)
	for {
		raw, err := os.ReadFile(fmt.Sprintf("/proc/%d/cmdline", pid))
		cmd := strings.TrimSpace(strings.ReplaceAll(string(raw), "\x00", " "))
		if err == nil && cmd != "" {
			base := filepath.Base(binary)
			if base != "" && strings.Contains(cmd, base) {
				return true
			}
			return strings.Contains(cmd, "i2pd")
		}
		if time.Now().After(deadline) || !processAlive(pid) {
			return false
		}
		time.Sleep(10 * time.Millisecond)
	}
}

func (m *Manager) livePIDFile() int {
	pid := readPIDFile(m.pidFile)
	if pid == 0 {
		return 0
	}
	if processAlive(pid) && looksLikeI2PD(pid, m.binary) {
		return pid
	}
	_ = os.Remove(m.pidFile)
	return 0
}

func (m *Manager) adoptLocked(pid int) {
	m.adoptedPID = pid
	m.cmd = nil
	m.state = StateRunning
	m.startedAt = time.Now()
	m.lastError = ""
	m.exitCode = -1
	m.waitDone = make(chan struct{})
	done := m.waitDone
	go m.watchAdopted(pid, done)
}

func (m *Manager) watchAdopted(pid int, done chan struct{}) {
	ticker := time.NewTicker(400 * time.Millisecond)
	defer ticker.Stop()
	for range ticker.C {
		if processAlive(pid) {
			continue
		}
		m.mu.Lock()
		if m.adoptedPID != pid {
			m.mu.Unlock()
			close(done)
			return
		}
		m.adoptedPID = 0
		if m.state == StateStopping {
			m.state = StateStopped
		} else {
			m.state = StateCrashed
			if m.lastError == "" {
				m.lastError = fmt.Sprintf("adopted i2pd pid %d exited", pid)
			}
		}
		m.mu.Unlock()
		close(done)
		return
	}
}

func (m *Manager) portConflict() error {
	f, err := iniconf.Load(m.confPath)
	if err != nil {
		return nil
	}
	type check struct {
		section string
		key     string
		enabled bool
	}
	checks := []check{
		{"http", "port", f.GetDefault("http", "enabled", "true") != "false"},
		{"httpproxy", "port", f.GetDefault("httpproxy", "enabled", "true") != "false"},
		{"socksproxy", "port", f.GetDefault("socksproxy", "enabled", "true") != "false"},
		{"sam", "port", f.GetDefault("sam", "enabled", "true") != "false"},
		{"i2pcontrol", "port", f.GetDefault("i2pcontrol", "enabled", "true") != "false"},
	}
	defaults := map[string]string{
		"http":       "7070",
		"httpproxy":  "4444",
		"socksproxy": "4447",
		"sam":        "7656",
		"i2pcontrol": "7650",
	}
	for _, c := range checks {
		if !c.enabled {
			continue
		}
		port := f.GetDefault(c.section, c.key, defaults[c.section])
		if port == "" || port == "0" {
			continue
		}
		portNum, err := strconv.Atoi(port)
		if err != nil {
			continue
		}
		if listenport.PortListening(portNum) {
			addr := net.JoinHostPort("127.0.0.1", port)
			return fmt.Errorf("i2pd port %s is already in use; another router may be running", addr)
		}
	}
	return nil
}
