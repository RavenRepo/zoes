package awake

import (
	"bytes"
	"context"
	"log"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync/atomic"
	"syscall"
	"testing"
	"time"
)

// Like systemd-inhibit once logind grants the inhibitor: skip the flags, run the command.
const grant = `while [ "${1#--}" != "$1" ]; do shift; done; exec "$@"`

// fakeInhibit stands in for systemd-inhibit, so the tests need no logind.
func fakeInhibit(t *testing.T, script string) *Logind {
	path := filepath.Join(t.TempDir(), "systemd-inhibit")
	if err := os.WriteFile(path, []byte("#!/bin/sh\n"+script+"\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	return &Logind{Path: path, lost: make(chan struct{}, 1)}
}

// q quotes a path for a stand-in's script, so a TMPDIR with spaces or quotes names the same file there.
func q(path string) string { return "'" + strings.ReplaceAll(path, "'", `'\''`) + "'" }

// pidIn parses a pid a stand-in wrote, and fails the test on anything but a positive one:
// a signal to pid 0 or -1 would hit the test's own process group, or every process it may signal.
func pidIn(t *testing.T, s string) int {
	t.Helper()
	pid, err := strconv.Atoi(strings.TrimSpace(s))
	if err != nil || pid <= 0 {
		t.Fatalf("pid %q: want a positive number (%v)", s, err)
	}
	return pid
}

func quickly(t *testing.T) {
	was := answerWithin
	answerWithin = 200 * time.Millisecond
	t.Cleanup(func() { answerWithin = was })
}

func logs(t *testing.T) *bytes.Buffer {
	var b bytes.Buffer
	log.SetOutput(&b)
	t.Cleanup(func() { log.SetOutput(os.Stderr) })
	return &b
}

func TestLogindHoldsThenReleases(t *testing.T) {
	s := fakeInhibit(t, grant)
	if err := s.Hold(context.Background(), "pocketd test"); err != nil {
		t.Fatal(err)
	}
	if err := s.Release(); err != nil {
		t.Fatal(err)
	}
	select {
	case <-s.Lost():
		t.Fatal("a release was reported as lost")
	default:
	}
}

func TestLogindBlocksIdleOnlyWhenSleepIsRefusedAndSaysSoOnce(t *testing.T) {
	asked := filepath.Join(t.TempDir(), "asked")
	s := fakeInhibit(t, `echo "$1" >> `+q(asked)+`
case "$1" in --what=sleep:idle) echo "Failed to inhibit: Interactive authentication required." >&2; exit 1;; esac
`+grant)
	out := logs(t)
	for range 2 {
		if err := s.Hold(context.Background(), "pocketd test"); err != nil {
			t.Fatal(err)
		}
		if err := s.Release(); err != nil {
			t.Fatal(err)
		}
	}
	got, _ := os.ReadFile(asked)
	if want := "--what=sleep:idle\n--what=idle\n--what=sleep:idle\n--what=idle\n"; string(got) != want {
		t.Fatalf("asked %q, want %q", got, want)
	}
	if n := strings.Count(out.String(), "Interactive authentication required"); n != 1 {
		t.Fatalf("logged the refusal %d times, want once:\n%s", n, out)
	}
}

func TestLogindHoldFailsWhenLogindRefusesEverything(t *testing.T) {
	s := fakeInhibit(t, `echo "Failed to inhibit: Access denied" >&2; exit 1`)
	logs(t)
	err := s.Hold(context.Background(), "pocketd test")
	if err == nil || !strings.Contains(err.Error(), "--what=idle") || !strings.Contains(err.Error(), "Access denied") {
		t.Fatalf("err %v", err)
	}
	if err := s.Release(); err != nil {
		t.Fatal(err)
	}
}

func TestLogindHoldGivesUpWhenLogindNeverAnswers(t *testing.T) {
	quickly(t)
	logs(t)
	asked := filepath.Join(t.TempDir(), "asked")
	s := fakeInhibit(t, `echo "$1" >> `+q(asked)+`; exec sleep 60`)
	start := time.Now()
	if err := s.Hold(context.Background(), "pocketd test"); err == nil || !strings.Contains(err.Error(), "i/o timeout") {
		t.Fatalf("err %v, want a timeout", err)
	}
	// The child is killed and reaped before Hold returns.
	if took := time.Since(start); took > 3*time.Second {
		t.Fatalf("took %s", took)
	}
	// A timeout isn't a refusal, so Hold doesn't settle for idle only.
	if got, _ := os.ReadFile(asked); string(got) != "--what=sleep:idle\n" {
		t.Fatalf("asked %q, want sleep:idle only", got)
	}
}

func TestLogindHoldThatTimedOutIsNoRefusalEvenIfTheChildThenExitsWithAStatus(t *testing.T) {
	quickly(t)
	logs(t)
	dir := t.TempDir()
	asked, pids := filepath.Join(dir, "asked"), filepath.Join(dir, "pids")
	// Answers past answerWithin, with a status. The kill misses, so the exit is its own, as when it beats the kill.
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; echo "$1" >> `+q(asked)+`; sleep 0.3; exit 1`)
	missKills(t, pids)
	if err := s.Hold(context.Background(), "pocketd test"); err == nil || !strings.Contains(err.Error(), "i/o timeout") {
		t.Fatalf("err %v, want a timeout", err)
	}
	if got, _ := os.ReadFile(asked); string(got) != "--what=sleep:idle\n" {
		t.Fatalf("asked %q, want sleep:idle only", got)
	}
}

func TestLogindReportsTheChildDyingWhileHeld(t *testing.T) {
	pidFile := filepath.Join(t.TempDir(), "pid")
	s := fakeInhibit(t, `echo $$ > `+q(pidFile)+`; `+grant)
	if err := s.Hold(context.Background(), "pocketd test"); err != nil {
		t.Fatal(err)
	}
	raw, _ := os.ReadFile(pidFile)
	pid := pidIn(t, string(raw))
	if err := syscall.Kill(pid, syscall.SIGKILL); err != nil {
		t.Fatal(err)
	}
	select {
	case <-s.Lost():
	case <-time.After(5 * time.Second):
		t.Fatal("the child died and nothing said so")
	}
	if err := s.Release(); err != nil {
		t.Fatalf("release after the child died: %v", err)
	}
	if err := s.Hold(context.Background(), "pocketd test"); err != nil {
		t.Fatal(err)
	}
	if err := s.Release(); err != nil {
		t.Fatal(err)
	}
}

func TestLogindHoldTakesANewHoldOnceTheHeldChildDied(t *testing.T) {
	pids := filepath.Join(t.TempDir(), "pids")
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; `+grant)
	if err := s.Hold(context.Background(), "pocketd test"); err != nil {
		t.Fatal(err)
	}
	first := helpers(t, pids)[0]
	if err := syscall.Kill(first, syscall.SIGKILL); err != nil {
		t.Fatal(err)
	}
	select {
	case <-s.Lost():
	case <-time.After(5 * time.Second):
		t.Fatal("the child died and nothing said so")
	}
	// No Release in between: Hold itself must see the hold is gone.
	if err := s.Hold(context.Background(), "pocketd test"); err != nil {
		t.Fatal(err)
	}
	if got := helpers(t, pids); len(got) != 2 {
		t.Fatalf("helpers %v, want a new one beside the dead %d", got, first)
	}
	if err := s.Release(); err != nil {
		t.Fatal(err)
	}
}

// sigstop stops pid and waits until /proc shows it stopped, so a test of a stopped child tests one.
func sigstop(t *testing.T, pid int) {
	t.Helper()
	if err := syscall.Kill(pid, syscall.SIGSTOP); err != nil {
		t.Fatal(err)
	}
	for deadline := time.Now().Add(5 * time.Second); ; time.Sleep(10 * time.Millisecond) {
		stat, _ := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/stat")
		// The state is the field after the command name, which is in parentheses.
		if i := bytes.LastIndexByte(stat, ')'); i > 0 && len(stat) > i+2 && stat[i+2] == 'T' {
			return
		}
		if time.Now().After(deadline) {
			t.Fatalf("pid %d isn't stopped: %q", pid, stat)
		}
	}
}

func TestAnswersGivesUpOnAWedgedBus(t *testing.T) {
	quickly(t)
	for script, want := range map[string]bool{"exit 0": true, "exit 1": false, "exec sleep 60": false} {
		start := time.Now()
		if got := answers(fakeInhibit(t, script).Path); got != want || time.Since(start) > 3*time.Second {
			t.Errorf("%s: %v after %s, want %v", script, got, time.Since(start), want)
		}
	}
}

func TestLogindReleaseKillsAndReapsAChildThatWontExit(t *testing.T) {
	quickly(t)
	for name, tc := range map[string]struct {
		script string
		stop   bool
	}{
		// Granted, then ignores the closed stdin.
		"ignores EOF": {script: `head -c 1; exec sleep 60`},
		// systemd-inhibit and its cat both stopped, the cat still holding stderr.
		"stopped": {script: `while [ "${1#--}" != "$1" ]; do shift; done; "$@"`, stop: true},
	} {
		t.Run(name, func(t *testing.T) {
			pidFile := filepath.Join(t.TempDir(), "pid")
			s := fakeInhibit(t, `echo $$ > `+q(pidFile)+`; `+tc.script)
			if err := s.Hold(context.Background(), "pocketd test"); err != nil {
				t.Fatal(err)
			}
			raw, _ := os.ReadFile(pidFile)
			pid := pidIn(t, string(raw))
			if tc.stop {
				kids, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/task/" + strconv.Itoa(pid) + "/children")
				if len(strings.Fields(string(kids))) == 0 {
					t.Fatalf("no cat under the stand-in %d to stop (%v)", pid, err)
				}
				for _, kid := range strings.Fields(string(kids)) {
					cat := pidIn(t, kid)
					t.Cleanup(func() { syscall.Kill(cat, syscall.SIGKILL) })
					sigstop(t, cat)
				}
				sigstop(t, pid)
			}
			start := time.Now()
			if err := s.Release(); err != nil {
				t.Fatal(err)
			}
			if took := time.Since(start); took > 3*time.Second {
				t.Fatalf("release took %s", took)
			}
			if err := syscall.Kill(pid, 0); err != syscall.ESRCH {
				t.Fatalf("the child %d is still there after Release (kill 0: %v)", pid, err)
			}
			select {
			case <-s.Lost():
				t.Fatal("a released child was reported lost")
			default:
			}
		})
	}
}

func TestAKeeperOverAHelperThatDiesAtOnceRetriesWithoutAStorm(t *testing.T) {
	count := filepath.Join(t.TempDir(), "count")
	// Granted, echoes the byte, then exits: the inhibitor dies as soon as it is held.
	s := fakeInhibit(t, `echo start >> `+q(count)+`; head -c 1`)
	k := &Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour }, After: time.After}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	kick := make(chan struct{}, 1)
	go func() { k.Run(ctx, kick, func() bool { return true }); close(done) }()
	kick <- struct{}{}
	time.Sleep(2500 * time.Millisecond)
	cancel()
	<-done
	raw, _ := os.ReadFile(count)
	// One start at once and one after the first 1s retry; the next is due at 3s.
	if n := strings.Count(string(raw), "start"); n < 2 || n > 3 {
		t.Fatalf("%d helpers started in 2.5s, want 2 or 3", n)
	}
}

