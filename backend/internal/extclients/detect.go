package extclients

import (
	"os"
	"os/exec"
	"path/filepath"
)

type Client struct {
	ID         string   `json:"id"`
	Name       string   `json:"name"`
	Installed  bool     `json:"installed"`
	Kind       string   `json:"kind"`
	Launch     []string `json:"launch,omitempty"`
	ConfigPath string   `json:"configPath,omitempty"`
	Summary    string   `json:"summary"`
}

func Detect(home string) []Client {
	qbit := Client{
		ID:      "qbittorrent",
		Name:    "qBittorrent",
		Summary: "Apply I2P-only settings, then restart qBittorrent.",
	}
	if path, err := exec.LookPath("qbittorrent"); err == nil {
		qbit.Installed = true
		qbit.Kind = "native"
		qbit.Launch = []string{path}
		qbit.ConfigPath = ConfigPaths(home)[0]
	} else if flatpakInstalled(home, "org.qbittorrent.qBittorrent") {
		qbit.Installed = true
		qbit.Kind = "flatpak"
		qbit.Launch = []string{"flatpak", "run", "org.qbittorrent.qBittorrent"}
		qbit.ConfigPath = ConfigPaths(home)[1]
	}
	bigly := Client{
		ID:      "biglybt",
		Name:    "BiglyBT",
		Summary: "Point the I2P plugin at SAMv3 and the HTTP proxy.",
	}
	if path, err := exec.LookPath("biglybt"); err == nil {
		bigly.Installed = true
		bigly.Kind = "native"
		bigly.Launch = []string{path}
	} else if flatpakInstalled(home, "com.biglybt.BiglyBT") {
		bigly.Installed = true
		bigly.Kind = "flatpak"
		bigly.Launch = []string{"flatpak", "run", "com.biglybt.BiglyBT"}
	}
	return []Client{qbit, bigly}
}

func flatpakInstalled(home, id string) bool {
	candidates := []string{
		filepath.Join(home, ".local", "share", "flatpak", "app", id),
		filepath.Join(home, ".var", "app", id),
		filepath.Join("/var/lib/flatpak/app", id),
	}
	for _, path := range candidates {
		if st, err := os.Stat(path); err == nil && st.IsDir() {
			return true
		}
	}
	return false
}

func Launch(argv []string) error {
	if len(argv) == 0 {
		return os.ErrNotExist
	}
	cmd := exec.Command(argv[0], argv[1:]...)
	return cmd.Start()
}
