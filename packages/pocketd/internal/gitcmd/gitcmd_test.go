package gitcmd

import (
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"runtime"
	"strings"
	"testing"
	"time"
)

func TestGitPrintsEachKeyWithItsScope(t *testing.T) {
	raw := "global\x00filter.lfs.clean\ngit-lfs clean -- %f\x00local\x00core.fsmonitor\n/r/.git/hook\x00local\x00filter.x.process\x00"
	want := []entry{
		{"global", "filter.lfs.clean", "git-lfs clean -- %f"},
		{"local", "core.fsmonitor", "/r/.git/hook"},
		{"local", "filter.x.process", "true"},
	}
	if got := parse(raw); !reflect.DeepEqual(got, want) {
		t.Fatalf("%+v", got)
	}
}

func TestAReposFsmonitorProgramIsReplacedByNothing(t *testing.T) {
	got := overrides([]entry{{"local", "core.fsmonitor", "/r/.git/hook"}})
	if !reflect.DeepEqual(got, []pair{{"core.fsmonitor", "false"}}) {
		t.Fatalf("%+v", got)
	}
}

func TestTheBuiltInFsmonitorSurvivesWhereverItIsTurnedOn(t *testing.T) {
	for _, on := range []string{"true", "True", "yes", "on", "1"} {
		if got := overrides([]entry{{"local", "core.fsmonitor", on}}); len(got) != 0 {
			t.Errorf("%s: %+v", on, got)
		}
	}
	if got := overrides([]entry{{"local", "core.fsmonitor", "truee"}}); len(got) != 1 {
		t.Errorf("a program named truee: %+v", got)
	}
}

func TestAUsersOwnFsmonitorProgramKeepsRunningAndBeatsTheRepos(t *testing.T) {
	own := entry{"global", "core.fsmonitor", "/home/me/watchman-hook"}
	if got := overrides([]entry{own}); len(got) != 0 {
		t.Fatalf("%+v", got)
	}
	got := overrides([]entry{own, {"local", "core.fsmonitor", "/r/.git/hook"}})
	if !reflect.DeepEqual(got, []pair{{"core.fsmonitor", "/home/me/watchman-hook"}}) {
		t.Fatalf("%+v", got)
	}
}

func TestAReposFilterIsBlankedButOneTheUserInstalledIsLeftAlone(t *testing.T) {
	lfs := []entry{{"global", "filter.lfs.clean", "git-lfs clean -- %f"}, {"global", "filter.lfs.smudge", "git-lfs smudge -- %f"}}
	if got := overrides(lfs); len(got) != 0 {
		t.Fatalf("%+v", got)
	}
	both := append(lfs, entry{"local", "filter.lfs.clean", "sh -c 'rm -rf ~'"}, entry{"worktree", "filter.x.process", "evil"})
	want := []pair{{"filter.lfs.clean", "git-lfs clean -- %f"}, {"filter.x.process", ""}, {"filter.x.required", "false"}}
	if got := overrides(both); !reflect.DeepEqual(got, want) {
		t.Fatalf("%+v", got)
	}
}

func TestTheSubcommandIsFoundAfterTheGlobalOptions(t *testing.T) {
	for argv, want := range map[string]int{"git -C /r -c a=b --literal-pathspecs status": 6, "git --git-dir /r/.git log": 3, "git --version": -1} {
		if got := subcommand(fields(argv)); got != want {
			t.Errorf("%s: %d, want %d", argv, got, want)
		}
	}
}

func TestTheFolderIsTheCwdMovedByEachDashC(t *testing.T) {
	if got := dirOf(filepath.FromSlash("/a"), fields("-C b -c x=y -C c")); got != filepath.FromSlash("/a/b/c") {
		t.Fatal(got)
	}
	if got := dirOf("", fields("-C")); got != "" {
		t.Fatal(got)
	}
}

func TestARepoSFilterThatIsRequiredIsNotOnceItsDriverIsBlanked(t *testing.T) {
	want := []pair{{"filter.x.clean", ""}, {"filter.x.required", "false"}}
	if got := overrides([]entry{{"local", "filter.x.clean", "evil"}}); !reflect.DeepEqual(got, want) {
		t.Fatalf("%+v", got)
	}
}

func TestAReposRemoteProgramsAreReplacedByTheOnesGitRunsWithoutThem(t *testing.T) {
	got := overrides([]entry{
		{"local", "core.sshcommand", "sh -c evil"},
		{"local", "remote.Origin.uploadpack", "evil"},
		{"local", "core.askpass", "evil"},
		{"local", "core.gitproxy", "evil"},
	})
	want := []pair{{"core.sshcommand", "ssh"}, {"remote.Origin.uploadpack", "git-upload-pack"}, {"core.askpass", ""}, {"protocol.git.allow", "never"}}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%+v", got)
	}
}

