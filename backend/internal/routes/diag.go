package routes

import (
	"bufio"
	"encoding/hex"
	"fmt"
	"net"
	"os"
	"os/exec"
	"strconv"
	"strings"
)

type Report struct {
	IfName         string   `json:"ifname"`
	IPv4           string   `json:"ipv4"`
	DefaultIfName  string   `json:"defaultIfname"`
	IsDefaultRoute bool     `json:"isDefaultRoute"`
	RoutedVia      string   `json:"routedVia,omitempty"`
	Status         string   `json:"status"`
	Warning        string   `json:"warning,omitempty"`
	Commands       []string `json:"commands,omitempty"`
	RouteLine      string   `json:"routeLine,omitempty"`
	RuleLine       string   `json:"ruleLine,omitempty"`
	Table          string   `json:"table,omitempty"`
}

// Source supplies routing data. Tests inject fixtures; production reads the live kernel.
type Source struct {
	RouteFile string
	IPv4      func(ifname string) string
	IP        func(args ...string) (string, error)
}

type procRoute struct {
	Iface string
	Dest  net.IP
	Mask  net.IP
}

type policyRule struct {
	From  string
	Table string
}

func Diagnose(ifname, routeFile string) (Report, error) {
	src := LiveSource()
	if routeFile != "" {
		src.RouteFile = routeFile
		if routeFile != "/proc/net/route" {
			// Fixture files describe the main table only; do not mix in the host kernel.
			src.IP = nil
		}
	}
	return DiagnoseWith(ifname, src)
}

func LiveSource() Source {
	return Source{
		RouteFile: "/proc/net/route",
		IPv4:      firstIPv4,
		IP:        runIP,
	}
}

func DiagnoseWith(ifname string, src Source) (Report, error) {
	if src.RouteFile == "" {
		src.RouteFile = "/proc/net/route"
	}
	if src.IPv4 == nil {
		src.IPv4 = firstIPv4
	}
	rep := Report{IfName: ifname, Status: "ok", IsDefaultRoute: true}
	if ifname == "" {
		return rep, nil
	}

	routes, err := readProcRoutes(src.RouteFile)
	if err != nil {
		return rep, err
	}
	rep.DefaultIfName = defaultInterface(routes)
	rep.IPv4 = src.IPv4(ifname)

	if routed, via := mainTableRoutesVia(routes, ifname); routed {
		rep.Table = "main"
		rep.RouteLine = "dev " + via
		return okReport(rep, via), nil
	}

	if src.IP != nil && rep.IPv4 != "" {
		if out, err := src.IP("route", "get", "1.1.1.1", "from", rep.IPv4); err == nil {
			line := firstLine(out)
			if line != "" {
				rep.RouteLine = line
			}
			if ParseRouteGetDev(out) == ifname {
				if table := fieldAfter(strings.Fields(line), "table"); table != "" {
					rep.Table = table
				} else {
					rep.Table = "main"
				}
				return okReport(rep, ifname), nil
			}
		}
	}

	rules, tableRoutes := policySnapshot(src)
	if hasRule, table := ruleForSource(rules, rep.IPv4); hasRule && routedViaPolicy(rules, tableRoutes, rep.IPv4, ifname) {
		rep.Table = table
		rep.RuleLine = fmt.Sprintf("from %s lookup %s", rep.IPv4, table)
		if rep.RouteLine == "" {
			rep.RouteLine = fmt.Sprintf("dev %s table %s", ifname, table)
		}
		return okReport(rep, ifname), nil
	}

	rep.IsDefaultRoute = false
	rep.Status = "warning"
	rep.Warning, rep.Commands = policyWarning(rep, rules, tableRoutes)
	if rep.Table == "" {
		rep.Table = "main"
	}
	if rep.RouteLine == "" && rep.DefaultIfName != "" {
		rep.RouteLine = "dev " + rep.DefaultIfName
	}
	if hasRule, table := ruleForSource(rules, rep.IPv4); hasRule {
		rep.Table = table
		rep.RuleLine = fmt.Sprintf("from %s lookup %s", emptyDash(rep.IPv4), table)
	}
	return rep, nil
}

func firstLine(out string) string {
	for _, line := range strings.Split(out, "\n") {
		line = strings.TrimSpace(line)
		if line != "" {
			return line
		}
	}
	return ""
}

func okReport(rep Report, via string) Report {
	rep.IsDefaultRoute = true
	rep.Status = "ok"
	rep.RoutedVia = via
	rep.Warning = ""
	rep.Commands = nil
	return rep
}

