package browser

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestFirefoxUserJS(t *testing.T) {
	js := FirefoxUserJS(4444, "")
	for _, want := range []string{
		`network.proxy.type", 1`,
		`network.proxy.http", "127.0.0.1"`,
		`network.proxy.http_port", 4444`,
		`network.proxy.ssl_port", 4444`,
		`network.proxy.socks_remote_dns", true`,
		`media.peerconnection.enabled", false`,
		`keyword.enabled", false`,
		`browser.fixup.alternate.enabled", false`,
	} {
		if !strings.Contains(js, want) {
			t.Fatalf("missing %s in\n%s", want, js)
		}
	}
}

func TestFirefoxUserJSPAC(t *testing.T) {
	js := FirefoxUserJS(4444, "http://127.0.0.1:18080/proxy.pac")
	for _, want := range []string{
		`network.proxy.type", 2`,
		`network.proxy.autoconfig_url", "http://127.0.0.1:18080/proxy.pac"`,
		`keyword.enabled", false`,
		`browser.fixup.alternate.enabled", false`,
	} {
		if !strings.Contains(js, want) {
			t.Fatalf("missing %s in\n%s", want, js)
		}
	}
	if strings.Contains(js, `network.proxy.type", 1`) {
		t.Fatalf("PAC mode should not keep manual proxy type:\n%s", js)
	}
}

func TestBuiltinCandidatesIncludeExpandedBrowsers(t *testing.T) {
	want := map[string]candidate{
		"firefox":            {flatpak: "org.mozilla.firefox"},
		"librewolf":          {flatpak: "io.gitlab.librewolf-community"},
		"floorp":             {flatpak: "one.ablaze.floorp"},
		"zen":                {flatpak: "app.zen_browser.zen"},
		"waterfox":           {flatpak: "net.waterfox.waterfox"},
		"mullvad-browser":    {flatpak: "net.mullvad.MullvadBrowser"},
		"brave":              {flatpak: "com.brave.Browser"},
		"chromium":           {flatpak: "org.chromium.Chromium"},
		"chrome":             {flatpak: "com.google.Chrome"},
		"ungoogled-chromium": {flatpak: "io.github.ungoogled_software.ungoogled_chromium"},
		"vivaldi":            {flatpak: "com.vivaldi.Vivaldi"},
		"opera":              {flatpak: "com.opera.Opera"},
		"edge":               {flatpak: "com.microsoft.Edge"},
		"qutebrowser":        {flatpak: "org.qutebrowser.qutebrowser"},
		"epiphany":           {flatpak: "org.gnome.Epiphany"},
	}
	got := map[string]candidate{}
	for _, c := range candidates {
		got[c.id] = c
	}
	for id, expect := range want {
		c, ok := got[id]
		if !ok {
			t.Fatalf("missing candidate %s", id)
		}
		if c.flatpak != expect.flatpak {
			t.Fatalf("%s flatpak = %s, want %s", id, c.flatpak, expect.flatpak)
		}
	}
	if len(candidates) < 15 {
		t.Fatalf("expected expanded candidate list, got %d", len(candidates))
	}
}

func TestFlatpakFilesystemArg(t *testing.T) {
	profile := "/tmp/i2pd-ephemeral-test"
	b := Browser{ID: "firefox", Name: "Firefox", Kind: KindFirefox, Flatpak: "org.mozilla.firefox"}
	prepared := PrepareLaunch(b, LaunchRequest{HTTPPort: 4444, URL: "http://reg.i2p/"}, profile)
	if prepared.Name != "flatpak" {
		t.Fatalf("name = %s", prepared.Name)
	}
	if len(prepared.Args) < 3 {
		t.Fatalf("args = %v", prepared.Args)
	}
	if prepared.Args[0] != "run" {
		t.Fatalf("expected flatpak run, got %v", prepared.Args)
	}
	if prepared.Args[1] != "--filesystem="+profile+":rw" {
		t.Fatalf("filesystem arg = %s", prepared.Args[1])
	}
	if prepared.Args[2] != "org.mozilla.firefox" {
		t.Fatalf("app id should follow filesystem grant, got %v", prepared.Args)
	}
}

