//go:build linux || darwin

package sysstat

import (
	"os"
	"testing"
	"time"
)

func TestReadSeesThisMachineAndThisProcess(t *testing.T) {
	st, err := Read(true)
	if err != nil {
		t.Fatal(err)
	}
	if st.Cores == 0 || st.CPU.Total == 0 || st.CPU.Busy > st.CPU.Total || st.Mem.Total == 0 || st.Machine == "" || st.System == "" {
		t.Fatalf("%+v", st)
	}
	if st.Boot <= 0 || st.Boot > time.Now().Unix() {
		t.Fatalf("boot %d", st.Boot)
	}
	var used uint64
	for _, p := range st.Mem.Parts {
		if !p.Cache {
			used += p.Bytes
		}
	}
	if used == 0 || used > st.Mem.Total {
		t.Fatalf("used %d of %d: %+v", used, st.Mem.Total, st.Mem.Parts)
	}

	var me *Proc
	for i, p := range st.Procs {
		if p.Pid == os.Getpid() {
			me = &st.Procs[i]
		}
	}
	if me == nil {
		t.Fatalf("pid %d is not among %d processes", os.Getpid(), len(st.Procs))
	}
	if me.Ppid != os.Getppid() || me.RSS == 0 || me.Cmd == "" || me.User == "" {
		t.Fatalf("%+v", *me)
	}
	if now := time.Now().UnixMilli(); me.Start > now || me.Start < now-time.Hour.Milliseconds() {
		t.Fatalf("started at %d, now %d", me.Start, now)
	}
}

func TestProcsAreLeftOutUnlessAsked(t *testing.T) {
	st, err := Read(false)
	if err != nil || len(st.Procs) != 0 {
		t.Fatalf("%d procs, %v", len(st.Procs), err)
	}
}
