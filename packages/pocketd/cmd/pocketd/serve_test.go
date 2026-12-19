package main

import (
	"context"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"

	"pocketd/internal/awake"
	"pocketd/internal/botstore"
	"pocketd/internal/devices"
	"pocketd/internal/statedb/dbtest"
)

func legacyStore(t *testing.T) *devices.Store {
	t.Helper()
	s, err := devices.Open(dbtest.Open(t, filepath.Join(t.TempDir(), "pocketd.db")), "old-token")
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func TestServeStartsTheGraceAndKeepsTheLegacyDeviceUntilItEnds(t *testing.T) {
	s := legacyStore(t)
	if err := endGrace(s, func(id, _ string) { t.Errorf("closed %s", id) }); err != nil {
		t.Fatal(err)
	}
	if list := s.List(); list[0].GraceEndsAt < time.Now().Add(devices.Grace-time.Minute).UnixMilli() {
		t.Fatalf("%+v", list[0])
	}
	if _, ok := s.Lookup("old-token"); !ok {
		t.Fatal("the old token stopped working in its grace")
	}
}

func TestServeAfterTheGraceForgetsTheLegacyDeviceAndClosesItsSockets(t *testing.T) {
	s := legacyStore(t)
	s.StartGrace(time.Now().Add(-devices.Grace))
	var closed []string
	if err := endGrace(s, func(id, reason string) { closed = append(closed, id+" "+reason) }); err != nil {
		t.Fatal(err)
	}
	if len(closed) != 1 || closed[0] != "legacy revoked" || s.Has(devices.LegacyID) {
		t.Fatalf("closed %v, has legacy %v", closed, s.Has(devices.LegacyID))
	}
}

func TestServeClosesTheLegacySocketsEvenWhenForgettingTheDeviceFailsToSave(t *testing.T) {
	db := dbtest.Open(t, filepath.Join(t.TempDir(), "pocketd.db"))
	s, err := devices.Open(db, "old-token")
	if err != nil {
		t.Fatal(err)
	}
	s.StartGrace(time.Now().Add(-devices.Grace))
	db.Close()
	var closed []string
	if err := endGrace(s, func(id, reason string) { closed = append(closed, id+" "+reason) }); err != nil {
		t.Fatal(err)
	}
	if len(closed) != 1 || closed[0] != "legacy revoked" {
		t.Fatalf("closed %v", closed)
	}
	if _, ok := s.Lookup("old-token"); ok {
		t.Fatal("the old token works after its grace")
	}
}

type releaseSleeper struct{ released chan struct{} }

func (s releaseSleeper) Hold(context.Context, string) error { return nil }
func (s releaseSleeper) Release() error {
	close(s.released)
	return nil
}

func TestStoppingTheKeeperReleasesItsHoldBeforeReturning(t *testing.T) {
	s := releaseSleeper{released: make(chan struct{})}
	held := make(chan bool, 1)
	k := &awake.Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour },
		After: time.After, OnHeld: func(on bool) { held <- on }}
	kick := make(chan struct{}, 1)
	stop := keep(context.Background(), k, kick, func() bool { return true })
	kick <- struct{}{}
	if !<-held {
		t.Fatal("the keeper didn't hold")
	}

	stop()

	select {
	case <-s.released:
	default:
		t.Fatal("stop returned before the hold was released")
	}
}

type countSleeper struct{ holds, released atomic.Int32 }

func (s *countSleeper) Hold(context.Context, string) error { s.holds.Add(1); return nil }
func (s *countSleeper) Release() error                     { s.released.Add(1); return nil }

func TestAShutdownJoinsTheKeeperAFailedUpgradeResumed(t *testing.T) {
	s := &countSleeper{}
	held := make(chan bool, 4)
	k := &awake.Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour },
		After: time.After, OnHeld: func(on bool) { held <- on }}
	kick := make(chan struct{}, 1)
	busy := func() bool { return true }
	ctx := context.Background()
	handover, resume, join := overExec(ctx, k, kick, busy, keep(ctx, k, kick, busy), func() {}, func() {})
	next := func(want bool) {
		t.Helper()
		select {
		case on := <-held:
			if on != want {
				t.Fatalf("OnHeld %v, want %v", on, want)
			}
		case <-time.After(5 * time.Second):
			t.Fatalf("no OnHeld %v", want)
		}
	}
	kick <- struct{}{}
	next(true)
	if err := handover(); err != nil {
		t.Fatal(err)
	}
	next(false)
	resume() // as after an exec that failed
	next(true)

	if err := join(); err != nil {
		t.Fatal(err)
	}

	select {
	case on := <-held:
		if on {
			t.Fatal("OnHeld true, want the resumed keeper's hold let go")
		}
	default:
		t.Fatal("join returned before the resumed keeper let go")
	}
	if got := s.released.Load(); got != 2 {
		t.Fatalf("%d releases, want one per keeper", got)
	}
	if err := join(); err != nil { // a second join, as a deferred one after an explicit stop, returns at once
		t.Fatal(err)
	}
}

func TestAnUpgradeThatFailsAfterAShutdownJoinedStartsNoKeeper(t *testing.T) {
	s := &countSleeper{}
	k := &awake.Keeper{S: s, Enabled: func() bool { return true }, Linger: func() time.Duration { return time.Hour }, After: time.After}
	kick := make(chan struct{}, 1)
	busy := func() bool { return true }
	ctx := context.Background()
	handover, resume, join := overExec(ctx, k, kick, busy, keep(ctx, k, kick, busy), func() {}, func() {})
	if err := handover(); err != nil {
		t.Fatal(err)
	}
	if err := join(); err != nil {
		t.Fatal(err)
	}

	resume() // the exec failed while pocketd was already shutting down

	time.Sleep(300 * time.Millisecond)
	if got := s.holds.Load(); got != 0 {
		t.Fatalf("%d holds, want none: nothing would join the keeper that took them", got)
	}
}

func TestAWakeIsSentToALiveHomeChatOnlyWhenItsAccessIsAtLeastTheModeThatChatRunsAt(t *testing.T) {
	ask, full := botstore.Bot{Access: "ask"}, botstore.Bot{Access: "full"}
	chatAt := func(mode string) *botstore.Run { return &botstore.Run{EffectiveMode: mode} }
	for _, c := range []struct {
		name   string
		access string
		bot    botstore.Bot
		live   *botstore.Run
		want   bool
	}{
		{"no chat, a wake as broad as the bot", "ask", ask, nil, true},
		{"no chat, a wake narrower than the bot", "ask", full, nil, false},
		{"a chat that started at full, the bot now ask, an ask wake", "ask", ask, chatAt("full"), false},
		{"the same chat, a full wake", "full", ask, chatAt("full"), true},
		{"a chat at ask, the bot now full, an auto wake", "auto", full, chatAt("ask"), false},
		{"a wake that settings leave to the agent", "", ask, chatAt("full"), true},
	} {
		if got := homeKeepsWithin(c.access, c.bot, c.live); got != c.want {
			t.Errorf("%s: %v, want %v", c.name, got, c.want)
		}
	}
}
