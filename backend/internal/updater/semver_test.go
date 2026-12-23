package updater

import "testing"

func TestCompareVersions(t *testing.T) {
	cases := []struct {
		a, b string
		want int
	}{
		{"v0.2.1", "v0.2.2", -1},
		{"0.2.1", "v0.2.1", 0},
		{"v0.2.2", "v0.2.1", 1},
		{"v0.2.1", "0.2.1", 0},
		{"v1.0.0", "v0.9.9", 1},
		{"dev", "v0.2.1", -1},
		{"", "v0.1.0", -1},
		{"DEV", "dev", 0},
		{"v0.2.1", "dev", 1},
		{"v0.2.1-1-gabc1234", "v0.2.1", 0},
		{"v0.2.1", "v0.2.1-1-gabc1234", 0},
		{"v0.2.1-rc1", "v0.2.1", -1},
		{"v0.3.0", "v0.2.9", 1},
		{"v0.2", "v0.2.0", 0},
		{"v0.2.1+4", "v0.2.1", 0},
	}
	for _, tc := range cases {
		if got := CompareVersions(tc.a, tc.b); got != tc.want {
			t.Errorf("CompareVersions(%q, %q) = %d, want %d", tc.a, tc.b, got, tc.want)
		}
	}
}

func TestNewer(t *testing.T) {
	if !Newer("v0.2.1", "v0.2.2") {
		t.Fatal("expected v0.2.2 to be newer than v0.2.1")
	}
	if Newer("v0.2.1", "v0.2.1") {
		t.Fatal("same version should not be newer")
	}
	if !Newer("dev", "v0.2.1") {
		t.Fatal("dev builds should see a numbered release as newer")
	}
	if Newer("v0.2.1", "") {
		t.Fatal("empty latest should not count as newer")
	}
}
