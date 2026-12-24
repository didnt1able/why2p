package instance

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestSingleInstanceLock(t *testing.T) {
	path := filepath.Join(t.TempDir(), "app.lock")
	first, err := Acquire(path)
	if err != nil {
		t.Fatal(err)
	}
	defer first.Close()

	second, err := Acquire(path)
	if !errors.Is(err, ErrAlreadyRunning) {
		if second != nil {
			_ = second.Close()
		}
		t.Fatalf("second acquire = %v, want %v", err, ErrAlreadyRunning)
	}

	if err := first.Close(); err != nil {
		t.Fatal(err)
	}
	third, err := Acquire(path)
	if err != nil {
		t.Fatalf("lock after release: %v", err)
	}
	if err := third.Close(); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(path); err != nil {
		t.Fatal(err)
	}
}

func TestAcquireWaitRetriesUntilReleased(t *testing.T) {
	path := filepath.Join(t.TempDir(), "app.lock")
	first, err := Acquire(path)
	if err != nil {
		t.Fatal(err)
	}
	done := make(chan struct{})
	go func() {
		time.Sleep(150 * time.Millisecond)
		_ = first.Close()
		close(done)
	}()
	second, err := AcquireWait(path, time.Second)
	if err != nil {
		t.Fatalf("wait acquire: %v", err)
	}
	_ = second.Close()
	<-done
}

func TestLockFreeDetectsHolder(t *testing.T) {
	path := filepath.Join(t.TempDir(), "app.lock")
	if !LockFree(path) {
		t.Fatal("empty lock should be free")
	}
	held, err := Acquire(path)
	if err != nil {
		t.Fatal(err)
	}
	if LockFree(path) {
		t.Fatal("held lock reported free")
	}
	_ = held.Close()
	if !LockFree(path) {
		t.Fatal("released lock should be free")
	}
}
