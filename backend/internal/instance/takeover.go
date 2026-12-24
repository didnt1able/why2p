package instance

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// Scope chooses which already-running processes a launch replaces.
type Scope int

const (
	// ScopeUser replaces every I2P Desktop process owned by this user.
	ScopeUser Scope = iota
	// ScopeDataDir replaces only the processes recorded in this data dir.
	// Tests use it so a launch cannot signal an unrelated desktop session.
	ScopeDataDir
)

// Proc is one process visible to the takeover scan.
type Proc struct {
	PID     int
	PPID    int
	UID     int
	Cmdline string
}

// TakeoverOptions controls how a new launch replaces a previous one.
type TakeoverOptions struct {
	DataDir   string
	SelfPID   int
	ParentPID int
	Wait      time.Duration
	Scope     Scope
	List      func() ([]Proc, error)
	Signal    func(pid int, sig syscall.Signal) error
	Alive     func(pid int) bool
}

// Takeover stops a previous I2P Desktop instance, then removes a stale i2pd
// pid file. The caller acquires the app lock after this returns.
// The current process, its ancestors, and any browser whose command line
// contains i2pd-desktop/browser-profile are never signaled.
func Takeover(opt TakeoverOptions) ([]int, error) {
	if opt.SelfPID == 0 {
		opt.SelfPID = os.Getpid()
	}
	if opt.Wait <= 0 {
		opt.Wait = 4 * time.Second
	}
	if opt.List == nil {
		opt.List = listProcs
	}
	if opt.Signal == nil {
		opt.Signal = func(pid int, sig syscall.Signal) error {
			return syscall.Kill(pid, sig)
		}
	}
	if opt.Alive == nil {
		opt.Alive = processAlive
	}

	procs, err := opt.List()
	if err != nil {
		return nil, err
	}
	ancestors := ancestorSet(opt.SelfPID, procs)
	if opt.ParentPID > 1 {
		ancestors[opt.ParentPID] = true
	}
	recorded := readRecorded(opt.DataDir)
	byPID := map[int]Proc{}
	selfPPID := 0
	for _, p := range procs {
		byPID[p.PID] = p
		if p.PID == opt.SelfPID {
			selfPPID = p.PPID
		}
	}
	if selfPPID == 0 {
		if ppid, ok := realPPID(opt.SelfPID); ok {
			selfPPID = ppid
		}
	}

	var targets []int
	if opt.Scope == ScopeDataDir {
		for pid, source := range recorded {
			p, ok := byPID[pid]
			if !ok || !eligible(p, opt.SelfPID, opt.ParentPID, selfPPID, ancestors, os.Getuid(), recorded) || !matchesRecord(p, source) {
				continue
			}
			targets = append(targets, pid)
		}
		sort.Ints(targets)
	} else {
		targets = SelectTargets(procs, opt.SelfPID, opt.ParentPID, ancestors, os.Getuid(), recorded)
	}

	if err := Terminate(targets, opt.Wait, opt.Signal, opt.Alive); err != nil {
		return targets, err
	}
	removeStalePID(opt.DataDir, opt.Alive)
	return targets, nil
}

// SelectTargets returns the PIDs a full user-scoped launch should stop.
func SelectTargets(procs []Proc, self, parentPID int, ancestors map[int]bool, uid int, recorded map[int]string) []int {
	seen := map[int]bool{}
	selfPPID := 0
	for _, p := range procs {
		if p.PID == self {
			selfPPID = p.PPID
			break
		}
	}
	var out []int
	for _, p := range procs {
		if !eligible(p, self, parentPID, selfPPID, ancestors, uid, recorded) || !isManaged(p, recorded) {
			continue
		}
		if seen[p.PID] {
			continue
		}
		seen[p.PID] = true
		out = append(out, p.PID)
	}
	sort.Ints(out)
	return out
}

func eligible(p Proc, self, parentPID, selfPPID int, ancestors map[int]bool, uid int, recorded map[int]string) bool {
	if p.PID <= 1 || p.PID == self {
		return false
	}
	if p.UID != uid {
		return false
	}
	if strings.Contains(p.Cmdline, "i2pd-desktop/browser-profile") {
		return false
	}
	lockHolder := recorded[p.PID] == "lock"
	// Keep this launch's UI parent alive. The previous instance can also be an
	// ancestor during an AppImage update restart, because the old backend
	// spawned the new AppImage; that previous desktop/backend must still stop.
	if (p.PID == parentPID || p.PID == selfPPID) && !lockHolder {
		return false
	}
	if ancestors[p.PID] && !lockHolder && !isDesktopProcess(p) {
		return false
	}
	return true
}

func isDesktopProcess(p Proc) bool {
	switch argv0(p.Cmdline) {
	case "i2pd_desktop", "i2pd-desktop-backend":
		return true
	default:
		return false
	}
}

func isManaged(p Proc, recorded map[int]string) bool {
	switch argv0(p.Cmdline) {
	case "i2pd_desktop", "i2pd-desktop-backend":
		return true
	case "i2pd", "i2pd-daemon":
		if strings.Contains(p.Cmdline, "i2pd-desktop") {
			return true
		}
		return recorded[p.PID] == "i2pd"
	default:
		return false
	}
}

func matchesRecord(p Proc, source string) bool {
	base := argv0(p.Cmdline)
	switch source {
	case "lock":
		return base == "i2pd_desktop" || base == "i2pd-desktop-backend"
	case "i2pd":
		return base == "i2pd" || base == "i2pd-daemon"
	default:
		return false
	}
}

