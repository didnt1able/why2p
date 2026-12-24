package version

import "strings"

// Version is the desktop app version. Release and AppImage builds overwrite
// this with Go -ldflags "-X i2pd-desktop/backend/internal/version.Version=...".
var Version = "dev"

// Current returns the injected version, or "dev" when the binary was built
// without a tag or workflow version.
func Current() string {
	v := strings.TrimSpace(Version)
	if v == "" {
		return "dev"
	}
	return v
}
