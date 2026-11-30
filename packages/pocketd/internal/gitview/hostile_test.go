package gitview

import (
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"pocketd/internal/proto"
)

// program is a script a repo's config names; it writes dir/<name>.ran, then passes its input through when it
// filters.
func program(t *testing.T, dir, name string, filter bool) string {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("the programs here are shell scripts")
	}
	body := "#!/bin/sh\ntouch '" + filepath.Join(dir, name+".ran") + "'\n"
	if filter {
		body += "cat\n"
	}
	path := filepath.Join(dir, name+".sh")
	if err := os.WriteFile(path, []byte(body), 0o755); err != nil {
		t.Fatal(err)
	}
	return path
}

func ran(dir string, names ...string) []string {
	var out []string
	for _, n := range names {
		if _, err := os.Stat(filepath.Join(dir, n+".ran")); err == nil {
			out = append(out, n)
		}
	}
	return out
}

func TestReadingAShippedRepoRunsNoneOfTheProgramsItsConfigAndHooksNameOnTheStatus(t *testing.T) {
	repo := scratch(t)
	dir := filepath.Dir(repo)
	write(t, repo, ".gitattributes", "* filter=x\n")
	sh(t, repo, "add", ".")
	sh(t, repo, "commit", "-qm", "attrs")
	sh(t, repo, "config", "core.fsmonitor", program(t, dir, "fsmonitor", false))
	sh(t, repo, "config", "filter.x.clean", program(t, dir, "clean", true))
	if err := os.Symlink(program(t, dir, "post-index-change", false), filepath.Join(repo, ".git", "hooks", "post-index-change")); err != nil {
		t.Fatal(err)
	}
	old := time.Now().Add(-100 * time.Second)
	if err := os.Chtimes(filepath.Join(repo, "a"), old, old); err != nil {
		t.Fatal(err)
	}
	if _, err := service().Status(repo, 0, 100); err != nil {
		t.Fatal(err)
	}
	if got := ran(dir, "fsmonitor", "clean", "post-index-change"); len(got) != 0 {
		t.Fatalf("the repo's own programs ran: %v", got)
	}
}

func TestADiffOfAShippedRepoRunsNeitherItsExternalDiffNorItsTextconv(t *testing.T) {
	repo := scratch(t)
	dir := filepath.Dir(repo)
	write(t, repo, ".gitattributes", "a diff=x\n")
	sh(t, repo, "add", ".")
	sh(t, repo, "commit", "-qm", "attrs")
	sh(t, repo, "config", "diff.x.textconv", program(t, dir, "textconv", true))
	sh(t, repo, "config", "diff.external", program(t, dir, "external", false))
	write(t, repo, "a", "edited\n")
	if _, err := service().Diff(repo, "a", proto.DiffAt{Kind: "working"}, DiffOptions{}); err != nil {
		t.Fatal(err)
	}
	if got := ran(dir, "textconv", "external"); len(got) != 0 {
		t.Fatalf("the repo's own programs ran: %v", got)
	}
}
