package hostop

import (
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"testing"
)

func TestGetenvGivesOnlyTheNamesSetAndTheLastOfARepeat(t *testing.T) {
	got := Getenv([]string{"CODEX_HOME=/a", "PATH=/bin", "CODEX_HOME=/b", "=C:=C:\\"}, []string{"CODEX_HOME", "NOPE"})
	if len(got) != 1 || got["CODEX_HOME"] != "/b" {
		t.Fatalf("%v", got)
	}
	folded := Getenv([]string{"Path=C:\\bin"}, []string{"PATH"})
	if (runtime.GOOS == "windows") != (folded["PATH"] == "C:\\bin") {
		t.Fatalf("case on %s: %v", runtime.GOOS, folded)
	}
}

func TestRealpathResolvesLinksInSlashForm(t *testing.T) {
	dir, _ := filepath.EvalSymlinks(t.TempDir())
	real := filepath.Join(dir, "real")
	os.Mkdir(real, 0o755)
	link := filepath.Join(dir, "link")
	if err := os.Symlink(real, link); err != nil {
		t.Skip("no links here:", err)
	}
	if got, err := Realpath(link); err != nil || got != filepath.ToSlash(real) {
		t.Fatalf("%q %v", got, err)
	}
	if _, err := Realpath(filepath.Join(dir, "missing")); err == nil {
		t.Fatal("a missing path resolved")
	}
}

func TestFindFollowsLinksKeepsTheRootAsGivenAndSkipsMissingRoots(t *testing.T) {
	dir := filepath.ToSlash(t.TempDir())
	write(t, dir+"/elsewhere/-x/abc.jsonl", "{}")
	os.MkdirAll(dir+"/home/.claude", 0o755)
	if err := os.Symlink(filepath.FromSlash(dir+"/elsewhere"), filepath.FromSlash(dir+"/home/.claude/projects")); err != nil {
		t.Skip("no links here:", err)
	}
	root := dir + "/home/.claude/projects"
	got, err := Find([]string{dir + "/missing", root}, "abc.jsonl", 0)
	if err != nil || got != root+"/-x/abc.jsonl" {
		t.Fatalf("%q %v", got, err)
	}
	if got, _ := Find([]string{root}, "rollout-*-abc.jsonl", 0); got != "" {
		t.Fatalf("matched another name: %q", got)
	}
}

func TestFindMatchesAGlobAndStopsAtMaxDepth(t *testing.T) {
	dir := filepath.ToSlash(t.TempDir())
	write(t, dir+"/2026/11/21/rollout-2026-11-21T10-00-00-th1.jsonl", "{}")
	if got, _ := Find([]string{dir}, "rollout-*-th1.jsonl", 0); got != dir+"/2026/11/21/rollout-2026-11-21T10-00-00-th1.jsonl" {
		t.Fatalf("%q", got)
	}
	if got, _ := Find([]string{dir}, "rollout-*-th1.jsonl", 3); got != "" {
		t.Fatalf("found past maxDepth: %q", got)
	}
	if got, _ := Find([]string{dir}, "rollout-*-th1.jsonl", 4); got == "" {
		t.Fatal("not found at maxDepth")
	}
	if _, err := Find([]string{dir}, "[", 0); err == nil {
		t.Fatal("a bad pattern passed")
	}
}

func TestFindDoesNotLoopOnALinkBackUp(t *testing.T) {
	dir := filepath.ToSlash(t.TempDir())
	os.MkdirAll(dir+"/a", 0o755)
	if err := os.Symlink(filepath.FromSlash(dir), filepath.FromSlash(dir+"/a/up")); err != nil {
		t.Skip("no links here:", err)
	}
	if got, _ := Find([]string{dir}, "nothing", 0); got != "" {
		t.Fatalf("%q", got)
	}
}

func TestFindSkipsWhatIsNotARegularFile(t *testing.T) {
	dir := filepath.ToSlash(t.TempDir())
	if err := exec.Command("mkfifo", dir+"/t.jsonl").Run(); err != nil {
		t.Skip("no mkfifo here:", err)
	}
	write(t, dir+"/b/t.jsonl", "{}")
	if got, _ := Find([]string{dir}, "t.jsonl", 0); got != dir+"/b/t.jsonl" {
		t.Fatalf("%q", got)
	}
}

func TestFindSearchesAgainAFolderFirstReachedTooDeepToLookInside(t *testing.T) {
	dir := filepath.ToSlash(t.TempDir())
	write(t, dir+"/t/s/f.txt", "")
	os.MkdirAll(dir+"/x", 0o755)
	if err := os.Symlink(filepath.FromSlash(dir+"/t"), filepath.FromSlash(dir+"/x/l")); err != nil {
		t.Skip("no links here:", err)
	}
	if got, _ := Find([]string{dir + "/x", dir + "/t"}, "f.txt", 2); got != dir+"/t/s/f.txt" {
		t.Fatalf("%q", got)
	}
}
