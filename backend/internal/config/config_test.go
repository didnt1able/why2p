package config

import (
	"os"
	"path/filepath"
	"testing"

	"i2pd-desktop/backend/internal/iniconf"
	"i2pd-desktop/backend/internal/xdg"
)

func TestDefaultsAndApply(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(dir, "config"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(dir, "data"))
	t.Setenv("XDG_CACHE_HOME", filepath.Join(dir, "cache"))
	dirs, err := xdg.Resolve()
	if err != nil {
		t.Fatal(err)
	}
	if err := EnsureFiles(dirs); err != nil {
		t.Fatal(err)
	}
	f, err := iniconf.Load(dirs.I2PDConf())
	if err != nil {
		t.Fatal(err)
	}
	cfg := FromINI(f)
	if !cfg.HTTPProxy.Enabled || cfg.HTTPProxy.Port != 4444 {
		t.Fatalf("http proxy defaults: %+v", cfg.HTTPProxy)
	}
	if !cfg.SOCKSProxy.Enabled || cfg.SOCKSProxy.Port != 4447 {
		t.Fatalf("socks defaults: %+v", cfg.SOCKSProxy)
	}
	if cfg.HTTPProxy.Address != "127.0.0.1" {
		t.Fatalf("proxy not loopback: %s", cfg.HTTPProxy.Address)
	}
	cfg.IfName = "wg0"
	cfg.Bandwidth = "O"
	cfg.NoTransit = true
	Apply(f, cfg)
	if err := f.Save(dirs.I2PDConf()); err != nil {
		t.Fatal(err)
	}
	f2, _ := iniconf.Load(dirs.I2PDConf())
	got := FromINI(f2)
	if got.IfName != "wg0" || got.Bandwidth != "O" || !got.NoTransit {
		t.Fatalf("apply failed: %+v", got)
	}
}

func TestHardenRewritesPublicBind(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(dir, "config"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(dir, "data"))
	dirs, _ := xdg.Resolve()
	_ = dirs.Ensure()
	raw := "daemon = true\n\n[i2pcontrol]\nenabled = true\naddress = 0.0.0.0\npassword = itoopie\n"
	if err := os.WriteFile(dirs.I2PDConf(), []byte(raw), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := HardenLocalBinds(dirs); err != nil {
		t.Fatal(err)
	}
	f, _ := iniconf.Load(dirs.I2PDConf())
	if f.Get("i2pcontrol", "address") != "127.0.0.1" {
		t.Fatalf("i2pcontrol address = %s", f.Get("i2pcontrol", "address"))
	}
	if f.Get("i2pcontrol", "password") == "itoopie" {
		t.Fatal("default password was not rotated")
	}
}

func TestHardenContainerBindsDefaultsToLoopback(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(dir, "config"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(dir, "data"))
	t.Setenv("XDG_CACHE_HOME", filepath.Join(dir, "cache"))
	t.Setenv("WHY2P_DATA_DIR", "")
	dirs, err := xdg.Resolve()
	if err != nil {
		t.Fatal(err)
	}
	if err := EnsureFiles(dirs); err != nil {
		t.Fatal(err)
	}
	if err := HardenContainerBinds(dirs, false); err != nil {
		t.Fatal(err)
	}
	f, err := iniconf.Load(dirs.I2PDConf())
	if err != nil {
		t.Fatal(err)
	}
	if f.Get("httpproxy", "address") != "127.0.0.1" || f.Get("socksproxy", "address") != "127.0.0.1" || f.Get("sam", "address") != "127.0.0.1" {
		t.Fatalf("web mode proxies should stay on loopback: http=%s socks=%s sam=%s", f.Get("httpproxy", "address"), f.Get("socksproxy", "address"), f.Get("sam", "address"))
	}
	if err := HardenContainerBinds(dirs, true); err != nil {
		t.Fatal(err)
	}
	f, err = iniconf.Load(dirs.I2PDConf())
	if err != nil {
		t.Fatal(err)
	}
	if f.Get("httpproxy", "address") != "0.0.0.0" || f.Get("sam", "address") != "0.0.0.0" {
		t.Fatalf("expose proxies should bind all interfaces: http=%s sam=%s", f.Get("httpproxy", "address"), f.Get("sam", "address"))
	}
}
