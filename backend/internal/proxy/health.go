package proxy

import (
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"time"
)

type Health struct {
	HTTPProxyOK  bool   `json:"httpProxyOk"`
	SOCKSProxyOK bool   `json:"socksProxyOk"`
	HTTPI2POK    bool   `json:"httpI2pOk"`
	Message      string `json:"message"`
}

func Check(httpPort, socksPort int) Health {
	h := Health{}
	h.HTTPProxyOK = tcpOpen("127.0.0.1", httpPort)
	h.SOCKSProxyOK = tcpOpen("127.0.0.1", socksPort)
	if h.HTTPProxyOK {
		proxyURL, _ := url.Parse(fmt.Sprintf("http://127.0.0.1:%d", httpPort))
		client := &http.Client{
			Timeout: 8 * time.Second,
			Transport: &http.Transport{
				Proxy: http.ProxyURL(proxyURL),
			},
		}
		resp, err := client.Get("http://proxy.i2p/?i2pd_desktop_health=1")
		if err == nil {
			io.Copy(io.Discard, resp.Body)
			resp.Body.Close()
			h.HTTPI2POK = resp.StatusCode > 0
		}
	}
	switch {
	case h.HTTPProxyOK && h.SOCKSProxyOK && h.HTTPI2POK:
		h.Message = "HTTP and SOCKS proxies are listening; I2P HTTP proxy responded."
	case h.HTTPProxyOK && h.SOCKSProxyOK:
		h.Message = "Proxies are listening. I2P name resolution may still be warming up."
	case h.HTTPProxyOK || h.SOCKSProxyOK:
		h.Message = "Only one proxy port is reachable."
	default:
		h.Message = "HTTP and SOCKS proxy ports are not reachable. Start the router first."
	}
	return h
}

func PAC(httpPort int) string {
	return fmt.Sprintf(`function FindProxyForURL(url, host) {
  if (dnsDomainIs(host, ".i2p") || shExpMatch(host, "*.i2p")) {
    return "PROXY 127.0.0.1:%d";
  }
  return "DIRECT";
}
`, httpPort)
}

func tcpOpen(host string, port int) bool {
	conn, err := net.DialTimeout("tcp", fmt.Sprintf("%s:%d", host, port), 800*time.Millisecond)
	if err != nil {
		return false
	}
	_ = conn.Close()
	return true
}
