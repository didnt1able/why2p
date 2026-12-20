package addressbook

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestLocalAddRemoveAndSearchLoad(t *testing.T) {
	dir := t.TempDir()
	hosts := filepath.Join(dir, "hosts.txt")
	if err := os.WriteFile(hosts, []byte("reg.i2p=AAAA\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	ab := filepath.Join(dir, "addressbook")
	if err := AddLocal(ab, "forum", "BBBB"); err != nil {
		t.Fatal(err)
	}
	list, err := Load(hosts, ab)
	if err != nil {
		t.Fatal(err)
	}
	if len(list) != 2 {
		t.Fatalf("entries = %+v", list)
	}
	if err := Remove(hosts, ab, "forum.i2p"); err != nil {
		t.Fatal(err)
	}
	list, _ = Load(hosts, ab)
	if len(list) != 1 || list[0].Host != "reg.i2p" {
		t.Fatalf("after remove = %+v", list)
	}
}

func TestRemoveFromSubscriptionAndHostsFiles(t *testing.T) {
	dir := t.TempDir()
	hosts := filepath.Join(dir, "hosts.txt")
	ab := filepath.Join(dir, "addressbook")
	if err := os.MkdirAll(ab, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(hosts, []byte("# keep\nreg.i2p=AAAA\nstats.i2p=BBBB\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(ab, "addresses.csv"), []byte("reg.i2p,AAAA\nstats.i2p,BBBB\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(ab, "privatehosts.txt"), []byte("stats.i2p=BBBB\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	if err := Remove(hosts, ab, "stats.i2p"); err != nil {
		t.Fatal(err)
	}

	list, err := Load(hosts, ab)
	if err != nil {
		t.Fatal(err)
	}
	if len(list) != 1 || list[0].Host != "reg.i2p" {
		t.Fatalf("after remove = %+v", list)
	}
	for _, path := range []string{hosts, filepath.Join(ab, "addresses.csv"), filepath.Join(ab, "privatehosts.txt")} {
		raw, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(raw), "stats.i2p") {
			t.Fatalf("%s still contains deleted host: %s", path, raw)
		}
	}
	hostsRaw, _ := os.ReadFile(hosts)
	if !strings.Contains(string(hostsRaw), "# keep") {
		t.Fatalf("comment was dropped: %s", hostsRaw)
	}
}

func TestDeletedHostStaysGoneAfterSubscriptionRewrite(t *testing.T) {
	dir := t.TempDir()
	hosts := filepath.Join(dir, "hosts.txt")
	ab := filepath.Join(dir, "addressbook")
	if err := os.MkdirAll(ab, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(ab, "addresses.csv"), []byte("forum.i2p,CCCC\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := Remove(hosts, ab, "forum.i2p"); err != nil {
		t.Fatal(err)
	}
	// Simulate i2pd rewriting the subscription index from memory.
	if err := os.WriteFile(filepath.Join(ab, "addresses.csv"), []byte("forum.i2p,CCCC\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	list, err := Load(hosts, ab)
	if err != nil {
		t.Fatal(err)
	}
	if len(list) != 0 {
		t.Fatalf("deleted host reappeared: %+v", list)
	}

	if err := AddLocal(ab, "forum.i2p", "DDDD"); err != nil {
		t.Fatal(err)
	}
	list, _ = Load(hosts, ab)
	if len(list) != 1 || list[0].Host != "forum.i2p" || list[0].Destination != "DDDD" || list[0].Source != "local" {
		t.Fatalf("re-add failed: %+v", list)
	}
}
