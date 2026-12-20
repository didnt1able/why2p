package browser

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

type Kind string

const (
	KindFirefox  Kind = "firefox"
	KindChromium Kind = "chromium"
)

type Browser struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Kind     Kind   `json:"kind"`
	Path     string `json:"path,omitempty"`
	Flatpak  string `json:"flatpak,omitempty"`
	Available bool  `json:"available"`
}

type candidate struct {
	id, name string
	kind     Kind
	bins     []string
	flatpak  string
}

var candidates = []candidate{
	{id: "firefox", name: "Firefox", kind: KindFirefox, bins: []string{"firefox", "firefox-esr"}, flatpak: "org.mozilla.firefox"},
	{id: "librewolf", name: "LibreWolf", kind: KindFirefox, bins: []string{"librewolf"}, flatpak: "io.gitlab.librewolf-community"},
	{id: "floorp", name: "Floorp", kind: KindFirefox, bins: []string{"floorp"}, flatpak: "one.ablaze.floorp"},
	{id: "brave", name: "Brave", kind: KindChromium, bins: []string{"brave-browser", "brave"}, flatpak: "com.brave.Browser"},
	{id: "chromium", name: "Chromium", kind: KindChromium, bins: []string{"chromium", "chromium-browser"}, flatpak: "org.chromium.Chromium"},
	{id: "chrome", name: "Google Chrome", kind: KindChromium, bins: []string{"google-chrome", "google-chrome-stable"}},
}

func Detect() []Browser {
	var out []Browser
	for _, c := range candidates {
		b := Browser{ID: c.id, Name: c.name, Kind: c.kind, Flatpak: c.flatpak}
		for _, bin := range c.bins {
			if p, err := exec.LookPath(bin); err == nil {
				b.Path = p
				b.Available = true
				break
			}
		}
		if !b.Available && c.flatpak != "" && flatpakInstalled(c.flatpak) {
			b.Available = true
		}
		if b.Available {
			out = append(out, b)
		}
	}
	return out
}

func flatpakInstalled(id string) bool {
	if _, err := exec.LookPath("flatpak"); err != nil {
		return false
	}
	cmd := exec.Command("flatpak", "info", id)
	cmd.Env = os.Environ()
	return cmd.Run() == nil
}

func Find(id string) (Browser, bool) {
	for _, b := range Detect() {
		if b.ID == id {
			return b, true
		}
	}
	list := Detect()
	if id == "" && len(list) > 0 {
		return list[0], true
	}
	return Browser{}, false
}

func ProfileDir(root, browserID string) string {
	return filepath.Join(root, browserID)
}

func FirefoxUserJS(httpPort int) string {
	return strings.Join([]string{
		`user_pref("network.proxy.type", 1);`,
		`user_pref("network.proxy.http", "127.0.0.1");`,
		`user_pref("network.proxy.http_port", ` + itoa(httpPort) + `);`,
		`user_pref("network.proxy.ssl", "127.0.0.1");`,
		`user_pref("network.proxy.ssl_port", ` + itoa(httpPort) + `);`,
		`user_pref("network.proxy.share_proxy_settings", true);`,
		`user_pref("network.proxy.socks_remote_dns", true);`,
		`user_pref("network.proxy.no_proxies_on", "");`,
		`user_pref("network.dns.disablePrefetch", true);`,
		`user_pref("network.prefetch-next", false);`,
		`user_pref("media.peerconnection.enabled", false);`,
		`user_pref("media.peerconnection.ice.default_address_only", true);`,
		`user_pref("media.peerconnection.ice.no_host", true);`,
		`user_pref("network.trr.mode", 5);`,
		`user_pref("browser.safebrowsing.malware.enabled", false);`,
		`user_pref("browser.safebrowsing.phishing.enabled", false);`,
		`user_pref("geo.enabled", false);`,
		"",
	}, "\n")
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	var buf [12]byte
	i := len(buf)
	for n > 0 {
		i--
		buf[i] = byte('0' + n%10)
		n /= 10
	}
	return string(buf[i:])
}
