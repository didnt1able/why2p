package logs

import (
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"
)

const (
	DefaultLogMaxBytes = 20 << 20
	DefaultLogKeep     = 3
	rotateCheckEvery   = 5 * time.Second
	defaultReopenWait  = 1200 * time.Millisecond
)

// BackupPath returns the rotated sibling for i2pd.log, e.g. i2pd.log.1.
func BackupPath(path string, n int) string {
	return fmt.Sprintf("%s.%d", path, n)
}

// RotateFiles renames path to path.1 and shifts older backups up to keep.
// A new empty file is created at path so a subsequent reopen writes there.
func RotateFiles(path string, keep int) error {
	if keep < 1 {
		keep = 1
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	_ = os.Remove(BackupPath(path, keep))
	for i := keep - 1; i >= 1; i-- {
		_ = os.Rename(BackupPath(path, i), BackupPath(path, i+1))
	}
	if err := os.Rename(path, BackupPath(path, 1)); err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	return f.Close()
}

// TrimToTail rewrites path so it contains only the last maxBytes, aligned to a newline.
func TrimToTail(path string, maxBytes int64) error {
	if maxBytes <= 0 {
		return nil
	}
	f, err := os.Open(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	st, err := f.Stat()
	if err != nil {
		_ = f.Close()
		return err
	}
	if st.Size() <= maxBytes {
		return f.Close()
	}
	raw, _, err := readTailWindow(f, st.Size(), maxBytes)
	_ = f.Close()
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// RotateIfNeeded rotates path when it is at least maxBytes.
func RotateIfNeeded(path string, maxBytes int64, keep int, reopen func() error, reopenWait time.Duration) (bool, error) {
	st, err := os.Stat(path)
	if err != nil {
		if os.IsNotExist(err) {
			return false, nil
		}
		return false, err
	}
	if maxBytes <= 0 {
		maxBytes = DefaultLogMaxBytes
	}
	if st.Size() < maxBytes {
		return false, nil
	}
	if err := RotateFiles(path, keep); err != nil {
		return false, err
	}
	if reopen != nil {
		_ = reopen()
		if reopenWait > 0 {
			time.Sleep(reopenWait)
		}
	}
	_ = dropExtraBackups(path, keep)
	return true, nil
}

func trimOversizedBackups(path string, keep int, maxBytes int64) {
	if keep < 1 {
		keep = 1
	}
	for i := 1; i <= keep; i++ {
		_ = TrimToTail(BackupPath(path, i), maxBytes)
	}
}

func dropExtraBackups(path string, keep int) error {
	if keep < 1 {
		keep = 1
	}
	for i := keep + 1; i <= keep+8; i++ {
		_ = os.Remove(BackupPath(path, i))
	}
	return nil
}

// Rotator periodically size-rotates i2pd.log and asks i2pd to reopen it.
type Rotator struct {
	Path       string
	MaxBytes   int64
	Keep       int
	Reopen     func() error
	ReopenWait time.Duration
	Interval   time.Duration

	mu   sync.Mutex
	stop chan struct{}
	done chan struct{}
}

func NewRotator(path string, reopen func() error) *Rotator {
	return &Rotator{
		Path:       path,
		MaxBytes:   DefaultLogMaxBytes,
		Keep:       DefaultLogKeep,
		Reopen:     reopen,
		ReopenWait: defaultReopenWait,
		Interval:   rotateCheckEvery,
	}
}

func (r *Rotator) Check() error {
	if r == nil || r.Path == "" {
		return nil
	}
	maxBytes := r.MaxBytes
	if maxBytes <= 0 {
		maxBytes = DefaultLogMaxBytes
	}
	keep := r.Keep
	if keep <= 0 {
		keep = DefaultLogKeep
	}
	// Trim backups from a previous rotation first. i2pd may still hold the
	// just-rotated file until SIGUSR1 is processed, so the active rotation
	// itself does not rewrite .1.
	trimOversizedBackups(r.Path, keep, maxBytes)
	_, err := RotateIfNeeded(r.Path, maxBytes, keep, r.Reopen, r.ReopenWait)
	return err
}

func (r *Rotator) Start() {
	if r == nil {
		return
	}
	r.mu.Lock()
	if r.stop != nil {
		r.mu.Unlock()
		return
	}
	r.stop = make(chan struct{})
	r.done = make(chan struct{})
	stop := r.stop
	done := r.done
	interval := r.Interval
	if interval <= 0 {
		interval = rotateCheckEvery
	}
	r.mu.Unlock()

	go func() {
		defer close(done)
		_ = r.Check()
		ticker := time.NewTicker(interval)
		defer ticker.Stop()
		for {
			select {
			case <-stop:
				return
			case <-ticker.C:
				_ = r.Check()
			}
		}
	}()
}

func (r *Rotator) Stop() {
	if r == nil {
		return
	}
	r.mu.Lock()
	stop := r.stop
	done := r.done
	r.stop = nil
	r.mu.Unlock()
	if stop == nil {
		return
	}
	close(stop)
	if done != nil {
		<-done
	}
}
