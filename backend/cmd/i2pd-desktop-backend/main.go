package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"flag"
	"fmt"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"i2pd-desktop/backend/internal/api"
	"i2pd-desktop/backend/internal/certs"
	"i2pd-desktop/backend/internal/config"
	"i2pd-desktop/backend/internal/desktop"
	"i2pd-desktop/backend/internal/eepsite"
	"i2pd-desktop/backend/internal/iniconf"
	"i2pd-desktop/backend/internal/instance"
	"i2pd-desktop/backend/internal/logs"
	"i2pd-desktop/backend/internal/natpmp"
	"i2pd-desktop/backend/internal/process"
	"i2pd-desktop/backend/internal/torrents"
	"i2pd-desktop/backend/internal/updater"
	"i2pd-desktop/backend/internal/xdg"
)

func main() {
	listen := flag.String("listen", "127.0.0.1:0", "local API listen address")
	tokenFlag := flag.String("token", "", "bearer token (generated if empty)")
	webDirFlag := flag.String("web-dir", "", "directory of built Flutter web files to serve")
	webPasswordFlag := flag.String("web-password", "", "password for the WebUI login")
	exposeProxiesFlag := flag.Bool("expose-proxies", false, "bind HTTP/SOCKS/SAM proxies on all interfaces")
	parentPID := flag.Int("parent-pid", 0, "exit when this parent PID disappears")
	autostart := flag.Bool("autostart", true, "start i2pd on launch")
	i2pdBin := flag.String("i2pd", "", "path to i2pd binary")
	takeover := flag.Bool("takeover", true, "stop an already running I2P Desktop before starting")
	takeoverOnly := flag.Bool("takeover-only", false, "stop an already running I2P Desktop and exit")
	relaunchPID := flag.Int("relaunch-after-pid", 0, "wait for this PID to exit, then start -relaunch-appimage")
	relaunchApp := flag.String("relaunch-appimage", "", "AppImage to start after -relaunch-after-pid exits")
	flag.Parse()

	if *relaunchPID > 0 {
		if err := updater.RelaunchAfterExit(*relaunchPID, *relaunchApp, 20*time.Second); err != nil {
			fmt.Fprintf(os.Stderr, "relaunch: %v\n", err)
			os.Exit(1)
		}
		os.Exit(0)
	}

	webDir := firstNonEmpty(*webDirFlag, os.Getenv("WHY2P_WEB_DIR"))
	webMode := webDir != ""
	exposeProxies := *exposeProxiesFlag || envTruthy(os.Getenv("WHY2P_EXPOSE_PROXIES"))
	listenAddr := *listen
	if !flagWasSet("listen") {
		if envListen := strings.TrimSpace(os.Getenv("WHY2P_LISTEN")); envListen != "" {
			listenAddr = envListen
		} else if webMode {
			listenAddr = "0.0.0.0:8080"
		}
	}

	dirs, err := xdg.Resolve()
	if err != nil {
		fatal(err)
	}
	scope := instance.ScopeUser
	if os.Getenv("I2PD_DESKTOP_REPLACE_SCOPE") == "xdg" {
		scope = instance.ScopeDataDir
	}
	replaceWait := 8 * time.Second
	doTakeover := (*takeover || *takeoverOnly) && !webMode
	if doTakeover {
		if err := replaceRunningInstance(dirs, *parentPID, scope, replaceWait); err != nil {
			fmt.Fprintf(os.Stderr, "takeover: %v\n", err)
		}
	}
	if *takeoverOnly {
		os.Exit(0)
	}
	if err := config.EnsureFilesModeExpose(dirs, webMode, exposeProxies); err != nil {
		fatal(err)
	}
	process.RaiseOpenFileLimit()
	lock, err := acquireAfterReplace(dirs, *parentPID, scope, doTakeover, replaceWait)
	if err != nil {
		fmt.Fprintln(os.Stderr, err.Error())
		os.Exit(2)
	}
	defer lock.Close()
	_ = certs.Install(certs.FindSource(), api.CertsDir(dirs))

	bin := *i2pdBin
	if bin == "" {
		bin = process.FindBinary()
	}
	proc := process.New(bin, dirs.I2PDData(), dirs.I2PDConf(), dirs.TunnelsConf(), api.CertsDir(dirs), dirs.I2PDLog(), dirs.PIDFile())
	proc.ProbeVersion()

	providedToken := firstNonEmpty(*tokenFlag, os.Getenv("I2PD_DESKTOP_TOKEN"), os.Getenv("WHY2P_AUTH_TOKEN"))
	token := providedToken
	if token == "" {
		token = randomToken()
	}
	webPassword := firstNonEmpty(*webPasswordFlag, os.Getenv("WHY2P_WEB_PASSWORD"))
	webPasswordHash := ""
	if webMode && webPassword == "" {
		hash, err := api.LoadWebPasswordHash(dirs.Data)
		if err != nil {
			fatal(err)
		}
		webPasswordHash = hash
		if hash == "" {
			fmt.Fprintln(os.Stderr, "WHY2P WebUI first-launch setup required. Open the WebUI to set a password.")
		}
	}

	ln, err := api.ListenAPI(listenAddr, webMode)
	if err != nil {
		fatal(err)
	}
	_, portStr, _ := splitHostPort(ln.Addr().String())

	sites := eepsite.New(dirs.EepsitesConf(), dirs.EepsitesDir(), dirs.I2PDData(), dirs.TunnelsConf(), nil)
	if err := sites.Restore(); err != nil {
		fmt.Fprintf(os.Stderr, "eepsites restore: %v\n", err)
	}

	var tray *desktop.Tray
	if !webMode {
		tray = desktop.NewTray()
		tray.Start()
	}

	downloadDir := dirs.Downloads
	if downloadDir == "" {
		downloadDir = torrents.DefaultDownloadDir()
	}
	tm := torrents.New(dirs.TorrentsDir(), torrents.Options{
		DownloadDir: downloadDir,
		Endpoints: func() torrents.Endpoints {
			f, err := iniconf.Load(dirs.I2PDConf())
			if err != nil {
				return torrents.Endpoints{}
			}
			cfg := config.FromINI(f)
			samPort := cfg.SAM.Port
			if samPort == 0 {
				samPort = 7656
			}
			proxyPort := cfg.HTTPProxy.Port
			if proxyPort == 0 {
				proxyPort = 4444
			}
			return torrents.Endpoints{
				SAM:          fmt.Sprintf("127.0.0.1:%d", samPort),
				Proxy:        fmt.Sprintf("http://127.0.0.1:%d", proxyPort),
				SAMEnabled:   cfg.SAM.Enabled,
				ProxyEnabled: cfg.HTTPProxy.Enabled,
			}
		},
	})
	if err := tm.Load(); err != nil {
		fmt.Fprintf(os.Stderr, "torrents: %v\n", err)
	}
	tm.Start()

	runner := natpmp.NewRunner(func(ctx context.Context, gateway, local string, internal uint16) (natpmp.Mapping, error) {
		if gateway == "" {
			return natpmp.Mapping{}, fmt.Errorf("could not determine the NAT-PMP gateway")
		}
		client := &natpmp.Client{Gateway: gateway, LocalIP: local, Timeout: 3 * time.Second}
		return client.Sync(ctx, natpmp.DefaultLifetime)
	}, func(m natpmp.Mapping) (bool, error) {
		if m.ExternalIP == nil {
			return false, fmt.Errorf("NAT-PMP returned no external address")
		}
		port := int(m.TCPPort)
		if port == 0 {
			port = int(m.UDPPort)
		}
		changed, err := natpmp.ApplyFile(dirs.I2PDConf(), m.ExternalIP.String(), port)
		if err != nil || !changed {
			return changed, err
		}
		if proc.Running() {
			if err := proc.Restart(); err != nil {
				return true, err
			}
		}
		return true, nil
	})

	srv := &api.Server{
		Dirs:            dirs,
		Token:           token,
		WebPassword:     webPassword,
		WebPasswordHash: webPasswordHash,
		WebDir:          webDir,
		WebMode:         webMode,
		ExposeProxies:   exposeProxies,
		TrustedProxies:  parseTrustedProxyEnv(os.Getenv("WHY2P_TRUSTED_PROXIES")),
		Proc:            proc,
		Logs:            logs.New(dirs.I2PDLog()),
		PACPort:         atoi(portStr),
		Eepsites:        sites,
		Tray:            tray,
		Torrents:        tm,
		PortMap:         runner,
	}
	runner.SetRefresh(srv.PortMapTarget)
	srv.SyncPortMap()
	httpSrv := &http.Server{Handler: srv.Handler()}

	rotator := logs.NewRotator(dirs.I2PDLog(), proc.ReopenLogs)
	if *autostart {
		if err := proc.Start(); err != nil {
			fmt.Fprintf(os.Stderr, "i2pd start: %v\n", err)
		} else if proc.Adopted() {
			// Restore may have rebound a local port or dropped a site whose
			// server failed to start. The adopted router still has the old
			// tunnels until it rereads tunnels.conf.
			if err := proc.ApplyTunnelConfig(); err != nil {
				fmt.Fprintf(os.Stderr, "i2pd tunnel reload: %v\n", err)
			}
		}
	}
	rotator.Start()
	sites.SetRestart(func() error {
		if !proc.Running() {
			return nil
		}
		return proc.ApplyTunnelConfig()
	})

	api.AnnounceReady(os.Stdout, webMode, ln.Addr().String(), token)

	go func() {
		if err := httpSrv.Serve(ln); err != nil && err != http.ErrServerClosed {
			fmt.Fprintf(os.Stderr, "api: %v\n", err)
		}
	}()

	sig := make(chan os.Signal, 2)
	signal.Notify(sig, syscall.SIGINT, syscall.SIGTERM)
	stop := make(chan struct{})

	if !webMode {
		if *parentPID > 0 {
			go watchParent(*parentPID, stop)
		} else if ppid := os.Getppid(); ppid > 1 {
			go watchParent(ppid, stop)
		}
	}

	select {
	case <-sig:
	case <-stop:
	}

	if tray != nil {
		tray.Close()
	}
	stopWithTimeout(2*time.Second, tm.Stop)
	runner.Configure(false, "", "", 0)
	sites.StopAll()
	rotator.Stop()
	_ = proc.Stop(process.QuitTimeout)
	ctx, cancel := context.WithTimeout(context.Background(), 500*time.Millisecond)
	defer cancel()
	_ = httpSrv.Shutdown(ctx)
}

