package destkeys

import (
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base32"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

const (
	identitySize    = 387
	certTypeKey     = 5
	sigEd25519      = 7
	cryptoElGamal   = 0
	elgamalKeyLen   = 256
	ed25519PubLen   = 32
	ed25519PrivLen  = 32
	dsaPrivLen      = 20
	signingFieldLen = 128
)

var b32enc = base32.NewEncoding("abcdefghijklmnopqrstuvwxyz234567").WithPadding(base32.NoPadding)

// Info is the public view of a destination key file.
type Info struct {
	Name        string `json:"name"`
	Path        string `json:"path"`
	B32         string `json:"b32"`
	Destination string `json:"destination"`
	Signature   int    `json:"signatureType"`
	Crypto      int    `json:"cryptoType"`
	Error       string `json:"error,omitempty"`
}

// Generate writes a new i2pd-compatible Ed25519 destination .dat file.
func Generate(path string) (Info, error) {
	raw, info, err := generateBytes()
	if err != nil {
		return Info{}, err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return Info{}, err
	}
	if err := os.WriteFile(path, raw, 0o600); err != nil {
		return Info{}, err
	}
	info.Path = path
	info.Name = filepath.Base(path)
	return info, nil
}

func generateBytes() ([]byte, Info, error) {
	pub, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		return nil, Info{}, err
	}
	ident := make([]byte, identitySize+4)
	if _, err := rand.Read(ident[:256]); err != nil {
		return nil, Info{}, err
	}
	if _, err := rand.Read(ident[256 : 256+signingFieldLen-ed25519PubLen]); err != nil {
		return nil, Info{}, err
	}
	copy(ident[256+signingFieldLen-ed25519PubLen:256+signingFieldLen], pub)
	ident[384] = certTypeKey
	binary.BigEndian.PutUint16(ident[385:387], 4)
	binary.BigEndian.PutUint16(ident[387:389], sigEd25519)
	binary.BigEndian.PutUint16(ident[389:391], cryptoElGamal)

	encPriv := make([]byte, elgamalKeyLen)
	if _, err := rand.Read(encPriv); err != nil {
		return nil, Info{}, err
	}
	raw := append(ident, encPriv...)
	raw = append(raw, priv.Seed()...)
	info, err := ParseBytes(raw)
	return raw, info, err
}

// ParseFile reads a .dat key file and returns its destination addresses.
func ParseFile(path string) (Info, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return Info{}, err
	}
	info, err := ParseBytes(raw)
	info.Path = path
	info.Name = filepath.Base(path)
	return info, err
}

// ParseBytes decodes an i2pd PrivateKeys buffer.
func ParseBytes(raw []byte) (Info, error) {
	ident, sigType, cryptoType, err := identityFromKeys(raw)
	if err != nil {
		return Info{}, err
	}
	sum := sha256.Sum256(ident)
	return Info{
		B32:         b32enc.EncodeToString(sum[:]) + ".b32.i2p",
		Destination: i2pBase64(ident),
		Signature:   int(sigType),
		Crypto:      int(cryptoType),
	}, nil
}

func identityFromKeys(raw []byte) ([]byte, uint16, uint16, error) {
	if len(raw) < identitySize {
		return nil, 0, 0, fmt.Errorf("key file is too small")
	}
	certType := raw[384]
	certLen := binary.BigEndian.Uint16(raw[385:387])
	identLen := identitySize + int(certLen)
	if identLen > len(raw) {
		return nil, 0, 0, fmt.Errorf("certificate length exceeds key file")
	}
	sigType := uint16(0)
	cryptoType := uint16(0)
	if certType == certTypeKey {
		if certLen < 4 {
			return nil, 0, 0, fmt.Errorf("invalid key certificate")
		}
		sigType = binary.BigEndian.Uint16(raw[387:389])
		cryptoType = binary.BigEndian.Uint16(raw[389:391])
	}
	need := identLen + cryptoPrivLen(cryptoType) + signingPrivLen(sigType)
	if len(raw) < need {
		return nil, 0, 0, fmt.Errorf("key file is truncated")
	}
	ident := make([]byte, identLen)
	copy(ident, raw[:identLen])
	return ident, sigType, cryptoType, nil
}

func cryptoPrivLen(t uint16) int {
	switch t {
	case 4, 5, 6, 7:
		return 32
	default:
		return 256
	}
}

func signingPrivLen(t uint16) int {
	switch t {
	case 1, 7, 8, 9, 11:
		return 32
	case 2:
		return 48
	case 3:
		return 66
	case 10:
		return 64
	default:
		return dsaPrivLen
	}
}

func i2pBase64(b []byte) string {
	s := base64.StdEncoding.EncodeToString(b)
	s = strings.ReplaceAll(s, "+", "-")
	s = strings.ReplaceAll(s, "/", "~")
	return s
}

// NormalizeName turns a user-chosen name into a safe .dat filename.
func NormalizeName(name string) (string, error) {
	name = strings.TrimSpace(name)
	name = filepath.Base(name)
	if name == "" || name == "." || name == ".." {
		return "", fmt.Errorf("key name is required")
	}
	if !strings.HasSuffix(strings.ToLower(name), ".dat") {
		name += ".dat"
	}
	for _, r := range name {
		ok := r == '.' || r == '-' || r == '_' ||
			(r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9')
		if !ok {
			return "", fmt.Errorf("key name contains invalid characters")
		}
	}
	return name, nil
}

// List returns parsed .dat files from the i2pd data directory.
func List(dir string) ([]Info, error) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		if os.IsNotExist(err) {
			return []Info{}, nil
		}
		return nil, err
	}
	out := make([]Info, 0)
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(strings.ToLower(e.Name()), ".dat") {
			continue
		}
		path := filepath.Join(dir, e.Name())
		info, err := ParseFile(path)
		if err != nil {
			out = append(out, Info{Name: e.Name(), Path: path, Error: err.Error()})
			continue
		}
		out = append(out, info)
	}
	return out, nil
}

// Import copies an existing .dat file into the i2pd data directory.
func Import(dir, src, name string) (Info, error) {
	if _, err := ParseFile(src); err != nil {
		return Info{}, fmt.Errorf("not a valid destination key file: %w", err)
	}
	if name == "" {
		name = filepath.Base(src)
	}
	norm, err := NormalizeName(name)
	if err != nil {
		return Info{}, err
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return Info{}, err
	}
	dst := filepath.Join(dir, norm)
	if _, err := os.Stat(dst); err == nil {
		return Info{}, fmt.Errorf("key file %s already exists", norm)
	}
	raw, err := os.ReadFile(src)
	if err != nil {
		return Info{}, err
	}
	if err := os.WriteFile(dst, raw, 0o600); err != nil {
		return Info{}, err
	}
	return ParseFile(dst)
}

// Backup copies a destination key file to destPath for safekeeping.
func Backup(dir, name, destPath string) (Info, error) {
	norm, err := NormalizeName(name)
	if err != nil {
		return Info{}, err
	}
	src := filepath.Join(dir, norm)
	info, err := ParseFile(src)
	if err != nil {
		return Info{}, err
	}
	if strings.TrimSpace(destPath) == "" {
		return Info{}, fmt.Errorf("backup path is required")
	}
	if err := os.MkdirAll(filepath.Dir(destPath), 0o700); err != nil {
		return Info{}, err
	}
	raw, err := os.ReadFile(src)
	if err != nil {
		return Info{}, err
	}
	if err := os.WriteFile(destPath, raw, 0o600); err != nil {
		return Info{}, err
	}
	info.Path = destPath
	return info, nil
}
