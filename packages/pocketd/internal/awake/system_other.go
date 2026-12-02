//go:build !darwin && !linux

package awake

// System is the platform's sleep holder. Off macOS and Linux there is none yet.
func System() Sleeper { return none{} }