func policyWarning(rep Report, rules []policyRule, tables map[string]string) (string, []string) {
	src := rep.IPv4
	if src == "" {
		src = "<ipv4>"
	}
	table := "100"
	hasRule, ruleTable := ruleForSource(rules, rep.IPv4)
	if hasRule && ruleTable != "" {
		table = ruleTable
	}
	hasTable := tableRoutesVia(tables[table], rep.IfName) || tableRoutesVia(tables["100"], rep.IfName)
	if hasTable && tables[table] == "" {
		table = "100"
	}
	ruleCmd := fmt.Sprintf("sudo ip rule add from %s/32 table %s", src, table)
	routeCmd := fmt.Sprintf("sudo ip route add default dev %s table %s", rep.IfName, table)

	switch {
	case hasTable && !hasRule:
		return fmt.Sprintf("Table %s already has a default route via %s, but the matching rule is missing. Add: %s", table, rep.IfName, ruleCmd), []string{ruleCmd}
	case hasRule && !hasTable:
		return fmt.Sprintf("A rule already sends %s to table %s, but table %s has no default route via %s. Add: %s", emptyDash(rep.IPv4), table, table, rep.IfName, routeCmd), []string{routeCmd}
	default:
		return fmt.Sprintf("%s is not the default route (currently %s). Add policy routing so traffic sourced from %s leaves through %s.", rep.IfName, emptyDash(rep.DefaultIfName), emptyDash(rep.IPv4), rep.IfName), []string{ruleCmd, routeCmd}
	}
}

func policySnapshot(src Source) ([]policyRule, map[string]string) {
	tables := map[string]string{}
	var rules []policyRule
	if src.IP == nil {
		return rules, tables
	}
	if out, err := src.IP("rule", "list"); err == nil {
		rules = ParseIPRules(out)
	}
	if out, err := src.IP("route", "show", "table", "all"); err == nil {
		tables = ParseTableRoutes(out)
	} else {
		if out, err := src.IP("route", "show", "table", "100"); err == nil {
			tables["100"] = out
		}
	}
	return rules, tables
}

func routedViaPolicy(rules []policyRule, tables map[string]string, ipv4, ifname string) bool {
	if ipv4 == "" {
		return false
	}
	for _, rule := range rules {
		if !ruleMatchesSource(rule.From, ipv4) {
			continue
		}
		if tableRoutesVia(tables[rule.Table], ifname) {
			return true
		}
	}
	return false
}

func ruleForSource(rules []policyRule, ipv4 string) (bool, string) {
	if ipv4 == "" {
		return false, ""
	}
	for _, rule := range rules {
		if ruleMatchesSource(rule.From, ipv4) {
			return true, rule.Table
		}
	}
	return false, ""
}

func ruleMatchesSource(from, ipv4 string) bool {
	from = strings.TrimSpace(from)
	return from == ipv4 || from == ipv4+"/32"
}

func tableRoutesVia(tableText, ifname string) bool {
	if tableText == "" || ifname == "" {
		return false
	}
	hasHalf, hasOtherHalf := false, false
	for _, line := range strings.Split(tableText, "\n") {
		fields := strings.Fields(line)
		if len(fields) == 0 {
			continue
		}
		dev := fieldAfter(fields, "dev")
		if dev != ifname {
			continue
		}
		switch fields[0] {
		case "default":
			return true
		case "0.0.0.0/1":
			hasHalf = true
		case "128.0.0.0/1":
			hasOtherHalf = true
		}
	}
	return hasHalf && hasOtherHalf
}

func mainTableRoutesVia(routes []procRoute, ifname string) (bool, string) {
	if defaultInterface(routes) == ifname {
		return true, ifname
	}
	var low, high bool
	for _, rt := range routes {
		if rt.Iface != ifname || rt.Mask == nil || rt.Dest == nil {
			continue
		}
		if ones, bits := maskSize(rt.Mask); bits == 32 && ones == 1 {
			if rt.Dest.Equal(net.IPv4zero) {
				low = true
			}
			if rt.Dest.Equal(net.IPv4(128, 0, 0, 0)) {
				high = true
			}
		}
	}
	if low && high {
		return true, ifname
	}
	return false, ""
}

func defaultInterface(routes []procRoute) string {
	for _, rt := range routes {
		if rt.Dest != nil && rt.Dest.Equal(net.IPv4zero) && maskSizeOnes(rt.Mask) == 0 {
			return rt.Iface
		}
	}
	return ""
}

