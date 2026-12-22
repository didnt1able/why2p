package extclients

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestApplyI2POnlyBacksUpExactKeys(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "qBittorrent.conf")
	original := "[BitTorrent]\nSession\\DHTEnabled=true\nSession\\I2P\\Port=1\nSession\\LSDEnabled=true\n\n[Preferences]\nGeneral\\Locale=en\n"
	if err := os.WriteFile(path, []byte(original), 0o600); err != nil {
		t.Fatal(err)
	}
	backup, err := ApplyI2POnly(path, "127.0.0.1", 7656)
	if err != nil {
		t.Fatal(err)
	}
	if backup != path+".bak" {
		t.Fatalf("backup = %s", backup)
	}
	saved, err := os.ReadFile(backup)
	if err != nil || string(saved) != original {
		t.Fatalf("backup contents = %q err=%v", saved, err)
	}
	got, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	text := string(got)
	for _, kv := range I2POnlyKeys("127.0.0.1", 7656) {
		if !strings.Contains(text, kv[0]+"="+kv[1]) {
			t.Fatalf("missing %s=%s in\n%s", kv[0], kv[1], text)
		}
	}
	if !strings.Contains(text, "General\\Locale=en") {
		t.Fatalf("preferences were dropped\n%s", text)
	}
	if strings.Contains(text, "Session\\DHTEnabled=true") || strings.Contains(text, "Session\\I2P\\Port=1") {
		t.Fatalf("old values kept\n%s", text)
	}
}

func TestApplyCreatesMissingFile(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "qBittorrent", "qBittorrent.conf")
	if _, err := ApplyI2POnly(path, "127.0.0.1", 7656); err != nil {
		t.Fatal(err)
	}
	got, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(got), "[BitTorrent]") || !strings.Contains(string(got), "Session\\I2P\\MixedMode=false") {
		t.Fatalf("created file =\n%s", got)
	}
}
