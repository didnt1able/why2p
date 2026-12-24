package instance

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"testing"
	"time"
)

func TestSelectTargetsReplacesAncestorDesktopDuringUpdateRestart(t *testing.T) {
	const (
		self       = 40
		apprun     = 39
		oldBackend = 38
		oldUI      = 37
		newUI      = 41
	)
	procs := []Proc{
		{PID: self, PPID: apprun, UID: 1000, Cmdline: "/tmp/mount/usr/bin/i2pd-desktop-backend\x00--takeover-only"},
		{PID: apprun, PPID: oldBackend, UID: 1000, Cmdline: "/bin/bash\x00/tmp/mount/AppRun"},
		{PID: oldBackend, PPID: oldUI, UID: 1000, Cmdline: "/tmp/old/usr/bin/i2pd-desktop-backend\x00--parent-pid\x0037"},
		{PID: oldUI, PPID: 1, UID: 1000, Cmdline: "/tmp/old/usr/lib/i2pd-desktop/i2pd_desktop"},
	}
	ancestors := map[int]bool{apprun: true, oldBackend: true, oldUI: true}
	recorded := map[int]string{oldBackend: "lock"}
	got := SelectTargets(procs, self, 0, ancestors, 1000, recorded)
	want := []int{oldUI, oldBackend}
	if fmt.Sprint(got) != fmt.Sprint(want) {
		t.Fatalf("targets = %v, want %v", got, want)
	}

	child := []Proc{
		{PID: 50, PPID: newUI, UID: 1000, Cmdline: "/tmp/mount/usr/bin/i2pd-desktop-backend\x00--parent-pid\x0041"},
		{PID: newUI, PPID: 1, UID: 1000, Cmdline: "/tmp/mount/usr/lib/i2pd-desktop/i2pd_desktop"},
		{PID: apprun, PPID: oldBackend, UID: 1000, Cmdline: "/tmp/I2PD-Desktop-x86_64.AppImage"},
		{PID: oldBackend, PPID: oldUI, UID: 1000, Cmdline: "/tmp/old/usr/bin/i2pd-desktop-backend"},
		{PID: oldUI, PPID: 1, UID: 1000, Cmdline: "/tmp/old/usr/lib/i2pd-desktop/i2pd_desktop"},
	}
	childAncestors := map[int]bool{newUI: true, apprun: true, oldBackend: true, oldUI: true}
	got = SelectTargets(child, 50, newUI, childAncestors, 1000, recorded)
	want = []int{oldUI, oldBackend}
	if fmt.Sprint(got) != fmt.Sprint(want) {
		t.Fatalf("child targets = %v, want %v", got, want)
	}
}

func TestSelectTargetsSkipsSelfAncestorsBrowserAndStrangers(t *testing.T) {
	const (
		self     = 10
		parent   = 9
		ui       = 21
		backend  = 22
		managed  = 23
		recorded = 24
		browser  = 25
		stranger = 26
		otherUID = 27
		plain    = 28
	)
	procs := []Proc{
		{PID: self, PPID: parent, UID: 1000, Cmdline: "/usr/lib/i2pd-desktop/i2pd_desktop"},
		{PID: parent, PPID: 1, UID: 1000, Cmdline: "/usr/lib/i2pd-desktop/i2pd_desktop"},
		{PID: ui, PPID: 1, UID: 1000, Cmdline: "/opt/I2PD-Desktop/i2pd_desktop"},
		{PID: backend, PPID: ui, UID: 1000, Cmdline: "/opt/I2PD-Desktop/i2pd-desktop-backend\x00--parent-pid\x0021"},
		{PID: managed, PPID: backend, UID: 1000, Cmdline: "/usr/bin/i2pd\x00--datadir=/home/me/.local/share/i2pd-desktop/i2pd"},
		{PID: recorded, PPID: 1, UID: 1000, Cmdline: "/usr/bin/i2pd\x00--datadir=/var/lib/i2pd"},
		{PID: browser, PPID: ui, UID: 1000, Cmdline: "/usr/bin/brave\x00--user-data-dir=/home/me/.local/share/i2pd-desktop/browser-profile"},
		{PID: stranger, PPID: 1, UID: 1000, Cmdline: "/usr/bin/brave"},
		{PID: otherUID, PPID: 1, UID: 1001, Cmdline: "/usr/lib/i2pd-desktop/i2pd_desktop"},
		{PID: plain, PPID: 1, UID: 1000, Cmdline: "/usr/bin/i2pd\x00--datadir=/var/lib/i2pd"},
		{PID: 29, PPID: 1, UID: 1000, Cmdline: "/tmp/i2pd-desktop/browser-profile/i2pd_desktop"},
	}
	ancestors := map[int]bool{parent: true}
	recordedPIDs := map[int]string{recorded: "i2pd"}
	got := SelectTargets(procs, self, parent, ancestors, 1000, recordedPIDs)
	want := []int{ui, backend, managed, recorded}
	if fmt.Sprint(got) != fmt.Sprint(want) {
		t.Fatalf("targets = %v, want %v", got, want)
	}
}

