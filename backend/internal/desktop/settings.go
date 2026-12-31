package desktop

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
)

// Settings are desktop-shell preferences stored in XDG config.
type Settings struct {
	MinimizeToTray   bool   `json:"minimizeToTray"`
	Notifications    bool   `json:"notifications"`
	StartOnLogin     bool   `json:"startOnLogin"`
	Accent           string `json:"accent"`
	ThemeMode        string `json:"themeMode"`
	NatPMP           bool   `json:"natpmp"`
	NatPMPGateway    string `json:"natpmpGateway"`
	TorrentsLayout   string `json:"torrentsLayout"`
	BrowserID        string `json:"browserId"`
	EphemeralBrowser bool   `json:"ephemeralBrowser"`
}

func DefaultSettings() Settings {
	return Settings{
		MinimizeToTray: true,
		Notifications:  true,
		Accent:         "teal",
		ThemeMode:      "system",
		TorrentsLayout: "classic",
	}
}

func LoadSettings(path string) Settings {
	s := DefaultSettings()
	raw, err := os.ReadFile(path)
	if err != nil {
		return s
	}
	_ = json.Unmarshal(raw, &s)
	if s.Accent == "" {
		s.Accent = "teal"
	}
	if s.ThemeMode == "" {
		s.ThemeMode = "system"
	}
	if s.TorrentsLayout == "" {
		s.TorrentsLayout = "classic"
	}
	s.BrowserID = strings.TrimSpace(s.BrowserID)
	return s
}

func SaveSettings(path string, s Settings) error {
	s.BrowserID = strings.TrimSpace(s.BrowserID)
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	raw, err := json.MarshalIndent(s, "", "  ")
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}
