// Package crashreport sends pocketd's crashes to Sentry. docs/TELEMETRY.md names every field.
package crashreport

import (
	"bytes"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"
)

// dsn is set at link time by the release scripts: -X pocketd/internal/crashreport.dsn=$ZOES_SENTRY_DSN.
var dsn string

const maxFrames = 40

type Frame struct {
	Function string `json:"function"`
	File     string `json:"file"`
	Line     int    `json:"line"`
}

// Crash drops a panic's message, which can hold anything, but keeps a fatal error's in Where: the runtime writes it.
type Crash struct {
	at        int
	consented bool
	// Version is the pocketd that wrote it, from the line serve writes before it sets the crash output.
	Version string
	Kind    string
	Where   string
	Frames  []Frame
}

// Consent hands the user's choice, as this Mac's desktop states it, to this run's crash replay.
type Consent struct {
	home   string
	replay sync.Once
}

func NewConsent(home string) *Consent { return &Consent{home: home} }

// Told marks the choice in launchd.log, so a crash after it is known to have been captured with consent, and replays
// once per run on the first word: a pocketd the desktop never reaches sends nothing.
func (c *Consent) Told(on bool) {
	logMu.Lock()
	appendLine(filepath.Join(c.home, "logs", "launchd.log"), fmt.Sprintf("%s%t", consentMark, on))
	logMu.Unlock()
	c.replay.Do(func() { go Replay(c.home, on) })
}

const consentMark = "pocketd telemetry.crashes="

// logMu stops Cap rewriting launchd.log and its mark in the middle of unread or Told.
var logMu sync.Mutex

// Replay sends the crashes written to home/logs/launchd.log since the last call that were captured with consent, if
// on, and remembers how far it read either way, so turning reports on later never sends an old crash.
func Replay(home string, on bool) {
	logs := filepath.Join(home, "logs")
	text, from, err := unread(filepath.Join(logs, "launchd.log"), filepath.Join(logs, "launchd.log.reported"))
	if err != nil || !on {
		return
	}
	for _, c := range Parse(text) {
		if c.at < from || !c.consented {
			continue
		}
		payload := c.Payload(osVersion())
		outcome := send(dsn, payload)
		appendRecord(filepath.Join(logs, "telemetry.jsonl"), outcome, payload)
	}
}

// unread is the whole log, for the version and consent marks before the offset kept in mark, and that offset, which it
// moves to the end. A log shorter than the mark was started again, so it reads from the top.
func unread(log, mark string) (string, int, error) {
	logMu.Lock()
	defer logMu.Unlock()
	data, err := os.ReadFile(log)
	if err != nil {
		return "", 0, err
	}
	from, _ := strconv.Atoi(strings.TrimSpace(readString(mark)))
	if from < 0 || from > len(data) {
		from = 0
	}
	if err := os.WriteFile(mark, []byte(strconv.Itoa(len(data))), 0o600); err != nil {
		return "", 0, err
	}
	return string(data), from, nil
}

// Cap cuts home/logs/launchd.log down to its newest limit/2 bytes once it passes limit. launchd and the processes
// pocketd starts hold it open for append, so it's cut in place: a renamed file would keep taking their writes. The
// version and consent lines in force at the cut go back on top, so a kept crash parses as it did, and the replay mark
// moves with the text, so each crash is still sent once.
func Cap(home string, limit int64) error {
	logMu.Lock()
	defer logMu.Unlock()
	log := filepath.Join(home, "logs", "launchd.log")
	data, err := os.ReadFile(log)
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil || int64(len(data)) <= limit {
		return err
	}
	cut := len(data) - int(limit/2)
	cut += bytes.IndexByte(data[cut:], '\n') + 1
	_, version, consented := parse(string(data[:cut]))
	var head string
	if version != "" {
		head = "pocketd " + version + "\n"
	}
	if consented {
		head += consentMark + "true\n"
	}
	// By path, as Windows can't truncate through a handle opened for append.
	if err := os.Truncate(log, 0); err != nil {
		return err
	}
	f, err := os.OpenFile(log, os.O_WRONLY|os.O_APPEND, 0o600)
	if err != nil {
		return err
	}
	_, err = f.WriteString(head + string(data[cut:]))
	f.Close()
	if err != nil {
		return err
	}
	mark := log + ".reported"
	if from, err := strconv.Atoi(strings.TrimSpace(readString(mark))); err == nil {
		kept := 0
		if from > cut {
			kept = from - cut + len(head)
		}
		return os.WriteFile(mark, []byte(strconv.Itoa(kept)), 0o600)
	}
	return nil
}

