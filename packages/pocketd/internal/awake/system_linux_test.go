package awake

import (
	"os"
	"path/filepath"
	"testing"
)

// fakeInhibit stands in for systemd-inhibit, so the tests need no logind.
func fakeInhibit(t *testing.T, script string) *Logind {
	path := filepath.Join(t.TempDir(), "systemd-inhibit")
	if err := os.WriteFile(path, []byte("#!/bin/sh\n"+script), 0o755); err != nil {
		t.Fatal(err)
	}
	return &Logind{Path: path}
}

func TestLogindHoldsThenReleases(t *testing.T) {
	// Like systemd-inhibit once logind grants the inhibitor: skip the flags, run the command.
	s := fakeInhibit(t, `while [ "${1#--}" != "$1" ]; do shift; done; exec "$@"`)
	if err := s.Hold("pocketd test"); err != nil {
		t.Fatal(err)
	}
	if err := s.Release(); err != nil {
		t.Fatal(err)
	}
}

func TestLogindHoldFailsWhenLogindRefuses(t *testing.T) {
	s := fakeInhibit(t, "exit 1")
	if err := s.Hold("pocketd test"); err == nil {
		t.Fatal("held without an inhibitor")
	}
	if err := s.Release(); err != nil {
		t.Fatal(err)
	}
}
