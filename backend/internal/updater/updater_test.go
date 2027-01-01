package updater

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func elfPayload(tag string) []byte {
	return append([]byte{0x7f, 'E', 'L', 'F'}, []byte("fake-appimage-"+tag)...)
}

func sha256Hex(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

func writeAppImage(t *testing.T, dir, contents string) string {
	t.Helper()
	path := filepath.Join(dir, AssetFileName)
	if err := os.WriteFile(path, []byte(contents), 0o755); err != nil {
		t.Fatal(err)
	}
	return path
}

func mockGitHub(t *testing.T, tag string, payload []byte, digest string) *httptest.Server {
	t.Helper()
	mux := http.NewServeMux()
	var srv *httptest.Server
	mux.HandleFunc("/releases/latest", func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("User-Agent") == "" {
			t.Errorf("missing User-Agent")
		}
		assetURL := srv.URL + "/download/" + AssetFileName
		_ = json.NewEncoder(w).Encode(map[string]any{
			"tag_name":     tag,
			"name":         tag,
			"html_url":     "https://github.com/didnt1able/why2p/releases/tag/" + tag,
			"body":         "Bug fixes and the AppImage updater.",
			"published_at": "2026-12-23T13:16:56Z",
			"assets": []map[string]any{
				{
					"name":                 AssetFileName + ".zsync",
					"browser_download_url": srv.URL + "/download/" + AssetFileName + ".zsync",
					"size":                 128,
					"digest":               "sha256:" + sha256Hex([]byte("zsync")),
				},
				{
					"name":                 AssetFileName + ".sha256",
					"browser_download_url": srv.URL + "/download/" + AssetFileName + ".sha256",
					"size":                 64,
					"digest":               "sha256:" + sha256Hex([]byte("checksum")),
				},
				{
					"name":                 AssetFileName,
					"browser_download_url": assetURL,
					"size":                 len(payload),
					"digest":               digest,
				},
			},
		})
	})
	mux.HandleFunc("/download/"+AssetFileName, func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/octet-stream")
		_, _ = w.Write(payload)
	})
	srv = httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	return srv
}

func testClient(t *testing.T, srv *httptest.Server, current, appImage string) *Client {
	t.Helper()
	c := New()
	c.HTTP = srv.Client()
	c.HTTP.Timeout = 5 * time.Second
	c.ReleasesURL = srv.URL + "/releases/latest"
	c.CurrentVersion = current
	c.Getenv = func(key string) string {
		if key == "APPIMAGE" {
			return appImage
		}
		return ""
	}
	return c
}

func waitState(t *testing.T, c *Client, want string) Status {
	t.Helper()
	deadline := time.Now().Add(3 * time.Second)
	var st Status
	for time.Now().Before(deadline) {
		st = c.Snapshot()
		if st.State == want {
			return st
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatalf("state = %q (%s), want %q", st.State, st.Error, want)
	return st
}

func TestCheckFindsUpdateFromMockGitHub(t *testing.T) {
	payload := elfPayload("v0.2.2")
	srv := mockGitHub(t, "v0.2.2", payload, "sha256:"+sha256Hex(payload))
	dir := t.TempDir()
	app := writeAppImage(t, dir, "old")
	c := testClient(t, srv, "v0.2.1", app)

	st := c.Check(context.Background())
	if st.State != StateAvailable {
		t.Fatalf("state = %s err=%s", st.State, st.Error)
	}
	if !st.UpdateAvailable {
		t.Fatal("expected updateAvailable")
	}
	if st.CurrentVersion != "v0.2.1" || st.LatestVersion != "v0.2.2" {
		t.Fatalf("versions current=%s latest=%s", st.CurrentVersion, st.LatestVersion)
	}
	if st.AssetName != AssetFileName || st.AssetURL == "" || st.AssetSize != int64(len(payload)) {
		t.Fatalf("asset = %+v", st)
	}
	if st.AssetSHA256 != sha256Hex(payload) {
		t.Fatalf("digest = %s", st.AssetSHA256)
	}
	if !st.CanSelfUpdate || st.AppImagePath != app {
		t.Fatalf("appimage detection path=%s can=%v", st.AppImagePath, st.CanSelfUpdate)
	}
	if st.ReleaseNotes == "" || st.ReleaseURL == "" || st.PublishedAt == "" {
		t.Fatalf("missing release metadata: %+v", st)
	}
}

func TestCheckMissingAppImageAssetIsError(t *testing.T) {
	mux := http.NewServeMux()
	mux.HandleFunc("/releases/latest", func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{
			"tag_name":     "v0.2.2",
			"name":         "v0.2.2",
			"html_url":     "https://github.com/didnt1able/why2p/releases/tag/v0.2.2",
			"body":         "Container image only.",
			"published_at": "2026-12-23T13:16:56Z",
			"assets":       []map[string]any{},
		})
	})
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	c := testClient(t, srv, "v0.2.1", "")
	st := c.Check(context.Background())
	if st.State != StateAvailable || !st.UpdateAvailable {
		t.Fatalf("expected available update, got %+v", st)
	}
	if !strings.Contains(st.Error, AssetFileName) {
		t.Fatalf("desktop check should report a missing AppImage: %+v", st)
	}
}

