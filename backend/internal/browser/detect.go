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
	KindGeneric  Kind = "generic"
)

const (
	SourceNative  = "native"
	SourceFlatpak = "flatpak"
	SourceDesktop = "desktop"
	SourceCustom  = "custom"
)

type Browser struct {
	ID        string   `json:"id"`
	Name      string   `json:"name"`
	Kind      Kind     `json:"kind"`
	Path      string   `json:"path,omitempty"`
	Flatpak   string   `json:"flatpak,omitempty"`
	Available bool     `json:"available"`
	Source    string   `json:"source,omitempty"`
	ExtraArgs []string `json:"extraArgs,omitempty"`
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
	{id: "zen", name: "Zen Browser", kind: KindFirefox, bins: []string{"zen-browser", "zen"}, flatpak: "app.zen_browser.zen"},
	{id: "waterfox", name: "Waterfox", kind: KindFirefox, bins: []string{"waterfox"}, flatpak: "net.waterfox.waterfox"},
	{id: "mullvad-browser", name: "Mullvad Browser", kind: KindFirefox, bins: []string{"mullvad-browser"}, flatpak: "net.mullvad.MullvadBrowser"},
	{id: "brave", name: "Brave", kind: KindChromium, bins: []string{"brave-browser", "brave"}, flatpak: "com.brave.Browser"},
	{id: "chromium", name: "Chromium", kind: KindChromium, bins: []string{"chromium", "chromium-browser"}, flatpak: "org.chromium.Chromium"},
	{id: "chrome", name: "Google Chrome", kind: KindChromium, bins: []string{"google-chrome", "google-chrome-stable"}, flatpak: "com.google.Chrome"},
	{id: "ungoogled-chromium", name: "Ungoogled Chromium", kind: KindChromium, bins: []string{"ungoogled-chromium"}, flatpak: "io.github.ungoogled_software.ungoogled_chromium"},
	{id: "vivaldi", name: "Vivaldi", kind: KindChromium, bins: []string{"vivaldi", "vivaldi-stable"}, flatpak: "com.vivaldi.Vivaldi"},
	{id: "opera", name: "Opera", kind: KindChromium, bins: []string{"opera"}, flatpak: "com.opera.Opera"},
	{id: "edge", name: "Microsoft Edge", kind: KindChromium, bins: []string{"microsoft-edge", "microsoft-edge-stable"}, flatpak: "com.microsoft.Edge"},
	{id: "qutebrowser", name: "qutebrowser", kind: KindGeneric, bins: []string{"qutebrowser"}, flatpak: "org.qutebrowser.qutebrowser"},
	{id: "epiphany", name: "GNOME Web", kind: KindGeneric, bins: []string{"epiphany"}, flatpak: "org.gnome.Epiphany"},
}

// Detector finds installed browsers. Nil function fields use the host defaults.
type Detector struct {
	LookPath         func(string) (string, error)
	FlatpakInstalled func(string) bool
	DesktopDirs      []string
	Custom           []CustomBrowser
}

func Detect() []Browser {
	return SystemDetector(nil).Detect()
}

func DetectWithCustom(custom []CustomBrowser) []Browser {
	return SystemDetector(custom).Detect()
}

func SystemDetector(custom []CustomBrowser) Detector {
	return Detector{
		LookPath:         exec.LookPath,
		FlatpakInstalled: flatpakInstalled,
		DesktopDirs:      DefaultDesktopDirs(),
		Custom:           custom,
	}
}

func (d Detector) lookPath(bin string) (string, error) {
	if d.LookPath != nil {
		return d.LookPath(bin)
	}
	return exec.LookPath(bin)
}

func (d Detector) hasFlatpak(id string) bool {
	if id == "" {
		return false
	}
	if d.FlatpakInstalled != nil {
		return d.FlatpakInstalled(id)
	}
	return flatpakInstalled(id)
}

