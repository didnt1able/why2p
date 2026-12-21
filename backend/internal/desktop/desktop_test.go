package desktop

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestAutostartDesktopUsesAppImage(t *testing.T) {
	root := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(root, "config"))
	t.Setenv("APPIMAGE", "/opt/I2PD-Desktop-x86_64.AppImage")
	if err := SetAutostart(true, LaunchCommand()); err != nil {
		t.Fatal(err)
	}
	raw, err := os.ReadFile(AutostartPath())
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(raw), "Exec=/opt/I2PD-Desktop-x86_64.AppImage") {
		t.Fatalf("desktop file = %s", raw)
	}
	if !AutostartEnabled() {
		t.Fatal("expected autostart enabled")
	}
	if err := SetAutostart(false, ""); err != nil {
		t.Fatal(err)
	}
	if AutostartEnabled() {
		t.Fatal("expected autostart removed")
	}
}

func TestTrayStartDoesNotPanicWithoutHost(t *testing.T) {
	tr := NewTray()
	tr.Start()
	tr.Close()
}
