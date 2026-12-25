package metrics

import (
	"io"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode"
)

const (
	peerProfileExpiration = 36 * time.Hour
	peerUnreachableWindow = 30 * time.Minute
	peerQualityPeerCap    = 500
)

// PeerProfile is one i2pd peerProfiles INI file.
type PeerProfile struct {
	IdentHash        string
	Path             string
	Agreed           int
	Declined         int
	NonReplied       float64
	Taken            int
	Rejected         int
	Connected        bool
	Duplicated       bool
	LastUpdate       int64
	LastUnreachable  int64
	HasParticipation bool
	HasUsage         bool
	Malformed        bool
}

func identHashFromProfileName(name string) string {
	if !strings.HasPrefix(name, "profile-") || !strings.HasSuffix(name, ".txt") {
		return ""
	}
	hash := strings.TrimSuffix(strings.TrimPrefix(name, "profile-"), ".txt")
	if hash == "" || strings.Contains(hash, "..") || strings.ContainsAny(hash, `/\`) {
		return ""
	}
	for _, r := range hash {
		if unicode.IsLetter(r) || unicode.IsDigit(r) || r == '-' || r == '~' || r == '_' || r == '=' || r == '+' || r == '/' {
			continue
		}
		return ""
	}
	return hash
}

func parsePeerProfile(body, ident, path string) PeerProfile {
	profile := PeerProfile{IdentHash: ident, Path: path}
	if strings.TrimSpace(body) == "" {
		profile.Malformed = true
		return profile
	}
	section := ""
	sawKey := false
	for _, raw := range strings.Split(body, "\n") {
		line := strings.TrimSpace(raw)
		if line == "" || strings.HasPrefix(line, "#") || strings.HasPrefix(line, ";") {
			continue
		}
		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			section = strings.ToLower(strings.TrimSpace(line[1 : len(line)-1]))
			continue
		}
		key, value, ok := splitProfileKV(line)
		if !ok {
			continue
		}
		sawKey = true
		key = strings.ToLower(key)
		switch section {
		case "":
			switch key {
			case "lastupdatetimestamp":
				if ts, err := strconv.ParseInt(strings.TrimSpace(value), 10, 64); err == nil {
					profile.LastUpdate = ts
				}
			case "lastupdatetime":
				if profile.LastUpdate == 0 {
					if ts, ok := parseLegacyProfileTime(value); ok {
						profile.LastUpdate = ts
					}
				}
			case "lastunreachabletime":
				if ts, err := strconv.ParseInt(strings.TrimSpace(value), 10, 64); err == nil {
					profile.LastUnreachable = ts
				}
			case "taken":
				profile.HasUsage = true
				profile.Taken = parseProfileInt(value)
			case "rejected":
				profile.HasUsage = true
				profile.Rejected = parseProfileInt(value)
			case "connected":
				profile.HasUsage = true
				profile.Connected = parseProfileBool(value)
			case "duplicated":
				profile.HasUsage = true
				profile.Duplicated = parseProfileBool(value)
			}
		case "participation":
			profile.HasParticipation = true
			switch key {
			case "agreed":
				profile.Agreed = parseProfileInt(value)
			case "declined":
				profile.Declined = parseProfileInt(value)
			case "nonreplied":
				profile.NonReplied = parseProfileFloat(value)
			}
		case "usage":
			profile.HasUsage = true
			switch key {
			case "taken":
				profile.Taken = parseProfileInt(value)
			case "rejected":
				profile.Rejected = parseProfileInt(value)
			case "connected":
				profile.Connected = parseProfileBool(value)
			case "duplicated":
				profile.Duplicated = parseProfileBool(value)
			}
		}
	}
	if !sawKey {
		profile.Malformed = true
	}
	return profile
}

func splitProfileKV(line string) (string, string, bool) {
	i := strings.IndexByte(line, '=')
	if i <= 0 {
		return "", "", false
	}
	return strings.TrimSpace(line[:i]), strings.TrimSpace(line[i+1:]), true
}

func parseProfileInt(value string) int {
	n, err := strconv.Atoi(strings.TrimSpace(value))
	if err != nil {
		f, ferr := strconv.ParseFloat(strings.TrimSpace(value), 64)
		if ferr != nil {
			return 0
		}
		return int(f)
	}
	if n < 0 {
		return 0
	}
	return n
}

func parseProfileFloat(value string) float64 {
	n, err := strconv.ParseFloat(strings.TrimSpace(value), 64)
	if err != nil || n < 0 {
		return 0
	}
	return n
}

func parseProfileBool(value string) bool {
	switch strings.ToLower(strings.TrimSpace(value)) {
	case "1", "true", "yes", "on":
		return true
	default:
		return false
	}
}

func parseLegacyProfileTime(value string) (int64, bool) {
	value = strings.TrimSpace(value)
	if value == "" {
		return 0, false
	}
	layouts := []string{
		"2006-Jan-02 15:04:05",
		"2006-01-02 15:04:05",
		time.RFC3339,
	}
	for _, layout := range layouts {
		if ts, err := time.ParseInLocation(layout, value, time.Local); err == nil {
			return ts.Unix(), true
		}
	}
	return 0, false
}

func profileIsStale(profile PeerProfile, modTime time.Time, now time.Time) bool {
	cutoff := now.Add(-peerProfileExpiration).Unix()
	if profile.LastUpdate > 0 {
		return profile.LastUpdate < cutoff
	}
	if !modTime.IsZero() {
		return modTime.Unix() < cutoff
	}
	return false
}

type scannedProfile struct {
	profile PeerProfile
	modTime time.Time
}

type cachedProfileFile struct {
	size    int64
	modTime time.Time
	profile PeerProfile
}

const maxPeerProfileBytes = 16 << 10

func scanPeerProfileFiles(dataDir string) ([]scannedProfile, error) {
	out, _, err := scanPeerProfileFilesCached(dataDir, nil)
	return out, err
}

func scanPeerProfileFilesCached(dataDir string, cache map[string]cachedProfileFile) ([]scannedProfile, map[string]cachedProfileFile, error) {
	if dataDir == "" {
		return nil, cache, nil
	}
	root := filepath.Join(dataDir, "peerProfiles")
	entries, err := os.ReadDir(root)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, map[string]cachedProfileFile{}, nil
		}
		return nil, cache, err
	}
	next := make(map[string]cachedProfileFile, len(cache))
	var out []scannedProfile
	for _, dir := range entries {
		if !dir.IsDir() {
			continue
		}
		if !safeProfileDirName(dir.Name()) {
			continue
		}
		files, err := os.ReadDir(filepath.Join(root, dir.Name()))
		if err != nil {
			continue
		}
		for _, file := range files {
			if file.IsDir() {
				continue
			}
			hash := identHashFromProfileName(file.Name())
			if hash == "" {
				continue
			}
			path := filepath.Join(root, dir.Name(), file.Name())
			info, err := file.Info()
			if err != nil {
				continue
			}
			mod := info.ModTime()
			size := info.Size()
			if cached, ok := cache[path]; ok && cached.size == size && cached.modTime.Equal(mod) {
				next[path] = cached
				out = append(out, scannedProfile{profile: cached.profile, modTime: mod})
				continue
			}
			raw, err := readSmallFile(path, size)
			if err != nil {
				continue
			}
			profile := parsePeerProfile(string(raw), hash, path)
			if profile.LastUpdate == 0 && !mod.IsZero() {
				profile.LastUpdate = mod.Unix()
			}
			next[path] = cachedProfileFile{size: size, modTime: mod, profile: profile}
			out = append(out, scannedProfile{profile: profile, modTime: mod})
		}
	}
	return out, next, nil
}

func readSmallFile(path string, size int64) ([]byte, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	if size < 0 {
		size = 0
	}
	if size > maxPeerProfileBytes {
		size = maxPeerProfileBytes
	}
	if size == 0 {
		buf := make([]byte, 512)
		n, err := f.Read(buf)
		if n > 0 {
			return buf[:n], nil
		}
		if err == io.EOF {
			return []byte{}, nil
		}
		return nil, err
	}
	buf := make([]byte, size)
	n, err := io.ReadFull(f, buf)
	if err == io.EOF || err == io.ErrUnexpectedEOF {
		return buf[:n], nil
	}
	if err != nil {
		return nil, err
	}
	return buf, nil
}

func connectedProfileHashes(profiles []scannedProfile) []string {
	seen := map[string]struct{}{}
	for _, item := range profiles {
		if !item.profile.Connected || item.profile.IdentHash == "" {
			continue
		}
		seen[item.profile.IdentHash] = struct{}{}
	}
	hashes := make([]string, 0, len(seen))
	for hash := range seen {
		hashes = append(hashes, hash)
	}
	sort.Strings(hashes)
	if len(hashes) > maxPeerHashes {
		hashes = hashes[:maxPeerHashes]
	}
	return hashes
}

func safeProfileDirName(name string) bool {
	if name == "" || name == "." || name == ".." || strings.ContainsAny(name, `/\`) {
		return false
	}
	return true
}
