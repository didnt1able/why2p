package extclients

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// I2POnlyKeys are the qBittorrent session keys for an I2P-only client.
func I2POnlyKeys(address string, port int) [][2]string {
	return [][2]string{
		{"Session\\I2P\\Enabled", "true"},
		{"Session\\I2P\\Address", address},
		{"Session\\I2P\\Port", strconv.Itoa(port)},
		{"Session\\I2P\\MixedMode", "false"},
		{"Session\\AnonymousModeEnabled", "true"},
		{"Session\\DHTEnabled", "false"},
		{"Session\\PeXEnabled", "false"},
		{"Session\\LSDEnabled", "false"},
	}
}

// ApplyI2POnly backs up qBittorrent.conf and writes the I2P-only keys into [BitTorrent].
func ApplyI2POnly(path, address string, port int) (string, error) {
	if address == "" {
		address = "127.0.0.1"
	}
	if port == 0 {
		port = 7656
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return "", err
	}
	original, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		return "", err
	}
	backup := ""
	if err == nil {
		backup = path + ".bak"
		if _, statErr := os.Stat(backup); statErr == nil {
			backup = fmt.Sprintf("%s.bak-%s", path, time.Now().UTC().Format("20060102T150405Z"))
		}
		if err := os.WriteFile(backup, original, 0o600); err != nil {
			return "", err
		}
	}
	text := string(original)
	updated := setBitTorrentKeys(text, I2POnlyKeys(address, port))
	if err := os.WriteFile(path, []byte(updated), 0o600); err != nil {
		return "", err
	}
	return backup, nil
}

func setBitTorrentKeys(text string, keys [][2]string) string {
	lines := strings.Split(text, "\n")
	section := ""
	seen := map[string]bool{}
	var out []string
	flushMissing := func() {
		for _, kv := range keys {
			if !seen[kv[0]] {
				out = append(out, kv[0]+"="+kv[1])
				seen[kv[0]] = true
			}
		}
	}
	for _, line := range lines {
		trim := strings.TrimSpace(line)
		if strings.HasPrefix(trim, "[") && strings.HasSuffix(trim, "]") {
			if section == "BitTorrent" {
				flushMissing()
			}
			section = strings.TrimSuffix(strings.TrimPrefix(trim, "["), "]")
			out = append(out, line)
			continue
		}
		if section == "BitTorrent" && strings.Contains(trim, "=") {
			key := strings.TrimSpace(strings.SplitN(trim, "=", 2)[0])
			replaced := false
			for _, kv := range keys {
				if key == kv[0] {
					if !seen[kv[0]] {
						out = append(out, kv[0]+"="+kv[1])
						seen[kv[0]] = true
					}
					replaced = true
					break
				}
			}
			if replaced {
				continue
			}
		}
		out = append(out, line)
	}
	if section == "BitTorrent" {
		flushMissing()
	}
	if !seen["Session\\I2P\\Enabled"] {
		if len(out) > 0 && strings.TrimSpace(out[len(out)-1]) != "" {
			out = append(out, "")
		}
		out = append(out, "[BitTorrent]")
		for _, kv := range keys {
			out = append(out, kv[0]+"="+kv[1])
		}
	}
	result := strings.Join(out, "\n")
	if !strings.HasSuffix(result, "\n") {
		result += "\n"
	}
	return result
}

// ConfigPaths are the native and Flatpak qBittorrent locations.
func ConfigPaths(home string) []string {
	return []string{
		filepath.Join(home, ".config", "qBittorrent", "qBittorrent.conf"),
		filepath.Join(home, ".var", "app", "org.qbittorrent.qBittorrent", "config", "qBittorrent", "qBittorrent.conf"),
	}
}