func flagWasSet(name string) bool {
	found := false
	flag.Visit(func(f *flag.Flag) {
		if f.Name == name {
			found = true
		}
	})
	return found
}

func envTruthy(v string) bool {
	switch strings.ToLower(strings.TrimSpace(v)) {
	case "1", "true", "yes", "on":
		return true
	default:
		return false
	}
}

func parseTrustedProxyEnv(spec string) []string {
	var out []string
	for _, part := range strings.Split(spec, ",") {
		part = strings.TrimSpace(part)
		if part != "" {
			out = append(out, part)
		}
	}
	return out
}

func firstNonEmpty(values ...string) string {
	for _, v := range values {
		if strings.TrimSpace(v) != "" {
			return strings.TrimSpace(v)
		}
	}
	return ""
}

func replaceRunningInstance(dirs xdg.Dirs, parentPID int, scope instance.Scope, wait time.Duration) error {
	deadline := time.Now().Add(wait)
	var last error
	for {
		_, err := instance.Takeover(instance.TakeoverOptions{
			DataDir:   dirs.Data,
			ParentPID: parentPID,
			Scope:     scope,
			Wait:      4 * time.Second,
		})
		if err != nil {
			last = err
		} else {
			last = nil
		}
		if instance.LockFree(dirs.AppLock()) {
			return last
		}
		if time.Now().After(deadline) {
			if last != nil {
				return last
			}
			return instance.ErrAlreadyRunning
		}
		time.Sleep(50 * time.Millisecond)
	}
}

