package updater

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

var elfMagic = []byte{0x7f, 'E', 'L', 'F'}

// DetectAppImage reports the running AppImage path and whether this process
// can replace that file in place.
func DetectAppImage(getenv func(string) string) (string, bool) {
	if getenv == nil {
		getenv = os.Getenv
	}
	path := strings.TrimSpace(getenv("APPIMAGE"))
	if path == "" {
		return "", false
	}
	info, err := os.Stat(path)
	if err != nil || info.IsDir() {
		return path, false
	}
	if !dirWritable(filepath.Dir(path)) {
		return path, false
	}
	return path, true
}

func dirWritable(dir string) bool {
	f, err := os.CreateTemp(dir, ".i2pd-write-test-*")
	if err != nil {
		return false
	}
	name := f.Name()
	_ = f.Close()
	_ = os.Remove(name)
	return true
}

// VerifyAppImage checks ELF magic and, when wantSHA256 is set, the file digest.
func VerifyAppImage(path, wantSHA256 string) error {
	info, err := os.Stat(path)
	if err != nil {
		return fmt.Errorf("downloaded AppImage is missing: %w", err)
	}
	if info.Size() == 0 {
		return fmt.Errorf("downloaded AppImage is empty")
	}
	f, err := os.Open(path)
	if err != nil {
		return fmt.Errorf("could not read the downloaded AppImage: %w", err)
	}
	defer f.Close()
	magic := make([]byte, 4)
	n, err := f.Read(magic)
	if err != nil || n < 4 {
		return fmt.Errorf("downloaded AppImage is too small to be an ELF binary")
	}
	if magic[0] != elfMagic[0] || magic[1] != elfMagic[1] || magic[2] != elfMagic[2] || magic[3] != elfMagic[3] {
		return fmt.Errorf("downloaded file is not an ELF AppImage")
	}
	want := parseSHA256Digest(wantSHA256)
	if want == "" {
		return fmt.Errorf("release is missing a SHA-256 digest for the AppImage")
	}
	sum, err := fileSHA256(path)
	if err != nil {
		return fmt.Errorf("could not hash the downloaded AppImage: %w", err)
	}
	if sum != want {
		return fmt.Errorf("downloaded AppImage SHA-256 did not match the GitHub release digest")
	}
	return nil
}