// missKills makes kill miss, as a kill does a child stuck in the kernel, until hit is
// called, and kills the children listed in pids for real at the end.
func missKills(t *testing.T, pids string) (hit func()) {
	var miss atomic.Bool
	miss.Store(true)
	killChild = func(p *os.Process) error {
		if miss.Load() {
			return nil
		}
		return p.Kill()
	}
	t.Cleanup(func() {
		killChild = (*os.Process).Kill
		raw, _ := os.ReadFile(pids)
		for _, f := range strings.Fields(string(raw)) {
			if pid, err := strconv.Atoi(f); err != nil || pid <= 0 {
				t.Errorf("not killing pid %q: want a positive number (%v)", f, err)
			} else {
				syscall.Kill(pid, syscall.SIGKILL)
			}
		}
	})
	return func() { miss.Store(false) }
}

func TestLogindHoldReturnsWhenTheChildItKilledIsNeverReaped(t *testing.T) {
	quickly(t)
	logs(t)
	pids := filepath.Join(t.TempDir(), "pids")
	// Never answers, so Hold kills it.
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; exec sleep 10`)
	missKills(t, pids)
	start := time.Now()
	err := s.Hold(context.Background(), "pocketd test")
	if took := time.Since(start); took > 3*time.Second {
		t.Fatalf("hold took %s", took)
	}
	if err == nil || !strings.Contains(err.Error(), "after its kill") {
		t.Fatalf("err %v, want one saying the child wasn't reaped", err)
	}
}

func TestLogindReleaseReturnsWhenTheChildItKilledIsNeverReaped(t *testing.T) {
	quickly(t)
	pids := filepath.Join(t.TempDir(), "pids")
	// Granted, then ignores the closed stdin, so Release kills it.
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; head -c 1; exec sleep 10`)
	if err := s.Hold(context.Background(), "pocketd test"); err != nil {
		t.Fatal(err)
	}
	missKills(t, pids)
	start := time.Now()
	err := s.Release()
	if took := time.Since(start); took > 3*time.Second {
		t.Fatalf("release took %s", took)
	}
	if err == nil || !strings.Contains(err.Error(), "after its kill") {
		t.Fatalf("err %v, want one saying the child wasn't reaped", err)
	}
}

