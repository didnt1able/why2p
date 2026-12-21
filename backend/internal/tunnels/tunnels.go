package tunnels

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"i2pd-desktop/backend/internal/iniconf"
)

// disabledMarker prefixes a one-line JSON archive of tunnels that must not be
// loaded by i2pd. i2pd starts every tunnels.conf section that has a type, and
// it ignores an enabled key, so a disabled tunnel is kept out of the active
// sections and stored in this comment. iniconf and i2pd both skip '#' lines.
const disabledMarker = "# i2pd-desktop-disabled: "

type Tunnel struct {
	Name             string `json:"name"`
	Type             string `json:"type"`
	Address          string `json:"address,omitempty"`
	Host             string `json:"host,omitempty"`
	Port             string `json:"port,omitempty"`
	Destination      string `json:"destination,omitempty"`
	DestinationPort  string `json:"destinationport,omitempty"`
	Keys             string `json:"keys,omitempty"`
	InPort           string `json:"inport,omitempty"`
	AccessList       string `json:"accesslist,omitempty"`
	InboundLength    string `json:"inboundLength,omitempty"`
	OutboundLength   string `json:"outboundLength,omitempty"`
	InboundQuantity  string `json:"inboundQuantity,omitempty"`
	OutboundQuantity string `json:"outboundQuantity,omitempty"`
	SignatureType    string `json:"signaturetype,omitempty"`
	B32              string `json:"b32,omitempty"`
	// Enabled is nil when the tunnel should run. i2pd has no enabled key, so
	// a false value is persisted outside the active tunnels.conf sections.
	Enabled *bool `json:"enabled,omitempty"`
}

func (t Tunnel) IsEnabled() bool {
	return t.Enabled == nil || *t.Enabled
}

func (t *Tunnel) SetEnabled(v bool) {
	if v {
		t.Enabled = nil
		return
	}
	f := false
	t.Enabled = &f
}

var allowedTypes = map[string]bool{
	"client": true, "server": true, "http": true, "irc": true,
	"socks": true, "httpproxy": true, "udpclient": true, "udpserver": true,
}

func Load(path string) ([]Tunnel, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return []Tunnel{}, nil
		}
		return nil, err
	}
	active := FromINI(iniconf.Parse(string(raw)))
	seen := map[string]bool{}
	for i := range active {
		seen[active[i].Name] = true
	}
	for _, t := range parseDisabledMarker(raw) {
		if seen[t.Name] {
			continue
		}
		t.SetEnabled(false)
		active = append(active, t)
	}
	return active, nil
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
		t := Tunnel{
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
		}
		if v, ok := sec["enabled"]; ok && !iniEnabled(v) {
			t.SetEnabled(false)
		}
		out = append(out, t)
	}
	return out
}

func Save(path string, list []Tunnel) error {
	f := iniconf.New()
	var disabled []Tunnel
	for _, t := range list {
		if err := Validate(t); err != nil {
			return err
		}
		if t.IsEnabled() {
			writeTunnel(f, t)
			continue
		}
		t.SetEnabled(false)
		disabled = append(disabled, t)
	}
	var b strings.Builder
	b.WriteString("# I2P Desktop tunnels.conf\n# Managed by the desktop app. Disabled tunnels are kept in the comment below so they can be turned back on.\n\n")
	b.WriteString(f.String())
	if len(disabled) > 0 {
		raw, err := json.Marshal(disabled)
		if err != nil {
			return err
		}
		if !strings.HasSuffix(b.String(), "\n") {
			b.WriteByte('\n')
		}
		b.WriteString(disabledMarker)
		b.Write(raw)
		b.WriteByte('\n')
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(b.String()), 0o600); err != nil {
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

func parseDisabledMarker(raw []byte) []Tunnel {
	for _, line := range strings.Split(string(raw), "\n") {
		line = strings.TrimSpace(line)
		if !strings.HasPrefix(line, disabledMarker) {
			continue
		}
		var list []Tunnel
		if err := json.Unmarshal([]byte(strings.TrimPrefix(line, disabledMarker)), &list); err != nil {
			return nil
		}
		for i := range list {
			list[i].SetEnabled(false)
		}
		return list
	}
	return nil
}

func iniEnabled(v string) bool {
	switch strings.ToLower(strings.TrimSpace(v)) {
	case "false", "0", "no", "off":
		return false
	default:
		return true
	}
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
