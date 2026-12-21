package desktop

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

func AutostartPath() string {
	configHome := os.Getenv("XDG_CONFIG_HOME")
	if configHome == "" {
		home, _ := os.UserHomeDir()
		configHome = filepath.Join(home, ".config")
	}
	return filepath.Join(configHome, "autostart", "i2pd-desktop.desktop")
}

func LaunchCommand() string {
	if appimage := strings.TrimSpace(os.Getenv("APPIMAGE")); appimage != "" {
		return appimage
	}
	if exe, err := os.Executable(); err == nil {
		return exe
	}
	return "i2pd-desktop"
}

func DesktopFile(execPath string) string {
	if execPath == "" {
		execPath = LaunchCommand()
	}
	return fmt.Sprintf(`[Desktop Entry]
Type=Application
Name=I2P Desktop
Comment=Start I2P Desktop on login
Exec=%s
Icon=i2pd-desktop
Terminal=false
Categories=Network;
X-GNOME-Autostart-enabled=true
`, execPath)
}

func SetAutostart(enabled bool, execPath string) error {
	path := AutostartPath()
	if !enabled {
		if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
			return err
		}
		return nil
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, []byte(DesktopFile(execPath)), 0o644)
}

func AutostartEnabled() bool {
	_, err := os.Stat(AutostartPath())
	return err == nil
}
