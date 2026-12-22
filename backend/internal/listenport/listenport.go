package listenport

import (
	"bufio"
	"fmt"
	"os"
	"strings"
)

// PortListening reports whether a TCP port is in LISTEN state.
// It reads the kernel socket tables and does not open a client connection,
// so protocol servers such as SAM and the HTTP proxy are left undisturbed.
func PortListening(port int) bool {
	if port <= 0 || port > 65535 {
		return false
	}
	want := fmt.Sprintf("%04X", port)
	return tableHasListen("/proc/net/tcp", want) || tableHasListen("/proc/net/tcp6", want)
}

func tableHasListen(path, portHex string) bool {
	f, err := os.Open(path)
	if err != nil {
		return false
	}
	defer f.Close()
	scanner := bufio.NewScanner(f)
	if !scanner.Scan() {
		return false
	}
	for scanner.Scan() {
		fields := strings.Fields(scanner.Text())
		if len(fields) < 4 || fields[3] != "0A" {
			continue
		}
		local := fields[1]
		colon := strings.LastIndex(local, ":")
		if colon < 0 || colon+1 >= len(local) {
			continue
		}
		if strings.EqualFold(local[colon+1:], portHex) {
			return true
		}
	}
	return false
}