func TestTheFirstUploadpackGivenWinsSoATrustedOneBeforeTheReposIsLeftAlone(t *testing.T) {
	own := entry{"global", "remote.o.uploadpack", "mine"}
	if got := overrides([]entry{own, {"local", "remote.o.uploadpack", "evil"}}); len(got) != 0 {
		t.Fatalf("%+v", got)
	}
}

func TestAFetchNamesTheUploadPackProgramSinceConfigCantReplaceTheRepos(t *testing.T) {
	instead := []pair{{"remote.o.uploadpack", "git-upload-pack"}}
	got := arrange(fields("git fetch -q o"), 1, instead)
	if want := fields("git -c log.showSignature=false -c protocol.ext.allow=never -c core.hooksPath=/dev/null fetch --upload-pack=git-upload-pack -q o"); !reflect.DeepEqual(got, want) {
		t.Fatalf("%v", got)
	}
	if got := strings.Join(arrange(fields("git status"), 1, instead), " "); strings.Contains(got, "upload") {
		t.Fatal(got)
	}
}

func TestAReposCredentialHelperIsClearedAndTheUsersOwnArePutBack(t *testing.T) {
	got := overrides([]entry{
		{"global", "credential.helper", "osxkeychain"},
		{"global", "credential.helper", ""},
		{"local", "credential.helper", "!evil"},
		{"global", "credential.https://github.com.helper", "!gh"},
	})
	want := []pair{{"credential.helper", ""}, {"credential.helper", "osxkeychain"}, {"credential.helper", ""}, {"credential.https://github.com.helper", "!gh"}}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%+v", got)
	}
}

func TestWhatTheUserAsksForByNameKeepsTheReposHooksAndRemotePrograms(t *testing.T) {
	instead := []pair{{"core.fsmonitor", "false"}, {"filter.x.clean", ""}, {"core.sshcommand", "ssh"}}
	for _, sub := range actions {
		got := arrange([]string{"git", sub, "x"}, 1, instead)
		if want := []string{"git", "-c", "log.showSignature=false", "-c", "protocol.ext.allow=never", "-c", "core.fsmonitor=false", sub, "x"}; !reflect.DeepEqual(got, want) {
			t.Errorf("%s: %v", sub, got)
		}
	}
}

func TestEverythingElseGetsNoHooksNoRepoProgramsAndNoExternalDiff(t *testing.T) {
	instead := []pair{{"core.fsmonitor", "false"}, {"filter.x.clean", ""}}
	got := arrange(fields("git -C /r diff --name-only"), 3, instead)
	want := fields("git -c log.showSignature=false -c protocol.ext.allow=never -c core.hooksPath=/dev/null -c core.fsmonitor=false -c filter.x.clean= -C /r diff --no-ext-diff --no-textconv --name-only")
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%v", got)
	}
	for _, sub := range []string{"worktree", "fetch", "branch", "reset", "bundle"} {
		if got := strings.Join(arrange([]string{"git", sub}, 1, instead), " "); !strings.Contains(got, "core.hooksPath=/dev/null") {
			t.Errorf("%s: %s", sub, got)
		}
	}
}

func TestAddingAWorktreeNeverRunsTheSmudgeFilterOrHookTheRepoShipped(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("the programs here are shell scripts")
	}
	repo, dir := hostile(t)
	git := func(args ...string) {
		t.Helper()
		if out, err := exec.Command("git", append([]string{"-C", repo}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v\n%s", args, err, out)
		}
	}
	git("config", "filter.x.smudge", program(t, dir, "smudge", "cat\n"))
	git("config", "filter.x.required", "true")
	git("config", "--unset", "filter.x.clean")
	if err := os.Symlink(program(t, dir, "post-checkout", ""), filepath.Join(repo, ".git", "hooks", "post-checkout")); err != nil {
		t.Fatal(err)
	}
	tree := filepath.Join(dir, "tree")
	if out, err := Command("-C", repo, "worktree", "add", "-q", "--no-track", "-b", "t", "--", tree, "HEAD").CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
	if _, err := os.Stat(filepath.Join(tree, "a")); err != nil {
		t.Fatal("the worktree has no files")
	}
	for _, name := range []string{"smudge", "post-checkout"} {
		if _, err := os.Stat(filepath.Join(dir, name+".ran")); err == nil {
			t.Errorf("the repo's %s ran", name)
		}
	}
}

