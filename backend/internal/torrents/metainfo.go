package torrents

import (
	"crypto/sha1"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

const defaultPiece = 16 * 1024

// TrackerPresets are public I2P BitTorrent announce URLs.
var TrackerPresets = []string{
	"http://tracker2.postman.i2p/announce.php",
	"http://w7tpbzncbcocrqtwwm3nezhnnsw4ozadvi2hmvzdhrqzfxfum7wa.b32.i2p/a",
}

type FileEntry struct {
	Path   string
	Length int64
}

type Meta struct {
	Announce     string
	AnnounceList []string
	InfoHash     [20]byte
	Name         string
	PieceLength  int64
	Pieces       [][20]byte
	Private      bool
	Files        []FileEntry
	Total        int64
	Raw          []byte
}

func (m *Meta) Trackers() []string {
	seen := map[string]bool{}
	var out []string
	add := func(s string) {
		s = strings.TrimSpace(s)
		if s == "" || seen[s] {
			return
		}
		seen[s] = true
		out = append(out, s)
	}
	add(m.Announce)
	for _, t := range m.AnnounceList {
		add(t)
	}
	return out
}

// Build writes a private I2P torrent for a file or directory.
func Build(root string, trackers []string, pieceLen int64) ([]byte, [20]byte, error) {
	var zero [20]byte
	if len(trackers) == 0 {
		return nil, zero, fmt.Errorf("at least one I2P tracker is required")
	}
	for _, tr := range trackers {
		if err := ValidateTracker(tr); err != nil {
			return nil, zero, fmt.Errorf("%s: %w", tr, err)
		}
	}
	if pieceLen <= 0 {
		pieceLen = defaultPiece
	}
	info, err := infoDict(root, pieceLen)
	if err != nil {
		return nil, zero, err
	}
	info["private"] = int64(1)
	infoBytes, err := Marshal(info)
	if err != nil {
		return nil, zero, err
	}
	sum := sha1.Sum(infoBytes)
	var list []any
	for _, tr := range trackers {
		list = append(list, []any{tr})
	}
	meta := map[string]any{
		"announce":      trackers[0],
		"announce-list": list,
		"info":          info,
	}
	raw, err := Marshal(meta)
	if err != nil {
		return nil, zero, err
	}
	return raw, sum, nil
}

// ParseInfo builds metadata from a raw info dictionary, as fetched for a magnet.
func ParseInfo(infoBytes []byte, trackers []string) (*Meta, error) {
	v, err := Unmarshal(infoBytes)
	if err != nil {
		return nil, err
	}
	info, ok := v.(map[string]any)
	if !ok {
		return nil, fmt.Errorf("torrent metadata is not a dictionary")
	}
	root := map[string]any{"info": info}
	if len(trackers) > 0 {
		root["announce"] = trackers[0]
		var list []any
		for _, tr := range trackers {
			list = append(list, []any{tr})
		}
		root["announce-list"] = list
	}
	raw, err := Marshal(root)
	if err != nil {
		return nil, err
	}
	meta, err := Parse(raw)
	if err != nil {
		return nil, err
	}
	// Keep the original info bytes so the infohash stays stable.
	meta.InfoHash = sha1.Sum(infoBytes)
	meta.Raw = raw
	return meta, nil
}

// InfoBytes returns the raw bencoded info dictionary from a torrent file.
func InfoBytes(blob []byte) ([]byte, error) {
	// Walk the top-level dictionary and return the value of "info".
	if len(blob) == 0 || blob[0] != 'd' {
		return nil, fmt.Errorf("torrent is not a dictionary")
	}
	i := 1
	for i < len(blob) && blob[i] != 'e' {
		key, next, err := readValue(blob, i)
		if err != nil {
			return nil, err
		}
		ks, ok := key.(string)
		if !ok {
			return nil, fmt.Errorf("dict key is not a string")
		}
		_, end, err := readValue(blob, next)
		if err != nil {
			return nil, err
		}
		if ks == "info" {
			return append([]byte(nil), blob[next:end]...), nil
		}
		i = end
	}
	return nil, fmt.Errorf("torrent is missing info")
}

func Parse(blob []byte) (*Meta, error) {
	v, err := Unmarshal(blob)
	if err != nil {
		return nil, err
	}
	root, ok := v.(map[string]any)
	if !ok {
		return nil, fmt.Errorf("torrent is not a dictionary")
	}
	info, ok := root["info"].(map[string]any)
	if !ok {
		return nil, fmt.Errorf("torrent is missing info")
	}
	infoBytes, err := Marshal(info)
	if err != nil {
		return nil, err
	}
	meta := &Meta{
		Announce:    asString(root["announce"]),
		InfoHash:    sha1.Sum(infoBytes),
		Name:        asString(info["name"]),
		PieceLength: asInt(info["piece length"]),
		Private:     asInt(info["private"]) == 1,
		Raw:         append([]byte(nil), blob...),
	}
	if list, ok := root["announce-list"].([]any); ok {
		for _, tier := range list {
			switch t := tier.(type) {
			case []any:
				for _, u := range t {
					meta.AnnounceList = append(meta.AnnounceList, asString(u))
				}
			case string:
				meta.AnnounceList = append(meta.AnnounceList, t)
			}
		}
	}
	pieces := []byte(asString(info["pieces"]))
	if len(pieces)%20 != 0 || len(pieces) == 0 {
		return nil, fmt.Errorf("invalid piece hashes")
	}
	for i := 0; i < len(pieces); i += 20 {
		var sum [20]byte
		copy(sum[:], pieces[i:i+20])
		meta.Pieces = append(meta.Pieces, sum)
	}
	if err := validPathSegment(meta.Name); err != nil {
		return nil, fmt.Errorf("torrent name: %w", err)
	}
	if length := asInt(info["length"]); length > 0 {
		meta.Files = []FileEntry{{Path: meta.Name, Length: length}}
		meta.Total = length
	} else if files, ok := info["files"].([]any); ok {
		for _, item := range files {
			fm, ok := item.(map[string]any)
			if !ok {
				continue
			}
			var parts []string
			if path, ok := fm["path"].([]any); ok {
				for _, p := range path {
					seg := asString(p)
					if err := validPathSegment(seg); err != nil {
						return nil, fmt.Errorf("torrent path: %w", err)
					}
					parts = append(parts, seg)
				}
			}
			if len(parts) == 0 {
				return nil, fmt.Errorf("torrent path: empty")
			}
			fe := FileEntry{Path: filepath.Join(parts...), Length: asInt(fm["length"])}
			meta.Files = append(meta.Files, fe)
			meta.Total += fe.Length
		}
	}
	if meta.Total <= 0 || meta.Name == "" {
		return nil, fmt.Errorf("torrent has no files")
	}
	return meta, nil
}

func infoDict(root string, pieceLen int64) (map[string]any, error) {
	st, err := os.Stat(root)
	if err != nil {
		return nil, err
	}
	var files []FileEntry
	if !st.IsDir() {
		files = []FileEntry{{Path: filepath.Base(root), Length: st.Size()}}
	} else {
		err = filepath.WalkDir(root, func(path string, d os.DirEntry, err error) error {
			if err != nil || d.IsDir() {
				return err
			}
			if d.Type()&os.ModeSymlink != 0 {
				return nil
			}
			rel, err := filepath.Rel(root, path)
			if err != nil {
				return err
			}
			info, err := d.Info()
			if err != nil {
				return err
			}
			files = append(files, FileEntry{Path: rel, Length: info.Size()})
			return nil
		})
		if err != nil {
			return nil, err
		}
		sort.Slice(files, func(i, j int) bool { return files[i].Path < files[j].Path })
	}
	if len(files) == 0 {
		return nil, fmt.Errorf("nothing to share")
	}
	pieces, err := hashFiles(root, st.IsDir(), files, pieceLen)
	if err != nil {
		return nil, err
	}
	info := map[string]any{
		"name":         filepath.Base(root),
		"piece length": pieceLen,
		"pieces":       string(pieces),
	}
	if !st.IsDir() && len(files) == 1 {
		info["length"] = files[0].Length
		info["name"] = files[0].Path
		return info, nil
	}
	var list []any
	for _, f := range files {
		var path []any
		for _, part := range strings.Split(f.Path, string(filepath.Separator)) {
			if part != "" {
				path = append(path, part)
			}
		}
		list = append(list, map[string]any{"length": f.Length, "path": path})
	}
	info["files"] = list
	return info, nil
}

func hashFiles(root string, dir bool, files []FileEntry, pieceLen int64) ([]byte, error) {
	buf := make([]byte, pieceLen)
	filled := 0
	var pieces []byte
	flush := func(n int) {
		sum := sha1.Sum(buf[:n])
		pieces = append(pieces, sum[:]...)
		filled = 0
	}
	for _, f := range files {
		path := f.Path
		if dir {
			path = filepath.Join(root, f.Path)
		} else {
			path = root
		}
		fh, err := os.Open(path)
		if err != nil {
			return nil, err
		}
		for {
			n, err := fh.Read(buf[filled:])
			filled += n
			if filled == len(buf) {
				flush(len(buf))
			}
			if err == io.EOF {
				break
			}
			if err != nil {
				fh.Close()
				return nil, err
			}
		}
		fh.Close()
	}
	if filled > 0 {
		flush(filled)
	}
	if len(pieces) == 0 {
		return nil, fmt.Errorf("empty torrent")
	}
	return pieces, nil
}

func asString(v any) string {
	switch t := v.(type) {
	case string:
		return t
	case []byte:
		return string(t)
	default:
		return ""
	}
}

func asInt(v any) int64 {
	switch t := v.(type) {
	case int64:
		return t
	case int:
		return int64(t)
	default:
		return 0
	}
}
