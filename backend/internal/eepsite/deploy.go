package eepsite

import (
	"fmt"
	"io"
	"mime/multipart"
	"os"
	"path/filepath"
	"strings"
)

const maxDeployFile = 32 << 20

// DeployPaths copies local files or folders into the site root.
func (m *Manager) DeployPaths(id string, sources []string, destRel string) (int, error) {
	site, err := m.siteCopy(id)
	if err != nil {
		return 0, err
	}
	if site.Mode != "static" {
		return 0, fmt.Errorf("deploy is only available for static sites")
	}
	copied := 0
	for _, src := range sources {
		src = strings.TrimSpace(src)
		if src == "" {
			continue
		}
		info, err := os.Stat(src)
		if err != nil {
			return copied, err
		}
		base := filepath.Base(src)
		target := destRel
		if target == "" {
			target = base
		} else if info.IsDir() {
			target = filepath.ToSlash(filepath.Join(destRel, base))
		} else if destRel != "" && !strings.Contains(filepath.Base(destRel), ".") {
			target = filepath.ToSlash(filepath.Join(destRel, base))
		}
		n, err := copyIntoRoot(site.Root, src, target)
		copied += n
		if err != nil {
			return copied, err
		}
	}
	return copied, nil
}

// DeployMultipart writes uploaded files into the site root, preserving relative paths.
func (m *Manager) DeployMultipart(id string, form *multipart.Form) (int, error) {
	site, err := m.siteCopy(id)
	if err != nil {
		return 0, err
	}
	if site.Mode != "static" {
		return 0, fmt.Errorf("deploy is only available for static sites")
	}
	if form == nil {
		return 0, fmt.Errorf("missing upload")
	}
	copied := 0
	paths := form.Value["path"]
	idx := 0
	for _, headers := range form.File {
		for _, hdr := range headers {
			rel := hdr.Filename
			if idx < len(paths) && strings.TrimSpace(paths[idx]) != "" {
				rel = paths[idx]
			}
			idx++
			if rel == "" {
				rel = "upload.bin"
			}
			n, err := writeUpload(site.Root, rel, hdr)
			copied += n
			if err != nil {
				return copied, err
			}
		}
	}
	return copied, nil
}

func writeUpload(root, rel string, hdr *multipart.FileHeader) (int, error) {
	if hdr.Size > maxDeployFile {
		return 0, fmt.Errorf("%s is too large to deploy", hdr.Filename)
	}
	dst, err := safeJoin(root, rel)
	if err != nil {
		return 0, err
	}
	in, err := hdr.Open()
	if err != nil {
		return 0, err
	}
	defer in.Close()
	if err := os.MkdirAll(filepath.Dir(dst), 0o700); err != nil {
		return 0, err
	}
	out, err := os.OpenFile(dst, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o600)
	if err != nil {
		return 0, err
	}
	defer out.Close()
	written, err := io.Copy(out, io.LimitReader(in, maxDeployFile+1))
	if err != nil {
		return 0, err
	}
	if written > maxDeployFile {
		return 0, fmt.Errorf("%s is too large to deploy", hdr.Filename)
	}
	return 1, nil
}

func copyIntoRoot(root, src, destRel string) (int, error) {
	info, err := os.Stat(src)
	if err != nil {
		return 0, err
	}
	if info.IsDir() {
		copied := 0
		err := filepath.Walk(src, func(p string, fi os.FileInfo, err error) error {
			if err != nil {
				return err
			}
			rel, err := filepath.Rel(src, p)
			if err != nil {
				return err
			}
			target := destRel
			if rel != "." {
				target = filepath.ToSlash(filepath.Join(destRel, rel))
			}
			if fi.IsDir() {
				full, err := safeJoin(root, target)
				if err != nil {
					return err
				}
				return os.MkdirAll(full, 0o700)
			}
			if err := CopyFile(p, mustJoin(root, target)); err != nil {
				return err
			}
			copied++
			return nil
		})
		return copied, err
	}
	dst, err := safeJoin(root, destRel)
	if err != nil {
		return 0, err
	}
	if err := CopyFile(src, dst); err != nil {
		return 0, err
	}
	return 1, nil
}

func mustJoin(root, rel string) string {
	full, err := safeJoin(root, rel)
	if err != nil {
		return filepath.Join(root, filepath.Base(rel))
	}
	return full
}
