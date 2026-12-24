package proxy

import (
	"fmt"

	"i2pd-desktop/backend/internal/listenport"
)

type Health struct {
	HTTPProxyOK  bool   `json:"httpProxyOk"`
	SOCKSProxyOK bool   `json:"socksProxyOk"`
	HTTPI2POK    bool   `json:"httpI2pOk"`
	Message      string `json:"message"`
}

func Check(httpPort, socksPort int) Health {
	h := Health{}
	h.HTTPProxyOK = listenport.PortListening(httpPort)
	h.SOCKSProxyOK = listenport.PortListening(socksPort)
	switch {
	case h.HTTPProxyOK && h.SOCKSProxyOK:
		h.Message = "HTTP and SOCKS proxies are listening."
	case h.HTTPProxyOK || h.SOCKSProxyOK:
		h.Message = "Only one proxy port is listening."
	default:
		h.Message = "HTTP and SOCKS proxy ports are not listening. Start the router first."
	}
	return h
}

func PAC(httpPort int) string {
	return fmt.Sprintf(`function FindProxyForURL(url, host) {
  host = host.toLowerCase();
  if (host === "127.0.0.1" || host === "localhost" || host === "::1" || host === "[::1]") {
    return "DIRECT";
  }
  return "PROXY 127.0.0.1:%d";
}
`, httpPort)
}
