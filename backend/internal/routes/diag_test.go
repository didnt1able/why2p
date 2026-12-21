package routes

import (
	"os"
	"path/filepath"
	"testing"
)

func TestDiagnoseNonDefaultInterface(t *testing.T) {
	dir := t.TempDir()
	route := filepath.Join(dir, "route")
	// Iface Destination Gateway Flags RefCnt Use Metric Mask MTU Window IRTT
	content := "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT\n" +
		"eth0\t00000000\t0102A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n" +
		"wg0\t00000000\t00000000\t0001\t0\t0\t0\t00000000\t0\t0\t0\n"
	if err := os.WriteFile(route, []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}
	rep, err := Diagnose("wg0", route)
	if err != nil {
		t.Fatal(err)
	}
	if rep.DefaultIfName != "eth0" {
		t.Fatalf("default = %s", rep.DefaultIfName)
	}
	if rep.IsDefaultRoute {
		t.Fatal("wg0 should not be default")
	}
	if len(rep.Commands) != 2 {
		t.Fatalf("commands = %#v", rep.Commands)
	}
}

func TestDefaultInterfaceEmptyIfname(t *testing.T) {
	rep, err := Diagnose("", "/no/such/route")
	if err != nil {
		t.Fatal(err)
	}
	if !rep.IsDefaultRoute {
		t.Fatal("empty ifname should be treated as default route")
	}
}
