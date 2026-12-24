package config

import (
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"i2pd-desktop/backend/internal/iniconf"
	"i2pd-desktop/backend/internal/xdg"
)

const (
	DefaultHTTPProxyPort  = 4444
	DefaultSOCKSPort      = 4447
	DefaultSAMPort        = 7656
	DefaultSAMUDPPort     = 7655
	DefaultI2CPPort       = 7654
	DefaultBOBPort        = 2827
	DefaultI2PControlPort = 7650
	DefaultWebConsolePort = 7070
	DefaultAddressbookURL = "http://shx5vqsw7usdaunyzr2qmes2fq37oumybpudrd4jjj4e4vk4uusa.b32.i2p/hosts.txt"
	DefaultSubscriptions  = "http://reg.i2p/hosts.txt,http://identiguy.i2p/hosts.txt,http://stats.i2p/cgi-bin/newhosts.txt"
)

func RandomPassword() string {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "i2pd-desktop"
	}
	return hex.EncodeToString(b[:])
}

func DefaultI2PDConf(dirs xdg.Dirs, controlPassword string) *iniconf.File {
	f := iniconf.New()
	f.Set("", "log", "file")
	f.Set("", "logfile", dirs.I2PDLog())
	f.Set("", "loglevel", "info")
	f.Set("", "logclftime", "true")
	f.Set("", "daemon", "false")
	f.Set("", "pidfile", dirs.PIDFile())
	f.Set("", "ipv4", "true")
	f.Set("", "ipv6", "false")
	f.Set("", "nat", "true")
	f.Set("", "notransit", "false")
	f.Set("", "floodfill", "false")
	f.Set("", "bandwidth", "L")
	f.Set("", "share", "100")
	f.Set("", "tunconf", dirs.TunnelsConf())
	f.Set("", "tunnelsdir", filepath.Join(dirs.Config, "tunnels.d"))
	f.Set("", "certsdir", filepath.Join(dirs.I2PDData(), "certificates"))

	f.Set("http", "enabled", "true")
	f.Set("http", "address", "127.0.0.1")
	f.Set("http", "port", fmt.Sprintf("%d", DefaultWebConsolePort))
	f.Set("http", "strictheaders", "true")

	f.Set("httpproxy", "enabled", "true")
	f.Set("httpproxy", "address", "127.0.0.1")
	f.Set("httpproxy", "port", fmt.Sprintf("%d", DefaultHTTPProxyPort))
	f.Set("httpproxy", "addresshelper", "true")

	f.Set("socksproxy", "enabled", "true")
	f.Set("socksproxy", "address", "127.0.0.1")
	f.Set("socksproxy", "port", fmt.Sprintf("%d", DefaultSOCKSPort))
	f.Set("socksproxy", "outproxy.enabled", "false")

	f.Set("sam", "enabled", "true")
	f.Set("sam", "address", "127.0.0.1")
	f.Set("sam", "port", fmt.Sprintf("%d", DefaultSAMPort))
	f.Set("sam", "portudp", fmt.Sprintf("%d", DefaultSAMUDPPort))

	f.Set("i2cp", "enabled", "false")
	f.Set("i2cp", "address", "127.0.0.1")
	f.Set("i2cp", "port", fmt.Sprintf("%d", DefaultI2CPPort))

	f.Set("bob", "enabled", "false")
	f.Set("bob", "address", "127.0.0.1")
	f.Set("bob", "port", fmt.Sprintf("%d", DefaultBOBPort))

	f.Set("i2pcontrol", "enabled", "true")
	f.Set("i2pcontrol", "address", "127.0.0.1")
	f.Set("i2pcontrol", "port", fmt.Sprintf("%d", DefaultI2PControlPort))
	f.Set("i2pcontrol", "password", controlPassword)

	f.Set("upnp", "enabled", "true")
	f.Set("upnp", "name", "I2P Desktop")

	f.Set("addressbook", "enabled", "true")
	f.Set("addressbook", "defaulturl", DefaultAddressbookURL)
	f.Set("addressbook", "subscriptions", DefaultSubscriptions)
	f.Set("addressbook", "hostsfile", dirs.HostsFile())

	f.Set("reseed", "verify", "true")
	f.Set("reseed", "threshold", "25")
	return f
}

func DefaultTunnelsConf() string {
	return `# Client and server tunnels for I2P Desktop.
# Built-in HTTP and SOCKS proxies are configured in i2pd.conf.

`
}

func EnsureFiles(dirs xdg.Dirs) error {
	return EnsureFilesMode(dirs, false)
}

func EnsureFilesMode(dirs xdg.Dirs, containerBinds bool) error {
	if err := dirs.Ensure(); err != nil {
		return err
	}
	if _, err := os.Stat(dirs.I2PDConf()); os.IsNotExist(err) {
		if err := DefaultI2PDConf(dirs, RandomPassword()).Save(dirs.I2PDConf()); err != nil {
			return err
		}
	}
	if _, err := os.Stat(dirs.TunnelsConf()); os.IsNotExist(err) {
		if err := os.WriteFile(dirs.TunnelsConf(), []byte(DefaultTunnelsConf()), 0o600); err != nil {
			return err
		}
	}
	if containerBinds {
		return HardenContainerBinds(dirs, false)
	}
	return HardenLocalBinds(dirs)
}