// helpers lists the pids the stand-ins wrote to pids, oldest first.
func helpers(t *testing.T, pids string) []int {
	t.Helper()
	raw, _ := os.ReadFile(pids)
	var got []int
	for _, f := range strings.Fields(string(raw)) {
		got = append(got, pidIn(t, f))
	}
	return got
}

// A Release that gave up on its child keeps it: a later Release tries again, the Run that
// follows (after a failed exec) starts no helper beside it, and once it goes the hold is taken anew.
func TestLogindKeepsAChildItCouldntReapAndStartsNoOtherUntilItGoes(t *testing.T) {
	quickly(t)
	logs(t)
	pids := filepath.Join(t.TempDir(), "pids")
	// Granted, then ignores the closed stdin, so Release kills it.
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; head -c 1; exec sleep 10`)
	if err := s.Hold(context.Background(), "pocketd test"); err != nil {
		t.Fatal(err)
	}
	first := helpers(t, pids)[0]
	hit := missKills(t, pids)
	if err := s.Release(); err == nil {
		t.Fatal("the release says the child it couldn't reap is gone")
	}
	if err := s.Release(); err == nil {
		t.Fatalf("a second release says the child is gone; %d still runs", first)
	}

	held := make(chan bool, 4)
	k := &Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour },
		After: time.After, OnHeld: func(on bool) { held <- on }}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	kick := make(chan struct{}, 1)
	kick <- struct{}{}
	go func() { k.Run(ctx, kick, func() bool { return true }); close(done) }()
	defer func() { cancel(); <-done }()
	time.Sleep(time.Second)
	if got := helpers(t, pids); len(got) != 1 {
		t.Fatalf("helpers %v while the first still runs, want only %d", got, first)
	}
	select {
	case on := <-held:
		t.Fatalf("OnHeld %v while the first child still runs", on)
	default:
	}

	hit()
	syscall.Kill(first, syscall.SIGKILL)
	select {
	case on := <-held:
		if !on {
			t.Fatal("OnHeld false")
		}
	case <-time.After(5 * time.Second):
		t.Fatal("no hold once the first child went")
	}
	if err := syscall.Kill(first, 0); err != syscall.ESRCH {
		t.Fatalf("held again while %d is still there (kill 0: %v)", first, err)
	}
	if got := helpers(t, pids); len(got) != 2 {
		t.Fatalf("helpers %v, want the first and one more", got)
	}
}

func TestAKeeperWhoseReleaseGaveUpSaysTheHoldIsGoneOnceTheChildIs(t *testing.T) {
	quickly(t)
	logs(t)
	pids := filepath.Join(t.TempDir(), "pids")
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; head -c 1; exec sleep 10`)
	var busy atomic.Bool
	busy.Store(true)
	held := make(chan bool, 4)
	k := &Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return 0 },
		After: time.After, OnHeld: func(on bool) { held <- on }}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	kick := make(chan struct{}, 1)
	kick <- struct{}{}
	go func() { k.Run(ctx, kick, busy.Load); close(done) }()
	defer func() { cancel(); <-done }()
	if !<-held {
		t.Fatal("the keeper didn't hold")
	}

	hit := missKills(t, pids)
	busy.Store(false)
	kick <- struct{}{}
	select {
	case on := <-held:
		t.Fatalf("OnHeld %v while the child its release gave up on still runs", on)
	case <-time.After(time.Second):
	}

	hit()
	syscall.Kill(helpers(t, pids)[0], syscall.SIGKILL)
	select {
	case on := <-held:
		if on {
			t.Fatal("OnHeld true")
		}
	case <-time.After(5 * time.Second):
		t.Fatal("the hold still shows as kept after its child went")
	}
}

