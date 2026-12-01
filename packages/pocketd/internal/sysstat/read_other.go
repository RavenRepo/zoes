//go:build !linux && !darwin

package sysstat

import (
	"errors"
	"runtime"
)

func Read(procs bool) (Stats, error) {
	return Stats{}, errors.New("stats unsupported on " + runtime.GOOS)
}
