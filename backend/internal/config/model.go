package config

import (
	"strconv"
	"strings"

	"i2pd-desktop/backend/internal/iniconf"
)

type RouterConfig struct {
	IfName                   string        `json:"ifname"`
	IfName4                  string        `json:"ifname4"`
	IfName6                  string        `json:"ifname6"`
	Address4                 string        `json:"address4"`
	Address6                 string        `json:"address6"`
	Port                     string        `json:"port"`
	Host                     string        `json:"host"`
	IPv4                     bool          `json:"ipv4"`
	IPv6                     bool          `json:"ipv6"`
	NAT                      bool          `json:"nat"`
	NoTransit                bool          `json:"notransit"`
	Floodfill                bool          `json:"floodfill"`
	Bandwidth                string        `json:"bandwidth"`
	Share                    int           `json:"share"`
	UPNP                     bool          `json:"upnp"`
	LogLevel                 string        `json:"loglevel"`
	HTTPProxy                ServiceConfig `json:"httpproxy"`
	SOCKSProxy               ServiceConfig `json:"socksproxy"`
	SAM                      ServiceConfig `json:"sam"`
	I2CP                     ServiceConfig `json:"i2cp"`
	BOB                      ServiceConfig `json:"bob"`
	I2PControl               ServiceConfig `json:"i2pcontrol"`
	WebConsole               ServiceConfig `json:"webconsole"`
	HTTPOutproxy             string        `json:"httpOutproxy"`
	SOCKSOutproxy            string        `json:"socksOutproxy"`
	SOCKSOutproxyEnabled     bool          `json:"socksOutproxyEnabled"`
	ReseedURLs               string        `json:"reseedUrls"`
	ReseedVerify             bool          `json:"reseedVerify"`
	AddressbookEnabled       bool          `json:"addressbookEnabled"`
	AddressbookDefaultURL    string        `json:"addressbookDefaultUrl"`
	AddressbookSubscriptions string        `json:"addressbookSubscriptions"`
}

type ServiceConfig struct {
	Enabled bool   `json:"enabled"`
	Address string `json:"address"`
	Port    int    `json:"port"`
}

func FromINI(f *iniconf.File) RouterConfig {
	share, _ := strconv.Atoi(f.GetDefault("", "share", "100"))
	return RouterConfig{
		IfName:                   f.Get("", "ifname"),
		IfName4:                  f.Get("", "ifname4"),
		IfName6:                  f.Get("", "ifname6"),
		Address4:                 f.Get("", "address4"),
		Address6:                 f.Get("", "address6"),
		Port:                     f.Get("", "port"),
		Host:                     f.Get("", "host"),
		IPv4:                     f.Bool("", "ipv4", true),
		IPv6:                     f.Bool("", "ipv6", false),
		NAT:                      f.Bool("", "nat", true),
		NoTransit:                f.Bool("", "notransit", false),
		Floodfill:                f.Bool("", "floodfill", false),
		Bandwidth:                f.GetDefault("", "bandwidth", "L"),
		Share:                    share,
		UPNP:                     f.Bool("upnp", "enabled", true),
		LogLevel:                 f.GetDefault("", "loglevel", "info"),
		HTTPProxy:                serviceFrom(f, "httpproxy", true, DefaultHTTPProxyPort),
		SOCKSProxy:               serviceFrom(f, "socksproxy", true, DefaultSOCKSPort),
		SAM:                      serviceFrom(f, "sam", true, DefaultSAMPort),
		I2CP:                     serviceFrom(f, "i2cp", false, DefaultI2CPPort),
		BOB:                      serviceFrom(f, "bob", false, DefaultBOBPort),
		I2PControl:               serviceFrom(f, "i2pcontrol", true, DefaultI2PControlPort),
		WebConsole:               serviceFrom(f, "http", true, DefaultWebConsolePort),
		HTTPOutproxy:             f.Get("httpproxy", "outproxy"),
		SOCKSOutproxy:            f.Get("socksproxy", "outproxy"),
		SOCKSOutproxyEnabled:     f.Bool("socksproxy", "outproxy.enabled", false),
		ReseedURLs:               f.Get("reseed", "urls"),
		ReseedVerify:             f.Bool("reseed", "verify", true),
		AddressbookEnabled:       f.Bool("addressbook", "enabled", true),
		AddressbookDefaultURL:    f.GetDefault("addressbook", "defaulturl", DefaultAddressbookURL),
		AddressbookSubscriptions: f.GetDefault("addressbook", "subscriptions", DefaultSubscriptions),
	}
}

