package process

import (
	"syscall"

	"golang.org/x/sys/unix"
)

// RaiseOpenFileLimit lifts this process's soft open-file limit to the hard
// limit. i2pd inherits that limit, and a desktop session soft cap of 1024 is
// too low once more than one eepsite destination is publishing tunnels.
func RaiseOpenFileLimit() {
	var lim syscall.Rlimit
	if err := syscall.Getrlimit(syscall.RLIMIT_NOFILE, &lim); err != nil {
		return
	}
	if lim.Max == 0 || lim.Cur >= lim.Max {
		return
	}
	lim.Cur = lim.Max
	_ = syscall.Setrlimit(syscall.RLIMIT_NOFILE, &lim)
}

// RaiseProcessOpenFileLimit lifts another process's soft open-file limit to
// its hard limit. Used when an already-running i2pd is adopted.
func RaiseProcessOpenFileLimit(pid int) {
	if pid <= 1 {
		return
	}
	var lim unix.Rlimit
	if err := unix.Prlimit(pid, unix.RLIMIT_NOFILE, nil, &lim); err != nil {
		return
	}
	if lim.Max == 0 || lim.Cur >= lim.Max {
		return
	}
	lim.Cur = lim.Max
	_ = unix.Prlimit(pid, unix.RLIMIT_NOFILE, &lim, nil)
}