func argv0(cmdline string) string {
	cmdline = strings.TrimSpace(strings.ReplaceAll(cmdline, "\x00", " "))
	if cmdline == "" {
		return ""
	}
	return filepath.Base(strings.Fields(cmdline)[0])
}

// Terminate sends SIGTERM, waits for the processes to exit, then SIGKILL.
func Terminate(pids []int, wait time.Duration, signal func(int, syscall.Signal) error, alive func(int) bool) error {
	var targets []int
	for _, pid := range pids {
		if pid > 1 {
			targets = append(targets, pid)
		}
	}
	if len(targets) == 0 {
		return nil
	}
	if signal == nil {
		signal = func(pid int, sig syscall.Signal) error { return syscall.Kill(pid, sig) }
	}
	if alive == nil {
		alive = processAlive
	}
	for _, pid := range targets {
		_ = signal(pid, syscall.SIGTERM)
	}
	deadline := time.Now().Add(wait)
	for {
		var left []int
		for _, pid := range targets {
			if alive(pid) {
				left = append(left, pid)
			}
		}
		if len(left) == 0 {
			return nil
		}
		if time.Now().After(deadline) {
			for _, pid := range left {
				_ = signal(pid, syscall.SIGKILL)
			}
			killDeadline := time.Now().Add(time.Second)
			for time.Now().Before(killDeadline) {
				still := false
				for _, pid := range left {
					if alive(pid) {
						still = true
						break
					}
				}
				if !still {
					return nil
				}
				time.Sleep(50 * time.Millisecond)
			}
			for _, pid := range left {
				if alive(pid) {
					return fmt.Errorf("process %d is still running after SIGKILL", pid)
				}
			}
			return nil
		}
		time.Sleep(50 * time.Millisecond)
	}
}

func ancestorSet(self int, procs []Proc) map[int]bool {
	ppidOf := map[int]int{}
	for _, p := range procs {
		ppidOf[p.PID] = p.PPID
	}
	out := map[int]bool{}
	pid := self
	for i := 0; i < 64; i++ {
		ppid, ok := ppidOf[pid]
		if !ok {
			var real bool
			ppid, real = realPPID(pid)
			if !real {
				break
			}
		}
		if ppid <= 1 || ppid == pid {
			break
		}
		out[ppid] = true
		pid = ppid
	}
	return out
}

func readRecorded(dataDir string) map[int]string {
	out := map[int]string{}
	if dataDir == "" {
		return out
	}
	if pid := readPIDFile(filepath.Join(dataDir, "app.lock")); pid > 0 {
		out[pid] = "lock"
	}
	if pid := readPIDFile(filepath.Join(dataDir, "i2pd.pid")); pid > 0 {
		if _, exists := out[pid]; !exists {
			out[pid] = "i2pd"
		}
	}
	return out
}

func readPIDFile(path string) int {
	b, err := os.ReadFile(path)
	if err != nil {
		return 0
	}
	pid, _ := strconv.Atoi(strings.TrimSpace(string(b)))
	if pid <= 1 {
		return 0
	}
	return pid
}

func removeStalePID(dataDir string, alive func(int) bool) {
	if dataDir == "" {
		return
	}
	path := filepath.Join(dataDir, "i2pd.pid")
	pid := readPIDFile(path)
	if pid <= 0 {
		return
	}
	if alive != nil && alive(pid) {
		return
	}
	_ = os.Remove(path)
}

func processAlive(pid int) bool {
	if pid <= 1 {
		return false
	}
	err := syscall.Kill(pid, 0)
	if err != nil && err != syscall.EPERM {
		return false
	}
	raw, readErr := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid))
	if readErr != nil {
		return false
	}
	text := string(raw)
	end := strings.LastIndex(text, ")")
	if end < 0 || end+2 >= len(text) {
		return true
	}
	state := text[end+2]
	return state != 'Z' && state != 'X'
}

func listProcs() ([]Proc, error) {
	entries, err := os.ReadDir("/proc")
	if err != nil {
		return nil, err
	}
	var out []Proc
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		pid, err := strconv.Atoi(e.Name())
		if err != nil || pid <= 0 {
			continue
		}
		p, err := readProc(pid)
		if err != nil {
			continue
		}
		out = append(out, p)
	}
	return out, nil
}

func readProc(pid int) (Proc, error) {
	cmd, err := os.ReadFile(fmt.Sprintf("/proc/%d/cmdline", pid))
	if err != nil {
		return Proc{}, err
	}
	status, err := os.ReadFile(fmt.Sprintf("/proc/%d/status", pid))
	if err != nil {
		return Proc{}, err
	}
	ppid, uid := parseStatus(string(status))
	return Proc{PID: pid, PPID: ppid, UID: uid, Cmdline: string(cmd)}, nil
}

func realPPID(pid int) (int, bool) {
	b, err := os.ReadFile(fmt.Sprintf("/proc/%d/status", pid))
	if err != nil {
		return 0, false
	}
	ppid, _ := parseStatus(string(b))
	if ppid <= 0 {
		return 0, false
	}
	return ppid, true
}

func parseStatus(text string) (ppid, uid int) {
	uid = -1
	for _, line := range strings.Split(text, "\n") {
		switch {
		case strings.HasPrefix(line, "PPid:"):
			fmt.Sscanf(strings.TrimSpace(strings.TrimPrefix(line, "PPid:")), "%d", &ppid)
		case strings.HasPrefix(line, "Uid:"):
			fmt.Sscanf(strings.TrimSpace(strings.TrimPrefix(line, "Uid:")), "%d", &uid)
		}
	}
	return ppid, uid
}
