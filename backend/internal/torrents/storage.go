package torrents

import (
	"crypto/sha1"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

const maxOpenFiles = 32

type diskFile struct {
	path   string
	offset int64
	length int64
	flag   int
	perm   os.FileMode
	file   *os.File
	used   uint64
}

type storage struct {
	mu     sync.Mutex
	files  []diskFile
	total  int64
	clock  uint64
	opened int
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
			info, statErr := os.Stat(path)
			if statErr != nil {
				st.Close()
				return nil, statErr
			}
			if info.Size() != entry.Length {
				st.Close()
				return nil, fmt.Errorf("seed source %s has size %d, want %d", path, info.Size(), entry.Length)
			}
			st.files = append(st.files, diskFile{path: path, offset: offset, length: entry.Length, flag: os.O_RDONLY, perm: 0})
			offset += entry.Length
			continue
		}
		if create {
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				st.Close()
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
		_ = fh.Close()
		st.files = append(st.files, diskFile{path: path, offset: offset, length: entry.Length, flag: os.O_RDWR, perm: 0o644})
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
	s.mu.Lock()
	defer s.mu.Unlock()
	for i := range s.files {
		s.closeFileLocked(i)
	}
}

func (s *storage) OpenFiles() int {
	if s == nil {
		return 0
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.opened
}

func (s *storage) WriteAt(off int64, p []byte) error {
	return s.do(off, p, true)
}

func (s *storage) ReadAt(off int64, n int) ([]byte, error) {
	buf := make([]byte, n)
	if err := s.ReadInto(off, buf); err != nil {
		return nil, err
	}
	return buf, nil
}

func (s *storage) ReadInto(off int64, buf []byte) error {
	return s.do(off, buf, false)
}

func (s *storage) filesMatch(meta *Meta) bool {
	if s == nil || meta == nil || len(s.files) != len(meta.Files) {
		return false
	}
	for i, entry := range meta.Files {
		info, err := os.Stat(s.files[i].path)
		if err != nil || info.Size() != entry.Length {
			return false
		}
	}
	return true
}

func (s *storage) do(off int64, p []byte, write bool) error {
	if s == nil {
		return fmt.Errorf("torrent storage is closed")
	}
	if off < 0 || off+int64(len(p)) > s.total {
		return fmt.Errorf("torrent data is outside the file")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	for len(p) > 0 {
		idx := s.fileIndexAtLocked(off)
		if idx < 0 {
			return fmt.Errorf("torrent data is outside the file")
		}
		f := &s.files[idx]
		if err := s.ensureOpenLocked(idx); err != nil {
			return err
		}
		local := off - f.offset
		n := len(p)
		if remain := int(f.length - local); n > remain {
			n = remain
		}
		var err error
		if write {
			if f.flag&os.O_RDWR == 0 {
				return fmt.Errorf("seed-only storage is read-only")
			}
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

func (s *storage) fileIndexAtLocked(off int64) int {
	lo, hi := 0, len(s.files)
	for lo < hi {
		mid := (lo + hi) / 2
		f := s.files[mid]
		if off < f.offset {
			hi = mid
			continue
		}
		if f.length <= 0 || off >= f.offset+f.length {
			lo = mid + 1
			continue
		}
		return mid
	}
	return -1
}

func (s *storage) ensureOpenLocked(idx int) error {
	f := &s.files[idx]
	s.clock++
	f.used = s.clock
	if f.file != nil {
		return nil
	}
	for s.opened >= maxOpenFiles {
		if !s.evictLocked() {
			break
		}
	}
	fh, err := os.OpenFile(f.path, f.flag, f.perm)
	if err != nil {
		return err
	}
	f.file = fh
	s.opened++
	return nil
}

func (s *storage) evictLocked() bool {
	oldest := -1
	var oldestUsed uint64
	for i := range s.files {
		if s.files[i].file == nil {
			continue
		}
		if oldest < 0 || s.files[i].used < oldestUsed {
			oldest = i
			oldestUsed = s.files[i].used
		}
	}
	if oldest < 0 {
		return false
	}
	s.closeFileLocked(oldest)
	return true
}

func (s *storage) closeFileLocked(idx int) {
	if s.files[idx].file == nil {
		return
	}
	_ = s.files[idx].file.Close()
	s.files[idx].file = nil
	if s.opened > 0 {
		s.opened--
	}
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
