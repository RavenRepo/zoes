//go:build darwin

package sysstat

import (
	"os"
	"testing"
)

func TestMacPressureLevels(t *testing.T) {
	for lvl, want := range map[uint32]string{1: "normal", 2: "elevated", 4: "high", 0: "", 3: ""} {
		if got := pressureName(lvl); got != want {
			t.Errorf("%d: %q, want %q", lvl, got, want)
		}
	}
}

func TestMacNetSkipsInterfacesThatRepeatOthersTraffic(t *testing.T) {
	for name, want := range map[string]bool{"en0": false, "en5": false, "utun4": true, "tailscale0": true, "bridge100": true, "awdl0": true, "llw0": true} {
		if got := virtualIface(name); got != want {
			t.Errorf("%s: %v, want %v", name, got, want)
		}
	}
}

func TestMacListsProcessesItCannotMeasureAsRestricted(t *testing.T) {
	if os.Geteuid() == 0 {
		t.Skip("root can measure everything")
	}
	st, err := Read(true)
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range st.Procs {
		if p.Pid != 1 {
			continue
		}
		if !p.Restricted || p.CPUMs != 0 || p.RSS != 0 || p.Name != "launchd" || p.User != "root" || p.Ppid != 0 || p.Start == 0 || p.Cmd == "" {
			t.Fatalf("%+v", p)
		}
		return
	}
	t.Fatal("launchd is not listed")
}
