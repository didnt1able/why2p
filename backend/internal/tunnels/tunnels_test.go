package tunnels

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCRUD(t *testing.T) {
	path := filepath.Join(t.TempDir(), "tunnels.conf")
	list := []Tunnel{{
		Name:        "irc-out",
		Type:        "client",
		Address:     "127.0.0.1",
		Port:        "6668",
		Destination: "irc.ilita.i2p",
		Keys:        "irc.dat",
	}}
	if err := Save(path, list); err != nil {
		t.Fatal(err)
	}
	got, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 1 || got[0].Destination != "irc.ilita.i2p" {
		t.Fatalf("load = %+v", got)
	}
	got[0].Port = "6669"
	if err := Save(path, got); err != nil {
		t.Fatal(err)
	}
	got, _ = Load(path)
	if got[0].Port != "6669" {
		t.Fatalf("edit failed: %+v", got[0])
	}
	if err := Save(path, nil); err != nil {
		t.Fatal(err)
	}
	got, _ = Load(path)
	if len(got) != 0 {
		t.Fatalf("delete failed: %+v", got)
	}
}

func TestDisabledTunnelStaysOutOfActiveConfig(t *testing.T) {
	path := filepath.Join(t.TempDir(), "tunnels.conf")
	off := Tunnel{Name: "irc", Type: "client", Port: "6668", Destination: "irc.ilita.i2p", Keys: "irc.dat"}
	off.SetEnabled(false)
	on := Tunnel{Name: "website", Type: "http", Host: "127.0.0.1", Port: "8080", Keys: "website.dat"}
	if err := Save(path, []Tunnel{on, off}); err != nil {
		t.Fatal(err)
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	text := string(raw)
	if !strings.Contains(text, "\n[website]\n") {
		t.Fatalf("enabled tunnel missing:\n%s", text)
	}
	if strings.Contains(text, "\n[irc]\n") {
		t.Fatalf("disabled tunnel was written as an active section:\n%s", text)
	}
	if !strings.Contains(text, "i2pd-desktop-disabled:") || !strings.Contains(text, `"name":"irc"`) {
		t.Fatalf("disabled tunnel was not archived:\n%s", text)
	}

	got, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 2 {
		t.Fatalf("load = %+v", got)
	}
	byName := map[string]Tunnel{}
	for _, tnl := range got {
		byName[tnl.Name] = tnl
	}
	if !byName["website"].IsEnabled() || byName["website"].Port != "8080" {
		t.Fatalf("website = %+v", byName["website"])
	}
	if byName["irc"].IsEnabled() || byName["irc"].Destination != "irc.ilita.i2p" || byName["irc"].Keys != "irc.dat" {
		t.Fatalf("irc = %+v", byName["irc"])
	}

	// A later save, the way eepsite sync rewrites tunnels.conf, must keep it.
	if err := Save(path, got); err != nil {
		t.Fatal(err)
	}
	got, err = Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 2 || got[1].IsEnabled() || got[1].Name != "irc" {
		t.Fatalf("resave dropped disabled tunnel: %+v", got)
	}
	raw, _ = os.ReadFile(path)
	if strings.Contains(string(raw), "\n[irc]\n") {
		t.Fatalf("resave activated irc:\n%s", raw)
	}
}

func TestEnabledFalseSectionIsArchivedOnSave(t *testing.T) {
	path := filepath.Join(t.TempDir(), "tunnels.conf")
	text := "[irc]\ntype = client\nport = 6668\ndestination = irc.ilita.i2p\nenabled = false\n"
	if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
	got, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 1 || got[0].IsEnabled() {
		t.Fatalf("load = %+v", got)
	}
	if err := Save(path, got); err != nil {
		t.Fatal(err)
	}
	raw, _ := os.ReadFile(path)
	if strings.Contains(string(raw), "\n[irc]\n") {
		t.Fatalf("enabled=false section stayed active:\n%s", raw)
	}
	again, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(again) != 1 || again[0].IsEnabled() || again[0].Destination != "irc.ilita.i2p" {
		t.Fatalf("archived = %+v", again)
	}
}

func TestValidate(t *testing.T) {
	if err := Validate(Tunnel{Name: "x", Type: "client", Port: "1"}); err == nil {
		t.Fatal("expected destination error")
	}
	if err := ValidateRaw("[a]\ntype = client\nport = 1\ndestination = x.i2p\n"); err != nil {
		t.Fatal(err)
	}
}