func readString(path string) string {
	b, _ := os.ReadFile(path)
	return string(b)
}

var (
	argsRE  = regexp.MustCompile(`\([^()]*\)$`)
	inGorRE = regexp.MustCompile(` in goroutine \d+$`)
	fileRE  = regexp.MustCompile(`^\s+(.+):(\d+)(?: \+0x[0-9a-f]+)?$`)
	headRE  = regexp.MustCompile(`^goroutine \d+ \[.*\]:$`)
	// What a frame and a runtime fatal error may say; anything else is dropped as possible message text.
	funcRE  = regexp.MustCompile(`^[A-Za-z0-9_./*()\[\]{},-]+$`)
	nameRE  = regexp.MustCompile(`^[A-Za-z0-9_.-]+$`)
	fatalRE = regexp.MustCompile(`^[a-z0-9 :;,'!_./()-]{1,120}$`)
)

func Parse(text string) []Crash {
	out, _, _ := parse(text)
	return out
}

// parse also gives the version and consent that the text ends under, which apply to whatever is written after it.
func parse(text string) ([]Crash, string, bool) {
	var out []Crash
	var cur *Crash
	version, consented := "", false
	message, stack, orphan := false, false, false
	at := 0
	for _, line := range strings.SplitAfter(text, "\n") {
		start := at
		at += len(line)
		line = strings.TrimSuffix(line, "\n")
		switch {
		case message:
			// A panic's message can run over lines and say anything, up to the first goroutine's header.
			if headRE.MatchString(line) {
				message, stack = false, true
			}
		case stack:
			switch {
			case strings.TrimSpace(line) == "" || headRE.MatchString(line):
				cur, stack = nil, false
			case fileRE.MatchString(line):
				m := fileRE.FindStringSubmatch(line)
				if n := len(cur.Frames); !orphan && n > 0 && cur.Frames[n-1].File == "" && nameRE.MatchString(filepath.Base(m[1])) {
					cur.Frames[n-1].File = filepath.Base(m[1])
					cur.Frames[n-1].Line, _ = strconv.Atoi(m[2])
				}
				orphan = false
			default:
				fn := strings.TrimPrefix(line, "created by ")
				fn = inGorRE.ReplaceAllString(argsRE.ReplaceAllString(fn, ""), "")
				orphan = !funcRE.MatchString(fn) || len(cur.Frames) >= maxFrames
				if !orphan {
					cur.Frames = append(cur.Frames, Frame{Function: fn})
				}
			}
		case strings.HasPrefix(line, consentMark):
			consented = strings.TrimPrefix(line, consentMark) == "true"
		case strings.HasPrefix(line, "pocketd "):
			version, consented = strings.TrimPrefix(line, "pocketd "), false
		case strings.HasPrefix(line, "panic: "), strings.HasPrefix(line, "fatal error: "):
			c := Crash{Version: version, Kind: "panic", consented: consented, at: start}
			if fatal, ok := strings.CutPrefix(line, "fatal error: "); ok {
				c.Kind = "fatal error"
				if fatalRE.MatchString(fatal) {
					c.Where = fatal
				}
			}
			out = append(out, c)
			cur, message = &out[len(out)-1], true
		}
	}
	for i := range out {
		if out[i].Where == "" {
			out[i].Where = firstOwnFrame(out[i].Frames)
		}
	}
	return out, version, consented
}

