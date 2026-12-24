package xdg

import (
	"path/filepath"
	"testing"
)

func TestResolveUsesXDG(t *testing.T) {
	root := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(root, "cfg"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(root, "data"))
	t.Setenv("WHY2P_DATA_DIR", "")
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

func TestResolveUsesWhy2pDataDir(t *testing.T) {
	root := t.TempDir()
	t.Setenv("WHY2P_DATA_DIR", root)
	t.Setenv("WHY2P_DOWNLOADS_DIR", filepath.Join(root, "downloads"))
	d, err := Resolve()
	if err != nil {
		t.Fatal(err)
	}
	if d.Data != root {
		t.Fatalf("data = %s", d.Data)
	}
	if d.Config != filepath.Join(root, "config") {
		t.Fatalf("config = %s", d.Config)
	}
	if d.Downloads != filepath.Join(root, "downloads") {
		t.Fatalf("downloads = %s", d.Downloads)
	}
	if err := d.Ensure(); err != nil {
		t.Fatal(err)
	}
}
