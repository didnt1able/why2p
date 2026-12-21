package routes

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func writeRouteFile(t *testing.T, body string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "route")
	content := "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT\n" + body
	if err := os.WriteFile(path, []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}
	return path
}

func TestDiagnoseMainTableDefaultRoute(t *testing.T) {
	route := writeRouteFile(t, "eth0\t00000000\t0102A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n")
	rep, err := DiagnoseWith("eth0", Source{
		RouteFile: route,
		IPv4:      func(string) string { return "192.168.1.20" },
	})
	if err != nil {
		t.Fatal(err)
	}
	if !rep.IsDefaultRoute || rep.Status != "ok" || rep.RoutedVia != "eth0" {
		t.Fatalf("main default should be OK: %+v", rep)
	}
	if rep.Warning != "" {
		t.Fatalf("unexpected warning: %s", rep.Warning)
	}
}

func TestDiagnoseNonDefaultInterface(t *testing.T) {
	route := writeRouteFile(t,
		"eth0\t00000000\t0102A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n"+
			"wg0\t00000000\t00000000\t0001\t0\t0\t0\t00000000\t0\t0\t0\n")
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

func TestDiagnoseVPNSplitDefault(t *testing.T) {
	// 0.0.0.0/1 and 128.0.0.0/1 via proton0, while eth0 still owns 0.0.0.0/0.
	route := writeRouteFile(t,
		"eth0\t00000000\t0102A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n"+
			"proton0\t00000000\t00000000\t0001\t0\t0\t0\t00000080\t0\t0\t0\n"+
			"proton0\t00000080\t00000000\t0001\t0\t0\t0\t00000080\t0\t0\t0\n")
	rep, err := DiagnoseWith("proton0", Source{
		RouteFile: route,
		IPv4:      func(string) string { return "10.2.0.2" },
	})
	if err != nil {
		t.Fatal(err)
	}
	if !rep.IsDefaultRoute || rep.RoutedVia != "proton0" || rep.Warning != "" {
		t.Fatalf("split default should clear warning: %+v", rep)
	}
}

func TestDiagnosePolicyRoutingComplete(t *testing.T) {
	route := writeRouteFile(t, "eth0\t00000000\t0102A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n")
	rep, err := DiagnoseWith("proton0", Source{
		RouteFile: route,
		IPv4:      func(string) string { return "10.2.0.2" },
		IP: func(args ...string) (string, error) {
			switch strings.Join(args, " ") {
			case "route get 1.1.1.1 from 10.2.0.2":
				return "1.1.1.1 from 10.2.0.2 via 10.2.0.1 dev proton0 table 100 src 10.2.0.2\n    cache\n", nil
			case "rule list":
				return "0:\tfrom all lookup local\n32764:\tfrom 10.2.0.2 lookup 100\n32766:\tfrom all lookup main\n", nil
			case "route show table all":
				return "default via 192.168.1.1 dev eth0\ndefault dev proton0 table 100\n", nil
			default:
				return "", nil
			}
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	if !rep.IsDefaultRoute || rep.Status != "ok" || rep.RoutedVia != "proton0" {
		t.Fatalf("complete policy routing should be OK: %+v", rep)
	}
}

func TestDiagnosePolicyRoutingFromRuleAndTable(t *testing.T) {
	route := writeRouteFile(t, "eth0\t00000000\t0102A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n")
	rep, err := DiagnoseWith("proton0", Source{
		RouteFile: route,
		IPv4:      func(string) string { return "10.2.0.2" },
		IP: func(args ...string) (string, error) {
			switch strings.Join(args, " ") {
			case "route get 1.1.1.1 from 10.2.0.2":
				return "", os.ErrNotExist
			case "rule list":
				return "32764:\tfrom 10.2.0.2/32 lookup 100\n", nil
			case "route show table all":
				return "default via 192.168.1.1 dev eth0\ndefault dev proton0 table 100\n", nil
			default:
				return "", nil
			}
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	if !rep.IsDefaultRoute || rep.RoutedVia != "proton0" {
		t.Fatalf("rule + table 100 should clear warning: %+v", rep)
	}
}

func TestDiagnosePolicyRoutingMissingRule(t *testing.T) {
	route := writeRouteFile(t, "eth0\t00000000\t0102A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n")
	rep, err := DiagnoseWith("proton0", Source{
		RouteFile: route,
		IPv4:      func(string) string { return "10.2.0.2" },
		IP: func(args ...string) (string, error) {
			switch strings.Join(args, " ") {
			case "route get 1.1.1.1 from 10.2.0.2":
				return "1.1.1.1 from 10.2.0.2 via 192.168.1.1 dev eth0 src 192.168.1.20\n", nil
			case "rule list":
				return "0:\tfrom all lookup local\n32766:\tfrom all lookup main\n", nil
			case "route show table all":
				return "default via 192.168.1.1 dev eth0\ndefault dev proton0 table 100\n", nil
			default:
				return "", nil
			}
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	if rep.IsDefaultRoute {
		t.Fatal("missing ip rule should still warn")
	}
	if !strings.Contains(rep.Warning, "rule is missing") {
		t.Fatalf("warning = %s", rep.Warning)
	}
	if len(rep.Commands) != 1 || !strings.Contains(rep.Commands[0], "ip rule add from 10.2.0.2/32 table 100") {
		t.Fatalf("commands = %#v", rep.Commands)
	}
}

func TestDiagnosePolicyRoutingMissingTableRoute(t *testing.T) {
	route := writeRouteFile(t, "eth0\t00000000\t0102A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n")
	rep, err := DiagnoseWith("proton0", Source{
		RouteFile: route,
		IPv4:      func(string) string { return "10.2.0.2" },
		IP: func(args ...string) (string, error) {
			switch strings.Join(args, " ") {
			case "route get 1.1.1.1 from 10.2.0.2":
				return "1.1.1.1 from 10.2.0.2 via 192.168.1.1 dev eth0 src 192.168.1.20\n", nil
			case "rule list":
				return "32764:\tfrom 10.2.0.2/32 lookup 100\n", nil
			case "route show table all":
				return "default via 192.168.1.1 dev eth0\n", nil
			default:
				return "", nil
			}
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	if rep.IsDefaultRoute {
		t.Fatal("missing table default should still warn")
	}
	if !strings.Contains(rep.Warning, "no default route via proton0") {
		t.Fatalf("warning = %s", rep.Warning)
	}
	if len(rep.Commands) != 1 || !strings.Contains(rep.Commands[0], "ip route add default dev proton0 table 100") {
		t.Fatalf("commands = %#v", rep.Commands)
	}
}

func TestParseRouteGetDev(t *testing.T) {
	out := "1.1.1.1 from 10.2.0.2 via 10.2.0.1 dev proton0 table 51820 src 10.2.0.2 uid 1000\n    cache\n"
	if got := ParseRouteGetDev(out); got != "proton0" {
		t.Fatalf("dev = %q", got)
	}
	if got := ParseRouteGetDev("1.1.1.1 via 192.168.1.1 dev eth0 src 192.168.1.20"); got != "eth0" {
		t.Fatalf("dev = %q", got)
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