func firstOwnFrame(frames []Frame) string {
	for _, f := range frames {
		if f.File != "" && !strings.HasPrefix(f.Function, "runtime.") && f.Function != "panic" {
			return fmt.Sprintf("%s:%d", f.File, f.Line)
		}
	}
	return ""
}

// Payload has the same shape the desktop sends.
func (c Crash) Payload(os string) map[string]any {
	frames := c.Frames
	if frames == nil {
		frames = []Frame{}
	}
	return map[string]any{"kind": c.Kind, "where": c.Where, "frames": frames, "app": c.Version, "os": os, "from": "pocketd"}
}

func osVersion() string {
	if runtime.GOOS == "darwin" {
		if out, err := exec.Command("sw_vers", "-productVersion").Output(); err == nil && len(bytes.TrimSpace(out)) > 0 {
			return "macOS " + string(bytes.TrimSpace(out))
		}
	}
	return runtime.GOOS
}

func send(dsn string, payload map[string]any) string {
	u, err := url.Parse(strings.TrimSpace(dsn))
	if dsn == "" || err != nil || u.User == nil || u.User.Username() == "" {
		return "no_key"
	}
	base, project := filepath.Split(strings.TrimSuffix(u.Path, "/"))
	if project == "" {
		return "no_key"
	}
	endpoint := fmt.Sprintf("%s://%s%sapi/%s/envelope/?sentry_key=%s&sentry_version=7&sentry_client=pocketd/%s",
		u.Scheme, u.Host, base, project, url.QueryEscape(u.User.Username()), url.QueryEscape(fmt.Sprint(payload["app"])))
	body, err := envelope(payload)
	if err != nil {
		return "failed"
	}
	resp, err := (&http.Client{Timeout: 10 * time.Second}).Post(endpoint, "application/json", bytes.NewReader(body))
	if err != nil {
		return "failed"
	}
	resp.Body.Close()
	if resp.StatusCode/100 != 2 {
		return "failed"
	}
	return "sent"
}

// Sentry lists frames oldest first.
func envelope(payload map[string]any) ([]byte, error) {
	frames := payload["frames"].([]Frame)
	sentry := make([]map[string]any, 0, len(frames))
	for i := len(frames) - 1; i >= 0; i-- {
		f := frames[i]
		sentry = append(sentry, map[string]any{"function": f.Function, "filename": f.File, "lineno": f.Line, "in_app": true})
	}
	osName, osVer, _ := strings.Cut(fmt.Sprint(payload["os"]), " ")
	id := make([]byte, 16)
	rand.Read(id)
	event := map[string]any{
		"event_id":  hex.EncodeToString(id),
		"timestamp": time.Now().Unix(),
		"platform":  "go",
		"level":     "fatal",
		"release":   fmt.Sprintf("zoes@%s", payload["app"]),
		"tags":      map[string]any{"from": "pocketd"},
		"contexts":  map[string]any{"os": map[string]any{"name": osName, "version": osVer}},
		"exception": map[string]any{"values": []any{map[string]any{"type": payload["kind"], "value": payload["where"], "stacktrace": map[string]any{"frames": sentry}}}},
	}
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	for _, v := range []any{map[string]any{"event_id": event["event_id"]}, map[string]any{"type": "event"}, event} {
		if err := enc.Encode(v); err != nil {
			return nil, err
		}
	}
	return buf.Bytes(), nil
}

// appendRecord matches telemetry::log::Record, since the desktop reads this file.
func appendRecord(path, outcome string, payload map[string]any) {
	line, err := json.Marshal(map[string]any{"at": time.Now().Unix(), "kind": "crash", "from": "pocketd", "outcome": outcome, "payload": payload})
	if err == nil {
		appendLine(path, string(line))
	}
}

func appendLine(path, line string) {
	f, err := os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return
	}
	defer f.Close()
	f.WriteString(line + "\n")
}
