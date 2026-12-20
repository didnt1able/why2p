package browser

import (
	"strings"
	"testing"
)

func TestFirefoxUserJS(t *testing.T) {
	js := FirefoxUserJS(4444)
	for _, want := range []string{
		`network.proxy.type", 1`,
		`network.proxy.http", "127.0.0.1"`,
		`network.proxy.http_port", 4444`,
		`network.proxy.ssl_port", 4444`,
		`network.proxy.socks_remote_dns", true`,
		`media.peerconnection.enabled", false`,
	} {
		if !strings.Contains(js, want) {
			t.Fatalf("missing %s in\n%s", want, js)
		}
	}
}
