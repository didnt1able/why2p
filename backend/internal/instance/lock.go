package instance

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"syscall"
	"time"
)

// ErrAlreadyRunning is returned when another I2P Desktop backend holds the lock.
var ErrAlreadyRunning = errors.New("I2P Desktop is already running")

// Lock is an exclusive flock on the desktop app lock file.
type Lock struct {
	path string
	file *os.File
}

// AcquireWait retries Acquire until the lock is free or timeout expires.
func AcquireWait(path string, timeout time.Duration) (*Lock, error) {
	if timeout <= 0 {
		return Acquire(path)
	}
	deadline := time.Now().Add(timeout)
	for {
		lock, err := Acquire(path)
		if err == nil {
			return lock, nil
		}
		if !errors.Is(err, ErrAlreadyRunning) || time.Now().After(deadline) {
			return nil, err
		}
		time.Sleep(50 * time.Millisecond)
	}
}

// LockFree reports whether path can be locked exclusively right now.
func LockFree(path string) bool {
	lock, err := Acquire(path)
	if err != nil {
		return false
	}
	_ = lock.Close()
	return true
}

// Acquire takes a non-blocking exclusive lock on path.
// The lock is released when the process exits or Close is called.
func Acquire(path string) (*Lock, error) {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return nil, err
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		_ = f.Close()
		if errors.Is(err, syscall.EWOULDBLOCK) || errors.Is(err, syscall.EAGAIN) {
			return nil, ErrAlreadyRunning
		}
		return nil, fmt.Errorf("lock %s: %w", path, err)
	}
	if err := f.Truncate(0); err == nil {
		_, _ = f.Seek(0, 0)
		_, _ = fmt.Fprintf(f, "%d\n", os.Getpid())
		_ = f.Sync()
	}
	return &Lock{path: path, file: f}, nil
}

// Path returns the lock file path.
func (l *Lock) Path() string {
	if l == nil {
		return ""
	}
	return l.path
}

// Close releases the exclusive lock.
func (l *Lock) Close() error {
	if l == nil || l.file == nil {
		return nil
	}
	_ = syscall.Flock(int(l.file.Fd()), syscall.LOCK_UN)
	err := l.file.Close()
	l.file = nil
	return err
}
