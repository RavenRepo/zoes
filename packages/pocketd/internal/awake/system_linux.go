package awake

import (
	"bytes"
	"cmp"
	"context"
	"errors"
	"fmt"
	"io"
	"log"
	"os"
	"os/exec"
	"strings"
	"sync"
	"time"
)

// answerWithin bounds each wait on logind, so a wedged system bus can't stall startup or the Keeper.
var answerWithin = 5 * time.Second

// System is the platform's sleep holder: a logind inhibitor, or none where logind
// doesn't answer (containers, hosts without systemd).
func System() Sleeper {
	path, err := exec.LookPath("systemd-inhibit")
	if err != nil || !answers(path) {
		return none{}
	}
	return &Logind{Path: path, lost: make(chan struct{}, 1)}
}

// answers says whether systemd-inhibit --list succeeds within answerWithin. Past that it kills
// the child and returns at once; a goroutine reaps the child whenever it goes.
func answers(path string) bool {
	cmd := exec.Command(path, "--list")
	if cmd.Start() != nil {
		return false
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	select {
	case err := <-done:
		return err == nil
	case <-time.After(answerWithin):
		killChild(cmd.Process)
		return false
	}
}

// Logind holds a block inhibitor through systemd-inhibit running cat. cat exits
// when its stdin closes, so logind drops the inhibitor on Release or if pocketd dies.
type Logind struct {
	Path   string
	h      *helper // its one child: held, or let go but not reaped yet
	lost   chan struct{}
	mu     sync.Mutex // orders a reaper's loss report against a caller letting its child go
	warned bool
}

// helper is one systemd-inhibit child.
type helper struct {
	in       io.WriteCloser
	proc     *os.Process
	done     chan struct{} // closed once the child is reaped
	exit     error         // what Wait said, once done is closed
	quiet    bool          // under Logind.mu: a caller is waiting on its exit, so the exit isn't reported on Lost
	unreaped bool          // let go, but not reaped when last waited on
}

// Lost receives when the child exits with no caller waiting on it: it died while held,
// or a Hold or Release had given up on it. Either way the Keeper's view is stale.
func (s *Logind) Lost() <-chan struct{} { return s.lost }

// Hold blocks sleep and idle. polkit lets a process outside an active local session
// (a lingering user service with nobody at the console) block idle only, so Hold
// falls back to that and says so once. Only a refusal falls back: a wait on logind
// that timed out would most likely time out again.
func (s *Logind) Hold(ctx context.Context, reason string) error {
	if s.h != nil {
		select {
		case <-s.h.done: // it died while held: let it go and ask for a new one
		default:
			if !s.h.unreaped {
				return nil
			}
		}
		// One given up on before isn't reaped yet: none starts beside it until it is.
		if err := s.let(0); err != nil {
			return err
		}
	}
	err := s.start(ctx, "sleep:idle", reason)
	if !errors.As(err, new(refusal)) || ctx.Err() != nil { // a refusal's child is reaped already
		return err
	}
	if !s.warned {
		s.warned = true
		log.Printf("keep awake: %v; blocking idle only", err)
	}
	return s.start(ctx, "idle", reason)
}

func (s *Logind) start(ctx context.Context, what, reason string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	var stderr bytes.Buffer
	// --no-ask-password: polkit refuses at once rather than ask a desktop agent for a password nobody gives.
	cmd := exec.Command(s.Path, "--what="+what, "--who=pocketd", "--why="+reason, "--mode=block", "--no-ask-password", "cat")
	cmd.Stderr = &stderr
	// A grandchild still holding stderr mustn't keep Wait, and so the reaper, from returning once the child exits.
	cmd.WaitDelay = answerWithin
	// Our own pipes, not StdinPipe and StdoutPipe: the reaper's Wait would close StdoutPipe's read
	// end under the read below, and a failed setup would leave the other's ends to the finalizer.
	inR, in, err := os.Pipe()
	if err != nil {
		return err
	}
	out, outW, err := os.Pipe()
	if err != nil {
		inR.Close()
		in.Close()
		return err
	}
	defer out.Close() // the grant's byte is all start reads
	cmd.Stdin, cmd.Stdout = inR, outW
	err = cmd.Start()
	inR.Close() // the child has its own copies
	outW.Close()
	if err != nil {
		in.Close()
		return err
	}
	h := &helper{in: in, proc: cmd.Process, done: make(chan struct{})}
	go func() {
		h.exit = cmd.Wait() // only reaps: once the child is gone, so is the inhibitor
		close(h.done)
		s.mu.Lock()
		defer s.mu.Unlock()
		if !h.quiet {
			select {
			case s.lost <- struct{}{}:
			default:
			}
		}
	}()
	s.h = h
	// systemd-inhibit starts cat only once logind grants the inhibitor, so an echoed byte confirms it.
	_, err = in.Write([]byte{'\n'})
	if err == nil {
		// os.Pipe's ends take deadlines; one that didn't must fail here, not leave the read unbounded.
		err = setDeadline(out, time.Now().Add(answerWithin))
	}
	if err == nil {
		fired := make(chan struct{})
		stop := context.AfterFunc(ctx, func() {
			defer close(fired)
			setDeadline(out, time.Now()) // a cancel ends the wait at once
		})
		_, err = out.Read(make([]byte, 1))
		if !stop() {
			<-fired // so the callback can't touch out once start returns
		}
	}
	timedOut := errors.Is(err, os.ErrDeadlineExceeded)
	if cerr := ctx.Err(); cerr != nil {
		err = cerr // a cancel wins over a grant that raced it
	}
	if err != nil {
		// Not granted. A child that won't go stays s's, so Hold starts no other beside it.
		if kerr := s.let(0); kerr != nil {
			return fmt.Errorf("systemd-inhibit --what=%s: %v; %v", what, err, kerr)
		}
		why := cmp.Or(strings.TrimSpace(stderr.String()), err.Error())
		err = fmt.Errorf("systemd-inhibit --what=%s: %s (%v)", what, why, h.exit)
		var exit *exec.ExitError
		if !timedOut && errors.As(h.exit, &exit) && exit.Exited() {
			return refusal{err}
		}
		return err
	}
	return nil
}

// refusal is a start that systemd-inhibit turned down itself before answerWithin, exiting with
// a status rather than to a kill, so asking logind for less may still be granted. A wait that
// timed out is never one, even if the child exits with a status before let kills it.
type refusal struct{ error }

// Release closes cat's stdin, which ends it and so the inhibitor. A child that is
// stopped or ignores EOF gets answerWithin, then is killed (see let).
func (s *Logind) Release() error {
	if s.h == nil {
		return nil
	}
	return s.let(answerWithin)
}

// let ends s's child: it closes cat's stdin, waits up to grace, then kills it (see kill).
// Once the child is reaped, s owns none. One that isn't stays s's: no other starts, the
// next Hold or Release checks on it again, without waiting, and its reaper reports its exit on Lost.
func (s *Logind) let(grace time.Duration) error {
	h := s.h
	err := fmt.Errorf("systemd-inhibit (pid %d) still not gone after its kill", h.proc.Pid)
	if !h.unreaped {
		s.mu.Lock()
		h.quiet = true
		s.mu.Unlock()
		h.in.Close()
		err = nil
		select {
		case <-h.done:
		case <-time.After(grace):
			err = kill(h.proc, h.done)
		}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	select {
	case <-h.done:
		s.h, h.quiet = nil, true
		// A loss of the hold just let go is moot, and the next Run must not drop its new hold
		// over it. With quiet set under mu, the reaper can't send one any more.
		select {
		case <-s.lost:
		default:
		}
		return nil
	default:
		h.quiet, h.unreaped = false, true
		return err
	}
}

// setDeadline is (*os.File).SetReadDeadline; a test holds a cancel's call to race it with a grant.
var setDeadline = (*os.File).SetReadDeadline

// killChild is (*os.Process).Kill; a test swaps in one that misses, like a kill of a child stuck in the kernel.
var killChild = (*os.Process).Kill

// kill kills p and gives the reaper 2*answerWithin to close done: the kill to take, then
// WaitDelay for Wait to give up on pipes a stopped grandchild holds. A child still not
// reaped (stuck in the kernel) is an error, so no caller waits on it forever; the reaper
// goroutine stays and reaps it whenever it goes.
func kill(p *os.Process, done <-chan struct{}) error {
	if err := killChild(p); err != nil && !errors.Is(err, os.ErrProcessDone) {
		return fmt.Errorf("kill systemd-inhibit: %w", err)
	}
	select {
	case <-done:
		return nil
	case <-time.After(2 * answerWithin):
		return fmt.Errorf("systemd-inhibit (pid %d) not gone %s after its kill", p.Pid, 2*answerWithin)
	}
}