func TestChromiumPACDoesNotPassProxyServer(t *testing.T) {
	req := LaunchRequest{
		HTTPPort: 4444,
		PACURL:   "http://127.0.0.1:18080/proxy.pac",
		URL:      "http://reg.i2p/",
	}
	args := ChromiumArgs("/tmp/profile", req)
	joined := strings.Join(args, " ")
	if !strings.Contains(joined, "--proxy-pac-url=http://127.0.0.1:18080/proxy.pac") {
		t.Fatalf("missing PAC flag: %v", args)
	}
	if strings.Contains(joined, "--proxy-server=") {
		t.Fatalf("PAC mode must not also pass --proxy-server: %v", args)
	}

	direct := ChromiumArgs("/tmp/profile", LaunchRequest{HTTPPort: 4444, URL: "http://reg.i2p/"})
	joined = strings.Join(direct, " ")
	if !strings.Contains(joined, "--proxy-server=http://127.0.0.1:4444") {
		t.Fatalf("direct mode missing proxy-server: %v", direct)
	}
	if strings.Contains(joined, "--proxy-pac-url=") {
		t.Fatalf("direct mode should not pass PAC: %v", direct)
	}
}

func TestQutebrowserAndGenericLaunch(t *testing.T) {
	qute := Browser{ID: "qutebrowser", Name: "qutebrowser", Kind: KindGeneric, Path: "/usr/bin/qutebrowser"}
	prepared := PrepareLaunch(qute, LaunchRequest{HTTPPort: 4444, URL: "http://reg.i2p/"}, "/tmp/qute-profile")
	joined := strings.Join(prepared.Args, " ")
	for _, want := range []string{"--basedir", "/tmp/qute-profile", "-s", "content.proxy", "http://127.0.0.1:4444"} {
		if !strings.Contains(joined, want) {
			t.Fatalf("missing %s in %v", want, prepared.Args)
		}
	}
	env := envMap(prepared.Env)
	for _, key := range []string{"HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy"} {
		if env[key] != "http://127.0.0.1:4444" {
			t.Fatalf("%s = %s", key, env[key])
		}
	}
	if env["NO_PROXY"] != "127.0.0.1,localhost" {
		t.Fatalf("NO_PROXY = %s", env["NO_PROXY"])
	}

	epi := Browser{ID: "epiphany", Name: "GNOME Web", Kind: KindGeneric, Flatpak: "org.gnome.Epiphany"}
	prepared = PrepareLaunch(epi, LaunchRequest{HTTPPort: 4444, URL: "http://reg.i2p/"}, "/var/lib/i2p/profile")
	if prepared.Name != "flatpak" {
		t.Fatalf("epiphany should launch via flatpak, got %s", prepared.Name)
	}
	joined = strings.Join(prepared.Args, " ")
	if !strings.Contains(joined, "--filesystem=/var/lib/i2p/profile:rw") {
		t.Fatalf("missing filesystem grant: %v", prepared.Args)
	}
	if !strings.Contains(joined, "--env=HTTP_PROXY=http://127.0.0.1:4444") {
		t.Fatalf("flatpak generic launch should pass proxy env: %v", prepared.Args)
	}
	if strings.Contains(joined, "content.proxy") {
		t.Fatalf("epiphany should not get qutebrowser proxy flags: %v", prepared.Args)
	}
}

func TestGenericLaunchArgsStayUnenforced(t *testing.T) {
	epi := Browser{ID: "epiphany", Name: "GNOME Web", Kind: KindGeneric, Path: "/usr/bin/epiphany"}
	prepared := PrepareLaunch(epi, LaunchRequest{HTTPPort: 4444, URL: "http://reg.i2p/"}, "/tmp/epi-profile")
	if len(prepared.Args) != 1 || prepared.Args[0] != "http://reg.i2p/" {
		t.Fatalf("epiphany args = %v", prepared.Args)
	}
	env := envMap(prepared.Env)
	if env["HTTP_PROXY"] != "http://127.0.0.1:4444" {
		t.Fatalf("HTTP_PROXY = %s", env["HTTP_PROXY"])
	}
}

