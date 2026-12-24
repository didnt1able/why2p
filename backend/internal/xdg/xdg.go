package xdg

import (
	"os"
	"path/filepath"
	"strings"
)

const appName = "i2pd-desktop"

// Dirs holds the XDG locations used by the desktop app.
type Dirs struct {
	Config    string
	Data      string
	Cache     string
	Log       string
	Downloads string
}

func Resolve() (Dirs, error) {
	if dataDir := strings.TrimSpace(os.Getenv("WHY2P_DATA_DIR")); dataDir != "" {
		d := Dirs{
			Config:    filepath.Join(dataDir, "config"),
			Data:      dataDir,
			Cache:     filepath.Join(dataDir, "cache"),
			Log:       filepath.Join(dataDir, "logs"),
			Downloads: strings.TrimSpace(os.Getenv("WHY2P_DOWNLOADS_DIR")),
		}
		return d, nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return Dirs{}, err
	}
	configHome := envOr("XDG_CONFIG_HOME", filepath.Join(home, ".config"))
	dataHome := envOr("XDG_DATA_HOME", filepath.Join(home, ".local", "share"))
	cacheHome := envOr("XDG_CACHE_HOME", filepath.Join(home, ".cache"))

	d := Dirs{
		Config:    filepath.Join(configHome, appName),
		Data:      filepath.Join(dataHome, appName),
		Cache:     filepath.Join(cacheHome, appName),
		Downloads: strings.TrimSpace(os.Getenv("WHY2P_DOWNLOADS_DIR")),
	}
	d.Log = filepath.Join(d.Data, "logs")
	return d, nil
}

func (d Dirs) Ensure() error {
	for _, p := range []string{
		d.Config,
		d.Data,
		d.Cache,
		d.Log,
		filepath.Join(d.Data, "i2pd"),
		filepath.Join(d.Data, "browser-profile"),
		filepath.Join(d.Data, "i2pd", "certificates"),
		filepath.Join(d.Data, "eepsites"),
		filepath.Join(d.Data, "torrents"),
		filepath.Join(d.Config, "tunnels.d"),
	} {
		if err := os.MkdirAll(p, 0o700); err != nil {
			return err
		}
	}
	if d.Downloads != "" {
		if err := os.MkdirAll(d.Downloads, 0o755); err != nil {
			return err
		}
	}
	return nil
}

func (d Dirs) I2PDConf() string    { return filepath.Join(d.Config, "i2pd.conf") }
func (d Dirs) TunnelsConf() string { return filepath.Join(d.Config, "tunnels.conf") }
func (d Dirs) AppSettings() string { return filepath.Join(d.Config, "app.json") }
func (d Dirs) CustomBrowsers() string {
	return filepath.Join(d.Config, "browsers.json")
}
func (d Dirs) I2PDData() string   { return filepath.Join(d.Data, "i2pd") }
func (d Dirs) I2PDLog() string    { return filepath.Join(d.Log, "i2pd.log") }
func (d Dirs) BackendLog() string { return filepath.Join(d.Log, "backend.log") }
func (d Dirs) PIDFile() string    { return filepath.Join(d.Data, "i2pd.pid") }
func (d Dirs) AppLock() string    { return filepath.Join(d.Data, "app.lock") }
func (d Dirs) BrowserProfile() string {
	return filepath.Join(d.Data, "browser-profile")
}
func (d Dirs) HostsFile() string { return filepath.Join(d.Data, "i2pd", "hosts.txt") }
func (d Dirs) AddressbookDir() string {
	return filepath.Join(d.Data, "i2pd", "addressbook")
}
func (d Dirs) EepsitesDir() string  { return filepath.Join(d.Data, "eepsites") }
func (d Dirs) TorrentsDir() string  { return filepath.Join(d.Data, "torrents") }
func (d Dirs) EepsitesConf() string { return filepath.Join(d.Config, "eepsites.json") }

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
