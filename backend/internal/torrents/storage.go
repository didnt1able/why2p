package torrents

import (
	"crypto/sha1"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

type diskFile struct {
	path   string
	offset int64
	length int64
	file   *os.File
}

type storage struct {
	files []diskFile
	total int64
}

func openStorage(meta *Meta, savePath string, create bool, seedOnly bool, confineRoot string) (*storage, error) {
	if meta == nil {
		return nil, fmt.Errorf("torrent metadata is missing")
	}
	if strings.TrimSpace(confineRoot) == "" {
		confineRoot = storageConfineRoot(savePath, "", seedOnly)
	}
	if seedOnly {
		if _, err := confinedPath(confineRoot, savePath); err != nil {
			return nil, err
		}
	} else if _, err := confinedInside(confineRoot, savePath); err != nil {
		return nil, err
	}
	st := &storage{total: meta.Total}
	single := len(meta.Files) == 1 && meta.Files[0].Path == meta.Name
	var offset int64
	for _, entry := range meta.Files {
		path := savePath
		if single {
			if info, err := os.Stat(savePath); err == nil && info.IsDir() {
				path = filepath.Join(savePath, entry.Path)
			}
		} else {
			path = filepath.Join(savePath, entry.Path)
		}
		confined, err := confinedPath(confineRoot, path)
		if err != nil {
			st.Close()
			return nil, err
		}
		path = confined
		if !single {
			if _, err := confinedInside(savePath, path); err != nil {
				st.Close()
				return nil, err
			}
		}
		if seedOnly {
			fh, err := os.OpenFile(path, os.O_RDONLY, 0)
			if err != nil {
				st.Close()
				return nil, err
			}
			info, statErr := fh.Stat()
			if statErr != nil {
				fh.Close()
				st.Close()
				return nil, statErr
			}
			if info.Size() != entry.Length {
				fh.Close()
				st.Close()
				return nil, fmt.Errorf("seed source %s has size %d, want %d", path, info.Size(), entry.Length)
			}
			st.files = append(st.files, diskFile{path: path, offset: offset, length: entry.Length, file: fh})
			offset += entry.Length
			continue
		}
		if create {
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				return nil, err
			}
		}
		flag := os.O_RDWR
		if create {
			flag |= os.O_CREATE
		}
		fh, err := os.OpenFile(path, flag, 0o644)
		if err != nil {
			st.Close()
			return nil, err
		}
		if create {
			info, statErr := fh.Stat()
			if statErr != nil {
				fh.Close()
				st.Close()
				return nil, statErr
			}
			if info.Size() != entry.Length {
				if err := fh.Truncate(entry.Length); err != nil {
					fh.Close()
					st.Close()
					return nil, err
				}
			}
		}
		st.files = append(st.files, diskFile{path: path, offset: offset, length: entry.Length, file: fh})
		offset += entry.Length
	}
	if len(st.files) == 0 {
		return nil, fmt.Errorf("torrent has no files")
	}
	return st, nil
}

func (s *storage) Close() {
	if s == nil {
		return
	}
	for i := range s.files {
		if s.files[i].file != nil {
			_ = s.files[i].file.Close()
			s.files[i].file = nil
		}
	}
}

func (s *storage) WriteAt(off int64, p []byte) error {
	return s.do(off, p, true)
}

func (s *storage) ReadAt(off int64, n int) ([]byte, error) {
	buf := make([]byte, n)
	if err := s.do(off, buf, false); err != nil {
		return nil, err
	}
	return buf, nil
}

func (s *storage) do(off int64, p []byte, write bool) error {
	if off < 0 || off+int64(len(p)) > s.total {
		return fmt.Errorf("torrent data is outside the file")
	}
	for len(p) > 0 {
		f := s.fileAt(off)
		if f == nil {
			return fmt.Errorf("torrent data is outside the file")
		}
		local := off - f.offset
		n := len(p)
		if remain := int(f.length - local); n > remain {
			n = remain
		}
		var err error
		if write {
			_, err = f.file.WriteAt(p[:n], local)
		} else {
			_, err = f.file.ReadAt(p[:n], local)
		}
		if err != nil {
			return err
		}
		off += int64(n)
		p = p[n:]
	}
	return nil
}

func (s *storage) fileAt(off int64) *diskFile {
	for i := range s.files {
		f := &s.files[i]
		if off >= f.offset && off < f.offset+f.length {
			return f
		}
	}
	return nil
}

func pieceLength(meta *Meta, index int) int {
	if index < 0 || index >= len(meta.Pieces) {
		return 0
	}
	start := int64(index) * meta.PieceLength
	left := meta.Total - start
	if left < meta.PieceLength {
		return int(left)
	}
	return int(meta.PieceLength)
}

func hashPiece(meta *Meta, data []byte) [20]byte {
	return sha1.Sum(data)
}

func checkPiece(meta *Meta, index int, data []byte) bool {
	if index < 0 || index >= len(meta.Pieces) || len(data) != pieceLength(meta, index) {
		return false
	}
	return hashPiece(meta, data) == meta.Pieces[index]
}
