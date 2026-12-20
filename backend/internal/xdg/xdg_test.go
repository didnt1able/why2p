package xdg

import (
	"path/filepath"
	"testing"
)

func TestResolveUsesXDG(t *testing.T) {
	root := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(root, "cfg"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(root, "data"))
	d, err := Resolve()
	if err != nil {
		t.Fatal(err)
	}
	if d.Config != filepath.Join(root, "cfg", "i2pd-desktop") {
		t.Fatalf("config = %s", d.Config)
	}
	if err := d.Ensure(); err != nil {
		t.Fatal(err)
	}
}
