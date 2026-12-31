package torrents

import (
	"os"
	"path/filepath"
	"testing"
)

func TestInstallTrustsHaveBitsWhenFileSizesMatch(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "payload.bin")
	payload := make([]byte, blockSize*3)
	for i := range payload {
		payload[i] = byte(i)
	}
	if err := os.WriteFile(src, payload, 0o644); err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "payload.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	meta, _, _, err := m.cachedMeta(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	save := rec.SavePath
	if st, err := os.Stat(save); err == nil && st.IsDir() {
		save = filepath.Join(save, meta.Name)
	}
	store, err := openStorage(meta, rec.SavePath, false, true, filepath.Join(root, "dl"))
	if err != nil {
		store, err = openStorage(meta, save, false, true, root)
	}
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	if !store.filesMatch(meta) {
		t.Fatal("created seed files should match torrent sizes")
	}
}
