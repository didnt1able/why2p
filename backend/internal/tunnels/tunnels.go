package tunnels

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"i2pd-desktop/backend/internal/iniconf"
)

type Tunnel struct {
	Name                 string `json:"name"`
	Type                 string `json:"type"`
	Address              string `json:"address,omitempty"`
	Host                 string `json:"host,omitempty"`
	Port                 string `json:"port,omitempty"`
	Destination          string `json:"destination,omitempty"`
	DestinationPort      string `json:"destinationport,omitempty"`
	Keys                 string `json:"keys,omitempty"`
	InPort               string `json:"inport,omitempty"`
	AccessList           string `json:"accesslist,omitempty"`
	InboundLength        string `json:"inboundLength,omitempty"`
	OutboundLength       string `json:"outboundLength,omitempty"`
	InboundQuantity      string `json:"inboundQuantity,omitempty"`
	OutboundQuantity     string `json:"outboundQuantity,omitempty"`
	SignatureType        string `json:"signaturetype,omitempty"`
	B32                  string `json:"b32,omitempty"`
}

var allowedTypes = map[string]bool{
	"client": true, "server": true, "http": true, "irc": true,
	"socks": true, "httpproxy": true, "udpclient": true, "udpserver": true,
}

func Load(path string) ([]Tunnel, error) {
	f, err := iniconf.Load(path)
	if err != nil {
		if os.IsNotExist(err) {
			return []Tunnel{}, nil
		}
		return nil, err
	}
	return FromINI(f), nil
}

func FromINI(f *iniconf.File) []Tunnel {
	out := make([]Tunnel, 0, len(f.Order))
	seen := map[string]bool{}
	names := append([]string{}, f.Order...)
	for name := range f.Sections {
		found := false
		for _, n := range names {
			if n == name {
				found = true
				break
			}
		}
		if !found {
			names = append(names, name)
		}
	}
	for _, name := range names {
		if seen[name] {
			continue
		}
		seen[name] = true
		sec := f.Sections[name]
		if sec == nil {
			continue
		}
		out = append(out, Tunnel{
			Name:             name,
			Type:             sec["type"],
			Address:          sec["address"],
			Host:             sec["host"],
			Port:             sec["port"],
			Destination:      sec["destination"],
			DestinationPort:  sec["destinationport"],
			Keys:             sec["keys"],
			InPort:           sec["inport"],
			AccessList:       sec["accesslist"],
			InboundLength:    sec["inbound.length"],
			OutboundLength:   sec["outbound.length"],
			InboundQuantity:  sec["inbound.quantity"],
			OutboundQuantity: sec["outbound.quantity"],
			SignatureType:    sec["signaturetype"],
		})
	}
	return out
}

func Save(path string, list []Tunnel) error {
	f := iniconf.New()
	for _, t := range list {
		if err := Validate(t); err != nil {
			return err
		}
		writeTunnel(f, t)
	}
	header := "# I2P Desktop tunnels.conf\n# Managed by the desktop app; comments may be rewritten on save.\n\n"
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(header+f.String()), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func Validate(t Tunnel) error {
	if strings.TrimSpace(t.Name) == "" {
		return fmt.Errorf("tunnel name is required")
	}
	if strings.ContainsAny(t.Name, "[]=\n") {
		return fmt.Errorf("tunnel name contains invalid characters")
	}
	if !allowedTypes[t.Type] {
		return fmt.Errorf("unsupported tunnel type %q", t.Type)
	}
	if t.Port == "" {
		return fmt.Errorf("tunnel %s: port is required", t.Name)
	}
	switch t.Type {
	case "client", "udpclient":
		if t.Destination == "" {
			return fmt.Errorf("tunnel %s: destination is required", t.Name)
		}
	case "server", "http", "irc", "udpserver":
		if t.Host == "" && t.Address == "" {
			return fmt.Errorf("tunnel %s: host is required", t.Name)
		}
	}
	return nil
}

func ValidateRaw(text string) error {
	f := iniconf.Parse(text)
	for _, t := range FromINI(f) {
		if t.Type == "" {
			return fmt.Errorf("section %s is missing type", t.Name)
		}
		if err := Validate(t); err != nil {
			return err
		}
	}
	return nil
}

func writeTunnel(f *iniconf.File, t Tunnel) {
	set := func(k, v string) {
		if strings.TrimSpace(v) != "" {
			f.Set(t.Name, k, v)
		}
	}
	f.Set(t.Name, "type", t.Type)
	set("address", t.Address)
	set("host", t.Host)
	set("port", t.Port)
	set("destination", t.Destination)
	set("destinationport", t.DestinationPort)
	set("keys", t.Keys)
	set("inport", t.InPort)
	set("accesslist", t.AccessList)
	set("inbound.length", t.InboundLength)
	set("outbound.length", t.OutboundLength)
	set("inbound.quantity", t.InboundQuantity)
	set("outbound.quantity", t.OutboundQuantity)
	set("signaturetype", t.SignatureType)
}

func KeysDir(dataDir string) string {
	return dataDir
}

func ResolveKeysPath(dataDir, keys string) string {
	if keys == "" {
		return ""
	}
	if filepath.IsAbs(keys) {
		return keys
	}
	return filepath.Join(dataDir, keys)
}
