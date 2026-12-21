package backup

import (
	"archive/tar"
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"

	"golang.org/x/crypto/scrypt"
)

const magic = "I2PDBAK1"

type Sources struct {
	ConfigDir string
	DataDir   string
	I2PDDir   string
	SitesDir  string
}

func Export(src Sources, passphrase string) ([]byte, error) {
	if strings.TrimSpace(passphrase) == "" {
		return nil, fmt.Errorf("passphrase is required")
	}
	var tarBuf bytes.Buffer
	tw := tar.NewWriter(&tarBuf)
	addFile := func(path, name string) error {
		raw, err := os.ReadFile(path)
		if err != nil {
			if os.IsNotExist(err) {
				return nil
			}
			return err
		}
		hdr := &tar.Header{Name: name, Mode: 0o600, Size: int64(len(raw))}
		if err := tw.WriteHeader(hdr); err != nil {
			return err
		}
		_, err = tw.Write(raw)
		return err
	}
	addTree := func(root, prefix string) error {
		return filepath.Walk(root, func(path string, info os.FileInfo, err error) error {
			if err != nil || info.IsDir() {
				return err
			}
			rel, err := filepath.Rel(root, path)
			if err != nil {
				return err
			}
			return addFile(path, filepath.ToSlash(filepath.Join(prefix, rel)))
		})
	}
	_ = addFile(filepath.Join(src.ConfigDir, "i2pd.conf"), "config/i2pd.conf")
	_ = addFile(filepath.Join(src.ConfigDir, "tunnels.conf"), "config/tunnels.conf")
	_ = addFile(filepath.Join(src.ConfigDir, "eepsites.json"), "config/eepsites.json")
	_ = addFile(filepath.Join(src.ConfigDir, "app.json"), "config/app.json")
	if src.I2PDDir != "" {
		entries, _ := os.ReadDir(src.I2PDDir)
		for _, e := range entries {
			if !e.IsDir() && strings.HasSuffix(e.Name(), ".dat") {
				_ = addFile(filepath.Join(src.I2PDDir, e.Name()), "keys/"+e.Name())
			}
		}
		_ = addTree(filepath.Join(src.I2PDDir, "addressbook"), "addressbook")
		_ = addFile(filepath.Join(src.I2PDDir, "hosts.txt"), "addressbook/hosts.txt")
	}
	if src.SitesDir != "" {
		_ = addTree(src.SitesDir, "eepsites")
	}
	if err := tw.Close(); err != nil {
		return nil, err
	}
	return encrypt(tarBuf.Bytes(), passphrase)
}

func Restore(blob []byte, passphrase string, src Sources) error {
	plain, err := decrypt(blob, passphrase)
	if err != nil {
		return err
	}
	tr := tar.NewReader(bytes.NewReader(plain))
	for {
		hdr, err := tr.Next()
		if err == io.EOF {
			return nil
		}
		if err != nil {
			return err
		}
		name := filepath.Clean(hdr.Name)
		if strings.Contains(name, "..") {
			return fmt.Errorf("invalid backup path")
		}
		var dest string
		switch {
		case strings.HasPrefix(name, "config/"):
			dest = filepath.Join(src.ConfigDir, strings.TrimPrefix(name, "config/"))
		case strings.HasPrefix(name, "keys/"):
			dest = filepath.Join(src.I2PDDir, strings.TrimPrefix(name, "keys/"))
		case strings.HasPrefix(name, "addressbook/"):
			rel := strings.TrimPrefix(name, "addressbook/")
			if rel == "hosts.txt" {
				dest = filepath.Join(src.I2PDDir, "hosts.txt")
			} else {
				dest = filepath.Join(src.I2PDDir, "addressbook", rel)
			}
		case strings.HasPrefix(name, "eepsites/"):
			dest = filepath.Join(src.SitesDir, strings.TrimPrefix(name, "eepsites/"))
		default:
			continue
		}
		if err := os.MkdirAll(filepath.Dir(dest), 0o700); err != nil {
			return err
		}
		out, err := os.OpenFile(dest, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o600)
		if err != nil {
			return err
		}
		if _, err := io.Copy(out, tr); err != nil {
			_ = out.Close()
			return err
		}
		_ = out.Close()
	}
}

func encrypt(plain []byte, passphrase string) ([]byte, error) {
	salt := make([]byte, 16)
	if _, err := rand.Read(salt); err != nil {
		return nil, err
	}
	key, err := scrypt.Key([]byte(passphrase), salt, 1<<15, 8, 1, 32)
	if err != nil {
		return nil, err
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	nonce := make([]byte, gcm.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return nil, err
	}
	out := append([]byte(magic), salt...)
	out = append(out, nonce...)
	out = append(out, gcm.Seal(nil, nonce, plain, nil)...)
	return out, nil
}

func decrypt(blob []byte, passphrase string) ([]byte, error) {
	if len(blob) < len(magic)+16+12+16 || string(blob[:len(magic)]) != magic {
		return nil, fmt.Errorf("not an I2P Desktop backup")
	}
	salt := blob[len(magic) : len(magic)+16]
	nonce := blob[len(magic)+16 : len(magic)+16+12]
	ct := blob[len(magic)+16+12:]
	key, err := scrypt.Key([]byte(passphrase), salt, 1<<15, 8, 1, 32)
	if err != nil {
		return nil, err
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	plain, err := gcm.Open(nil, nonce, ct, nil)
	if err != nil {
		return nil, fmt.Errorf("wrong passphrase or corrupted backup")
	}
	return plain, nil
}
