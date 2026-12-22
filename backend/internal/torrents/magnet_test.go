package torrents

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestBuildMagnetURIIncludesHashNameAndTrackers(t *testing.T) {
	uri := BuildMagnetURI(
		"0123456789ABCDEF0123456789ABCDEF01234567",
		"I2P Guide",
		[]string{
			"http://tracker2.postman.i2p/announce.php",
			"http://w7tpbzncbcocrqtwwm3nezhnnsw4ozadvi2hmvzdhrqzfxfum7wa.b32.i2p/a",
		},
	)
	if !strings.HasPrefix(uri, "magnet:?") {
		t.Fatalf("uri = %s", uri)
	}
	if !strings.Contains(uri, "xt=urn%3Abtih%3A0123456789abcdef0123456789abcdef01234567") &&
		!strings.Contains(uri, "xt=urn:btih:0123456789abcdef0123456789abcdef01234567") {
		t.Fatalf("missing infohash in %s", uri)
	}
	if !strings.Contains(uri, "dn=I2P+Guide") && !strings.Contains(uri, "dn=I2P%20Guide") {
		t.Fatalf("missing name in %s", uri)
	}
	if !strings.Contains(uri, "tracker2.postman.i2p") {
		t.Fatalf("missing tracker in %s", uri)
	}
}

func TestMagnetAndExportFromCreatedTorrent(t *testing.T) {
	root := t.TempDir()
	src := filepath.Join(root, "note.txt")
	if err := os.WriteFile(src, []byte("seed me"), 0o644); err != nil {
		t.Fatal(err)
	}
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.Create(src, []string{"http://tracker2.postman.i2p/announce.php"}, filepath.Join(root, "note.torrent"), true)
	if err != nil {
		t.Fatal(err)
	}
	list := m.List()
	if len(list) != 1 || !list[0].MetainfoAvailable || list[0].Magnet == "" {
		t.Fatalf("list = %+v", list)
	}
	uri, err := m.MagnetURI(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(uri, rec.InfoHash) || !strings.Contains(uri, "tracker2.postman.i2p") {
		t.Fatalf("magnet = %s", uri)
	}
	out := filepath.Join(root, "exported", SuggestedTorrentFileName(rec.Name))
	saved, err := m.ExportTorrent(rec.ID, out)
	if err != nil {
		t.Fatal(err)
	}
	got, err := os.ReadFile(saved)
	if err != nil {
		t.Fatal(err)
	}
	want, err := os.ReadFile(filepath.Join(root, "state", rec.ID+".torrent"))
	if err != nil {
		t.Fatal(err)
	}
	if string(got) != string(want) {
		t.Fatal("exported torrent bytes differ from stored metainfo")
	}
}

func TestExportUnavailableUntilMagnetMetadataArrives(t *testing.T) {
	root := t.TempDir()
	m := New(filepath.Join(root, "state"), Options{DownloadDir: filepath.Join(root, "dl")})
	rec, err := m.AddMagnet("magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=Notes&tr=http://tracker2.postman.i2p/announce.php")
	if err != nil {
		t.Fatal(err)
	}
	list := m.List()
	if len(list) != 1 || list[0].MetainfoAvailable {
		t.Fatalf("magnet without metadata = %+v", list)
	}
	uri, err := m.MagnetURI(rec.ID)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(uri, "0123456789abcdef0123456789abcdef01234567") {
		t.Fatalf("magnet = %s", uri)
	}
	if _, err := m.ExportTorrent(rec.ID, filepath.Join(root, "Notes.torrent")); err == nil {
		t.Fatal("expected export to fail before metadata is available")
	} else if !strings.Contains(err.Error(), "not available yet") {
		t.Fatalf("export err = %v", err)
	}
}