func TestParseDesktopFileAndDiscovery(t *testing.T) {
	dir := t.TempDir()
	writeDesktop(t, dir, "falkon.desktop", `[Desktop Entry]
Name=Falkon
Exec=falkon %u
TryExec=falkon
Categories=Qt;Network;WebBrowser;
`)
	writeDesktop(t, dir, "hidden.desktop", `[Desktop Entry]
Name=Hidden Browser
Exec=hidden-browser
Categories=WebBrowser;
NoDisplay=true
`)
	writeDesktop(t, dir, "files.desktop", `[Desktop Entry]
Name=Files
Exec=nautilus
Categories=FileManager;
`)
	writeDesktop(t, dir, "firefox.desktop", `[Desktop Entry]
Name=Firefox
Exec=/usr/bin/flatpak run --branch=stable --command=firefox org.mozilla.firefox
Categories=Network;WebBrowser;
X-Flatpak=org.mozilla.firefox
`)

	entry, ok := ParseDesktopFile(filepath.Join(dir, "falkon.desktop"))
	if !ok || entry.Name != "Falkon" || entry.Binary != "falkon" {
		t.Fatalf("falkon parse = %+v ok=%v", entry, ok)
	}
	if _, ok := ParseDesktopFile(filepath.Join(dir, "hidden.desktop")); ok {
		t.Fatal("NoDisplay entries should be ignored")
	}
	if _, ok := ParseDesktopFile(filepath.Join(dir, "files.desktop")); ok {
		t.Fatal("non-browser entries should be ignored")
	}
	ff, ok := ParseDesktopFile(filepath.Join(dir, "firefox.desktop"))
	if !ok || ff.Flatpak != "org.mozilla.firefox" {
		t.Fatalf("flatpak desktop parse = %+v ok=%v", ff, ok)
	}

	bin := filepath.Join(dir, "falkon")
	if err := os.WriteFile(bin, []byte("#!/bin/sh\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	d := Detector{
		LookPath: func(name string) (string, error) {
			if name == "falkon" {
				return bin, nil
			}
			return "", exec.ErrNotFound
		},
		FlatpakInstalled: func(id string) bool { return id == "org.mozilla.firefox" },
		DesktopDirs:      []string{dir},
	}
	got := d.Detect()
	var names []string
	sources := map[string]string{}
	for _, b := range got {
		names = append(names, b.ID+":"+b.Source+":"+string(b.Kind))
		sources[b.ID] = b.Source
	}
	if sources["firefox"] != SourceFlatpak && sources["firefox"] != SourceDesktop {
		t.Fatalf("firefox not detected from desktop/flatpak: %v", names)
	}
	foundFalkon := false
	for _, b := range got {
		if b.Name == "Falkon" {
			foundFalkon = true
			if b.Source != SourceDesktop {
				t.Fatalf("falkon source = %s", b.Source)
			}
			if b.Kind != KindGeneric {
				t.Fatalf("falkon kind = %s", b.Kind)
			}
		}
		if b.Name == "Hidden Browser" || b.Name == "Files" {
			t.Fatalf("unexpected browser %+v", b)
		}
	}
	if !foundFalkon {
		t.Fatalf("discovered Falkon missing: %v", names)
	}
}

func TestClassifyKind(t *testing.T) {
	if ClassifyKind("firefox", "", "Firefox") != KindFirefox {
		t.Fatal("firefox")
	}
	if ClassifyKind("brave-browser", "com.brave.Browser", "Brave") != KindChromium {
		t.Fatal("brave")
	}
	if ClassifyKind("epiphany", "org.gnome.Epiphany", "GNOME Web") != KindGeneric {
		t.Fatal("epiphany")
	}
	if ClassifyKind("zen-browser", "app.zen_browser.zen", "Zen Browser") != KindFirefox {
		t.Fatal("zen")
	}
}

func TestCustomBrowserPersistenceAndDetect(t *testing.T) {
	dir := t.TempDir()
	bin := filepath.Join(dir, "my-browser")
	if err := os.WriteFile(bin, []byte("#!/bin/sh\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	store := filepath.Join(dir, "browsers.json")
	saved, list, err := UpsertCustom(store, CustomBrowser{
		Name:      "Lab Browser",
		Path:      bin,
		Kind:      KindChromium,
		ExtraArgs: []string{"--foo"},
	})
	if err != nil {
		t.Fatal(err)
	}
	if saved.ID != "custom-lab-browser" {
		t.Fatalf("id = %s", saved.ID)
	}
	if len(list) != 1 {
		t.Fatalf("list = %+v", list)
	}

	loaded, err := LoadCustom(store)
	if err != nil {
		t.Fatal(err)
	}
	if len(loaded) != 1 || loaded[0].Path != bin {
		t.Fatalf("loaded = %+v", loaded)
	}

	d := Detector{
		LookPath:         func(string) (string, error) { return "", exec.ErrNotFound },
		FlatpakInstalled: func(string) bool { return false },
		DesktopDirs:      []string{},
		Custom:           loaded,
	}
	got := d.Detect()
	if len(got) != 1 || got[0].Source != SourceCustom || got[0].Kind != KindChromium {
		t.Fatalf("detect custom = %+v", got)
	}

	saved.Name = "Lab Browser Edited"
	if _, _, err := UpsertCustom(store, saved); err != nil {
		t.Fatal(err)
	}
	loaded, _ = LoadCustom(store)
	if loaded[0].Name != "Lab Browser Edited" {
		t.Fatalf("edit failed: %+v", loaded)
	}

	if _, err := RemoveCustom(store, saved.ID); err != nil {
		t.Fatal(err)
	}
	loaded, _ = LoadCustom(store)
	if len(loaded) != 0 {
		t.Fatalf("remove failed: %+v", loaded)
	}
}

func TestPreferredIDUsesSavedWhenRequestEmpty(t *testing.T) {
	if got := PreferredID("zen", "firefox"); got != "zen" {
		t.Fatalf("requested = %q", got)
	}
	if got := PreferredID("", " custom-nyxt "); got != "custom-nyxt" {
		t.Fatalf("saved = %q", got)
	}
	if got := PreferredID("  ", "brave"); got != "brave" {
		t.Fatalf("blank request = %q", got)
	}
}

func TestCustomBrowserValidation(t *testing.T) {
	if _, err := NormalizeCustom(CustomBrowser{Name: "Bad", Path: "relative-bin", Kind: KindGeneric}); err == nil {
		t.Fatal("relative path should fail")
	}
	if _, err := NormalizeCustom(CustomBrowser{Name: "Bad", Flatpak: "not a valid id", Kind: KindGeneric}); err == nil {
		t.Fatal("invalid flatpak id should fail")
	}
	if _, err := NormalizeCustom(CustomBrowser{Name: "Bad\nName", Path: "/bin/true", Kind: KindGeneric}); err == nil {
		t.Fatal("control chars in name should fail")
	}
	if _, err := NormalizeCustom(CustomBrowser{Name: "Ok", Path: "/bin/true", Kind: "netscape"}); err == nil {
		t.Fatal("unknown kind should fail")
	}
	got, err := NormalizeCustom(CustomBrowser{Name: "Chrome Flatpak", Path: "com.google.Chrome", Kind: KindChromium})
	if err != nil {
		t.Fatal(err)
	}
	if got.Flatpak != "com.google.Chrome" || got.Path != "" {
		t.Fatalf("flatpak target parse = %+v", got)
	}
}

func TestDetectNativeBeatsDesktopDuplicate(t *testing.T) {
	dir := t.TempDir()
	writeDesktop(t, dir, "firefox.desktop", `[Desktop Entry]
Name=Firefox
Exec=firefox %u
Categories=WebBrowser;
`)
	d := Detector{
		LookPath: func(name string) (string, error) {
			if name == "firefox" {
				return "/usr/bin/firefox", nil
			}
			return "", exec.ErrNotFound
		},
		FlatpakInstalled: func(string) bool { return false },
		DesktopDirs:      []string{dir},
	}
	got := d.Detect()
	count := 0
	for _, b := range got {
		if b.ID == "firefox" || normalizeName(b.Name) == "firefox" {
			count++
			if b.Source != SourceNative {
				t.Fatalf("source = %s", b.Source)
			}
		}
	}
	if count != 1 {
		t.Fatalf("expected one firefox entry, got %+v", got)
	}
}

func writeDesktop(t *testing.T, dir, name, body string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(dir, name), []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func envMap(env []string) map[string]string {
	out := map[string]string{}
	for _, item := range env {
		key, val, ok := strings.Cut(item, "=")
		if ok {
			out[key] = val
		}
	}
	return out
}