// A Run stopped (for an exec) while its child can't be reaped leaves the hold with that child.
// The Run that follows (the exec failed) starts no other beside it, and when it goes, says the
// hold is gone once before taking it again.
func TestARunAfterOneThatCouldntLetGoSaysTheHoldIsGoneOnceBeforeTakingItAgain(t *testing.T) {
	quickly(t)
	logs(t)
	pids := filepath.Join(t.TempDir(), "pids")
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; head -c 1; exec sleep 10`)
	held := make(chan bool, 8)
	k := &Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour },
		After: time.After, OnHeld: func(on bool) { held <- on }}
	kick := make(chan struct{}, 1)
	run := func() (stop func()) {
		ctx, cancel := context.WithCancel(context.Background())
		done := make(chan struct{})
		go func() { k.Run(ctx, kick, func() bool { return true }); close(done) }()
		return func() { cancel(); <-done }
	}
	stop := run()
	kick <- struct{}{}
	if !<-held {
		t.Fatal("the keeper didn't hold")
	}
	hit := missKills(t, pids)
	stop()
	stop = run()
	defer func() { stop() }()
	kick <- struct{}{}
	time.Sleep(500 * time.Millisecond)
	first := helpers(t, pids)[0]
	if got := helpers(t, pids); len(got) != 1 {
		t.Fatalf("helpers %v while the first still runs, want only %d", got, first)
	}
	select {
	case on := <-held:
		t.Fatalf("OnHeld %v while the first child still runs", on)
	default:
	}

	hit()
	syscall.Kill(first, syscall.SIGKILL)
	for _, want := range []bool{false, true} {
		select {
		case on := <-held:
			if on != want {
				t.Fatalf("OnHeld %v, want %v", on, want)
			}
		case <-time.After(5 * time.Second):
			t.Fatalf("no OnHeld %v", want)
		}
	}
	if err := syscall.Kill(first, 0); err != syscall.ESRCH {
		t.Fatalf("held again while %d is still there (kill 0: %v)", first, err)
	}
	if got := helpers(t, pids); len(got) != 2 {
		t.Fatalf("helpers %v, want the first and one more", got)
	}
}

// A Run stopped just as its helper dies takes ctx.Done and releases without reading
// Lost; the Run that follows (after a failed exec) must keep the hold it takes.
func TestALossAsTheKeeperStopsDoesntDropTheNextRunsHold(t *testing.T) {
	pids := filepath.Join(t.TempDir(), "pids")
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; `+grant)
	if err := s.Hold(context.Background(), "pocketd test"); err != nil {
		t.Fatal(err)
	}
	raw, _ := os.ReadFile(pids)
	first := pidIn(t, string(raw))
	syscall.Kill(first, syscall.SIGKILL)
	for deadline := time.Now().Add(5 * time.Second); len(s.lost) == 0; time.Sleep(10 * time.Millisecond) {
		if time.Now().After(deadline) {
			t.Fatal("the child died and nothing said so")
		}
	}
	if err := s.Release(); err != nil {
		t.Fatal(err)
	}
	if len(s.lost) != 0 {
		t.Fatal("the released hold's loss is still pending, for the next Run to act on")
	}

	held := make(chan bool, 4)
	k := &Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour },
		After: time.After, OnHeld: func(on bool) { held <- on }}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	kick := make(chan struct{}, 1)
	kick <- struct{}{}
	go func() { k.Run(ctx, kick, func() bool { return true }); close(done) }()
	defer func() { cancel(); <-done }()
	if !<-held {
		t.Fatal("the next Run didn't hold")
	}
	select {
	case on := <-held:
		t.Fatalf("the next Run's hold was dropped (OnHeld %v)", on)
	case <-time.After(300 * time.Millisecond):
	}
}

