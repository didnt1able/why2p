package reachability

import (
	"strings"
	"testing"
	"time"
)

func TestI2PDStatusCodesAndWebconsole(t *testing.T) {
	codes := []struct {
		code int
		want string
	}{
		{0, "OK"},
		{1, "Firewalled"},
		{2, "Testing"},
		{3, "Proxy"},
		{4, "Mesh"},
		{5, "Stan"},
		{11, "Symmetric NAT"},
		{8, "I2CP error"},
		{14, "UDP disabled and TCP unset"},
	}
	for _, tc := range codes {
		got := Explain(Input{Running: true, ControlOK: true, Code: tc.code, UptimeMs: 60_000}).Label
		if got != tc.want {
			t.Fatalf("code %d label = %q, want %q", tc.code, got, tc.want)
		}
	}

	page := `<b>Network status:</b> Unknown (Testing)<br>
<b>Network status v6:</b> OK<br>`
	console := ParseConsole(page)
	if !console.HasV4 || !console.Testing || console.V4 != "Unknown" || console.V6 != "OK" {
		t.Fatalf("console = %+v", console)
	}
	got := Explain(Input{
		Running: true, Code: 2, Console: console.V4 + " (Testing)", UptimeMs: 30_000, Port: "12345",
	})
	if got.Label != "Testing" || got.Source != "webconsole" {
		t.Fatalf("testing fallback = %+v", got)
	}
	if !strings.Contains(got.Explanation, "Testing inbound reachability") || !strings.Contains(got.Explanation, "12345") {
		t.Fatalf("warmup explanation = %q", got.Explanation)
	}

	stuck := Explain(Input{
		Running: true, ControlOK: true, Code: 2, Console: "Unknown (Testing)",
		UptimeMs: 8 * 60 * 1000, Port: "18888", IfName: "proton0", UPnP: false,
		OutboundTunnels: 4, InState: 8 * time.Minute,
	})
	if stuck.Label != "Testing" {
		t.Fatal(stuck.Label)
	}
	if !strings.Contains(stuck.Explanation, "Still testing after 8m") || !strings.Contains(stuck.Explanation, "proton0") {
		t.Fatalf("stuck explanation = %q", stuck.Explanation)
	}
	if stuck.Detail != "In this state for 8m" {
		t.Fatal(stuck.Detail)
	}

	fire := Explain(Input{Running: true, ControlOK: true, Code: 1, Console: "Firewalled", Port: "18888", InState: time.Minute})
	if fire.Label != "Firewalled" || !strings.Contains(fire.Explanation, "introducers") {
		t.Fatalf("firewalled = %+v", fire)
	}
	sym := Explain(Input{Running: true, Console: "Firewalled - Symmetric NAT", Code: 1, Port: "18888"})
	if sym.Label != "Symmetric NAT" || !strings.Contains(sym.Explanation, "different external port") {
		t.Fatalf("symmetric = %+v", sym)
	}
	ok := Explain(Input{Running: true, ControlOK: true, Code: 0, Console: "OK", Port: "18888"})
	if ok.Label != "OK" || !strings.Contains(ok.Explanation, "Reachable") {
		t.Fatalf("ok = %+v", ok)
	}
	down := Explain(Input{Running: false})
	if down.Label != "Offline" {
		t.Fatal(down.Label)
	}
	blind := Explain(Input{Running: true})
	if blind.Label == "Unknown" || blind.Label != "Checking" {
		t.Fatalf("running without a report = %+v", blind)
	}
}
