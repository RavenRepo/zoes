package main

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"pocketd/internal/agent"
	"pocketd/internal/awake"
	"pocketd/internal/daemon"
	"pocketd/internal/handoff"
	"pocketd/internal/host"
	"pocketd/internal/hub"
	"pocketd/internal/lock"
	"pocketd/internal/proto"
	"pocketd/internal/terminal"
)

// fakePocketd is a script that answers --version as pocketd v-bad and fails anything else.
func fakePocketd(t *testing.T) string {
	f := filepath.Join(t.TempDir(), "pocketd")
	if err := os.WriteFile(f, []byte("#!/bin/sh\n[ \"$1\" = --version ] && echo 'pocketd v-bad' && exit 0\nexit 1\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	return f
}

func TestAFailedDryRunLeavesTheTerminalsRunningAndFlagsTheHost(t *testing.T) {
	skipHandoffOnWindows(t)
	d := &daemon.Daemon{Terminals: terminal.NewManager(), Agents: agent.NewRegistry(hub.New())}
	term, err := d.Terminals.Spawn(terminal.Spec{Cmd: "sh", Args: []string{"-c", `read x; echo "got:$x"; sleep 5`}, Cols: 40, Rows: 5})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(term.Close)
	mon := host.NewMonitor()
	home := t.TempDir()
	held, err := lock.Acquire(home)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { held.Close() })
	u := &upgrader{exe: fakePocketd(t), home: home, d: d, lock: held, starting: func() bool { return false }, mon: mon}

	if err := u.run(); err == nil || !strings.Contains(err.Error(), "check") {
		t.Fatalf("err = %v", err)
	}
	if got := mon.State().UpgradeFailed; got != "v-bad" {
		t.Fatalf("upgradeFailed = %q", got)
	}
	if _, err := os.Stat(handoff.Path(u.home)); !os.IsNotExist(err) {
		t.Fatalf("the handoff file is left: %v", err)
	}
	term.Write([]byte("hi\r"))
	for deadline := time.Now().Add(5 * time.Second); !strings.Contains(term.Screen(), "got:hi"); time.Sleep(20 * time.Millisecond) {
		if time.Now().After(deadline) {
			t.Fatalf("the terminal stopped reading:\n%s", term.Screen())
		}
	}
}

type nopSleeper struct{}

func (nopSleeper) Hold(context.Context, string) error { return nil }
func (nopSleeper) Release() error                     { return nil }

// The binary goes between the check and the exec, so the exec fails and this pocketd
// goes on: the keeper, stopped for the exec, runs again and takes its hold back.
func TestAFailedExecRestartsTheKeeperAndItHoldsAgain(t *testing.T) {
	skipHandoffOnWindows(t)
	exe := filepath.Join(t.TempDir(), "pocketd")
	if err := os.WriteFile(exe, []byte("#!/bin/sh\n[ \"$1\" = --version ] && echo 'pocketd v-next'\nexit 0\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	home := t.TempDir()
	held, err := lock.Acquire(home)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { held.Close() })
	on := make(chan bool, 8)
	k := &awake.Keeper{S: nopSleeper{}, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour },
		After: time.After, OnHeld: func(b bool) { on <- b }}
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	kick := make(chan struct{}, 1)
	busy := func() bool { return true }
	stop := keep(ctx, k, kick, busy)
	kick <- struct{}{}
	next := func() bool {
		t.Helper()
		select {
		case b := <-on:
			return b
		case <-time.After(5 * time.Second):
			t.Fatal("no OnHeld")
		}
		return false
	}
	if !next() {
		t.Fatal("the keeper didn't hold")
	}

	var order []string
	handover, resume, _ := overExec(ctx, k, kick, busy, stop,
		func() { order = append(order, "handover"); os.Remove(exe) },
		func() { order = append(order, "resume") })
	mon := host.NewMonitor()
	u := &upgrader{exe: exe, home: home, d: &daemon.Daemon{Terminals: terminal.NewManager(), Agents: agent.NewRegistry(hub.New())},
		lock: held, starting: func() bool { return false }, mon: mon, handover: handover, resume: resume}

	if err := u.run(); err == nil || !strings.Contains(err.Error(), ": exec: ") {
		t.Fatalf("err = %v, want the exec's", err)
	}
	if got := strings.Join(order, " "); got != "handover resume" {
		t.Fatalf("ran %q", got)
	}
	if next() || !next() {
		t.Fatal("the keeper didn't let go before the exec and hold again after it failed")
	}
	select {
	case b := <-on:
		t.Fatalf("the hold taken again changed (OnHeld %v)", b)
	case <-time.After(300 * time.Millisecond):
	}
	if got := mon.State().UpgradeFailed; got != "v-next" {
		t.Fatalf("upgradeFailed = %q", got)
	}
	if _, err := os.Stat(handoff.Path(home)); !os.IsNotExist(err) {
		t.Fatalf("the handoff file is left: %v", err)
	}
}

// stuckSleeper's Release can't let go of its helper until gone is closed, as when a kill
// hasn't taken; Linux's then reports the helper's exit on Lost.
type stuckSleeper struct {
	holds atomic.Int32
	gone  chan struct{}
	lost  chan struct{}
}

func (s *stuckSleeper) Hold(context.Context, string) error { s.holds.Add(1); return nil }
func (s *stuckSleeper) Lost() <-chan struct{}              { return s.lost }
func (s *stuckSleeper) Release() error {
	select {
	case <-s.gone:
		return nil
	default:
		return errors.New("systemd-inhibit not gone after its kill")
	}
}

// The keeper can't let go before the exec, so the upgrade stops short of it: an exec would
// leave the helper unreaped under the new image. This pocketd goes on with the same hold,
// starts no other, and reports it gone once the helper is.
func TestAnUpgradeWhoseKeeperCantLetGoStopsBeforeTheExec(t *testing.T) {
	skipHandoffOnWindows(t)
	exe := filepath.Join(t.TempDir(), "pocketd")
	if err := os.WriteFile(exe, []byte("#!/bin/sh\n[ \"$1\" = --version ] && echo 'pocketd v-next'\nexit 0\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	home := t.TempDir()
	held, err := lock.Acquire(home)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { held.Close() })
	s := &stuckSleeper{gone: make(chan struct{}), lost: make(chan struct{}, 1)}
	mon := host.NewMonitor()
	on := make(chan bool, 8)
	k := &awake.Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour },
		After: time.After, OnHeld: func(b bool) {
			mon.Set(func(st *proto.HostState) { st.KeepingAwake = b })
			on <- b
		}}
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	kick := make(chan struct{}, 1)
	busy := func() bool { return true }
	stop := keep(ctx, k, kick, busy)
	kick <- struct{}{}
	next := func() bool {
		t.Helper()
		select {
		case b := <-on:
			return b
		case <-time.After(5 * time.Second):
			t.Fatal("no OnHeld")
		}
		return false
	}
	if !next() {
		t.Fatal("the keeper didn't hold")
	}

	var order []string
	// Removing the binary makes an exec, were one tried, fail instead of replacing the test.
	handover, resume, _ := overExec(ctx, k, kick, busy, stop,
		func() { order = append(order, "handover"); os.Remove(exe) },
		func() { order = append(order, "resume") })
	u := &upgrader{exe: exe, home: home, d: &daemon.Daemon{Terminals: terminal.NewManager(), Agents: agent.NewRegistry(hub.New())},
		lock: held, starting: func() bool { return false }, mon: mon, handover: handover, resume: resume}

	if err := u.run(); err == nil || !strings.Contains(err.Error(), ": handover: ") {
		t.Fatalf("err = %v, want the handover's, before any exec", err)
	}
	if got := strings.Join(order, " "); got != "handover resume" {
		t.Fatalf("ran %q", got)
	}
	select {
	case b := <-on:
		t.Fatalf("OnHeld %v while the helper is still there", b)
	case <-time.After(300 * time.Millisecond):
	}
	if !mon.State().KeepingAwake || s.holds.Load() != 1 {
		t.Fatalf("keepingAwake %v after %d holds, want the first hold still kept", mon.State().KeepingAwake, s.holds.Load())
	}

	close(s.gone)
	s.lost <- struct{}{}
	if next() {
		t.Fatal("OnHeld true, want the hold reported gone first")
	}
	if mon.State().KeepingAwake {
		t.Fatal("keepingAwake still true once the helper went")
	}
	if !next() || s.holds.Load() != 2 {
		t.Fatalf("the hold wasn't taken again once the helper went (%d holds)", s.holds.Load())
	}
	if got := mon.State().UpgradeFailed; got != "v-next" {
		t.Fatalf("upgradeFailed = %q", got)
	}
	if _, err := os.Stat(handoff.Path(home)); !os.IsNotExist(err) {
		t.Fatalf("the handoff file is left: %v", err)
	}
}

