package tunnels

import (
	"path/filepath"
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

func TestValidate(t *testing.T) {
	if err := Validate(Tunnel{Name: "x", Type: "client", Port: "1"}); err == nil {
		t.Fatal("expected destination error")
	}
	if err := ValidateRaw("[a]\ntype = client\nport = 1\ndestination = x.i2p\n"); err != nil {
		t.Fatal(err)
	}
}
