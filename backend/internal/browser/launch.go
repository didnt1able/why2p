package browser

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

type LaunchRequest struct {
	BrowserID   string
	ProfileRoot string
	URL         string
	HTTPPort    int
	PACURL      string
	Ephemeral   bool
	Custom      []CustomBrowser
}

type PreparedLaunch struct {
	Browser Browser
	Profile string
	Name    string
	Args    []string
	Env     []string
}

func Launch(req LaunchRequest) error {
	b, ok := FindWithCustom(req.BrowserID, req.Custom)
	if !ok {
		return fmt.Errorf("no supported browser found")
	}
	if req.URL == "" {
		req.URL = "http://reg.i2p/"
	}
	if req.HTTPPort == 0 {
		req.HTTPPort = 4444
	}
	profile := ProfileDir(req.ProfileRoot, b.ID)
	if req.Ephemeral {
		tmp, err := os.MkdirTemp("", "i2pd-ephemeral-*")
		if err != nil {
			return err
		}
		profile = tmp
	}
	if err := os.MkdirAll(profile, 0o700); err != nil {
		return err
	}

	if b.Kind == KindFirefox {
		if err := os.WriteFile(filepath.Join(profile, "user.js"), []byte(FirefoxUserJS(req.HTTPPort, req.PACURL)), 0o600); err != nil {
			return err
		}
	}

	prepared := PrepareLaunch(b, req, profile)
	cmd := exec.Command(prepared.Name, prepared.Args...)
	if len(prepared.Env) > 0 {
		cmd.Env = prepared.Env
	}
	cmd.Stdout = nil
	cmd.Stderr = nil
	if err := cmd.Start(); err != nil {
		if req.Ephemeral {
			_ = os.RemoveAll(profile)
		}
		return err
	}
	go func() {
		_ = cmd.Wait()
		if req.Ephemeral {
			_ = os.RemoveAll(profile)
		}
	}()
	return nil
}

func PrepareLaunch(b Browser, req LaunchRequest, profile string) PreparedLaunch {
	if req.URL == "" {
		req.URL = "http://reg.i2p/"
	}
	if req.HTTPPort == 0 {
		req.HTTPPort = 4444
	}
	var args []string
	var env []string
	switch b.Kind {
	case KindFirefox:
		args = []string{"--profile", profile, "--no-remote", req.URL}
	case KindChromium:
		args = ChromiumArgs(profile, req)
	default:
		args = GenericArgs(b, profile, req)
		env = ProxyEnviron(req.HTTPPort)
	}
	if len(b.ExtraArgs) > 0 {
		args = insertBeforeURL(args, b.ExtraArgs, req.URL)
	}
	name, cmdArgs := commandArgs(b, profile, args, req)
	return PreparedLaunch{Browser: b, Profile: profile, Name: name, Args: cmdArgs, Env: env}
}

func ChromiumArgs(profile string, req LaunchRequest) []string {
	args := []string{"--user-data-dir=" + profile}
	if req.PACURL != "" {
		args = append(args, "--proxy-pac-url="+req.PACURL)
	} else {
		proxy := fmt.Sprintf("http://127.0.0.1:%d", req.HTTPPort)
		args = append(args, "--proxy-server="+proxy)
	}
	args = append(args,
		"--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1",
		"--disable-webrtc",
		"--force-webrtc-ip-handling-policy=disable_non_proxied_udp",
		"--no-first-run",
		"--no-default-browser-check",
		req.URL,
	)
	return args
}

func GenericArgs(b Browser, profile string, req LaunchRequest) []string {
	if isQutebrowser(b) {
		proxy := fmt.Sprintf("http://127.0.0.1:%d", req.HTTPPort)
		return []string{
			"--basedir", profile,
			"-s", "content.proxy", proxy,
			req.URL,
		}
	}
	return []string{req.URL}
}

func isQutebrowser(b Browser) bool {
	if strings.EqualFold(b.ID, "qutebrowser") || strings.Contains(strings.ToLower(b.ID), "qutebrowser") {
		return true
	}
	base := strings.ToLower(filepath.Base(b.Path))
	if base == "qutebrowser" {
		return true
	}
	if strings.EqualFold(b.Flatpak, "org.qutebrowser.qutebrowser") {
		return true
	}
	return strings.Contains(strings.ToLower(b.Name), "qutebrowser")
}

func ProxyEnviron(httpPort int) []string {
	proxy := fmt.Sprintf("http://127.0.0.1:%d", httpPort)
	return setEnv(os.Environ(), map[string]string{
		"HTTP_PROXY":  proxy,
		"HTTPS_PROXY": proxy,
		"http_proxy":  proxy,
		"https_proxy": proxy,
		"NO_PROXY":    "127.0.0.1,localhost",
		"no_proxy":    "127.0.0.1,localhost",
	})
}

func commandArgs(b Browser, profile string, args []string, req LaunchRequest) (string, []string) {
	if b.Path != "" {
		return b.Path, args
	}
	fp := []string{"run", "--filesystem=" + profile + ":rw"}
	if b.Kind == KindGeneric || b.Kind == "" {
		proxy := fmt.Sprintf("http://127.0.0.1:%d", req.HTTPPort)
		fp = append(fp,
			"--env=HTTP_PROXY="+proxy,
			"--env=HTTPS_PROXY="+proxy,
			"--env=http_proxy="+proxy,
			"--env=https_proxy="+proxy,
			"--env=NO_PROXY=127.0.0.1,localhost",
			"--env=no_proxy=127.0.0.1,localhost",
		)
	}
	fp = append(fp, b.Flatpak)
	fp = append(fp, args...)
	return "flatpak", fp
}

func insertBeforeURL(args, extra []string, url string) []string {
	if len(args) == 0 {
		return append(append([]string{}, extra...), url)
	}
	if url != "" && args[len(args)-1] == url {
		out := append([]string{}, args[:len(args)-1]...)
		out = append(out, extra...)
		out = append(out, url)
		return out
	}
	return append(append([]string{}, args...), extra...)
}

func setEnv(base []string, kv map[string]string) []string {
	seen := map[string]bool{}
	out := make([]string, 0, len(base)+len(kv))
	for _, item := range base {
		key, _, ok := strings.Cut(item, "=")
		if !ok {
			out = append(out, item)
			continue
		}
		if val, exists := kv[key]; exists {
			out = append(out, key+"="+val)
			seen[key] = true
			continue
		}
		out = append(out, item)
	}
	for key, val := range kv {
		if !seen[key] {
			out = append(out, key+"="+val)
		}
	}
	return out
}
