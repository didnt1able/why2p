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

func TestSettingsPersistPreferredBrowser(t *testing.T) {
	path := filepath.Join(t.TempDir(), "app.json")
	st := DefaultSettings()
	st.BrowserID = "  custom-lab-browser  "
	if err := SaveSettings(path, st); err != nil {
		t.Fatal(err)
	}
	loaded := LoadSettings(path)
	if loaded.BrowserID != "custom-lab-browser" {
		t.Fatalf("browserId = %q", loaded.BrowserID)
	}

	st.BrowserID = "org-mozilla-firefox"
	if err := SaveSettings(path, st); err != nil {
		t.Fatal(err)
	}
	loaded = LoadSettings(path)
	if loaded.BrowserID != "org-mozilla-firefox" {
		t.Fatalf("xdg browserId = %q", loaded.BrowserID)
	}
	if loaded.Accent != "teal" {
		t.Fatalf("other settings lost: %+v", loaded)
	}
}
