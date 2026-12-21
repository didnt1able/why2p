package eepsite

import (
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestStudioTemplatesFilesStatsAndDomain(t *testing.T) {
	root := t.TempDir()
	keys := filepath.Join(root, "keys")
	sites := filepath.Join(root, "sites")
	tun := filepath.Join(root, "tunnels.conf")
	cfg := filepath.Join(root, "eepsites.json")
	if err := os.WriteFile(tun, []byte(""), 0o600); err != nil {
		t.Fatal(err)
	}
	m := New(cfg, sites, keys, tun, nil)
	site, err := m.Create(CreateRequest{Name: "Wiki", Mode: "static", GenerateKey: true, Start: true, Template: "docs"})
	if err != nil {
		t.Fatal(err)
	}
	defer m.StopAll()
	tree, err := m.Tree(site.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(tree.Kids) < 2 {
		t.Fatalf("tree = %+v", tree)
	}
	if err := m.Mkdir(site.ID, "assets"); err != nil {
		t.Fatal(err)
	}
	src := filepath.Join(root, "logo.css")
	if err := os.WriteFile(src, []byte("body{}"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := m.ImportAsset(site.ID, src, "assets/logo.css"); err != nil {
		t.Fatal(err)
	}
	if err := m.Rename(site.ID, "guide.html", "help.html"); err != nil {
		t.Fatal(err)
	}
	resp, err := http.Get(site.LocalURL)
	if err != nil {
		t.Fatal(err)
	}
	_, _ = io.Copy(io.Discard, resp.Body)
	_ = resp.Body.Close()
	st := m.Stats(site.ID)
	if st.Hits < 1 || len(st.Recent) < 1 {
		t.Fatalf("stats = %+v", st)
	}
	helper := DomainHelper("wiki", site.Destination)
	if !strings.HasPrefix(helper["payload"], "wiki.i2p=") {
		t.Fatalf("payload = %s", helper["payload"])
	}
	if err := m.RemovePath(site.ID, "help.html"); err != nil {
		t.Fatal(err)
	}
}
