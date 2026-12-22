package process

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestQuitTimeoutIsBounded(t *testing.T) {
	if QuitTimeout < time.Second || QuitTimeout > 3*time.Second {
		t.Fatalf("quit timeout = %s", QuitTimeout)
	}
}

func TestStopKillsProcessThatIgnoresTerm(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "i2pd")
	script := "#!/bin/bash\ntrap '' TERM INT\nwhile true; do sleep 0.2; done\n"
	if err := os.WriteFile(path, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	m := New(path, dir, filepath.Join(dir, "i2pd.conf"), filepath.Join(dir, "tunnels.conf"), dir, filepath.Join(dir, "i2pd.log"), filepath.Join(dir, "i2pd.pid"))
	if err := m.Start(); err != nil {
		t.Fatal(err)
	}
	start := time.Now()
	if err := m.Stop(300 * time.Millisecond); err != nil {
		t.Fatal(err)
	}
	elapsed := time.Since(start)
	if elapsed > 1200*time.Millisecond {
		t.Fatalf("stop took %s", elapsed)
	}
	if m.Running() {
		t.Fatal("process still running")
	}
}
