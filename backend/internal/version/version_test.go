package version

import "testing"

func TestCurrentFallsBackToDev(t *testing.T) {
	orig := Version
	t.Cleanup(func() { Version = orig })

	Version = "  "
	if got := Current(); got != "dev" {
		t.Fatalf("empty version = %q", got)
	}
	Version = "v0.2.1"
	if got := Current(); got != "v0.2.1" {
		t.Fatalf("injected version = %q", got)
	}
}