func (d Detector) Detect() []Browser {
	desktop := d.scanDesktop()
	seen := map[string]bool{}
	var out []Browser

	for _, c := range candidates {
		b := Browser{ID: c.id, Name: c.name, Kind: c.kind, Flatpak: c.flatpak}
		for _, bin := range c.bins {
			if p, err := d.lookPath(bin); err == nil {
				b.Path = p
				b.Available = true
				b.Source = SourceNative
				break
			}
		}
		if !b.Available && c.flatpak != "" && d.hasFlatpak(c.flatpak) {
			b.Available = true
			b.Source = SourceFlatpak
		}
		if !b.Available {
			if entry, ok := matchDesktop(c, desktop); ok {
				if entry.Flatpak != "" {
					b.Flatpak = entry.Flatpak
				}
				if entry.Binary != "" {
					if p, err := d.resolveBinary(entry.Binary); err == nil {
						b.Path = p
					} else if filepath.IsAbs(entry.Binary) && isExecutable(entry.Binary) {
						b.Path = entry.Binary
					}
				}
				if b.Path != "" || (b.Flatpak != "" && (d.hasFlatpak(b.Flatpak) || entry.Path != "")) {
					b.Available = true
					b.Source = SourceDesktop
				}
			}
		}
		if b.Available {
			out = append(out, b)
			seen[c.id] = true
			markSeen(seen, b)
		}
	}

	for _, entry := range desktop {
		if desktopTaken(seen, entry) {
			continue
		}
		b := browserFromDesktop(d, entry)
		if !b.Available {
			continue
		}
		if seen[b.ID] {
			b.ID = "desktop-" + b.ID
		}
		if seen[b.ID] {
			continue
		}
		out = append(out, b)
		seen[b.ID] = true
		markSeen(seen, b)
	}

	for _, custom := range d.Custom {
		b := Browser{
			ID:        custom.ID,
			Name:      custom.Name,
			Kind:      custom.Kind,
			Path:      custom.Path,
			Flatpak:   custom.Flatpak,
			Source:    SourceCustom,
			ExtraArgs: append([]string(nil), custom.ExtraArgs...),
		}
		if custom.Path != "" {
			if p, err := d.resolveBinary(custom.Path); err == nil {
				b.Path = p
				b.Available = true
			}
		}
		if !b.Available && custom.Flatpak != "" && d.hasFlatpak(custom.Flatpak) {
			b.Available = true
		}
		if b.Available {
			out = append(out, b)
		}
	}
	return out
}

func (d Detector) scanDesktop() []desktopEntry {
	dirs := d.DesktopDirs
	if dirs == nil {
		dirs = DefaultDesktopDirs()
	}
	return ScanDesktopBrowsers(dirs)
}

func (d Detector) resolveBinary(bin string) (string, error) {
	if bin == "" {
		return "", os.ErrNotExist
	}
	if filepath.IsAbs(bin) {
		if isExecutable(bin) {
			return bin, nil
		}
		return "", os.ErrNotExist
	}
	return d.lookPath(bin)
}

func matchDesktop(c candidate, entries []desktopEntry) (desktopEntry, bool) {
	for _, entry := range entries {
		if candidateMatches(c, entry) {
			return entry, true
		}
	}
	return desktopEntry{}, false
}

func candidateMatches(c candidate, entry desktopEntry) bool {
	base := strings.ToLower(filepath.Base(entry.Binary))
	base = strings.TrimSuffix(base, ".exe")
	for _, bin := range c.bins {
		if base == bin {
			return true
		}
	}
	if c.flatpak != "" && strings.EqualFold(entry.Flatpak, c.flatpak) {
		return true
	}
	if normalizeName(entry.Name) == normalizeName(c.name) {
		return true
	}
	if normalizeName(entry.ID) == normalizeName(c.id) || normalizeName(entry.ID) == normalizeName(c.name) {
		return true
	}
	return false
}

func desktopTaken(seen map[string]bool, entry desktopEntry) bool {
	if entry.Flatpak != "" && seen["fp:"+strings.ToLower(entry.Flatpak)] {
		return true
	}
	base := strings.ToLower(filepath.Base(entry.Binary))
	if base != "" && seen["bin:"+base] {
		return true
	}
	if entry.Name != "" && seen["name:"+normalizeName(entry.Name)] {
		return true
	}
	if entry.ID != "" && seen[strings.ToLower(entry.ID)] {
		return true
	}
	return false
}

func markSeen(seen map[string]bool, b Browser) {
	if b.Flatpak != "" {
		seen["fp:"+strings.ToLower(b.Flatpak)] = true
	}
	if b.Path != "" {
		seen["bin:"+strings.ToLower(filepath.Base(b.Path))] = true
	}
	if b.Name != "" {
		seen["name:"+normalizeName(b.Name)] = true
	}
	for _, c := range candidates {
		if c.id == b.ID {
			for _, bin := range c.bins {
				seen["bin:"+bin] = true
			}
			if c.flatpak != "" {
				seen["fp:"+strings.ToLower(c.flatpak)] = true
			}
			seen["name:"+normalizeName(c.name)] = true
		}
	}
}

