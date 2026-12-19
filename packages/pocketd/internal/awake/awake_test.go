package awake

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"
)

type fakeSleeper struct {
	calls chan string
	lost  chan struct{}
	fail  *atomic.Bool // Hold fails while set
}

// Hold reads fail before it reports the call, so a test that has seen the call can change fail without racing this one.
func (s fakeSleeper) Hold(context.Context, string) error {
	fail := s.fail.Load()
	s.calls <- "hold"
	if fail {
		return errors.New("refused")
	}
	return nil
}
func (s fakeSleeper) Release() error        { s.calls <- "release"; return nil }
func (s fakeSleeper) Lost() <-chan struct{} { return s.lost }

type rig struct {
	calls  chan string
	held   chan bool
	kick   chan struct{}
	lost   chan struct{}
	linger chan time.Time
	armed  chan armed
	busy   atomic.Bool
	off    atomic.Bool
	fail   atomic.Bool
}

func start(t *testing.T) *rig {
	r := &rig{calls: make(chan string, 8), held: make(chan bool, 16), kick: make(chan struct{}), lost: make(chan struct{}), linger: make(chan time.Time, 1),
		armed: make(chan armed, 16)}
	k := &Keeper{S: fakeSleeper{r.calls, r.lost, &r.fail}, Enabled: func() bool { return !r.off.Load() }, Linger: func() time.Duration { return 2 * time.Minute },
		After: func(d time.Duration) <-chan time.Time {
			if d == 2*time.Minute {
				return r.linger
			}
			a := armed{d, make(chan time.Time, 1)}
			r.armed <- a
			return a.fire
		}, OnHeld: func(on bool) { r.held <- on }}
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	go k.Run(ctx, r.kick, r.busy.Load)
	return r
}

// set kicks twice: the second send returns only once the first kick is handled.
func (r *rig) set(busy bool) {
	r.busy.Store(busy)
	r.kick <- struct{}{}
	r.kick <- struct{}{}
}

func (r *rig) expect(t *testing.T, want string) {
	t.Helper()
	select {
	case got := <-r.calls:
		if got != want {
			t.Fatalf("got %s, want %s", got, want)
		}
	case <-time.After(5 * time.Second):
		t.Fatalf("no %s", want)
	}
}

func (r *rig) none(t *testing.T) {
	t.Helper()
	select {
	case got := <-r.calls:
		t.Fatalf("unexpected %s", got)
	default:
	}
}

func TestKeeperHoldsWhileAnAgentIsWorking(t *testing.T) {
	r := start(t)
	r.set(false)
	r.none(t)
	r.set(true)
	r.expect(t, "hold")
	r.set(true)
	r.none(t)
}

func TestKeeperReleasesAfterTheLinger(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.set(false)
	r.none(t)
	r.linger <- time.Now()
	r.expect(t, "release")
}

func TestKeeperKeepsHoldingWhenWorkResumesWithinTheLinger(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.set(false)
	r.set(true)
	r.linger <- time.Now()
	r.set(true)
	r.none(t)
}

func TestKeeperLetsTheMacSleepOnceKeepingAwakeIsTurnedOff(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.off.Store(true)
	r.set(true)
	r.expect(t, "release")
	r.set(true)
	r.none(t)
}

// heldNow drains OnHeld and returns what it last said.
func (r *rig) heldNow(t *testing.T) []bool {
	t.Helper()
	var got []bool
	for {
		select {
		case on := <-r.held:
			got = append(got, on)
		default:
			return got
		}
	}
}

func TestKeeperTakesTheHoldAgainWhenItIsLostWhileBusy(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.lost <- struct{}{}
	r.expect(t, "release")
	retry := r.retried(t, time.Second)
	r.none(t)
	retry <- time.Now()
	r.expect(t, "hold")
	r.set(true)
	if got := r.heldNow(t); len(got) != 3 || got[0] != true || got[1] != false || got[2] != true {
		t.Fatalf("OnHeld %v, want [true false true]", got)
	}
}

func TestKeeperReportsALostHoldGoneOnceNothingIsBusy(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.set(false)
	r.lost <- struct{}{}
	r.expect(t, "release")
	r.set(false)
	r.none(t)
	if got := r.heldNow(t); len(got) != 2 || got[1] != false {
		t.Fatalf("OnHeld %v, want [true false]", got)
	}
}

// armed is a retry Run asked for: how long it waits, and the channel that fires it.
type armed struct {
	d    time.Duration
	fire chan time.Time
}

// retried waits for Run to arm a retry, checks how long it waits and returns what fires it.
func (r *rig) retried(t *testing.T, want time.Duration) chan time.Time {
	t.Helper()
	select {
	case got := <-r.armed:
		if got.d != want {
			t.Fatalf("retry in %s, want %s", got.d, want)
		}
		return got.fire
	case <-time.After(5 * time.Second):
		t.Fatal("no retry armed")
	}
	return nil
}

