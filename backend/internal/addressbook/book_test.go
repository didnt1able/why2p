package addressbook

import (
	"os"
	"path/filepath"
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
	if err := RemoveLocal(ab, "forum.i2p"); err != nil {
		t.Fatal(err)
	}
	list, _ = Load(hosts, ab)
	if len(list) != 1 || list[0].Host != "reg.i2p" {
		t.Fatalf("after remove = %+v", list)
	}
}
