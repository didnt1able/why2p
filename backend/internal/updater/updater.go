package updater

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"i2pd-desktop/backend/internal/version"
)

const (
	StateIdle           = "idle"
	StateChecking       = "checking"
	StateAvailable      = "available"
	StateUpToDate       = "up_to_date"
	StateDownloading    = "downloading"
	StateVerifying      = "verifying"
	StateReadyToRestart = "ready_to_restart"
	StateError          = "error"

	DefaultReleasesURL = "https://api.github.com/repos/didnt1able/why2p/releases/latest"
	AssetFileName      = "I2PD-Desktop-x86_64.AppImage"
	checkTimeout       = 15 * time.Second
	downloadTimeout    = 10 * time.Minute
)

// Status is the JSON payload returned by the update API.
type Status struct {
	CurrentVersion  string `json:"currentVersion"`
	LatestVersion   string `json:"latestVersion"`
	UpdateAvailable bool   `json:"updateAvailable"`
	ReleaseName     string `json:"releaseName"`
	ReleaseURL      string `json:"releaseUrl"`
	ReleaseNotes    string `json:"releaseNotes"`
	PublishedAt     string `json:"publishedAt"`
	AssetName       string `json:"assetName"`
	AssetURL        string `json:"assetUrl"`
	AssetSize       int64  `json:"assetSize"`
	AssetSHA256     string `json:"assetSha256"`
	AppImagePath    string `json:"appImagePath"`
	CanSelfUpdate   bool   `json:"canSelfUpdate"`
	State           string `json:"state"`
	DownloadedBytes int64  `json:"downloadedBytes"`
	TotalBytes      int64  `json:"totalBytes"`
	Error           string `json:"error"`
}

// Client checks GitHub Releases and replaces a running AppImage in place.
type Client struct {
	HTTP           *http.Client
	ReleasesURL    string
	UserAgent      string
	CurrentVersion string
	Getenv         func(string) string
	StopRouter     func() error
	StartAppImage  func(path string) error
	Exit           func(code int)
	// SkipAppImage is set for the container WebUI. Update checks still query
	// GitHub Releases, but a missing AppImage asset is not an error and
	// in-place self-update stays disabled. Access it through SetSkipAppImage
	// after the client may already be serving requests.
	SkipAppImage bool

	mu     sync.Mutex
	status Status
	busy   bool
}

type githubRelease struct {
	TagName     string        `json:"tag_name"`
	Name        string        `json:"name"`
	HTMLURL     string        `json:"html_url"`
	Body        string        `json:"body"`
	PublishedAt string        `json:"published_at"`
	Assets      []githubAsset `json:"assets"`
}

type githubAsset struct {
	Name               string `json:"name"`
	BrowserDownloadURL string `json:"browser_download_url"`
	Size               int64  `json:"size"`
	Digest             string `json:"digest"`
}

// New returns a client with production defaults.
func New() *Client {
	c := &Client{
		HTTP: &http.Client{Timeout: checkTimeout},
	}
	c.status = Status{State: StateIdle}
	return c
}

// SetSkipAppImage enables or disables container-mode update checks.
func (c *Client) SetSkipAppImage(skip bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.SkipAppImage = skip
}

func (c *Client) skipAppImage() bool {
	return c.SkipAppImage
}

func (c *Client) getenv(key string) string {
	if c.Getenv != nil {
		return c.Getenv(key)
	}
	return os.Getenv(key)
}

func (c *Client) currentVersion() string {
	if strings.TrimSpace(c.CurrentVersion) != "" {
		return strings.TrimSpace(c.CurrentVersion)
	}
	return version.Current()
}

func (c *Client) releasesURL() string {
	if strings.TrimSpace(c.ReleasesURL) != "" {
		return strings.TrimSpace(c.ReleasesURL)
	}
	if env := strings.TrimSpace(c.getenv("I2PD_DESKTOP_RELEASES_URL")); env != "" {
		return env
	}
	return DefaultReleasesURL
}

func (c *Client) userAgent() string {
	if strings.TrimSpace(c.UserAgent) != "" {
		return strings.TrimSpace(c.UserAgent)
	}
	return "i2pd-desktop-updater/" + c.currentVersion()
}

func (c *Client) httpClient() *http.Client {
	if c.HTTP != nil {
		return c.HTTP
	}
	return &http.Client{Timeout: checkTimeout}
}

// Snapshot returns the latest known status, refreshing AppImage detection.
func (c *Client) Snapshot() Status {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.refreshRuntimeLocked()
	return c.status
}

