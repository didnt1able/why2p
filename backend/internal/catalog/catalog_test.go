package catalog

import "testing"

func TestDirectoryAndPresets(t *testing.T) {
	sites := Directory()
	if len(sites) < 8 {
		t.Fatalf("directory too small: %d", len(sites))
	}
	found := false
	for _, s := range sites {
		if s.Host == "stats.i2p" {
			found = true
		}
	}
	if !found {
		t.Fatal("stats.i2p missing")
	}
	if len(TunnelPresets()) < 6 {
		t.Fatal("expected tunnel presets")
	}
	if len(PerfPresets()) != 4 {
		t.Fatal("expected four performance presets")
	}
}