// A child Hold couldn't reap after refusing it stays the only one: no idle fallback and no
// later Hold starts another until it goes.
func TestLogindStartsNoHelperBesideARefusedOneItCouldntReap(t *testing.T) {
	quickly(t)
	logs(t)
	dir := t.TempDir()
	pids, ok := filepath.Join(dir, "pids"), filepath.Join(dir, "ok")
	// Never answers until ok exists.
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; [ -e `+q(ok)+` ] || exec sleep 10; `+grant)
	hit := missKills(t, pids)
	for range 2 {
		if err := s.Hold(context.Background(), "pocketd test"); err == nil {
			t.Fatal("held with no answer")
		}
		if got := helpers(t, pids); len(got) != 1 {
			t.Fatalf("helpers %v, want only the first while it isn't reaped", got)
		}
	}

	os.WriteFile(ok, nil, 0o644)
	hit()
	first := helpers(t, pids)[0]
	syscall.Kill(first, syscall.SIGKILL)
	select {
	case <-s.Lost():
	case <-time.After(5 * time.Second):
		t.Fatal("the unreaped child went and nothing said so")
	}
	if err := s.Hold(context.Background(), "pocketd test"); err != nil {
		t.Fatal(err)
	}
	if err := syscall.Kill(first, 0); err != syscall.ESRCH {
		t.Fatalf("held again while %d is still there (kill 0: %v)", first, err)
	}
	if err := s.Release(); err != nil {
		t.Fatal(err)
	}
}

func TestAnswersReturnsByItsDeadlineEvenWhenTheKillMisses(t *testing.T) {
	quickly(t)
	pids := filepath.Join(t.TempDir(), "pids")
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; exec sleep 10`)
	missKills(t, pids)
	start := time.Now()
	if answers(s.Path) {
		t.Fatal("a bus that never answered counts as answering")
	}
	if took := time.Since(start); took > time.Second {
		t.Fatalf("answers took %s, want about %s", took, answerWithin)
	}
}