func (c *Client) refreshRuntimeLocked() {
	if c.status.State == "" {
		c.status.State = StateIdle
	}
	c.status.CurrentVersion = c.currentVersion()
	if c.skipAppImage() {
		c.status.AppImagePath = ""
		c.status.CanSelfUpdate = false
		return
	}
	path, can := DetectAppImage(c.getenv)
	c.status.AppImagePath = path
	c.status.CanSelfUpdate = can
}

// Check queries GitHub Releases and updates cached status.
func (c *Client) Check(ctx context.Context) Status {
	c.mu.Lock()
	if c.busy {
		c.refreshRuntimeLocked()
		out := c.status
		c.mu.Unlock()
		return out
	}
	c.status.State = StateChecking
	c.status.Error = ""
	c.refreshRuntimeLocked()
	c.mu.Unlock()

	rel, err := c.fetchLatest(ctx)

	c.mu.Lock()
	defer c.mu.Unlock()
	c.refreshRuntimeLocked()
	if err != nil {
		c.status.State = StateError
		c.status.Error = err.Error()
		c.status.UpdateAvailable = false
		return c.status
	}
	c.applyReleaseLocked(rel)
	return c.status
}

func (c *Client) fetchLatest(ctx context.Context) (githubRelease, error) {
	if ctx == nil {
		ctx = context.Background()
	}
	reqCtx, cancel := context.WithTimeout(ctx, checkTimeout)
	defer cancel()

	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, c.releasesURL(), nil)
	if err != nil {
		return githubRelease{}, err
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", c.userAgent())
	req.Header.Set("X-GitHub-Api-Version", "2022-11-28")

	resp, err := c.httpClient().Do(req)
	if err != nil {
		return githubRelease{}, fmt.Errorf("could not reach GitHub Releases: %w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
	if err != nil {
		return githubRelease{}, fmt.Errorf("could not read GitHub Releases response: %w", err)
	}
	if resp.StatusCode != http.StatusOK {
		return githubRelease{}, fmt.Errorf("GitHub Releases returned HTTP %d", resp.StatusCode)
	}
	var rel githubRelease
	if err := json.Unmarshal(body, &rel); err != nil {
		return githubRelease{}, fmt.Errorf("could not parse GitHub Releases response: %w", err)
	}
	if strings.TrimSpace(rel.TagName) == "" {
		return githubRelease{}, fmt.Errorf("GitHub Releases response did not include a tag")
	}
	return rel, nil
}

func (c *Client) applyReleaseLocked(rel githubRelease) {
	c.status.LatestVersion = rel.TagName
	c.status.ReleaseName = rel.Name
	if c.status.ReleaseName == "" {
		c.status.ReleaseName = rel.TagName
	}
	c.status.ReleaseURL = rel.HTMLURL
	c.status.ReleaseNotes = rel.Body
	c.status.PublishedAt = rel.PublishedAt
	c.status.AssetName = ""
	c.status.AssetURL = ""
	c.status.AssetSize = 0
	c.status.AssetSHA256 = ""
	c.status.DownloadedBytes = 0
	c.status.TotalBytes = 0
	c.status.Error = ""

	for _, asset := range rel.Assets {
		if asset.Name == AssetFileName {
			c.status.AssetName = asset.Name
			c.status.AssetURL = asset.BrowserDownloadURL
			c.status.AssetSize = asset.Size
			c.status.TotalBytes = asset.Size
			c.status.AssetSHA256 = parseSHA256Digest(asset.Digest)
			break
		}
	}

	c.status.UpdateAvailable = Newer(c.status.CurrentVersion, rel.TagName)
	if c.status.UpdateAvailable {
		c.status.State = StateAvailable
		if c.status.AssetURL == "" && !c.skipAppImage() {
			c.status.Error = "latest release is missing " + AssetFileName
		}
	} else {
		c.status.State = StateUpToDate
	}
}

// Install starts an asynchronous download and replacement of $APPIMAGE.
func (c *Client) Install() (Status, error) {
	c.mu.Lock()
	c.refreshRuntimeLocked()
	if !c.status.CanSelfUpdate {
		c.mu.Unlock()
		return c.Snapshot(), fmt.Errorf("this copy of I2P Desktop is not running from a writable AppImage, so it cannot replace itself")
	}
	if c.busy {
		out := c.status
		c.mu.Unlock()
		return out, nil
	}
	needCheck := c.status.AssetURL == "" || !c.status.UpdateAvailable
	c.busy = true
	c.status.State = StateDownloading
	c.status.Error = ""
	c.status.DownloadedBytes = 0
	out := c.status
	c.mu.Unlock()

	go c.runInstall(needCheck)
	return out, nil
}

func (c *Client) runInstall(needCheck bool) {
	defer func() {
		c.mu.Lock()
		c.busy = false
		c.mu.Unlock()
	}()

	if needCheck {
		rel, err := c.fetchLatest(context.Background())
		c.mu.Lock()
		c.refreshRuntimeLocked()
		if err != nil {
			c.status.State = StateError
			c.status.Error = err.Error()
			c.mu.Unlock()
			return
		}
		c.applyReleaseLocked(rel)
		if !c.status.UpdateAvailable {
			c.mu.Unlock()
			return
		}
		c.status.State = StateDownloading
		c.mu.Unlock()
	}

	c.mu.Lock()
	assetURL := c.status.AssetURL
	assetSize := c.status.AssetSize
	wantHash := c.status.AssetSHA256
	appPath := c.status.AppImagePath
	can := c.status.CanSelfUpdate
	c.mu.Unlock()

	if !can {
		c.fail("this copy of I2P Desktop is not running from a writable AppImage, so it cannot replace itself")
		return
	}
	if assetURL == "" {
		c.fail("latest release is missing " + AssetFileName)
		return
	}
	if parseSHA256Digest(wantHash) == "" {
		c.fail("latest release is missing a SHA-256 digest for " + AssetFileName)
		return
	}

	tmpPath, err := c.download(assetURL, assetSize, appPath)
	if err != nil {
		c.fail(err.Error())
		return
	}

	c.mu.Lock()
	c.status.State = StateVerifying
	c.mu.Unlock()

	if err := VerifyAppImage(tmpPath, wantHash); err != nil {
		_ = os.Remove(tmpPath)
		c.fail(err.Error())
		return
	}
	if err := os.Chmod(tmpPath, 0o755); err != nil {
		_ = os.Remove(tmpPath)
		c.fail("could not mark the downloaded AppImage executable: " + err.Error())
		return
	}
	if err := os.Rename(tmpPath, appPath); err != nil {
		_ = os.Remove(tmpPath)
		c.fail("could not replace the running AppImage: " + err.Error())
		return
	}

	c.mu.Lock()
	c.status.State = StateReadyToRestart
	c.status.Error = ""
	c.status.DownloadedBytes = c.status.TotalBytes
	c.refreshRuntimeLocked()
	c.mu.Unlock()
}

func (c *Client) download(assetURL string, assetSize int64, appPath string) (string, error) {
	dir := filepath.Dir(appPath)
	tmp, err := os.CreateTemp(dir, ".i2pd-desktop-update-*.AppImage")
	if err != nil {
		return "", fmt.Errorf("could not create a temporary file next to the AppImage: %w", err)
	}
	tmpPath := tmp.Name()
	cleanup := true
	defer func() {
		_ = tmp.Close()
		if cleanup {
			_ = os.Remove(tmpPath)
		}
	}()

	ctx, cancel := context.WithTimeout(context.Background(), downloadTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, assetURL, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", c.userAgent())
	req.Header.Set("Accept", "application/octet-stream")

	client := c.httpClient()
	// Release assets can be tens of megabytes; do not inherit the short check timeout.
	dlClient := *client
	dlClient.Timeout = downloadTimeout
	resp, err := dlClient.Do(req)
	if err != nil {
		return "", fmt.Errorf("could not download the AppImage: %w", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("AppImage download returned HTTP %d", resp.StatusCode)
	}

	total := assetSize
	if resp.ContentLength > 0 {
		total = resp.ContentLength
	}
	c.mu.Lock()
	c.status.TotalBytes = total
	c.status.DownloadedBytes = 0
	c.mu.Unlock()

	buf := make([]byte, 32*1024)
	var written int64
	for {
		n, readErr := resp.Body.Read(buf)
		if n > 0 {
			if _, err := tmp.Write(buf[:n]); err != nil {
				return "", fmt.Errorf("could not write the downloaded AppImage: %w", err)
			}
			written += int64(n)
			c.mu.Lock()
			c.status.DownloadedBytes = written
			if total > 0 {
				c.status.TotalBytes = total
			} else {
				c.status.TotalBytes = written
			}
			c.mu.Unlock()
		}
		if readErr == io.EOF {
			break
		}
		if readErr != nil {
			return "", fmt.Errorf("AppImage download failed: %w", readErr)
		}
	}
	if err := tmp.Close(); err != nil {
		return "", fmt.Errorf("could not finish writing the downloaded AppImage: %w", err)
	}
	cleanup = false
	return tmpPath, nil
}

func (c *Client) fail(msg string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.status.State = StateError
	c.status.Error = msg
	c.refreshRuntimeLocked()
}

// Restart launches the replaced AppImage and exits this process.
func (c *Client) Restart() (Status, error) {
	c.mu.Lock()
	c.refreshRuntimeLocked()
	state := c.status.State
	path := c.status.AppImagePath
	c.mu.Unlock()

	if state != StateReadyToRestart {
		return c.Snapshot(), fmt.Errorf("restart is only available after an update is installed")
	}
	if path == "" {
		return c.Snapshot(), fmt.Errorf("AppImage path is missing")
	}
	if _, err := os.Stat(path); err != nil {
		return c.Snapshot(), fmt.Errorf("updated AppImage is missing: %w", err)
	}

	if c.StopRouter != nil {
		_ = c.StopRouter()
	}
	start := c.StartAppImage
	if start == nil {
		start = func(path string) error {
			return StartAppImageAfterExit(path, os.Getpid())
		}
	}
	if err := start(path); err != nil {
		c.fail("could not start the updated AppImage: " + err.Error())
		return c.Snapshot(), err
	}
	exit := c.Exit
	if exit == nil {
		exit = os.Exit
	}
	go func() {
		time.Sleep(150 * time.Millisecond)
		exit(0)
	}()
	return c.Snapshot(), nil
}

// StartDetachedAppImage launches path in a new session so it survives this process.
func StartDetachedAppImage(path string) error {
	cmd := exec.Command(path)
	cmd.Env = cleanedAppImageEnv(os.Environ())
	cmd.Stdin = nil
	cmd.Stdout = nil
	cmd.Stderr = nil
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	return cmd.Start()
}

// StartAppImageAfterExit starts a helper that waits until pid exits, then launches path.
// The helper is detached so the new AppImage is not a child of the instance being replaced.
func StartAppImageAfterExit(path string, pid int) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	cmd := exec.Command(self, "--relaunch-after-pid", strconv.Itoa(pid), "--relaunch-appimage", path)
	cmd.Env = cleanedAppImageEnv(os.Environ())
	cmd.Stdin = nil
	cmd.Stdout = nil
	cmd.Stderr = nil
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	return cmd.Start()
}

// RelaunchAfterExit waits for pid to disappear, then starts the updated AppImage.
func RelaunchAfterExit(pid int, appImage string, timeout time.Duration) error {
	appImage = strings.TrimSpace(appImage)
	if pid <= 1 {
		return fmt.Errorf("relaunch pid is missing")
	}
	if appImage == "" {
		return fmt.Errorf("AppImage path is missing")
	}
	if err := WaitForPID(pid, timeout); err != nil {
		_ = syscall.Kill(pid, syscall.SIGTERM)
		if waitErr := WaitForPID(pid, 2*time.Second); waitErr != nil {
			_ = syscall.Kill(pid, syscall.SIGKILL)
			_ = WaitForPID(pid, time.Second)
		}
	}
	if _, err := os.Stat(appImage); err != nil {
		return fmt.Errorf("updated AppImage is missing: %w", err)
	}
	return StartDetachedAppImage(appImage)
}

// WaitForPID waits until pid is gone or timeout expires.
// A zombie is treated as exited so a parent that has not reaped the old
// backend cannot stall the update relaunch.
func WaitForPID(pid int, timeout time.Duration) error {
	if pid <= 1 {
		return nil
	}
	deadline := time.Now().Add(timeout)
	for {
		if processExited(pid) {
			return nil
		}
		if time.Now().After(deadline) {
			return fmt.Errorf("process %d is still running", pid)
		}
		time.Sleep(50 * time.Millisecond)
	}
}

func processExited(pid int) bool {
	if err := syscall.Kill(pid, 0); err != nil {
		return true
	}
	raw, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid))
	if err != nil {
		return true
	}
	text := string(raw)
	end := strings.LastIndex(text, ")")
	if end < 0 || end+2 >= len(text) {
		return false
	}
	state := text[end+2]
	return state == 'Z' || state == 'X'
}

func cleanedAppImageEnv(env []string) []string {
	skip := map[string]struct{}{
		"APPIMAGE": {},
		"APPDIR":   {},
		"ARGV0":    {},
		"OWD":      {},
	}
	out := make([]string, 0, len(env))
	for _, kv := range env {
		key, _, _ := strings.Cut(kv, "=")
		if _, drop := skip[key]; drop {
			continue
		}
		out = append(out, kv)
	}
	return out
}

func parseSHA256Digest(digest string) string {
	digest = strings.TrimSpace(digest)
	digest = strings.TrimPrefix(strings.ToLower(digest), "sha256:")
	if len(digest) != 64 {
		return ""
	}
	for _, c := range digest {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return ""
		}
	}
	return digest
}

func fileSHA256(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}
