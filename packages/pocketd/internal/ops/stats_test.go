package ops

import (
	"os"
	"runtime"
	"slices"
	"testing"

	"pocketd/internal/sysstat"
	"pocketd/internal/terminal"
)

func TestStatsListsProcessesOnlyWhenAsked(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("stats is unsupported on windows")
	}
	c := start(t, &Server{Terminals: terminal.NewManager()})
	c.Send(Msg{Op: "stats", ID: "1"})
	m := recv(t, c, "stats")
	if m.ID != "1" || m.Stats == nil || m.Stats.Cores == 0 || m.Stats.Mem.Total == 0 || m.Stats.CPU.Total == 0 {
		t.Fatalf("%+v", m.Stats)
	}
	if len(m.Stats.Procs) != 0 {
		t.Fatalf("%d procs without asking", len(m.Stats.Procs))
	}
	c.Send(Msg{Op: "stats", ID: "2", Procs: true})
	m = recv(t, c, "stats")
	if !slices.ContainsFunc(m.Stats.Procs, func(p sysstat.Proc) bool { return p.Pid == os.Getpid() }) {
		t.Fatalf("this process is not among %d", len(m.Stats.Procs))
	}
}

func TestStatsCarriesTheTailnetAddress(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("stats is unsupported on windows")
	}
	c := start(t, &Server{Terminals: terminal.NewManager(), Host: func() (string, bool) { return "100.71.30.9:7878", true }})
	c.Send(Msg{Op: "stats", ID: "1"})
	if m := recv(t, c, "stats"); m.Stats.Net.Tailnet != "100.71.30.9" {
		t.Fatalf("%q", m.Stats.Net.Tailnet)
	}
}

func TestStatsIsAnErrorWhereItCannotBeRead(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("only windows lacks stats")
	}
	c := start(t, &Server{Terminals: terminal.NewManager()})
	c.Send(Msg{Op: "stats", ID: "1"})
	if m := recv(t, c, "error"); m.ID != "1" || m.Error == "" {
		t.Fatalf("%+v", m)
	}
}