func TestCheckSkipAppImageIgnoresMissingAsset(t *testing.T) {
	mux := http.NewServeMux()
	mux.HandleFunc("/releases/latest", func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{
			"tag_name":     "v0.2.2",
			"name":         "v0.2.2",
			"html_url":     "https://github.com/didnt1able/why2p/releases/tag/v0.2.2",
			"body":         "Container image only.",
			"published_at": "2026-12-23T13:16:56Z",
			"assets":       []map[string]any{},
		})
	})
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	c := testClient(t, srv, "v0.2.1", "")
	c.SetSkipAppImage(true)
	st := c.Check(context.Background())
	if st.State != StateAvailable || !st.UpdateAvailable {
		t.Fatalf("expected available update, got %+v", st)
	}
	if st.Error != "" {
		t.Fatalf("container check should ignore a missing AppImage: %+v", st)
	}
	if st.CanSelfUpdate {
		t.Fatal("container check must keep canSelfUpdate false")
	}
	if st.CurrentVersion != "v0.2.1" || st.LatestVersion != "v0.2.2" {
		t.Fatalf("versions current=%s latest=%s", st.CurrentVersion, st.LatestVersion)
	}
	if st.ReleaseNotes == "" || st.ReleaseURL == "" || st.PublishedAt == "" {
		t.Fatalf("missing release metadata: %+v", st)
	}
}

func TestCheckSkipAppImageUpToDate(t *testing.T) {
	payload := elfPayload("same")
	srv := mockGitHub(t, "v0.2.1", payload, "sha256:"+sha256Hex(payload))
	c := testClient(t, srv, "v0.2.1", "")
	c.SetSkipAppImage(true)
	st := c.Check(context.Background())
	if st.State != StateUpToDate || st.UpdateAvailable {
		t.Fatalf("expected up_to_date, got %+v", st)
	}
	if st.CanSelfUpdate {
		t.Fatal("container check must keep canSelfUpdate false")
	}
}

func TestSetSkipAppImageConcurrentSnapshot(t *testing.T) {
	c := New()
	done := make(chan struct{})
	go func() {
		defer close(done)
		for i := 0; i < 200; i++ {
			c.SetSkipAppImage(true)
			_ = c.Snapshot()
		}
	}()
	for i := 0; i < 200; i++ {
		c.SetSkipAppImage(true)
		_ = c.Snapshot()
	}
	<-done
	st := c.Snapshot()
	if st.CanSelfUpdate {
		t.Fatal("container snapshot must keep canSelfUpdate false")
	}
}

func TestCheckUpToDate(t *testing.T) {
	payload := elfPayload("same")
	srv := mockGitHub(t, "v0.2.1", payload, "sha256:"+sha256Hex(payload))
	c := testClient(t, srv, "v0.2.1", "")
	st := c.Check(context.Background())
	if st.State != StateUpToDate || st.UpdateAvailable {
		t.Fatalf("expected up_to_date, got %+v", st)
	}
	if st.CanSelfUpdate {
		t.Fatal("non-AppImage run should not self-update")
	}
}

func TestDevBuildSeesReleaseAsNewer(t *testing.T) {
	payload := elfPayload("dev")
	srv := mockGitHub(t, "v0.2.1", payload, "")
	c := testClient(t, srv, "dev", "")
	st := c.Check(context.Background())
	if !st.UpdateAvailable || st.State != StateAvailable {
		t.Fatalf("dev build should be offered the latest release: %+v", st)
	}
}

func TestInstallDownloadsVerifiesAndReplaces(t *testing.T) {
	payload := elfPayload("new")
	srv := mockGitHub(t, "v0.2.2", payload, "sha256:"+sha256Hex(payload))
	dir := t.TempDir()
	app := writeAppImage(t, dir, "old-bytes")
	c := testClient(t, srv, "v0.2.1", app)
	if st := c.Check(context.Background()); st.State != StateAvailable {
		t.Fatalf("check: %+v", st)
	}

	if _, err := c.Install(); err != nil {
		t.Fatal(err)
	}
	st := waitState(t, c, StateReadyToRestart)
	got, err := os.ReadFile(app)
	if err != nil {
		t.Fatal(err)
	}
	if string(got) != string(payload) {
		t.Fatalf("AppImage was not replaced: %q", got)
	}
	info, err := os.Stat(app)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode()&0o111 == 0 {
		t.Fatalf("replaced AppImage is not executable: %v", info.Mode())
	}
	if st.DownloadedBytes == 0 {
		t.Fatal("expected download progress to be recorded")
	}
	matches, _ := filepath.Glob(filepath.Join(dir, ".i2pd-desktop-update-*.AppImage"))
	if len(matches) != 0 {
		t.Fatalf("temp files left behind: %v", matches)
	}
}

