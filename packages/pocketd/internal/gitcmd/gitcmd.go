// Package gitcmd runs git in a repository without letting the repository's own config run programs. A folder
// someone sent brings its .git/config and hooks, and git runs what they name (core.fsmonitor, a filter.*
// driver, an external diff, a textconv, core.sshCommand, a credential helper, a hook) when pocketd reads it,
// creates a worktree in it or fetches it. Every git pocketd starts goes through Guard, as the desktop's does
// through its git crate's.
//
// Only the system and global config are trusted. A key the repo's config sets is replaced by the trusted value
// of the same key, or by what git does when it is unset. What the user asks for by name (actions) is theirs to
// run with the repo's hooks and filters.
package gitcmd

import (
	"context"
	"fmt"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"
)

// keys are the keys whose value git runs, or that let it run something else, and that a repo's config can set.
// Names are lowercase as git prints them, but for the subsection. The filter drivers and the others with a
// subsection are named by the repo, so they are found in its config rather than listed for -c.
const keys = `^(core\.(fsmonitor|sshcommand|gitproxy|askpass|editor|pager|alternaterefscommand)|sequence\.editor|pager\..+|credential\.(.+\.)?helper|remote\..+\.uploadpack|gpg\.(.+\.)?program|gpg\.ssh\.defaultkeycommand|diff\.external|diff\..+\.(command|textconv)|merge\..+\.driver|filter\..+\.(clean|smudge|process))$`

// fresh is how long a tree's config is believed: one refresh reads a tree in well under it, the next asks again.
const fresh = time.Second

// actions are what the user asks for by name, and so run with the repo's own hooks, filters and remote programs:
// staging through a clean filter such as git-crypt's must encrypt, a push must use the repo's ssh identity, a
// commit must run its hooks. Everything else pocketd runs on its own, and none of it runs the repo's programs.
var actions = []string{"add", "commit", "push", "restore", "checkout", "clean", "stash", "rm"}

// transports take --upload-pack, which git reads before remote.<name>.uploadpack: the first value given wins
// there, so -c can't replace the repo's.
var transports = []string{"fetch", "pull", "ls-remote", "clone"}

var diffs = []string{"diff", "show", "log"}

var takesValue = []string{"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix", "--config-env"}

type entry struct{ scope, key, value string }

type pair struct{ key, value string }

// Refused is what git said about a folder it can't read the config of, which the command would have said too.
type Refused struct {
	Code   int
	Stderr []byte
}

func (r *Refused) Error() string {
	return fmt.Sprintf("git config exited %d: %s", r.Code, strings.TrimSpace(string(r.Stderr)))
}

// Command is exec.Command("git", args...) with the repo's config kept from running anything.
func Command(args ...string) *exec.Cmd { return CommandContext(context.Background(), args...) }

func CommandContext(ctx context.Context, args ...string) *exec.Cmd {
	cmd := exec.CommandContext(ctx, "git", args...)
	if cmd.Err != nil {
		return cmd
	}
	guarded, refused := Guard(cmd.Path, nil, "", append([]string{"git"}, args...))
	if refused != nil {
		cmd.Err = refused
		return cmd
	}
	cmd.Args = guarded
	return cmd
}

// Guard is argv, which starts with git, with the repo's config kept from running anything. git is the program
// that reads the config, with env (this process's when nil), in dir moved by argv's -C.
func Guard(git string, env []string, dir string, argv []string) ([]string, *Refused) {
	if len(argv) == 0 || argv[0] != "git" {
		return argv, nil
	}
	sub := subcommand(argv)
	if sub < 0 {
		return argv, nil
	}
	dir = dirOf(dir, argv[1:sub])
	var entries []entry
	if dir != "" {
		var refused *Refused
		if entries, refused = config(git, env, dir); refused != nil {
			return nil, refused
		}
	}
	return arrange(argv, sub, overrides(entries)), nil
}

func dirOf(dir string, options []string) string {
	for i := 0; i < len(options); i++ {
		if options[i] == "-C" && i+1 < len(options) {
			to := options[i+1]
			if !filepath.IsAbs(to) {
				to = filepath.Join(dir, to)
			}
			dir = to
			i++
		} else if slices.Contains(takesValue, options[i]) {
			i++
		}
	}
	return dir
}

func subcommand(argv []string) int {
	for i := 1; i < len(argv); {
		if !strings.HasPrefix(argv[i], "-") {
			return i
		}
		if slices.Contains(takesValue, argv[i]) {
			i++
		}
		i++
	}
	return -1
}

var cache struct {
	sync.Mutex
	at      map[string]time.Time
	entries map[string][]entry
}

