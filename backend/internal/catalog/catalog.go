package catalog

import "i2pd-desktop/backend/internal/tunnels"

type Site struct {
	Host        string `json:"host"`
	Name        string `json:"name"`
	Category    string `json:"category"`
	Description string `json:"description"`
}

func Directory() []Site {
	return []Site{
		{Host: "stats.i2p", Name: "stats.i2p", Category: "stats", Description: "Network statistics and the official jump service helper."},
		{Host: "reg.i2p", Name: "reg.i2p", Category: "reg", Description: "Register a human-readable .i2p hostname for your destination."},
		{Host: "notbob.i2p", Name: "notbob.i2p", Category: "search", Description: "Community search engine for public eepsites."},
		{Host: "identiguy.i2p", Name: "identiguy.i2p", Category: "reg", Description: "Addressbook subscription and hostname lookup service."},
		{Host: "i2pforum.i2p", Name: "i2pforum.i2p", Category: "forums", Description: "Community discussion forum for I2P users and operators."},
		{Host: "git.idk.i2p", Name: "git.idk.i2p", Category: "git", Description: "Public Git hosting reachable only over I2P."},
		{Host: "postman.i2p", Name: "postman.i2p", Category: "mail", Description: "I2P mail and messaging portal."},
		{Host: "tracker2.postman.i2p", Name: "tracker2.postman.i2p", Category: "trackers", Description: "Community BitTorrent tracker for I2P peers."},
		{Host: "paste.i2p", Name: "paste.i2p", Category: "paste", Description: "Anonymous paste service on I2P."},
		{Host: "forum.i2p", Name: "forum.i2p", Category: "forums", Description: "Long-running community forum mirror and discussion board."},
	}
}

type TunnelPreset struct {
	ID          string         `json:"id"`
	Name        string         `json:"name"`
	Description string         `json:"description"`
	Tunnel      tunnels.Tunnel `json:"tunnel"`
}

func TunnelPresets() []TunnelPreset {
	return []TunnelPreset{
		{ID: "irc", Name: "I2P IRC client", Description: "Local IRC client tunnel to irc.ilita.i2p.", Tunnel: tunnels.Tunnel{Name: "irc", Type: "client", Address: "127.0.0.1", Port: "6668", Destination: "irc.ilita.i2p", Keys: "irc.dat"}},
		{ID: "ssh-client", Name: "SSH over I2P client", Description: "Connect to a remote I2P SSH destination.", Tunnel: tunnels.Tunnel{Name: "ssh-client", Type: "client", Address: "127.0.0.1", Port: "2222", Destination: "example.i2p", DestinationPort: "22"}},
		{ID: "ssh-server", Name: "SSH over I2P server", Description: "Publish local SSH as an I2P server tunnel.", Tunnel: tunnels.Tunnel{Name: "ssh-server", Type: "server", Host: "127.0.0.1", Port: "22", Keys: "ssh-server.dat"}},
		{ID: "git", Name: "Git over I2P", Description: "Client tunnel for git:// style I2P Git hosts.", Tunnel: tunnels.Tunnel{Name: "git", Type: "client", Address: "127.0.0.1", Port: "9418", Destination: "git.idk.i2p"}},
		{ID: "http-server", Name: "HTTP Server", Description: "Publish a local website through an HTTP server tunnel.", Tunnel: tunnels.Tunnel{Name: "website", Type: "http", Host: "127.0.0.1", Port: "8080", Keys: "website.dat"}},
		{ID: "socks", Name: "SOCKS5 Client", Description: "Extra local SOCKS5 proxy on port 14447.", Tunnel: tunnels.Tunnel{Name: "socks-alt", Type: "socks", Address: "127.0.0.1", Port: "14447"}},
		{ID: "sam", Name: "SAM / qBittorrent helper", Description: "Enable the local SAM bridge on 127.0.0.1:7656 for I2P-aware apps such as qBittorrent.", Tunnel: tunnels.Tunnel{}},
	}
}

type PerfPreset struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Bandwidth string `json:"bandwidth"`
	Share     int    `json:"share"`
	NoTransit bool   `json:"notransit"`
	Floodfill bool   `json:"floodfill"`
	Hops      string `json:"hops"`
	Quantity  string `json:"quantity"`
	Summary   string `json:"summary"`
}

func PerfPresets() []PerfPreset {
	return []PerfPreset{
		{ID: "stealth", Name: "Stealth", Bandwidth: "256", Share: 40, NoTransit: true, Floodfill: false, Hops: "3", Quantity: "3", Summary: "No transit, modest bandwidth, 3-hop tunnels."},
		{ID: "balanced", Name: "Balanced", Bandwidth: "L", Share: 100, NoTransit: false, Floodfill: false, Hops: "3", Quantity: "5", Summary: "Default desktop balance of speed and share."},
		{ID: "fast", Name: "Fast", Bandwidth: "X", Share: 100, NoTransit: false, Floodfill: false, Hops: "3", Quantity: "8", Summary: "Higher bandwidth and more tunnels for throughput."},
		{ID: "floodfill", Name: "High-Share / Floodfill", Bandwidth: "X", Share: 100, NoTransit: false, Floodfill: true, Hops: "3", Quantity: "6", Summary: "Share more capacity and act as a floodfill."},
	}
}
