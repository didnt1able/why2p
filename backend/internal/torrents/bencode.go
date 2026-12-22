package torrents

import (
	"bytes"
	"fmt"
	"sort"
	"strconv"
)

func Marshal(v any) ([]byte, error) {
	var buf bytes.Buffer
	if err := writeValue(&buf, v); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

func Unmarshal(b []byte) (any, error) {
	v, n, err := readValue(b, 0)
	if err != nil {
		return nil, err
	}
	if n != len(b) {
		return nil, fmt.Errorf("trailing bencode")
	}
	return v, nil
}

func writeValue(buf *bytes.Buffer, v any) error {
	switch t := v.(type) {
	case string:
		buf.WriteString(strconv.Itoa(len(t)))
		buf.WriteByte(':')
		buf.WriteString(t)
	case []byte:
		buf.WriteString(strconv.Itoa(len(t)))
		buf.WriteByte(':')
		buf.Write(t)
	case int:
		fmt.Fprintf(buf, "i%de", t)
	case int64:
		fmt.Fprintf(buf, "i%de", t)
	case []any:
		buf.WriteByte('l')
		for _, item := range t {
			if err := writeValue(buf, item); err != nil {
				return err
			}
		}
		buf.WriteByte('e')
	case map[string]any:
		keys := make([]string, 0, len(t))
		for k := range t {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		buf.WriteByte('d')
		for _, k := range keys {
			if err := writeValue(buf, k); err != nil {
				return err
			}
			if err := writeValue(buf, t[k]); err != nil {
				return err
			}
		}
		buf.WriteByte('e')
	default:
		return fmt.Errorf("unsupported bencode %T", v)
	}
	return nil
}

func readValue(b []byte, i int) (any, int, error) {
	if i >= len(b) {
		return nil, i, fmt.Errorf("unexpected end")
	}
	switch b[i] {
	case 'i':
		j := bytes.IndexByte(b[i+1:], 'e')
		if j < 0 {
			return nil, i, fmt.Errorf("bad int")
		}
		n, err := strconv.ParseInt(string(b[i+1:i+1+j]), 10, 64)
		if err != nil {
			return nil, i, err
		}
		return n, i + 1 + j + 1, nil
	case 'l':
		i++
		var list []any
		for i < len(b) && b[i] != 'e' {
			v, next, err := readValue(b, i)
			if err != nil {
				return nil, i, err
			}
			list = append(list, v)
			i = next
		}
		if i >= len(b) || b[i] != 'e' {
			return nil, i, fmt.Errorf("bad list")
		}
		return list, i + 1, nil
	case 'd':
		i++
		m := map[string]any{}
		for i < len(b) && b[i] != 'e' {
			key, next, err := readValue(b, i)
			if err != nil {
				return nil, i, err
			}
			ks, ok := key.(string)
			if !ok {
				return nil, i, fmt.Errorf("dict key is not a string")
			}
			val, next, err := readValue(b, next)
			if err != nil {
				return nil, i, err
			}
			m[ks] = val
			i = next
		}
		if i >= len(b) || b[i] != 'e' {
			return nil, i, fmt.Errorf("bad dict")
		}
		return m, i + 1, nil
	default:
		colon := bytes.IndexByte(b[i:], ':')
		if colon <= 0 {
			return nil, i, fmt.Errorf("bad string")
		}
		n, err := strconv.Atoi(string(b[i : i+colon]))
		if err != nil || n < 0 {
			return nil, i, fmt.Errorf("bad string length")
		}
		start := i + colon + 1
		end := start + n
		if end > len(b) {
			return nil, i, fmt.Errorf("short string")
		}
		return string(b[start:end]), end, nil
	}
}
