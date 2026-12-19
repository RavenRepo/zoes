// Package awake keeps the host from idle sleep while an agent is working or needs you.
package awake

import (
	"context"
	"log"
	"time"
)

// Hold gives up once ctx is done and leaves nothing new held. Release is
// idempotent and also cleans any partial ownership left by a failed Hold.
// Runs using one Keeper are serial.
type Sleeper interface {
	Hold(ctx context.Context, reason string) error
	Release() error
}

type Keeper struct {
	S       Sleeper
	Enabled func() bool
	Linger  func() time.Duration
	After   func(time.Duration) <-chan time.Time
	OnHeld  func(bool)
	held    bool // what OnHeld last said, kept across Runs: one stopped may not have let go
}

// A lost hold is taken again after retryFirst, doubling up to retryMost while it keeps
// being lost, so a helper that dies at once can't make Run start one after another.
const retryFirst, retryMost = time.Second, time.Minute

// Run holds S while Enabled() and busy(), and releases it Linger() after busy() goes false.
// Enabled and Linger are read on each kick, so a changed setting applies at the next one.
// busy is checked on each kick, so Run costs nothing between status changes.
// A Sleeper that can lose its hold on its own says so on Lost(); Run then reports
// the hold gone and checks again after a backoff. A kick still checks at once. One that takes the
// hold back drops the pending retry; one after which nothing wants a hold (keeping awake off, or
// nothing busy) drops it and starts the backoff over, as does stopping Run. A Hold that failed,
// on a kick or a retry, keeps the pending retry or arms the next, so Run keeps trying while a
// hold is wanted and missing. Stopping Run also ends a Hold in progress, and returns what Release says:
// an error means S may still own a child, which an exec would leave unreaped.
func (k *Keeper) Run(ctx context.Context, kick <-chan struct{}, busy func() bool) error {
	var linger, retry <-chan time.Time
	wait := retryFirst
	var lost <-chan struct{}
	if l, ok := k.S.(interface{ Lost() <-chan struct{} }); ok {
		lost = l.Lost()
	}
	set := func(on bool) error {
		if on == k.held {
			return nil
		}
		var err error
		if on {
			err = k.S.Hold(ctx, "Pocket: an agent is working")
		} else {
			err = k.S.Release()
		}
		if err != nil {
			log.Printf("keep awake: %v", err)
			return err
		}
		k.held = on
		if k.OnHeld != nil {
			k.OnHeld(on)
		}
		return nil
	}
	// check takes or lets go of the hold as the settings and busy() say, and reports whether one is wanted.
	check := func() bool {
		if !k.Enabled() {
			linger = nil
			set(false)
			return false
		}
		if busy() {
			linger = nil
			set(true)
			return true
		}
		if k.held && linger == nil {
			linger = k.After(k.Linger())
		}
		return false
	}
	arm := func() {
		retry = k.After(wait)
		wait = min(2*wait, retryMost)
	}
	// settle drops a pending retry the check made moot: once held, or once nothing wants a hold, when
	// the next loss starts the backoff over. A wanted Hold that failed keeps the retry, or arms one.
	settle := func(wanted bool) {
		switch {
		case !wanted:
			retry, wait = nil, retryFirst
		case k.held:
			retry = nil
		case retry == nil:
			arm()
		}
	}
	for {
		select {
		case <-ctx.Done():
			if !k.held {
				return k.S.Release() // a Hold given up on may still own a child not reaped yet
			}
			return set(false)
		case <-kick:
			settle(check())
		case <-lost:
			if !k.held {
				// A child a Hold gave up on is gone, so the next Hold may go through: check
				// again soon, not when the backoff its failures stretched runs out.
				retry, wait = nil, retryFirst
			}
			linger = nil
			set(false)
			if retry == nil {
				arm()
			}
		case <-retry:
			retry = nil
			settle(check())
		case <-linger:
			linger, wait = nil, retryFirst
			set(false)
		}
	}
}