func acquireAfterReplace(dirs xdg.Dirs, parentPID int, scope instance.Scope, takeover bool, wait time.Duration) (*instance.Lock, error) {
	if !takeover {
		return instance.Acquire(dirs.AppLock())
	}
	deadline := time.Now().Add(wait)
	for {
		lock, err := instance.Acquire(dirs.AppLock())
		if err == nil {
			return lock, nil
		}
		if err != instance.ErrAlreadyRunning || time.Now().After(deadline) {
			return nil, err
		}
		_ = replaceRunningInstance(dirs, parentPID, scope, time.Second)
		time.Sleep(50 * time.Millisecond)
	}
}

func stopWithTimeout(timeout time.Duration, stop func()) {
	done := make(chan struct{})
	go func() {
		stop()
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(timeout):
	}
}

func watchParent(pid int, stop chan struct{}) {
	ticker := time.NewTicker(1 * time.Second)
	defer ticker.Stop()
	for range ticker.C {
		if err := syscall.Kill(pid, 0); err != nil {
			close(stop)
			return
		}
	}
}

func randomToken() string {
	var b [24]byte
	_, _ = rand.Read(b[:])
	return hex.EncodeToString(b[:])
}

func fatal(err error) {
	fmt.Fprintln(os.Stderr, err)
	os.Exit(1)
}

func splitHostPort(addr string) (string, string, error) {
	for i := len(addr) - 1; i >= 0; i-- {
		if addr[i] == ':' {
			return addr[:i], addr[i+1:], nil
		}
	}
	return addr, "", fmt.Errorf("bad addr")
}

func atoi(s string) int {
	n := 0
	for _, c := range s {
		if c < '0' || c > '9' {
			return n
		}
		n = n*10 + int(c-'0')
	}
	return n
}