func Apply(f *iniconf.File, cfg RouterConfig) {
	setOrDelete(f, "", "ifname", cfg.IfName)
	setOrDelete(f, "", "ifname4", cfg.IfName4)
	setOrDelete(f, "", "ifname6", cfg.IfName6)
	setOrDelete(f, "", "address4", cfg.Address4)
	setOrDelete(f, "", "address6", cfg.Address6)
	setOrDelete(f, "", "port", cfg.Port)
	setOrDelete(f, "", "host", cfg.Host)
	f.Set("", "ipv4", iniconf.FormatBool(cfg.IPv4))
	f.Set("", "ipv6", iniconf.FormatBool(cfg.IPv6))
	f.Set("", "nat", iniconf.FormatBool(cfg.NAT))
	f.Set("", "notransit", iniconf.FormatBool(cfg.NoTransit))
	f.Set("", "floodfill", iniconf.FormatBool(cfg.Floodfill))
	if cfg.Bandwidth != "" {
		f.Set("", "bandwidth", cfg.Bandwidth)
	}
	if cfg.Share >= 0 && cfg.Share <= 100 {
		f.Set("", "share", strconv.Itoa(cfg.Share))
	}
	if cfg.LogLevel != "" {
		f.Set("", "loglevel", cfg.LogLevel)
	}
	f.Set("upnp", "enabled", iniconf.FormatBool(cfg.UPNP))
	applyService(f, "httpproxy", cfg.HTTPProxy, "127.0.0.1")
	applyService(f, "socksproxy", cfg.SOCKSProxy, "127.0.0.1")
	applyService(f, "sam", cfg.SAM, "127.0.0.1")
	applyService(f, "i2cp", cfg.I2CP, "127.0.0.1")
	applyService(f, "bob", cfg.BOB, "127.0.0.1")
	applyService(f, "i2pcontrol", cfg.I2PControl, "127.0.0.1")
	f.Set("i2pcontrol", "enabled", "true")
	applyService(f, "http", cfg.WebConsole, "127.0.0.1")
	setOrDelete(f, "httpproxy", "outproxy", cfg.HTTPOutproxy)
	setOrDelete(f, "socksproxy", "outproxy", cfg.SOCKSOutproxy)
	f.Set("socksproxy", "outproxy.enabled", iniconf.FormatBool(cfg.SOCKSOutproxyEnabled))
	setOrDelete(f, "reseed", "urls", cfg.ReseedURLs)
	f.Set("reseed", "verify", iniconf.FormatBool(cfg.ReseedVerify))
	f.Set("addressbook", "enabled", iniconf.FormatBool(cfg.AddressbookEnabled))
	if cfg.AddressbookDefaultURL != "" {
		f.Set("addressbook", "defaulturl", cfg.AddressbookDefaultURL)
	}
	f.Set("addressbook", "subscriptions", cfg.AddressbookSubscriptions)
}

func ApplyInterface(f *iniconf.File, ifname, ifname4, ifname6, address4, address6 string) {
	setOrDelete(f, "", "ifname", ifname)
	setOrDelete(f, "", "ifname4", ifname4)
	setOrDelete(f, "", "ifname6", ifname6)
	setOrDelete(f, "", "address4", address4)
	setOrDelete(f, "", "address6", address6)
}

func serviceFrom(f *iniconf.File, section string, enabledDefault bool, portDefault int) ServiceConfig {
	port, err := strconv.Atoi(f.Get(section, "port"))
	if err != nil || port == 0 {
		port = portDefault
	}
	addr := f.GetDefault(section, "address", "127.0.0.1")
	return ServiceConfig{
		Enabled: f.Bool(section, "enabled", enabledDefault),
		Address: addr,
		Port:    port,
	}
}

func applyService(f *iniconf.File, section string, svc ServiceConfig, forceAddr string) {
	f.Set(section, "enabled", iniconf.FormatBool(svc.Enabled))
	addr := forceAddr
	if addr == "" {
		addr = svc.Address
	}
	if addr == "" {
		addr = "127.0.0.1"
	}
	f.Set(section, "address", addr)
	if svc.Port > 0 {
		f.Set(section, "port", strconv.Itoa(svc.Port))
	}
}

func setOrDelete(f *iniconf.File, section, key, value string) {
	value = strings.TrimSpace(value)
	if value == "" {
		f.Delete(section, key)
		return
	}
	f.Set(section, key, value)
}
