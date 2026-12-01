package proc

import (
	"slices"
	"unicode/utf16"
)

// envBlock splits a Windows environment block: NUL-terminated UTF-16
// strings, ended by an empty one. An entry cut off before its NUL is dropped.
func envBlock(raw []uint16) []string {
	var env []string
	for {
		i := slices.Index(raw, 0)
		if i <= 0 {
			return env
		}
		env = append(env, string(utf16.Decode(raw[:i])))
		raw = raw[i+1:]
	}
}