func TestInstallSHA256MismatchRollsBack(t *testing.T) {
	payload := elfPayload("tampered")
	srv := mockGitHub(t, "v0.2.2", payload, "sha256:"+sha256Hex([]byte("other")))
	dir := t.TempDir()
	app := writeAppImage(t, dir, "original-appimage")
	c := testClient(t, srv, "v0.2.1", app)
	_ = c.Check(context.Background())
	if _, err := c.Install(); err != nil {
		t.Fatal(err)
	}
	st := waitState(t, c, StateError)
	if !strings.Contains(st.Error, "SHA-256") {
		t.Fatalf("error = %q", st.Error)
	}
	got, err := os.ReadFile(app)
	if err != nil {
		t.Fatal(err)
	}
	if string(got) != "original-appimage" {
		t.Fatalf("original AppImage was modified: %q", got)
	}
	matches, _ := filepath.Glob(filepath.Join(dir, ".i2pd-desktop-update-*.AppImage"))
	if len(matches) != 0 {
		t.Fatalf("temp files left behind: %v", matches)
	}
}

func TestVerifyRejectsNonELF(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "not-elf")
	if err := os.WriteFile(path, []byte("MZ not an elf"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := VerifyAppImage(path, ""); err == nil {
		t.Fatal("expected ELF magic check to fail")
	}
	empty := filepath.Join(dir, "empty")
	if err := os.WriteFile(empty, nil, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := VerifyAppImage(empty, ""); err == nil {
		t.Fatal("expected empty file to fail")
	}
}

func TestInstallRefusesWhenNotAppImage(t *testing.T) {
	payload := elfPayload("x")
	srv := mockGitHub(t, "v0.2.2", payload, "")
	c := testClient(t, srv, "v0.2.1", "")
	_ = c.Check(context.Background())
	st, err := c.Install()
	if err == nil {
		t.Fatal("expected refusal")
	}
	if !strings.Contains(err.Error(), "AppImage") {
		t.Fatalf("error = %v", err)
	}
	if st.CanSelfUpdate {
		t.Fatal("canSelfUpdate should be false")
	}
}

func TestRestartUsesHooksAndDoesNotExitTestProcess(t *testing.T) {
	dir := t.TempDir()
	app := writeAppImage(t, dir, string(elfPayload("ready")))
	c := New()
	c.CurrentVersion = "v0.2.2"
	c.Getenv = func(key string) string {
		if key == "APPIMAGE" {
			return app
		}
		return ""
	}
	c.mu.Lock()
	c.status.State = StateReadyToRestart
	c.mu.Unlock()

	var started atomic.Value
	var stopped atomic.Bool
	exited := make(chan int, 1)
	c.StopRouter = func() error {
		stopped.Store(true)
		return nil
	}
	c.StartAppImage = func(path string) error {
		started.Store(path)
		return nil
	}
	c.Exit = func(code int) {
		exited <- code
	}

	if _, err := c.Restart(); err != nil {
		t.Fatal(err)
	}
	select {
	case code := <-exited:
		if code != 0 {
			t.Fatalf("exit code %d", code)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("exit hook was not called")
	}
	if !stopped.Load() {
		t.Fatal("router was not stopped")
	}
	if started.Load() != app {
		t.Fatalf("started %v", started.Load())
	}
}

func TestWaitForPIDReturnsWhenProcessExits(t *testing.T) {
	cmd := exec.Command("sleep", "0.2")
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	if err := WaitForPID(cmd.Process.Pid, 2*time.Second); err != nil {
		t.Fatal(err)
	}
	_ = cmd.Wait()
}

func TestRelaunchAfterExitStartsAppImage(t *testing.T) {
	dir := t.TempDir()
	marker := filepath.Join(dir, "started")
	app := filepath.Join(dir, "updated.AppImage")
	script := "#!/bin/bash\necho started > \"" + marker + "\"\n"
	if err := os.WriteFile(app, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	holder := exec.Command("sleep", "30")
	if err := holder.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if holder.Process != nil {
			_ = holder.Process.Kill()
			_, _ = holder.Process.Wait()
		}
	})
	done := make(chan error, 1)
	go func() {
		done <- RelaunchAfterExit(holder.Process.Pid, app, 3*time.Second)
	}()
	time.Sleep(100 * time.Millisecond)
	if _, err := os.Stat(marker); err == nil {
		t.Fatal("AppImage started before the previous pid exited")
	}
	_ = holder.Process.Kill()
	_, _ = holder.Process.Wait()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("relaunch did not finish")
	}
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		if _, err := os.Stat(marker); err == nil {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal("updated AppImage was not started after the previous pid exited")
}

func TestRestartRefusedUnlessReady(t *testing.T) {
	c := New()
	c.Exit = func(code int) { t.Fatalf("exit should not run, code %d", code) }
	if _, err := c.Restart(); err == nil {
		t.Fatal("expected restart to be refused")
	}
}

func TestDetectAppImageRequiresWritableParent(t *testing.T) {
	dir := t.TempDir()
	app := writeAppImage(t, dir, "img")
	path, can := DetectAppImage(func(key string) string {
		if key == "APPIMAGE" {
			return app
		}
		return ""
	})
	if path != app || !can {
		t.Fatalf("path=%s can=%v", path, can)
	}
	missing, can := DetectAppImage(func(key string) string {
		if key == "APPIMAGE" {
			return filepath.Join(dir, "missing.AppImage")
		}
		return ""
	})
	if can || missing == "" {
		t.Fatalf("missing file should not self-update: %s %v", missing, can)
	}
}

func TestStatusJSONFields(t *testing.T) {
	st := Status{State: StateIdle, CurrentVersion: "dev"}
	b, err := json.Marshal(st)
	if err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{
		"currentVersion", "latestVersion", "updateAvailable", "releaseName", "releaseUrl",
		"releaseNotes", "publishedAt", "assetName", "assetUrl", "assetSize", "assetSha256",
		"appImagePath", "canSelfUpdate", "state", "downloadedBytes", "totalBytes", "error",
	} {
		if !strings.Contains(string(b), `"`+key+`"`) {
			t.Errorf("missing json field %s in %s", key, b)
		}
	}
}

func TestCheckHTTPError(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, "nope", http.StatusBadGateway)
	}))
	t.Cleanup(srv.Close)
	c := New()
	c.HTTP = srv.Client()
	c.ReleasesURL = srv.URL
	c.CurrentVersion = "v0.2.1"
	st := c.Check(context.Background())
	if st.State != StateError || st.Error == "" {
		t.Fatalf("expected error status, got %+v", st)
	}
}