func browserFromDesktop(d Detector, entry desktopEntry) Browser {
	id := slugID(entry.ID)
	if id == "" {
		id = slugID(entry.Name)
	}
	kind := ClassifyKind(entry.Binary, entry.Flatpak, entry.Name)
	b := Browser{
		ID:      id,
		Name:    entry.Name,
		Kind:    kind,
		Flatpak: entry.Flatpak,
		Source:  SourceDesktop,
	}
	if b.Name == "" {
		b.Name = entry.ID
	}
	if entry.Flatpak != "" && d.hasFlatpak(entry.Flatpak) {
		b.Available = true
	}
	if entry.Binary != "" {
		if p, err := d.resolveBinary(entry.Binary); err == nil {
			b.Path = p
			b.Available = true
		} else if filepath.IsAbs(entry.Binary) && isExecutable(entry.Binary) {
			b.Path = entry.Binary
			b.Available = true
		}
	}
	if !b.Available && entry.Flatpak != "" {
		// Desktop export exists even when `flatpak info` is unavailable in this environment.
		if _, err := os.Stat(entry.Path); err == nil {
			b.Available = true
		}
	}
	return b
}

func ClassifyKind(binary, flatpak, name string) Kind {
	hay := strings.ToLower(strings.Join([]string{filepath.Base(binary), flatpak, name}, " "))
	firefoxHints := []string{
		"firefox", "librewolf", "floorp", "zen-browser", "zen browser", "waterfox",
		"mullvad", "icecat", "palemoon", "seamonkey", "firedragon", "tor browser",
		"app.zen_browser",
	}
	chromiumHints := []string{
		"chrom", "brave", "vivaldi", "opera", "microsoft-edge", "msedge", "microsoft edge",
		"ungoogled", "iridium", "thorium", "yandex",
	}
	for _, hint := range firefoxHints {
		if strings.Contains(hay, hint) {
			return KindFirefox
		}
	}
	if hasWord(hay, "zen") {
		return KindFirefox
	}
	for _, hint := range chromiumHints {
		if strings.Contains(hay, hint) {
			return KindChromium
		}
	}
	if hasWord(hay, "edge") {
		return KindChromium
	}
	return KindGeneric
}

func hasWord(hay, word string) bool {
	for _, part := range strings.FieldsFunc(hay, func(r rune) bool {
		return r == ' ' || r == '.' || r == '-' || r == '_' || r == '/'
	}) {
		if part == word {
			return true
		}
	}
	return false
}

func normalizeName(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	replacer := strings.NewReplacer(
		"web browser", "",
		"browser", "",
		"stable", "",
		"-", " ",
		"_", " ",
		".", " ",
	)
	s = replacer.Replace(s)
	return strings.Join(strings.Fields(s), " ")
}

func slugID(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	s = strings.TrimSuffix(s, ".desktop")
	var b strings.Builder
	lastDash := false
	for _, r := range s {
		ok := (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9')
		if ok {
			b.WriteRune(r)
			lastDash = false
			continue
		}
		if !lastDash && b.Len() > 0 {
			b.WriteByte('-')
			lastDash = true
		}
	}
	return strings.Trim(b.String(), "-")
}

func isExecutable(path string) bool {
	info, err := os.Stat(path)
	if err != nil || info.IsDir() {
		return false
	}
	return info.Mode()&0o111 != 0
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
	return FindIn(Detect(), id)
}

func FindWithCustom(id string, custom []CustomBrowser) (Browser, bool) {
	return FindIn(DetectWithCustom(custom), id)
}

func FindIn(list []Browser, id string) (Browser, bool) {
	for _, b := range list {
		if b.ID == id {
			return b, true
		}
	}
	if id == "" && len(list) > 0 {
		return list[0], true
	}
	return Browser{}, false
}

// PreferredID returns the requested browser when set, otherwise the saved preference.
func PreferredID(requested, saved string) string {
	requested = strings.TrimSpace(requested)
	if requested != "" {
		return requested
	}
	return strings.TrimSpace(saved)
}

func ProfileDir(root, browserID string) string {
	return filepath.Join(root, browserID)
}

func FirefoxUserJS(httpPort int, pacURL string) string {
	var lines []string
	if pacURL != "" {
		lines = append(lines,
			`user_pref("network.proxy.type", 2);`,
			`user_pref("network.proxy.autoconfig_url", "`+jsEscape(pacURL)+`");`,
		)
	} else {
		lines = append(lines,
			`user_pref("network.proxy.type", 1);`,
			`user_pref("network.proxy.http", "127.0.0.1");`,
			`user_pref("network.proxy.http_port", `+itoa(httpPort)+`);`,
			`user_pref("network.proxy.ssl", "127.0.0.1");`,
			`user_pref("network.proxy.ssl_port", `+itoa(httpPort)+`);`,
			`user_pref("network.proxy.share_proxy_settings", true);`,
		)
	}
	lines = append(lines,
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
		`user_pref("keyword.enabled", false);`,
		`user_pref("browser.fixup.alternate.enabled", false);`,
		"",
	)
	return strings.Join(lines, "\n")
}

func jsEscape(s string) string {
	s = strings.ReplaceAll(s, `\`, `\\`)
	s = strings.ReplaceAll(s, `"`, `\"`)
	return s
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