func TestAnUpgradeWaitsForALaunchInFlight(t *testing.T) {
	skipHandoffOnWindows(t)
	u := &upgrader{exe: fakePocketd(t), starting: func() bool { return true }}
	if err := u.run(); !errors.Is(err, errBusy) {
		t.Fatalf("err = %v", err)
	}
}

func TestABinaryThatIsntPocketdHasNoVersion(t *testing.T) {
	if v, err := binaryVersion("/bin/echo"); err == nil {
		t.Fatalf("version = %q", v)
	}
}

func TestTheChecksANewBinaryRunsBesideTheOldPocketdLeaveTheStateAlone(t *testing.T) {
	skipHandoffOnWindows(t)
	home := t.TempDir()
	t.Setenv("POCKET_HOME", home)
	path := handoff.Path(home)
	if err := handoff.Write(path, handoff.File{Format: handoff.Format}); err != nil {
		t.Fatal(err)
	}
	if err := handoffCheck(path); err != nil {
		t.Fatal(err)
	}
	versionString()
	if _, err := os.Stat(filepath.Join(home, "state", "pocketd.db")); !os.IsNotExist(err) {
		t.Fatalf("pocketd.db: %v", err)
	}
}

func skipHandoffOnWindows(t *testing.T) {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("Windows can't hand terminals to a new pocketd, so upgrade refuses there by design")
	}
}
