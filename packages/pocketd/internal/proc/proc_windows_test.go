package proc

import (
	"os"
	"os/exec"
	"slices"
	"testing"
)

func TestReadGivesAProcessItsEnvironment(t *testing.T) {
	cmd := exec.Command("cmd", "/c", "pause")
	cmd.Env = append(os.Environ(), "POCKET_PROC_TEST=read me")
	stdin, err := cmd.StdinPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() { stdin.Close(); cmd.Wait() }()
	p, err := Read(cmd.Process.Pid)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Contains(p.Env, "POCKET_PROC_TEST=read me") {
		t.Fatalf("Read(%d).Env lacks POCKET_PROC_TEST among %d entries", cmd.Process.Pid, len(p.Env))
	}
}
