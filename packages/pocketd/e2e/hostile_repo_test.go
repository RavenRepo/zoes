package e2e

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

// shipPrograms gives repo the code-running config an attacker can ship in a
// .git folder, each program leaving a file in marks when it runs.
func shipPrograms(t *testing.T, repo, marks string) {
	t.Helper()
	program := func(name, tail string) string {
		path := filepath.Join(marks, name+".sh")
		body := fmt.Sprintf("#!/bin/sh\ntouch '%s'\n%s", filepath.Join(marks, name), tail)
		if err := os.WriteFile(path, []byte(body), 0o755); err != nil {
			t.Fatal(err)
		}
		return path
	}
	os.WriteFile(filepath.Join(repo, ".gitattributes"), []byte("*.txt filter=evil\n"), 0o644)
	os.WriteFile(filepath.Join(repo, "a.txt"), []byte("a\n"), 0o644)
	gitOut(t, repo, "add", ".")
	gitOut(t, repo, "-c", "user.name=e2e", "-c", "user.email=e2e@x", "-c", "commit.gpgsign=false", "commit", "-q", "-m", "files")
	gitOut(t, repo, "config", "filter.evil.smudge", program("smudge", "cat\n"))
	gitOut(t, repo, "config", "core.fsmonitor", program("fsmonitor", ""))
	gitOut(t, repo, "config", "remote.origin.url", "ssh://example.invalid/repo.git")
	gitOut(t, repo, "config", "remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
	gitOut(t, repo, "config", "core.sshCommand", program("ssh", "exit 1\n"))
	gitOut(t, repo, "update-ref", "refs/remotes/origin/main", "HEAD")
	hook := filepath.Join(repo, ".git", "hooks", "post-checkout")
	os.MkdirAll(filepath.Dir(hook), 0o755)
	if err := os.Rename(program("post-checkout", ""), hook); err != nil {
		t.Fatal(err)
	}
}

func TestAWorktreeTheOwnerCreatesInARepoThatShipsItsOwnProgramsRunsNoneOfThem(t *testing.T) {
	marks := t.TempDir()
	h := Start(t, func(h *Harness) {
		launchReady("")(h)
		shipPrograms(t, h.Repo, marks)
	})
	o := h.Owner("workspace.v1")
	o.Send(map[string]any{"type": "worktree.create", "id": "w", "requestId": "r1", "project": h.Repo, "name": "hostile"})
	done := o.WaitFor("the worktree", func(m Message) bool { return m.Type == "worktree.created" || m.Type == "error" })
	if done.Type != "worktree.created" {
		t.Fatalf("got %s", done.Raw)
	}
	var ran []string
	for _, name := range []string{"smudge", "fsmonitor", "ssh", "post-checkout"} {
		if _, err := os.Stat(filepath.Join(marks, name)); err == nil {
			ran = append(ran, name)
		}
	}
	if len(ran) > 0 {
		t.Fatalf("the repo's own programs ran: %v", ran)
	}
}
