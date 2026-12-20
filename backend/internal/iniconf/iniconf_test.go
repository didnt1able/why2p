package iniconf

import "testing"

func TestParseAndRoundTrip(t *testing.T) {
	src := `
# comment
ipv4 = true
ifname = wg0

[httpproxy]
enabled = true
port = 4444
`
	f := Parse(src)
	if f.Get("", "ifname") != "wg0" {
		t.Fatalf("ifname = %q", f.Get("", "ifname"))
	}
	if !f.Bool("httpproxy", "enabled", false) {
		t.Fatal("expected httpproxy enabled")
	}
	f.Set("", "ifname4", "eth0")
	out := Parse(f.String())
	if out.Get("", "ifname4") != "eth0" {
		t.Fatalf("round trip lost ifname4: %s", f.String())
	}
}

func TestDeleteSection(t *testing.T) {
	f := New()
	f.Set("irc", "type", "client")
	f.DeleteSection("irc")
	if f.Get("irc", "type") != "" {
		t.Fatal("section still present")
	}
}