func config(git string, env []string, dir string) ([]entry, *Refused) {
	now := time.Now()
	cache.Lock()
	if at, ok := cache.at[dir]; ok && now.Sub(at) < fresh {
		defer cache.Unlock()
		return cache.entries[dir], nil
	}
	cache.Unlock()
	cmd := exec.Command(git, "-C", dir, "config", "-z", "--show-scope", "--get-regexp", keys)
	cmd.Env = env
	out, err := cmd.Output()
	var entries []entry
	switch exit, ok := err.(*exec.ExitError); {
	case err == nil:
		entries = parse(string(out))
	case ok && exit.ExitCode() == 1:
		// No key matched.
	case ok:
		return nil, &Refused{Code: exit.ExitCode(), Stderr: exit.Stderr}
	default:
		return nil, &Refused{Code: -1, Stderr: []byte(err.Error())}
	}
	cache.Lock()
	defer cache.Unlock()
	if cache.at == nil {
		cache.at, cache.entries = map[string]time.Time{}, map[string][]entry{}
	}
	for d, at := range cache.at {
		if now.Sub(at) > 60*fresh {
			delete(cache.at, d)
			delete(cache.entries, d)
		}
	}
	cache.at[dir], cache.entries[dir] = now, entries
	return entries, nil
}

// parse reads "scope NUL key NL value NUL" for each entry; a key set with no value has no NL.
func parse(raw string) []entry {
	parts := strings.Split(raw, "\x00")
	var out []entry
	for i := 0; i+1 < len(parts); i += 2 {
		key, value, ok := strings.Cut(parts[i+1], "\n")
		if !ok {
			value = "true"
		}
		out = append(out, entry{parts[i], key, value})
	}
	return out
}

func trusted(scope string) bool { return scope == "system" || scope == "global" }

// builtin is a boolean git reads as true, which for core.fsmonitor is its own daemon rather than a program.
func builtin(value string) bool {
	switch strings.ToLower(value) {
	case "true", "yes", "on", "1":
		return true
	}
	return false
}

// unset is what git does with the key when nothing sets it.
func unset(key string) string {
	switch key[strings.LastIndex(key, ".")+1:] {
	case "fsmonitor":
		return "false"
	case "sshcommand":
		return "ssh"
	case "uploadpack":
		return "git-upload-pack"
	}
	return ""
}

// firstWins is a key git reads the first value of, so the repo's beats a -c.
func firstWins(key string) bool { return strings.HasPrefix(key, "remote.") || key == "core.gitproxy" }

// isList is a key that adds to one list with every other such key that matches the URL: the repo's value runs next
// to the user's, so an empty value, which clears the whole list, comes before every trusted one.
func isList(key string) bool { return strings.HasPrefix(key, "credential.") }

// overrides are the keys whose effective value comes from the repo, each with what to run git with instead: the
// last trusted value of that key, else what git does when it is unset. A filter with no driver left isn't
// required, or git refuses the file.
func overrides(entries []entry) []pair {
	var out []pair
	var seen []string
	cleared := false
	for _, e := range entries {
		if slices.Contains(seen, e.key) {
			continue
		}
		seen = append(seen, e.key)
		var mine []entry
		for _, m := range entries {
			if m.key == e.key {
				mine = append(mine, m)
			}
		}
		if isList(e.key) {
			if cleared || !slices.ContainsFunc(entries, func(m entry) bool { return isList(m.key) && !trusted(m.scope) }) {
				continue
			}
			cleared = true
			out = append(out, pair{"credential.helper", ""})
			for _, m := range entries {
				if isList(m.key) && trusted(m.scope) {
					out = append(out, pair{m.key, m.value})
				}
			}
			continue
		}
		effective := mine[len(mine)-1]
		if firstWins(e.key) {
			effective = mine[0]
		}
		fsmonitor := e.key == "core.fsmonitor"
		if trusted(effective.scope) || (fsmonitor && builtin(effective.value)) {
			continue
		}
		value, kept := unset(e.key), false
		for i := len(mine) - 1; i >= 0; i-- {
			if trusted(mine[i].scope) {
				value, kept = mine[i].value, true
				break
			}
		}
		if e.key == "core.gitproxy" {
			// The proxy runs for git:// remotes only, and -c can't empty it, so those are turned off.
			out = append(out, pair{"protocol.git.allow", "never"})
			continue
		}
		out = append(out, pair{e.key, value})
		if driver, ok := strings.CutPrefix(e.key, "filter."); ok && !kept {
			driver = driver[:strings.LastIndex(driver, ".")]
			out = append(out, pair{"filter." + driver + ".required", "false"})
		}
	}
	return out
}

// arrange is argv with -c for what to run git with instead, and unless the user asked for it by name, no hooks
// and no external diff or textconv.
func arrange(argv []string, sub int, instead []pair) []string {
	own := !slices.Contains(actions, argv[sub])
	config := []pair{{"log.showSignature", "false"}, {"protocol.ext.allow", "never"}}
	if own {
		config = append(config, pair{"core.hooksPath", "/dev/null"})
	}
	var uploadPack string
	for _, p := range instead {
		switch {
		case strings.HasPrefix(p.key, "remote."):
			if own && uploadPack == "" {
				uploadPack = p.value
			}
		case own || p.key == "core.fsmonitor":
			config = append(config, p)
		}
	}
	out := []string{"git"}
	for _, p := range config {
		out = append(out, "-c", p.key+"="+p.value)
	}
	out = append(out, argv[1:sub+1]...)
	if uploadPack != "" && slices.Contains(transports, argv[sub]) {
		out = append(out, "--upload-pack="+uploadPack)
	}
	if slices.Contains(diffs, argv[sub]) {
		out = append(out, "--no-ext-diff", "--no-textconv")
	}
	return append(out, argv[sub+1:]...)
}
