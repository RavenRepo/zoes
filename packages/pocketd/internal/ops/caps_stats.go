//go:build linux || darwin

package ops

func init() { HostCaps = append(HostCaps, "stats.v1") }