// said waits for Run's next OnHeld and checks it.
func (r *rig) said(t *testing.T, want bool) {
	t.Helper()
	select {
	case got := <-r.held:
		if got != want {
			t.Fatalf("OnHeld %v, want %v", got, want)
		}
	case <-time.After(5 * time.Second):
		t.Fatalf("no OnHeld %v", want)
	}
}

func TestKeeperBacksOffWhileTheHoldKeepsBeingLost(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.said(t, true)
	for _, wait := range []time.Duration{time.Second, 2 * time.Second, 4 * time.Second, 8 * time.Second, 16 * time.Second, 32 * time.Second, time.Minute, time.Minute} {
		r.lost <- struct{}{}
		r.expect(t, "release")
		r.said(t, false)
		retry := r.retried(t, wait)
		r.none(t)
		retry <- time.Now()
		r.expect(t, "hold")
		r.said(t, true) // taken as it comes, or the 17 reports would fill r.held and block Run on the last
	}
}

func TestKeeperChecksAtOnceOnAKickAndDropsTheRetryItMadeStale(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.lost <- struct{}{}
	r.expect(t, "release")
	stale := r.retried(t, time.Second)
	r.set(true)
	r.expect(t, "hold")
	// Lost again before the first retry is due: the next one backs off further, and the first is dead.
	r.lost <- struct{}{}
	r.expect(t, "release")
	retry := r.retried(t, 2*time.Second)
	stale <- time.Now()
	select {
	case got := <-r.calls:
		t.Fatalf("the stale retry fired a %s", got)
	case <-time.After(100 * time.Millisecond):
	}
	retry <- time.Now()
	r.expect(t, "hold")
}

func TestKeeperDropsThePendingRetryWhenKeepingAwakeIsTurnedOff(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.lost <- struct{}{}
	r.expect(t, "release")
	retry := r.retried(t, time.Second)
	r.off.Store(true)
	r.set(true)
	retry <- time.Now()
	r.set(true)
	r.none(t)
	r.off.Store(false)
	r.set(true)
	r.expect(t, "hold")
	r.lost <- struct{}{}
	r.expect(t, "release")
	r.retried(t, time.Second)
}

func TestKeeperStartsTheBackoffOverOnceAKickFindsNothingBusy(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.lost <- struct{}{}
	r.expect(t, "release")
	stale := r.retried(t, time.Second)
	r.set(false)
	stale <- time.Now()
	r.set(false)
	r.none(t)
	// Later work that loses its hold starts at the first wait, not where the old loss left off.
	r.set(true)
	r.expect(t, "hold")
	r.lost <- struct{}{}
	r.expect(t, "release")
	r.retried(t, time.Second)
}

func TestKeeperKeepsThePendingRetryWhenAKicksHoldFails(t *testing.T) {
	r := start(t)
	r.set(true)
	r.expect(t, "hold")
	r.lost <- struct{}{}
	r.expect(t, "release")
	retry := r.retried(t, time.Second)
	r.fail.Store(true)
	r.set(true)
	r.expect(t, "hold")
	r.expect(t, "hold")
	r.fail.Store(false)
	retry <- time.Now()
	r.expect(t, "hold")
	r.lost <- struct{}{}
	r.expect(t, "release")
	r.retried(t, 2*time.Second)
}

func TestKeeperKeepsRetryingWhileAWantedHoldKeepsFailing(t *testing.T) {
	r := start(t)
	r.fail.Store(true)
	r.set(true) // the first kick's failed Hold arms a retry; the second's keeps it
	r.expect(t, "hold")
	r.expect(t, "hold")
	retry := r.retried(t, time.Second)
	retry <- time.Now()
	r.expect(t, "hold")
	retry = r.retried(t, 2*time.Second)
	r.fail.Store(false)
	retry <- time.Now()
	r.expect(t, "hold")
	r.set(true)
	r.none(t)
	if got := r.heldNow(t); len(got) != 1 || !got[0] {
		t.Fatalf("OnHeld %v, want [true]", got)
	}
}

func TestKeeperChecksSoonOnceAChildAFailedHoldGaveUpOnIsGone(t *testing.T) {
	r := start(t)
	r.fail.Store(true)
	r.set(true)
	r.expect(t, "hold")
	r.expect(t, "hold")
	retry := r.retried(t, time.Second)
	retry <- time.Now()
	r.expect(t, "hold")
	stale := r.retried(t, 2*time.Second)
	// The child the failed Holds were stuck behind goes: the next check is a first wait away, and the stretched one is dead.
	r.fail.Store(false)
	r.lost <- struct{}{}
	retry = r.retried(t, time.Second)
	stale <- time.Now()
	r.none(t)
	retry <- time.Now()
	r.expect(t, "hold")
}