func TestTakeoverScopeLeavesOtherInstances(t *testing.T) {
	dir := t.TempDir()
	const holder = 420001
	const other = 420002
	if err := os.WriteFile(filepath.Join(dir, "app.lock"), []byte(fmt.Sprintf("%d\n", holder)), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "i2pd.pid"), []byte("999999\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	alive := map[int]bool{holder: true, other: true}
	var signaled []int
	procs := []Proc{
		{PID: holder, PPID: 1, UID: os.Getuid(), Cmdline: "/tmp/i2pd-desktop-backend"},
		{PID: other, PPID: 1, UID: os.Getuid(), Cmdline: "/tmp/other/i2pd_desktop"},
		{PID: os.Getpid(), PPID: os.Getppid(), UID: os.Getuid(), Cmdline: "go-test"},
	}
	killed, err := Takeover(TakeoverOptions{
		DataDir: dir,
		SelfPID: os.Getpid(),
		Wait:    200 * time.Millisecond,
		Scope:   ScopeDataDir,
		List:    func() ([]Proc, error) { return procs, nil },
		Signal: func(pid int, sig syscall.Signal) error {
			signaled = append(signaled, pid)
			if pid != holder {
				t.Errorf("signaled unrelated pid %d", pid)
			}
			if sig == syscall.SIGTERM || sig == syscall.SIGKILL {
				alive[pid] = false
			}
			return nil
		},
		Alive: func(pid int) bool { return alive[pid] },
	})
	if err != nil {
		t.Fatal(err)
	}
	if fmt.Sprint(killed) != fmt.Sprint([]int{holder}) {
		t.Fatalf("killed = %v", killed)
	}
	if alive[other] != true {
		t.Fatal("other instance was marked dead")
	}
	if _, err := os.Stat(filepath.Join(dir, "i2pd.pid")); !os.IsNotExist(err) {
		t.Fatalf("stale i2pd.pid still present: %v", err)
	}
	lock, err := Acquire(filepath.Join(dir, "app.lock"))
	if err != nil {
		t.Fatal(err)
	}
	_ = lock.Close()
}

func TestTakeoverStopsHolderAndSparesUnrelated(t *testing.T) {
	dir := t.TempDir()
	bin := buildHolder(t, filepath.Join(dir, "src"))
	lockPath := filepath.Join(dir, "app.lock")
	ready := filepath.Join(dir, "ready")
	holder := exec.Command(bin, lockPath, ready)
	if err := holder.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if holder.Process != nil {
			_ = holder.Process.Kill()
		}
	})
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		if _, err := os.Stat(ready); err == nil {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if _, err := os.Stat(ready); err != nil {
		t.Fatal("holder did not lock")
	}

	decoyDir := filepath.Join(dir, "i2pd-desktop", "browser-profile")
	if err := os.MkdirAll(decoyDir, 0o755); err != nil {
		t.Fatal(err)
	}
	decoyPath := filepath.Join(decoyDir, "i2pd_desktop")
	copyFile(t, "/bin/sleep", decoyPath)
	decoy := exec.Command(decoyPath, "30")
	if err := decoy.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if decoy.Process != nil {
			_ = decoy.Process.Kill()
			_, _ = decoy.Process.Wait()
		}
	})
	other := exec.Command("/bin/sleep", "30")
	if err := other.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if other.Process != nil {
			_ = other.Process.Kill()
			_, _ = other.Process.Wait()
		}
	})

	holderProc, err := readProc(holder.Process.Pid)
	if err != nil {
		t.Fatal(err)
	}
	decoyProc, err := readProc(decoy.Process.Pid)
	if err != nil {
		t.Fatal(err)
	}
	otherProc, err := readProc(other.Process.Pid)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "i2pd.pid"), []byte("999999\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	exited := make(chan struct{})
	go func() {
		_, _ = holder.Process.Wait()
		close(exited)
	}()

	killed, err := Takeover(TakeoverOptions{
		DataDir: dir,
		SelfPID: os.Getpid(),
		Wait:    3 * time.Second,
		Scope:   ScopeUser,
		List: func() ([]Proc, error) {
			return []Proc{
				holderProc,
				decoyProc,
				otherProc,
				{PID: os.Getpid(), PPID: os.Getppid(), UID: os.Getuid(), Cmdline: "go-test"},
				{PID: os.Getppid(), PPID: 1, UID: os.Getuid(), Cmdline: "/usr/lib/i2pd-desktop/i2pd_desktop"},
			}, nil
		},
		Signal: func(pid int, sig syscall.Signal) error {
			if pid != holder.Process.Pid {
				t.Errorf("refusing to signal pid %d", pid)
				return fmt.Errorf("unexpected pid %d", pid)
			}
			return syscall.Kill(pid, sig)
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(killed) != 1 || killed[0] != holder.Process.Pid {
		t.Fatalf("killed = %v, want %d", killed, holder.Process.Pid)
	}
	select {
	case <-exited:
	case <-time.After(2 * time.Second):
		t.Fatal("holder still running")
	}
	if !processAlive(decoy.Process.Pid) {
		t.Fatal("browser-profile process was killed")
	}
	if !processAlive(other.Process.Pid) {
		t.Fatal("unrelated process was killed")
	}
	if _, err := os.Stat(filepath.Join(dir, "i2pd.pid")); !os.IsNotExist(err) {
		t.Fatalf("stale pid file: %v", err)
	}
	lock, err := Acquire(lockPath)
	if err != nil {
		t.Fatalf("acquire after takeover: %v", err)
	}
	_ = lock.Close()
}

func TestTakeoverReplacesAncestorLockHolder(t *testing.T) {
	if os.Getenv("I2PD_DESKTOP_TAKEOVER_CHILD") == "1" {
		dir := os.Getenv("I2PD_DESKTOP_TAKEOVER_DIR")
		_, err := Takeover(TakeoverOptions{
			DataDir: dir,
			SelfPID: os.Getpid(),
			Wait:    3 * time.Second,
			Scope:   ScopeDataDir,
		})
		result := filepath.Join(dir, "child.result")
		if err != nil {
			_ = os.WriteFile(result, []byte("takeover: "+err.Error()), 0o644)
			os.Exit(1)
		}
		lock, err := AcquireWait(filepath.Join(dir, "app.lock"), 3*time.Second)
		if err != nil {
			_ = os.WriteFile(result, []byte("acquire: "+err.Error()), 0o644)
			os.Exit(1)
		}
		_ = lock.Close()
		_ = os.WriteFile(result, []byte("ok"), 0o644)
		os.Exit(0)
	}

	dir := t.TempDir()
	bin := buildAncestorHolder(t, filepath.Join(dir, "src"))
	ready := filepath.Join(dir, "ready")
	holder := exec.Command(bin, dir, ready, os.Args[0])
	holder.Env = append(os.Environ(),
		"I2PD_DESKTOP_TAKEOVER_CHILD=1",
		"I2PD_DESKTOP_TAKEOVER_DIR="+dir,
	)
	if err := holder.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if holder.Process != nil {
			_ = holder.Process.Kill()
			_, _ = holder.Process.Wait()
		}
	})
	deadline := time.Now().Add(8 * time.Second)
	for time.Now().Before(deadline) {
		if b, err := os.ReadFile(filepath.Join(dir, "child.result")); err == nil {
			if string(b) != "ok" {
				t.Fatalf("child result: %s", b)
			}
			if processAlive(holder.Process.Pid) {
				t.Fatal("ancestor lock holder is still running")
			}
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal("child did not replace the ancestor lock holder")
}

func buildAncestorHolder(t *testing.T, dir string) string {
	t.Helper()
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	src := []byte(`package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"time"
)

func main() {
	dir := os.Args[1]
	ready := os.Args[2]
	childBin := os.Args[3]
	lockPath := filepath.Join(dir, "app.lock")
	f, err := os.OpenFile(lockPath, os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		panic(err)
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX); err != nil {
		panic(err)
	}
	if err := f.Truncate(0); err != nil {
		panic(err)
	}
	if _, err := f.Seek(0, 0); err != nil {
		panic(err)
	}
	if _, err := fmt.Fprintf(f, "%d\n", os.Getpid()); err != nil {
		panic(err)
	}
	if err := f.Sync(); err != nil {
		panic(err)
	}
	if err := os.WriteFile(ready, []byte("ok"), 0o644); err != nil {
		panic(err)
	}
	cmd := exec.Command(childBin, "-test.run", "TestTakeoverReplacesAncestorLockHolder")
	cmd.Env = os.Environ()
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Start(); err != nil {
		panic(err)
	}
	time.Sleep(30 * time.Second)
}
`)
	if err := os.WriteFile(filepath.Join(dir, "main.go"), src, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "go.mod"), []byte("module holder\n\ngo 1.22\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	bin := filepath.Join(dir, "i2pd-desktop-backend")
	cmd := exec.Command("go", "build", "-o", bin, ".")
	cmd.Dir = dir
	out, err := cmd.CombinedOutput()
	if err != nil {
		t.Fatalf("build ancestor holder: %v\n%s", err, out)
	}
	return bin
}

func buildHolder(t *testing.T, dir string) string {
	t.Helper()
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	src := []byte(`package main

import (
	"fmt"
	"os"
	"syscall"
	"time"
)

func main() {
	f, err := os.OpenFile(os.Args[1], os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		panic(err)
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX); err != nil {
		panic(err)
	}
	if err := f.Truncate(0); err != nil {
		panic(err)
	}
	if _, err := f.Seek(0, 0); err != nil {
		panic(err)
	}
	if _, err := fmt.Fprintf(f, "%d\n", os.Getpid()); err != nil {
		panic(err)
	}
	if err := f.Sync(); err != nil {
		panic(err)
	}
	if err := os.WriteFile(os.Args[2], []byte("ok"), 0o644); err != nil {
		panic(err)
	}
	time.Sleep(30 * time.Second)
}
`)
	if err := os.WriteFile(filepath.Join(dir, "main.go"), src, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "go.mod"), []byte("module holder\n\ngo 1.22\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	bin := filepath.Join(dir, "i2pd-desktop-backend")
	cmd := exec.Command("go", "build", "-o", bin, ".")
	cmd.Dir = dir
	out, err := cmd.CombinedOutput()
	if err != nil {
		t.Fatalf("build holder: %v\n%s", err, out)
	}
	return bin
}

func copyFile(t *testing.T, src, dst string) {
	t.Helper()
	in, err := os.ReadFile(src)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(dst, in, 0o755); err != nil {
		t.Fatal(err)
	}
}
