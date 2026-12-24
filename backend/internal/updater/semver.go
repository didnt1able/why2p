package updater

import (
	"strconv"
	"strings"
	"unicode"
)

// CompareVersions compares two app versions. It accepts an optional "v" prefix,
// treats "dev" (and empty) as older than any numbered release, and ignores a
// trailing git-describe suffix such as "-3-gabc1234" after the numeric core.
// Returns -1 if a < b, 0 if equal, and 1 if a > b.
func CompareVersions(a, b string) int {
	left := parseVersion(a)
	right := parseVersion(b)
	if left.dev && right.dev {
		return 0
	}
	if left.dev {
		return -1
	}
	if right.dev {
		return 1
	}
	for i := 0; i < 3; i++ {
		if left.core[i] < right.core[i] {
			return -1
		}
		if left.core[i] > right.core[i] {
			return 1
		}
	}
	leftPre := comparablePre(left.pre)
	rightPre := comparablePre(right.pre)
	if leftPre == rightPre {
		return 0
	}
	if leftPre == "" {
		return 1
	}
	if rightPre == "" {
		return -1
	}
	if leftPre < rightPre {
		return -1
	}
	if leftPre > rightPre {
		return 1
	}
	return 0
}

// git describe suffixes such as "3-gabc1234" mean commits after a tag, not a
// prerelease, so they compare equal to the tagged version for update checks.
func comparablePre(pre string) string {
	if pre == "" {
		return ""
	}
	dash := strings.IndexByte(pre, '-')
	if dash <= 0 || dash+2 >= len(pre) || pre[dash+1] != 'g' {
		return pre
	}
	for _, c := range pre[:dash] {
		if c < '0' || c > '9' {
			return pre
		}
	}
	for _, c := range pre[dash+2:] {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') && (c < 'A' || c > 'F') {
			return pre
		}
	}
	return ""
}

// Newer reports whether latest is a strictly newer release than current.
func Newer(current, latest string) bool {
	if strings.TrimSpace(latest) == "" {
		return false
	}
	return CompareVersions(current, latest) < 0
}

type parsedVersion struct {
	dev  bool
	core [3]int
	pre  string
}

func parseVersion(raw string) parsedVersion {
	s := strings.TrimSpace(raw)
	s = strings.TrimPrefix(s, "v")
	s = strings.TrimPrefix(s, "V")
	if s == "" || strings.EqualFold(s, "dev") {
		return parsedVersion{dev: true}
	}

	pre := ""
	if i := strings.IndexByte(s, '+'); i >= 0 {
		s = s[:i]
	}
	if i := strings.IndexByte(s, '-'); i >= 0 {
		pre = s[i+1:]
		s = s[:i]
	}

	parts := strings.Split(s, ".")
	var core [3]int
	ok := false
	for i := 0; i < len(parts) && i < 3; i++ {
		n, err := strconv.Atoi(numericPrefix(parts[i]))
		if err != nil {
			return parsedVersion{dev: true}
		}
		core[i] = n
		ok = true
	}
	if !ok {
		return parsedVersion{dev: true}
	}
	return parsedVersion{core: core, pre: pre}
}

func numericPrefix(s string) string {
	s = strings.TrimSpace(s)
	end := 0
	for end < len(s) && unicode.IsDigit(rune(s[end])) {
		end++
	}
	if end == 0 {
		return "0"
	}
	return s[:end]
}
