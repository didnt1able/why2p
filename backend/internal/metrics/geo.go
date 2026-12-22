package metrics

import (
	"net"
	"os"
	"path/filepath"
	"sync"

	"github.com/oschwald/maxminddb-golang"
)

const geoFileName = "dbip-country-lite.mmdb"

type geoRecord struct {
	Country struct {
		ISOCode string            `maxminddb:"iso_code"`
		Names   map[string]string `maxminddb:"names"`
	} `maxminddb:"country"`
}

type geoDB struct {
	mu   sync.Mutex
	path string
	db   *maxminddb.Reader
}

func FindDatabase() string {
	if p := os.Getenv("I2PD_DESKTOP_GEOIP"); p != "" {
		if fileExists(p) {
			return p
		}
		return ""
	}
	var candidates []string
	if exe, err := os.Executable(); err == nil {
		dir := filepath.Dir(exe)
		candidates = append(candidates,
			filepath.Join(dir, "..", "share", "i2pd-desktop", "geoip", geoFileName),
			filepath.Join(dir, "geoip", geoFileName),
		)
	}
	if appdir := os.Getenv("APPDIR"); appdir != "" {
		candidates = append(candidates, filepath.Join(appdir, "usr", "share", "i2pd-desktop", "geoip", geoFileName))
	}
	if wd, err := os.Getwd(); err == nil {
		dir := wd
		for i := 0; i < 6; i++ {
			candidates = append(candidates, filepath.Join(dir, "third_party", "geoip", geoFileName))
			parent := filepath.Dir(dir)
			if parent == dir {
				break
			}
			dir = parent
		}
	}
	for _, p := range candidates {
		if fileExists(p) {
			return p
		}
	}
	return ""
}

func fileExists(path string) bool {
	st, err := os.Stat(path)
	return err == nil && !st.IsDir()
}

func (g *geoDB) open() *maxminddb.Reader {
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.db != nil {
		return g.db
	}
	path := g.path
	if path == "" {
		path = FindDatabase()
		g.path = path
	}
	if path == "" {
		return nil
	}
	db, err := maxminddb.Open(path)
	if err != nil {
		return nil
	}
	g.db = db
	return g.db
}

func (g *geoDB) available() bool {
	return g.open() != nil
}

func (g *geoDB) lookup(ip net.IP) (code, name string, ok bool) {
	db := g.open()
	if db == nil || ip == nil {
		return "", "", false
	}
	var rec geoRecord
	if err := db.Lookup(ip, &rec); err != nil {
		return "", "", false
	}
	code = rec.Country.ISOCode
	if code == "" {
		return "", "", false
	}
	name = rec.Country.Names["en"]
	if name == "" {
		name = countryNames[code]
	}
	if name == "" {
		name = code
	}
	return code, name, true
}

func publicIP(ip net.IP) bool {
	if ip == nil {
		return false
	}
	if ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast() || ip.IsLinkLocalMulticast() || ip.IsMulticast() || ip.IsUnspecified() {
		return false
	}
	return true
}
