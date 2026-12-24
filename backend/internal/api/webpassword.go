package api

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"unicode/utf8"

	"golang.org/x/crypto/bcrypt"
)

const (
	webPasswordHashFile = "web-password.hash"
	minWebPasswordLen   = 8
	maxWebPasswordBytes = 72
	bcryptCost          = bcrypt.DefaultCost
)

func WebPasswordHashPath(dataDir string) string {
	return filepath.Join(dataDir, webPasswordHashFile)
}

func LoadWebPasswordHash(dataDir string) (string, error) {
	if strings.TrimSpace(dataDir) == "" {
		return "", nil
	}
	raw, err := os.ReadFile(WebPasswordHashPath(dataDir))
	if err != nil {
		if os.IsNotExist(err) {
			return "", nil
		}
		return "", err
	}
	path := WebPasswordHashPath(dataDir)
	hash := strings.TrimSpace(string(raw))
	if hash == "" {
		return "", fmt.Errorf("stored WebUI password hash %s is empty", path)
	}
	if _, err := bcrypt.Cost([]byte(hash)); err != nil {
		return "", fmt.Errorf("stored WebUI password hash %s is invalid", path)
	}
	return hash, nil
}

func looksLikeBcryptHash(hash string) bool {
	_, err := bcrypt.Cost([]byte(hash))
	return err == nil
}

func validateNewWebPassword(password string) error {
	if strings.TrimSpace(password) == "" {
		return fmt.Errorf("password is required")
	}
	if utf8.RuneCountInString(password) < minWebPasswordLen {
		return fmt.Errorf("password must be at least %d characters", minWebPasswordLen)
	}
	if len(password) > maxWebPasswordBytes {
		return fmt.Errorf("password is too long")
	}
	return nil
}

func hashWebPassword(password string) (string, error) {
	hashed, err := bcrypt.GenerateFromPassword([]byte(password), bcryptCost)
	if err != nil {
		return "", err
	}
	return string(hashed), nil
}

func webPasswordMatchesHash(hash, password string) bool {
	if hash == "" || password == "" {
		return false
	}
	return bcrypt.CompareHashAndPassword([]byte(hash), []byte(password)) == nil
}

func persistWebPasswordHash(dataDir, hash string) error {
	if strings.TrimSpace(dataDir) == "" {
		return fmt.Errorf("data directory is not configured")
	}
	if err := os.MkdirAll(dataDir, 0o700); err != nil {
		return err
	}
	path := WebPasswordHashPath(dataDir)
	if _, err := os.Stat(path); err == nil {
		return errPasswordAlreadySet
	} else if !os.IsNotExist(err) {
		return err
	}

	tmp, err := os.CreateTemp(dataDir, ".web-password-*.tmp")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	cleanup := true
	defer func() {
		if cleanup {
			_ = os.Remove(tmpName)
		}
	}()
	if err := tmp.Chmod(0o600); err != nil {
		_ = tmp.Close()
		return err
	}
	if _, err := tmp.WriteString(hash + "\n"); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	// Link is exclusive: it fails if another setup already created the hash file.
	if err := os.Link(tmpName, path); err != nil {
		if os.IsExist(err) {
			return errPasswordAlreadySet
		}
		return err
	}
	cleanup = false
	_ = os.Remove(tmpName)
	if err := os.Chmod(path, 0o600); err != nil {
		return fmt.Errorf("%w: %v", errHashLinked, err)
	}
	if err := syncDir(dataDir); err != nil {
		return fmt.Errorf("%w: %v", errHashLinked, err)
	}
	return nil
}

func syncDir(dir string) error {
	f, err := os.Open(dir)
	if err != nil {
		return err
	}
	defer f.Close()
	return f.Sync()
}

var (
	errPasswordAlreadySet = fmt.Errorf("password already configured")
	errHashLinked         = fmt.Errorf("password hash linked")
)
