package eepsite

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type AccessEvent struct {
	Time   string `json:"time"`
	Method string `json:"method"`
	Path   string `json:"path"`
	Status int    `json:"status"`
	Bytes  int    `json:"bytes"`
}

type SiteStats struct {
	Hits   int           `json:"hits"`
	Bytes  int64         `json:"bytes"`
	Recent []AccessEvent `json:"recent"`
}

type FileNode struct {
	Name string     `json:"name"`
	Path string     `json:"path"`
	Dir  bool       `json:"dir"`
	Kids []FileNode `json:"children,omitempty"`
}

var statsMu sync.Mutex
var siteStats = map[string]*SiteStats{}

func Templates() map[string]map[string]string {
	return map[string]map[string]string{
		"minimal": {
			"index.html": starterHTML,
		},
		"blog": {
			"index.html": "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>Personal Blog</title><link rel=\"stylesheet\" href=\"style.css\"></head><body><h1>Personal Blog</h1><article><h2>First post</h2><p>Write from Eepsite Studio.</p></article></body></html>\n",
			"style.css":  "body{font-family:Georgia,serif;max-width:42rem;margin:3rem auto;padding:0 1rem;line-height:1.6}\n",
		},
		"files": {
			"index.html": "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>File Drop</title></head><body><h1>Downloads</h1><p>Place files in this folder and link them from this page.</p><ul><li><a href=\"README.txt\">README.txt</a></li></ul></body></html>\n",
			"README.txt": "Drop files into this eepsite folder and link them from index.html.\n",
		},
		"docs": {
			"index.html": "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>Docs</title><link rel=\"stylesheet\" href=\"style.css\"></head><body><nav><a href=\"index.html\">Home</a> · <a href=\"guide.html\">Guide</a></nav><h1>Docs / Wiki</h1><p>Start writing your I2P documentation.</p></body></html>\n",
			"guide.html": "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>Guide</title><link rel=\"stylesheet\" href=\"style.css\"></head><body><h1>Guide</h1><p>Replace this page with your own notes.</p></body></html>\n",
			"style.css":  "body{font-family:system-ui,sans-serif;max-width:48rem;margin:2rem auto;padding:0 1rem} nav{margin-bottom:1.5rem}\n",
		},
	}
}

func ApplyTemplate(root, name string) error {
	files, ok := Templates()[name]
	if !ok {
		files = Templates()["minimal"]
	}
	if err := os.MkdirAll(root, 0o700); err != nil {
		return err
	}
	for rel, body := range files {
		path := filepath.Join(root, rel)
		if _, err := os.Stat(path); err == nil {
			continue
		}
		if err := os.WriteFile(path, []byte(body), 0o600); err != nil {
			return err
		}
	}
	return nil
}

func DomainHelper(host, dest string) map[string]string {
	host = strings.TrimSpace(host)
	if host != "" && !strings.HasSuffix(host, ".i2p") {
		host += ".i2p"
	}
	payload := host + "=" + dest
	return map[string]string{
		"host":    host,
		"payload": payload,
		"reg":     "http://reg.i2p/",
		"stats":   "http://stats.i2p/",
		"helper":  "Submit this line on reg.i2p or stats.i2p to register a human-readable hostname.",
	}
}

func (m *Manager) Tree(id string) (FileNode, error) {
	site, err := m.siteCopy(id)
	if err != nil {
		return FileNode{}, err
	}
	return walkTree(site.Root, "")
}

func walkTree(root, rel string) (FileNode, error) {
	full := root
	if rel != "" {
		full = filepath.Join(root, rel)
	}
	info, err := os.Stat(full)
	if err != nil {
		return FileNode{}, err
	}
	node := FileNode{Name: info.Name(), Path: filepath.ToSlash(rel), Dir: info.IsDir()}
	if rel == "" {
		node.Name = filepath.Base(root)
	}
	if !info.IsDir() {
		return node, nil
	}
	entries, err := os.ReadDir(full)
	if err != nil {
		return node, err
	}
	for _, e := range entries {
		childRel := e.Name()
		if rel != "" {
			childRel = filepath.Join(rel, e.Name())
		}
		child, err := walkTree(root, childRel)
		if err != nil {
			return node, err
		}
		node.Kids = append(node.Kids, child)
	}
	return node, nil
}

func (m *Manager) Mkdir(id, rel string) error {
	site, err := m.siteCopy(id)
	if err != nil {
		return err
	}
	path, err := safeJoin(site.Root, rel)
	if err != nil {
		return err
	}
	return os.MkdirAll(path, 0o700)
}

func (m *Manager) Rename(id, from, to string) error {
	site, err := m.siteCopy(id)
	if err != nil {
		return err
	}
	src, err := safeJoin(site.Root, from)
	if err != nil {
		return err
	}
	dst, err := safeJoin(site.Root, to)
	if err != nil {
		return err
	}
	return os.Rename(src, dst)
}

func (m *Manager) RemovePath(id, rel string) error {
	site, err := m.siteCopy(id)
	if err != nil {
		return err
	}
	path, err := safeJoin(site.Root, rel)
	if err != nil {
		return err
	}
	if path == site.Root {
		return fmt.Errorf("cannot delete the site root")
	}
	return os.RemoveAll(path)
}

func (m *Manager) ImportAsset(id, src, destRel string) error {
	site, err := m.siteCopy(id)
	if err != nil {
		return err
	}
	if destRel == "" {
		destRel = filepath.Base(src)
	}
	dst, err := safeJoin(site.Root, destRel)
	if err != nil {
		return err
	}
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	if err := os.MkdirAll(filepath.Dir(dst), 0o700); err != nil {
		return err
	}
	out, err := os.OpenFile(dst, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	defer out.Close()
	_, err = io.Copy(out, in)
	return err
}

func (m *Manager) Stats(id string) SiteStats {
	statsMu.Lock()
	defer statsMu.Unlock()
	if st := siteStats[id]; st != nil {
		cp := *st
		cp.Recent = append([]AccessEvent{}, st.Recent...)
		return cp
	}
	return SiteStats{Recent: []AccessEvent{}}
}

func recordHit(id, method, path string, status, n int) {
	statsMu.Lock()
	defer statsMu.Unlock()
	st := siteStats[id]
	if st == nil {
		st = &SiteStats{}
		siteStats[id] = st
	}
	st.Hits++
	st.Bytes += int64(n)
	st.Recent = append(st.Recent, AccessEvent{
		Time: time.Now().Format(time.RFC3339), Method: method, Path: path, Status: status, Bytes: n,
	})
	if len(st.Recent) > 40 {
		st.Recent = st.Recent[len(st.Recent)-40:]
	}
}