// Stopping a Keeper while logind hasn't answered its Hold ends that wait at once: the child is
// killed and reaped, and no other starts, neither the idle fallback nor a second try.
func TestStoppingAKeeperEndsTheHoldItIsWaitingOn(t *testing.T) {
	was := answerWithin
	answerWithin = time.Second
	t.Cleanup(func() { answerWithin = was })
	logs(t)
	for name, tc := range map[string]struct {
		script  string
		started int // helpers started by the stop: one per --what asked
	}{
		"for sleep and idle":                   {`exec sleep 10`, 1},
		"for idle only, once sleep is refused": {`[ "$1" = --what=sleep:idle ] && exit 1; exec sleep 10`, 2},
	} {
		t.Run(name, func(t *testing.T) {
			pids := filepath.Join(t.TempDir(), "pids")
			s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; `+tc.script)
			k := &Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour }, After: time.After}
			ctx, cancel := context.WithCancel(context.Background())
			done := make(chan struct{})
			kick := make(chan struct{}, 1)
			kick <- struct{}{}
			go func() { k.Run(ctx, kick, func() bool { return true }); close(done) }()
			for deadline := time.Now().Add(5 * time.Second); len(helpers(t, pids)) < tc.started; time.Sleep(10 * time.Millisecond) {
				if time.Now().After(deadline) {
					t.Fatal("no helper started")
				}
			}
			start := time.Now()
			cancel()
			<-done
			if took := time.Since(start); took > answerWithin/2 {
				t.Fatalf("stopping took %s, want well under the %s wait on logind", took, answerWithin)
			}
			got := helpers(t, pids)
			if len(got) != tc.started {
				t.Fatalf("helpers %v, want %d", got, tc.started)
			}
			for _, pid := range got {
				if err := syscall.Kill(pid, 0); err != syscall.ESRCH {
					t.Fatalf("helper %d is still there after the stop (kill 0: %v)", pid, err)
				}
			}
		})
	}
}

// A Hold cancelled beside a child given up on before returns at once, and starts none even
// once that child is gone.
func TestAHoldCancelledBesideAChildNotReapedYetStartsNone(t *testing.T) {
	quickly(t)
	logs(t)
	pids := filepath.Join(t.TempDir(), "pids")
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; exec sleep 10`)
	hit := missKills(t, pids)
	if err := s.Hold(context.Background(), "pocketd test"); err == nil {
		t.Fatal("held with no answer")
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	start := time.Now()
	if err := s.Hold(ctx, "pocketd test"); err == nil {
		t.Fatal("a cancelled Hold says it holds")
	}
	if took := time.Since(start); took > answerWithin {
		t.Fatalf("a cancelled Hold took %s beside the child not reaped yet", took)
	}

	hit()
	syscall.Kill(helpers(t, pids)[0], syscall.SIGKILL)
	select {
	case <-s.Lost():
	case <-time.After(5 * time.Second):
		t.Fatal("the unreaped child went and nothing said so")
	}
	// A child killed as soon as it starts may not get to write its pid, but its error names it.
	if err := s.Hold(ctx, "pocketd test"); err == nil || strings.Contains(err.Error(), "--what") {
		t.Fatalf("a cancelled Hold asked logind (err %v)", err)
	}
	if got := helpers(t, pids); len(got) != 1 {
		t.Fatalf("helpers %v, want none started once cancelled", got)
	}
}

// A Keeper whose Hold gave up on a child it couldn't reap holds nothing, but still owns that
// child: stopping it says so, so an upgrade doesn't exec over it.
func TestStoppingAKeeperSaysSoWhileAChildItGaveUpOnIsntReaped(t *testing.T) {
	quickly(t)
	logs(t)
	pids := filepath.Join(t.TempDir(), "pids")
	s := fakeInhibit(t, `echo $$ >> `+q(pids)+`; exec sleep 10`)
	missKills(t, pids)
	k := &Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour }, After: time.After}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	kick := make(chan struct{})
	go func() { done <- k.Run(ctx, kick, func() bool { return true }) }()
	kick <- struct{}{}
	kick <- struct{}{} // taken only once the Hold over the first kick has given up
	cancel()
	if err := <-done; err == nil || !strings.Contains(err.Error(), "not gone") {
		t.Fatalf("stopped with err %v, want one saying the child isn't reaped", err)
	}
}

// spy passes Hold to S and keeps what it returned, and whether the cancel's callback was done by then.
type spy struct {
	Sleeper
	done func() bool
	err  error
	join bool
}

func (s *spy) Hold(ctx context.Context, reason string) error {
	s.err = s.Sleeper.Hold(ctx, reason)
	s.join = s.done()
	return s.err
}

func TestAGrantThatRacesAStopLosesToItAndItsCallbackIsDoneFirst(t *testing.T) {
	logs(t)
	pids := filepath.Join(t.TempDir(), "pids")
	ctx, cancel := context.WithCancel(context.Background())
	var calls atomic.Int32
	var finished atomic.Bool
	setDeadline = func(f *os.File, d time.Time) error {
		switch calls.Add(1) {
		case 1:
			cancel() // past start's check of ctx, before the read: the grant's byte still comes
		case 2:
			// The cancel's callback: held until the byte has surely been read, so the grant wins the read.
			time.Sleep(500 * time.Millisecond)
			defer finished.Store(true)
		}
		return f.SetReadDeadline(d)
	}
	t.Cleanup(func() { setDeadline = (*os.File).SetReadDeadline })
	s := &spy{Sleeper: fakeInhibit(t, `echo $$ >> `+q(pids)+`; `+grant), done: finished.Load}
	var held []bool
	k := &Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour }, After: time.After,
		OnHeld: func(on bool) { held = append(held, on) }}
	kick := make(chan struct{}, 1)
	kick <- struct{}{}
	if err := k.Run(ctx, kick, func() bool { return true }); err != nil {
		t.Fatalf("stopped with err %v", err)
	}
	if s.err == nil || !strings.Contains(s.err.Error(), context.Canceled.Error()) {
		t.Fatalf("Hold returned %v after its stop, want the context's error", s.err)
	}
	if !s.join {
		t.Fatal("Hold returned before the cancel's callback was done")
	}
	if len(held) != 0 {
		t.Fatalf("OnHeld %v, want none", held)
	}
	got := helpers(t, pids)
	if len(got) != 1 {
		t.Fatalf("helpers %v, want one: no fallback after the stop", got)
	}
	if err := syscall.Kill(got[0], 0); err != syscall.ESRCH {
		t.Fatalf("helper %d is still there after the stop (kill 0: %v)", got[0], err)
	}
}
