package backup

import (
	"os"
	"path/filepath"
	"testing"
)

func TestRoundTripAndWrongPassphrase(t *testing.T) {
	root := t.TempDir()
	src := Sources{
		ConfigDir: filepath.Join(root, "config"),
		I2PDDir:   filepath.Join(root, "i2pd"),
		SitesDir:  filepath.Join(root, "eepsites"),
	}
	for _, d := range []string{src.ConfigDir, src.I2PDDir, src.SitesDir, filepath.Join(src.I2PDDir, "addressbook")} {
		if err := os.MkdirAll(d, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.WriteFile(filepath.Join(src.ConfigDir, "i2pd.conf"), []byte("ipv4 = true\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(src.I2PDDir, "site.dat"), []byte("KEYDATA"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(src.SitesDir, "index.html"), []byte("<h1>hi</h1>"), 0o600); err != nil {
		t.Fatal(err)
	}
	blob, err := Export(src, "correct horse")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := decrypt(blob, "wrong"); err == nil {
		t.Fatal("expected wrong passphrase to fail")
	}
	dstRoot := t.TempDir()
	dst := Sources{
		ConfigDir: filepath.Join(dstRoot, "config"),
		I2PDDir:   filepath.Join(dstRoot, "i2pd"),
		SitesDir:  filepath.Join(dstRoot, "eepsites"),
	}
	if err := Restore(blob, "correct horse", dst); err != nil {
		t.Fatal(err)
	}
	got, _ := os.ReadFile(filepath.Join(dst.I2PDDir, "site.dat"))
	if string(got) != "KEYDATA" {
		t.Fatalf("restored key = %q", got)
	}
	got, _ = os.ReadFile(filepath.Join(dst.SitesDir, "index.html"))
	if string(got) != "<h1>hi</h1>" {
		t.Fatalf("restored site = %q", got)
	}
}
