package browser

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
)

type LaunchRequest struct {
	BrowserID   string
	ProfileRoot string
	URL         string
	HTTPPort    int
	PACURL      string
}

func Launch(req LaunchRequest) error {
	b, ok := Find(req.BrowserID)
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
	if err := os.MkdirAll(profile, 0o700); err != nil {
		return err
	}

	var cmd *exec.Cmd
	switch b.Kind {
	case KindFirefox:
		if err := os.WriteFile(filepath.Join(profile, "user.js"), []byte(FirefoxUserJS(req.HTTPPort)), 0o600); err != nil {
			return err
		}
		args := []string{"--profile", profile, "--no-remote", req.URL}
		cmd = commandFor(b, args)
	case KindChromium:
		proxy := fmt.Sprintf("http://127.0.0.1:%d", req.HTTPPort)
		args := []string{
			"--user-data-dir=" + profile,
			"--proxy-server=" + proxy,
			"--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1",
			"--disable-webrtc",
			"--force-webrtc-ip-handling-policy=disable_non_proxied_udp",
			"--no-first-run",
			"--no-default-browser-check",
			req.URL,
		}
		if req.PACURL != "" {
			args = append([]string{"--proxy-pac-url=" + req.PACURL}, args...)
		}
		cmd = commandFor(b, args)
	default:
		return fmt.Errorf("unsupported browser kind")
	}
	cmd.Stdout = nil
	cmd.Stderr = nil
	if err := cmd.Start(); err != nil {
		return err
	}
	go func() { _ = cmd.Wait() }()
	return nil
}

func commandFor(b Browser, args []string) *exec.Cmd {
	if b.Path != "" {
		return exec.Command(b.Path, args...)
	}
	fpArgs := append([]string{"run", b.Flatpak}, args...)
	return exec.Command("flatpak", fpArgs...)
}