func readProcRoutes(path string) ([]procRoute, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var out []procRoute
	sc := bufio.NewScanner(f)
	if sc.Scan() {
		// header
	}
	for sc.Scan() {
		fields := strings.Fields(sc.Text())
		if len(fields) < 8 {
			continue
		}
		dest, err := parseHexIPv4(fields[1])
		if err != nil {
			continue
		}
		mask, err := parseHexIPv4(fields[7])
		if err != nil {
			continue
		}
		out = append(out, procRoute{Iface: fields[0], Dest: dest, Mask: mask})
	}
	return out, sc.Err()
}

// ParseRouteGetDev extracts the output interface from `ip route get` text.
func ParseRouteGetDev(out string) string {
	return fieldAfter(strings.Fields(out), "dev")
}

// ParseIPRules parses `ip rule list` output.
func ParseIPRules(out string) []policyRule {
	var rules []policyRule
	for _, line := range strings.Split(out, "\n") {
		fields := strings.Fields(line)
		if len(fields) == 0 {
			continue
		}
		from := fieldAfter(fields, "from")
		table := fieldAfter(fields, "lookup")
		if table == "" {
			table = fieldAfter(fields, "table")
		}
		if from == "" || table == "" {
			continue
		}
		rules = append(rules, policyRule{From: from, Table: table})
	}
	return rules
}

// ParseTableRoutes groups `ip route show table all` lines by table name.
func ParseTableRoutes(out string) map[string]string {
	tables := map[string][]string{}
	for _, line := range strings.Split(out, "\n") {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		fields := strings.Fields(line)
		table := fieldAfter(fields, "table")
		if table == "" {
			table = "main"
		}
		tables[table] = append(tables[table], line)
	}
	outMap := map[string]string{}
	for name, lines := range tables {
		outMap[name] = strings.Join(lines, "\n")
	}
	return outMap
}

func fieldAfter(fields []string, key string) string {
	for i := 0; i < len(fields)-1; i++ {
		if fields[i] == key {
			return fields[i+1]
		}
	}
	return ""
}

func parseHexIPv4(h string) (net.IP, error) {
	raw, err := hex.DecodeString(h)
	if err != nil || len(raw) != 4 {
		return nil, fmt.Errorf("bad route address")
	}
	return net.IPv4(raw[3], raw[2], raw[1], raw[0]), nil
}

func maskSize(mask net.IP) (ones, bits int) {
	v4 := mask.To4()
	if v4 == nil {
		return 0, 0
	}
	ones, bits = net.IPMask(v4).Size()
	return ones, bits
}

func maskSizeOnes(mask net.IP) int {
	ones, _ := maskSize(mask)
	if mask != nil && mask.Equal(net.IPv4zero) {
		return 0
	}
	return ones
}

func firstIPv4(ifname string) string {
	iface, err := net.InterfaceByName(ifname)
	if err != nil {
		return ""
	}
	addrs, err := iface.Addrs()
	if err != nil {
		return ""
	}
	for _, a := range addrs {
		ip, _, err := net.ParseCIDR(a.String())
		if err != nil {
			continue
		}
		if v4 := ip.To4(); v4 != nil {
			return v4.String()
		}
	}
	return ""
}

func emptyDash(s string) string {
	if s == "" {
		return "unknown"
	}
	return s
}

func ParseTableID(s string) int {
	n, _ := strconv.Atoi(s)
	return n
}

func runIP(args ...string) (string, error) {
	bin := lookIP()
	if bin == "" {
		return "", fmt.Errorf("ip command not found")
	}
	cmd := exec.Command(bin, args...)
	out, err := cmd.CombinedOutput()
	return string(out), err
}

func lookIP() string {
	for _, candidate := range []string{"ip", "/usr/sbin/ip", "/sbin/ip", "/usr/bin/ip"} {
		if strings.Contains(candidate, "/") {
			if _, err := os.Stat(candidate); err == nil {
				return candidate
			}
			continue
		}
		if path, err := exec.LookPath(candidate); err == nil {
			return path
		}
	}
	return ""
}

// DefaultInterface returns the main-table default-route interface.
func DefaultInterface(routeFile string) (string, error) {
	routes, err := readProcRoutes(routeFile)
	if err != nil {
		return "", err
	}
	return defaultInterface(routes), nil
}