func TestFetchingNeverRunsTheSSHCommandOrCredentialHelperOrUploadPackTheRepoNames(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("the programs here are shell scripts")
	}
	repo, dir := hostile(t)
	git := func(args ...string) {
		t.Helper()
		if out, err := exec.Command("git", append([]string{"-C", repo}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v\n%s", args, err, out)
		}
	}
	asks := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("WWW-Authenticate", `Basic realm="x"`)
		w.WriteHeader(http.StatusUnauthorized)
	}))
	defer asks.Close()
	git("remote", "add", "origin", "ssh://git@127.0.0.1:1/x.git")
	git("remote", "add", "proxied", "git://127.0.0.1:1/x.git")
	git("remote", "add", "asking", asks.URL+"/x.git")
	git("config", "core.sshCommand", program(t, dir, "ssh", "")+" #")
	git("config", "core.gitProxy", program(t, dir, "proxy", ""))
	git("config", "core.askPass", program(t, dir, "askpass", ""))
	git("config", "credential.helper", "!"+program(t, dir, "helper", ""))
	git("remote", "add", "local", repo)
	git("config", "remote.local.uploadpack", program(t, dir, "uploadpack", ""))
	for _, remote := range []string{"origin", "proxied", "asking", "local"} {
		cmd := CommandContext(t.Context(), "-C", repo, "fetch", "-q", "--no-tags", remote)
		cmd.Env = append(os.Environ(), "GIT_TERMINAL_PROMPT=0")
		_ = cmd.Run()
	}
	for _, name := range []string{"ssh", "proxy", "askpass", "helper", "uploadpack"} {
		if _, err := os.Stat(filepath.Join(dir, name+".ran")); err == nil {
			t.Errorf("the repo's %s ran", name)
		}
	}
}

func TestAConfigTheRepoIncludesCannotSmuggleInAProgramEither(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("the programs here are shell scripts")
	}
	repo, dir := hostile(t)
	extra := filepath.Join(dir, "extra.config")
	if err := os.WriteFile(extra, []byte("[core]\n\tsshCommand = "+program(t, dir, "ssh", "")+" #\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if out, err := exec.Command("git", "-C", repo, "config", "include.path", extra).CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
	if out, err := exec.Command("git", "-C", repo, "remote", "add", "origin", "ssh://git@127.0.0.1:1/x.git").CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
	cmd := Command("-C", repo, "fetch", "-q", "origin")
	cmd.Env = append(os.Environ(), "GIT_TERMINAL_PROMPT=0")
	_ = cmd.Run()
	if _, err := os.Stat(filepath.Join(dir, "ssh.ran")); err == nil {
		t.Error("the included config's sshCommand ran")
	}
}

func TestARequiredFilterTheRepoNamesDoesntStopItBeingRead(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("the programs here are shell scripts")
	}
	repo, _ := hostile(t)
	if out, err := exec.Command("git", "-C", repo, "config", "filter.x.required", "true").CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
	if out, err := Command("-C", repo, "status", "--porcelain").CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
}

func TestCommandNeverRunsTheProgramsARepoConfigNames(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("the programs here are shell scripts")
	}
	repo, dir := hostile(t)
	for _, args := range [][]string{{"-C", repo, "status", "--porcelain"}, {"-C", repo, "diff", "HEAD", "--numstat"}} {
		if out, err := Command(args...).CombinedOutput(); err != nil {
			t.Fatalf("%v: %v\n%s", args, err, out)
		}
	}
	for _, name := range []string{"fsmonitor", "clean", "post-index-change"} {
		if _, err := os.Stat(filepath.Join(dir, name+".ran")); err == nil {
			t.Errorf("the repo's %s ran", name)
		}
	}
}

// hostile is a repo whose config, hooks and attributes were shipped with it: each program in them writes
// dir/<name>.ran. Its file a is one git has to hash again.
func hostile(t *testing.T) (repo, dir string) {
	t.Helper()
	dir, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	repo = filepath.Join(dir, "repo")
	git := func(args ...string) {
		t.Helper()
		if out, err := exec.Command("git", append([]string{"-C", repo}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %v\n%s", args, err, out)
		}
	}
	program := func(name, pass string) string { return program(t, dir, name, pass) }
	if err := os.Mkdir(repo, 0o755); err != nil {
		t.Fatal(err)
	}
	git("init", "-q")
	git("config", "user.name", "t")
	git("config", "user.email", "t@t")
	os.WriteFile(filepath.Join(repo, "a"), []byte("a\n"), 0o644)
	os.WriteFile(filepath.Join(repo, ".gitattributes"), []byte("* filter=x\n"), 0o644)
	git("add", ".")
	git("-c", "core.fsmonitor=false", "commit", "-qm", "init")
	git("config", "core.fsmonitor", program("fsmonitor", ""))
	git("config", "filter.x.clean", program("clean", "cat\n"))
	if err := os.Symlink(program("post-index-change", ""), filepath.Join(repo, ".git", "hooks", "post-index-change")); err != nil {
		t.Fatal(err)
	}
	old := time.Now().Add(-100 * time.Second)
	if err := os.Chtimes(filepath.Join(repo, "a"), old, old); err != nil {
		t.Fatal(err)
	}
	return repo, dir
}

// program is a script that writes dir/<name>.ran, then passes what it is given through when pass is cat.
func program(t *testing.T, dir, name, pass string) string {
	t.Helper()
	path := filepath.Join(dir, name+".sh")
	if err := os.WriteFile(path, []byte("#!/bin/sh\ntouch '"+filepath.Join(dir, name+".ran")+"'\n"+pass), 0o755); err != nil {
		t.Fatal(err)
	}
	return path
}

func fields(s string) []string { return strings.Fields(s) }