func TestInstallRejectsNonELFDownload(t *testing.T) {
	payload := []byte("not-an-elf-binary")
	srv := mockGitHub(t, "v0.2.2", payload, "sha256:"+sha256Hex(payload))
	dir := t.TempDir()
	app := writeAppImage(t, dir, "keep-me")
	c := testClient(t, srv, "v0.2.1", app)
	_ = c.Check(context.Background())
	if _, err := c.Install(); err != nil {
		t.Fatal(err)
	}
	st := waitState(t, c, StateError)
	if !strings.Contains(strings.ToLower(st.Error), "elf") {
		t.Fatalf("error = %q", st.Error)
	}
	got, _ := os.ReadFile(app)
	if string(got) != "keep-me" {
		t.Fatalf("original file changed: %q", got)
	}
}

func TestInstallRejectsMissingDigest(t *testing.T) {
	payload := elfPayload("new")
	srv := mockGitHub(t, "v0.2.2", payload, "")
	dir := t.TempDir()
	app := writeAppImage(t, dir, "keep-me")
	c := testClient(t, srv, "v0.2.1", app)
	_ = c.Check(context.Background())
	if _, err := c.Install(); err != nil {
		t.Fatal(err)
	}
	st := waitState(t, c, StateError)
	if !strings.Contains(strings.ToLower(st.Error), "sha-256") {
		t.Fatalf("error = %q", st.Error)
	}
	got, _ := os.ReadFile(app)
	if string(got) != "keep-me" {
		t.Fatalf("original file changed: %q", got)
	}
}

func TestVerifyAppImageRequiresDigest(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "app")
	if err := os.WriteFile(path, elfPayload("ok"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := VerifyAppImage(path, ""); err == nil {
		t.Fatal("expected missing digest to fail closed")
	}
}

func TestParseSHA256Digest(t *testing.T) {
	hex := sha256Hex([]byte("abc"))
	if got := parseSHA256Digest("sha256:" + hex); got != hex {
		t.Fatalf("got %s", got)
	}
	if got := parseSHA256Digest("md5:abcd"); got != "" {
		t.Fatalf("unexpected %s", got)
	}
}

func ExampleCompareVersions() {
	fmt.Println(CompareVersions("v0.2.1", "v0.2.2"))
	// Output: -1
}