func EnsureFilesModeExpose(dirs xdg.Dirs, webMode, exposeProxies bool) error {
	if err := dirs.Ensure(); err != nil {
		return err
	}
	if _, err := os.Stat(dirs.I2PDConf()); os.IsNotExist(err) {
		if err := DefaultI2PDConf(dirs, RandomPassword()).Save(dirs.I2PDConf()); err != nil {
			return err
		}
	}
	if _, err := os.Stat(dirs.TunnelsConf()); os.IsNotExist(err) {
		if err := os.WriteFile(dirs.TunnelsConf(), []byte(DefaultTunnelsConf()), 0o600); err != nil {
			return err
		}
	}
	if webMode {
		return HardenContainerBinds(dirs, exposeProxies)
	}
	return HardenLocalBinds(dirs)
}

// HardenLocalBinds forces management and proxy listeners onto loopback.
func HardenLocalBinds(dirs xdg.Dirs) error {
	f, err := iniconf.Load(dirs.I2PDConf())
	if err != nil {
		return err
	}
	changed := false
	force := func(section, key, value string) {
		if f.Get(section, key) != value {
			f.Set(section, key, value)
			changed = true
		}
	}
	force("", "daemon", "false")
	force("", "log", "file")
	force("", "logfile", dirs.I2PDLog())
	force("", "pidfile", dirs.PIDFile())
	force("", "tunconf", dirs.TunnelsConf())
	force("http", "address", "127.0.0.1")
	force("httpproxy", "address", "127.0.0.1")
	force("socksproxy", "address", "127.0.0.1")
	force("sam", "address", "127.0.0.1")
	force("i2cp", "address", "127.0.0.1")
	force("bob", "address", "127.0.0.1")
	force("i2pcontrol", "enabled", "true")
	force("i2pcontrol", "address", "127.0.0.1")
	if f.Get("i2pcontrol", "password") == "" || f.Get("i2pcontrol", "password") == "itoopie" {
		f.Set("i2pcontrol", "password", RandomPassword())
		changed = true
	}
	if f.Get("httpproxy", "enabled") == "" {
		f.Set("httpproxy", "enabled", "true")
		changed = true
	}
	if f.Get("socksproxy", "enabled") == "" {
		f.Set("socksproxy", "enabled", "true")
		changed = true
	}
	if f.Get("addressbook", "defaulturl") == "" {
		f.Set("addressbook", "enabled", "true")
		f.Set("addressbook", "defaulturl", DefaultAddressbookURL)
		changed = true
	}
	if f.Get("addressbook", "subscriptions") == "" {
		f.Set("addressbook", "subscriptions", DefaultSubscriptions)
		changed = true
	}
	if !changed {
		return nil
	}
	return f.Save(dirs.I2PDConf())
}

// HardenContainerBinds keeps management listeners on loopback. HTTP, SOCKS, and
// SAM proxies stay on loopback unless exposeProxies is set.
func HardenContainerBinds(dirs xdg.Dirs, exposeProxies bool) error {
	f, err := iniconf.Load(dirs.I2PDConf())
	if err != nil {
		return err
	}
	changed := false
	force := func(section, key, value string) {
		if f.Get(section, key) != value {
			f.Set(section, key, value)
			changed = true
		}
	}
	force("", "daemon", "false")
	force("", "log", "file")
	force("", "logfile", dirs.I2PDLog())
	force("", "pidfile", dirs.PIDFile())
	force("", "tunconf", dirs.TunnelsConf())
	proxyAddr := "127.0.0.1"
	if exposeProxies {
		proxyAddr = "0.0.0.0"
	}
	force("http", "address", "127.0.0.1")
	force("httpproxy", "address", proxyAddr)
	force("socksproxy", "address", proxyAddr)
	force("sam", "address", proxyAddr)
	force("i2cp", "address", "127.0.0.1")
	force("bob", "address", "127.0.0.1")
	force("i2pcontrol", "enabled", "true")
	force("i2pcontrol", "address", "127.0.0.1")
	if f.Get("i2pcontrol", "password") == "" || f.Get("i2pcontrol", "password") == "itoopie" {
		f.Set("i2pcontrol", "password", RandomPassword())
		changed = true
	}
	if f.Get("httpproxy", "enabled") == "" {
		f.Set("httpproxy", "enabled", "true")
		changed = true
	}
	if f.Get("socksproxy", "enabled") == "" {
		f.Set("socksproxy", "enabled", "true")
		changed = true
	}
	if port := strings.TrimSpace(os.Getenv("WHY2P_I2PD_PORT")); port != "" && f.Get("", "port") == "" {
		f.Set("", "port", port)
		changed = true
	}
	if f.Get("addressbook", "defaulturl") == "" {
		f.Set("addressbook", "enabled", "true")
		f.Set("addressbook", "defaulturl", DefaultAddressbookURL)
		changed = true
	}
	if f.Get("addressbook", "subscriptions") == "" {
		f.Set("addressbook", "subscriptions", DefaultSubscriptions)
		changed = true
	}
	if !changed {
		return nil
	}
	return f.Save(dirs.I2PDConf())
}
