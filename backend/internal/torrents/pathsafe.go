package torrents

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

func validPathSegment(seg string) error {
	if seg == "" || seg == "." || seg == ".." {
		return fmt.Errorf("invalid torrent path segment %q", seg)
	}
	if strings.ContainsRune(seg, 0) || strings.ContainsAny(seg, `/\`) {
		return fmt.Errorf("invalid torrent path segment %q", seg)
	}
	if filepath.IsAbs(seg) || isDrivePath(seg) {
		return fmt.Errorf("invalid torrent path segment %q", seg)
	}
	return nil
}

func isDrivePath(seg string) bool {
	if len(seg) < 2 || seg[1] != ':' {
		return false
	}
	c := seg[0]
	return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
}

func confinedPath(root, target string) (string, error) {
	if strings.TrimSpace(root) == "" {
		return "", fmt.Errorf("confine root is empty")
	}
	rootAbs, err := filepath.Abs(filepath.Clean(root))
	if err != nil {
		return "", err
	}
	targetAbs, err := filepath.Abs(filepath.Clean(target))
	if err != nil {
		return "", err
	}
	rel, err := filepath.Rel(rootAbs, targetAbs)
	if err != nil {
		return "", err
	}
	if rel == ".." || strings.HasPrefix(rel, ".."+string(os.PathSeparator)) || filepath.IsAbs(rel) {
		return "", fmt.Errorf("path %s escapes %s", targetAbs, rootAbs)
	}
	if err := rejectSymlinkEscape(rootAbs, targetAbs); err != nil {
		return "", err
	}
	return targetAbs, nil
}

func confinedInside(root, target string) (string, error) {
	cleaned, err := confinedPath(root, target)
	if err != nil {
		return "", err
	}
	rootAbs, err := filepath.Abs(filepath.Clean(root))
	if err != nil {
		return "", err
	}
	if cleaned == rootAbs {
		return "", fmt.Errorf("path %s is not strictly inside %s", cleaned, rootAbs)
	}
	return cleaned, nil
}

func rejectSymlinkEscape(rootAbs, targetAbs string) error {
	rootResolved := rootAbs
	if resolved, err := filepath.EvalSymlinks(rootAbs); err == nil {
		rootResolved = resolved
	}
	cur := targetAbs
	for {
		info, err := os.Lstat(cur)
		if err == nil && info.Mode()&os.ModeSymlink != 0 {
			resolved, err := filepath.EvalSymlinks(cur)
			if err != nil {
				return fmt.Errorf("symlink %s: %w", cur, err)
			}
			if err := resolvedInside(rootResolved, resolved); err != nil {
				return fmt.Errorf("symlink %s escapes %s", cur, rootResolved)
			}
		}
		if cur == rootAbs || cur == rootResolved {
			break
		}
		parent := filepath.Dir(cur)
		if parent == cur {
			break
		}
		cur = parent
	}
	if resolved, err := filepath.EvalSymlinks(targetAbs); err == nil {
		if err := resolvedInside(rootResolved, resolved); err != nil {
			return err
		}
	}
	return nil
}

func resolvedInside(rootResolved, resolved string) error {
	rel, err := filepath.Rel(rootResolved, resolved)
	if err != nil {
		return err
	}
	if rel == ".." || strings.HasPrefix(rel, ".."+string(os.PathSeparator)) || filepath.IsAbs(rel) {
		return fmt.Errorf("path %s escapes %s", resolved, rootResolved)
	}
	return nil
}

func storageConfineRoot(savePath, downloadDir string, seedOnly bool) string {
	if seedOnly {
		if info, err := os.Stat(savePath); err == nil && info.IsDir() {
			return savePath
		}
		dir := filepath.Dir(savePath)
		if dir == "" || dir == "." {
			return savePath
		}
		return dir
	}
	if strings.TrimSpace(downloadDir) != "" {
		return downloadDir
	}
	return filepath.Dir(savePath)
}
