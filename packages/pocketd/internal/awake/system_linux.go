package awake

import (
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
)

// System is the platform's sleep holder: a logind inhibitor, or none where logind
// doesn't answer (containers, hosts without systemd).
func System() Sleeper {
	path, err := exec.LookPath("systemd-inhibit")
	if err != nil || exec.Command(path, "--list").Run() != nil {
		return none{}
	}
	return &Logind{Path: path}
}

// Logind holds a sleep:idle inhibitor through systemd-inhibit running cat. cat exits
// when its stdin closes, so logind drops the inhibitor on Release or if pocketd dies.
type Logind struct {
	Path string
	cmd  *exec.Cmd
	in   io.WriteCloser
}

func (s *Logind) Hold(reason string) error {
	if s.cmd != nil {
		return nil
	}
	cmd := exec.Command(s.Path, "--what=sleep:idle", "--who=pocketd", "--why="+reason, "--mode=block", "cat")
	cmd.Stderr = os.Stderr
	in, err := cmd.StdinPipe()
	if err != nil {
		return err
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	// systemd-inhibit starts cat only once logind grants the inhibitor, so an echoed byte confirms it.
	if _, err = in.Write([]byte{'\n'}); err == nil {
		_, err = out.Read(make([]byte, 1))
	}
	if err != nil {
		in.Close()
		return fmt.Errorf("systemd-inhibit: %w", errors.Join(err, cmd.Wait()))
	}
	s.cmd, s.in = cmd, in
	return nil
}

func (s *Logind) Release() error {
	if s.cmd == nil {
		return nil
	}
	s.in.Close()
	err := s.cmd.Wait()
	s.cmd, s.in = nil, nil
	return err
}
