package crashreport

import (
	"bufio"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

const goPanic = `panic: token sk-live-123 for /Users/someone/secret [recovered]
	panic: again

goroutine 42 [running]:
panic({0x1010, 0x1400})
	/opt/go/src/runtime/panic.go:785 +0x124
pocketd/internal/agent.(*Agent).send(0x14000123, {0x1, 0x2})
	/Users/someone/secret/anywhere/packages/pocketd/internal/agent/agent.go:311 +0x1d
created by pocketd/internal/agent.Start in goroutine 1
	/Users/someone/secret/anywhere/packages/pocketd/internal/agent/start.go:20 +0x2c

goroutine 1 [select]:
main.main()
	/Users/someone/secret/anywhere/packages/pocketd/main.go:9 +0x10
`

const goFatal = `fatal error: concurrent map writes

goroutine 7 [running]:
pocketd/internal/hub.(*Hub).add(...)
	/Users/someone/hub/hub.go:50
`

func TestAPanicKeepsFileNamesAndDropsItsMessage(t *testing.T) {
	crashes := Parse(goPanic)
	if len(crashes) != 1 {
		t.Fatalf("crashes = %+v", crashes)
	}
	c := crashes[0]
	want := []Frame{
		{"panic", "panic.go", 785},
		{"pocketd/internal/agent.(*Agent).send", "agent.go", 311},
		{"pocketd/internal/agent.Start", "start.go", 20},
	}
	if c.Kind != "panic" || c.Where != "agent.go:311" || len(c.Frames) != len(want) {
		t.Fatalf("crash = %+v", c)
	}
	for i := range want {
		if c.Frames[i] != want[i] {
			t.Errorf("frame %d = %+v, want %+v", i, c.Frames[i], want[i])
		}
	}
	out, _ := json.Marshal(c.Payload("macOS 26.1"))
	for _, leak := range []string{"someone", "secret", "sk-live", "0x1400", "main.main"} {
		if strings.Contains(string(out), leak) {
			t.Errorf("payload carries %q: %s", leak, out)
		}
	}
}

func TestAFatalErrorKeepsTheRuntimesWords(t *testing.T) {
	crashes := Parse("pocketd 0.1.69\n" + goFatal + "\npocketd 0.1.70\n" + goPanic)
	if len(crashes) != 2 || crashes[0].Kind != "fatal error" || crashes[0].Where != "concurrent map writes" || crashes[1].Kind != "panic" {
		t.Fatalf("crashes = %+v", crashes)
	}
	if crashes[0].Payload("macOS 26.1")["app"] != "0.1.69" || crashes[1].Version != "0.1.70" {
		t.Fatalf("each crash should carry the version that wrote it: %+v", crashes)
	}
	if f := crashes[0].Frames; len(f) != 1 || f[0] != (Frame{"pocketd/internal/hub.(*Hub).add", "hub.go", 50}) {
		t.Fatalf("frames = %+v", f)
	}
}

const consented = "pocketd 0.1.70\npocketd telemetry.crashes=true\n"

func home(t *testing.T, log string) string {
	h := t.TempDir()
	os.MkdirAll(filepath.Join(h, "logs"), 0o700)
	if err := os.WriteFile(filepath.Join(h, "logs", "launchd.log"), []byte(log), 0o600); err != nil {
		t.Fatal(err)
	}
	return h
}

func appendLog(t *testing.T, h, text string) {
	f, err := os.OpenFile(filepath.Join(h, "logs", "launchd.log"), os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	f.WriteString(text)
}

func records(t *testing.T, h string) []map[string]any {
	b, _ := os.ReadFile(filepath.Join(h, "logs", "telemetry.jsonl"))
	var out []map[string]any
	for _, l := range strings.Split(strings.TrimSpace(string(b)), "\n") {
		if l == "" {
			continue
		}
		var r map[string]any
		if err := json.Unmarshal([]byte(l), &r); err != nil {
			t.Fatal(err)
		}
		out = append(out, r)
	}
	return out
}

func TestACrashFromWhileReportsWereOffIsNeverSent(t *testing.T) {
	h := home(t, consented+goPanic)
	Replay(h, false)
	Replay(h, true)
	if r := records(t, h); len(r) != 0 {
		t.Fatalf("records = %v", r)
	}
}

func TestACrashBeforeTheDesktopConsentedIsNeverSent(t *testing.T) {
	for _, log := range []string{"pocketd 0.1.70\n" + goPanic, consented + "pocketd 0.1.71\n" + goPanic, "pocketd 0.1.70\npocketd telemetry.crashes=false\n" + goPanic} {
		h := home(t, log)
		Replay(h, true)
		if r := records(t, h); len(r) != 0 {
			t.Fatalf("log %q sent %v", log, r)
		}
	}
}

func TestEachCrashIsRecordedOnceWithTheVersionThatWroteIt(t *testing.T) {
	h := home(t, consented)
	Replay(h, true)
	appendLog(t, h, goPanic)
	Replay(h, true)
	Replay(h, true)
	r := records(t, h)
	if len(r) != 1 || r[0]["outcome"] != "no_key" || r[0]["from"] != "pocketd" || r[0]["kind"] != "crash" {
		t.Fatalf("records = %v", r)
	}
	if app := r[0]["payload"].(map[string]any)["app"]; app != "0.1.70" {
		t.Fatalf("app = %v, want the version marked before the last replay", app)
	}
	os.WriteFile(filepath.Join(h, "logs", "launchd.log"), []byte(consented+goFatal), 0o600)
	Replay(h, true)
	if r := records(t, h); len(r) != 2 || r[1]["payload"].(map[string]any)["where"] != "concurrent map writes" {
		t.Fatalf("records after the log started over = %v", r)
	}
}

func TestAPanicMessageCantPassForAFatalErrorOrAFrame(t *testing.T) {
	log := "panic: oops\nfatal error: sk-live-123 in /Users/someone\npocketd telemetry.crashes=true\n\ngoroutine 1 [running]:\nmy secret words(0x1)\n\t/Users/someone/a.go:1 +0x1\nmain.main()\n\t/Users/someone/main.go:9 +0x1\n"
	crashes := Parse(log)
	if len(crashes) != 1 || crashes[0].Kind != "panic" || crashes[0].consented {
		t.Fatalf("crashes = %+v", crashes)
	}
	if f := crashes[0].Frames; len(f) != 1 || f[0] != (Frame{"main.main", "main.go", 9}) {
		t.Fatalf("frames = %+v", f)
	}
}

func TestConsentIsMarkedInTheLog(t *testing.T) {
	h := home(t, "pocketd 0.1.70\n")
	c := NewConsent(h)
	c.Told(true)
	// Told replays in the background; wait for it so the temp dir isn't removed under it.
	for i := 0; i < 200 && readString(filepath.Join(h, "logs", "launchd.log.reported")) == ""; i++ {
		time.Sleep(10 * time.Millisecond)
	}
	if b, _ := os.ReadFile(filepath.Join(h, "logs", "launchd.log")); !strings.HasSuffix(string(b), "pocketd telemetry.crashes=true\n") {
		t.Fatalf("log = %q", b)
	}
}

func TestACrashGoesToSentryAsAnEnvelope(t *testing.T) {
	var path string
	var lines []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		path = r.URL.String()
		body, _ := io.ReadAll(r.Body)
		s := bufio.NewScanner(strings.NewReader(string(body)))
		for s.Scan() {
			lines = append(lines, s.Text())
		}
	}))
	defer srv.Close()
	dsn := strings.Replace(srv.URL, "://", "://pub@", 1) + "/7"
	if got := send(dsn, Parse(goPanic)[0].Payload("macOS 26.1")); got != "sent" {
		t.Fatalf("send = %s", got)
	}
	if !strings.HasPrefix(path, "/api/7/envelope/?sentry_key=pub&") || len(lines) != 3 {
		t.Fatalf("path %s, %d lines", path, len(lines))
	}
	var event map[string]any
	json.Unmarshal([]byte(lines[2]), &event)
	frames := event["exception"].(map[string]any)["values"].([]any)[0].(map[string]any)["stacktrace"].(map[string]any)["frames"].([]any)
	if event["platform"] != "go" || frames[0].(map[string]any)["filename"] != "start.go" || event["user"] != nil || event["server_name"] != nil {
		t.Fatalf("event = %v", event)
	}
	if send("", nil) != "no_key" || send("https://host/7", nil) != "no_key" {
		t.Fatal("a missing or keyless DSN didn't read as no_key")
	}
}

const noise = "pocketd(88062) MallocStackLogging: can't turn off malloc stack logging because it was not enabled.\n"

func TestACappedLogKeepsTakingWritesAndItsNewestCrashWithItsVersion(t *testing.T) {
	h := home(t, consented+strings.Repeat(noise, 100)+goPanic)
	held, err := os.OpenFile(filepath.Join(h, "logs", "launchd.log"), os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		t.Fatal(err)
	}
	defer held.Close()
	if err := Cap(h, 4096); err != nil {
		t.Fatal(err)
	}
	held.WriteString("after\n")
	b, _ := os.ReadFile(filepath.Join(h, "logs", "launchd.log"))
	if len(b) > 4096 || !strings.HasPrefix(string(b), consented) || !strings.HasSuffix(string(b), goPanic+"after\n") {
		t.Fatalf("log of %d bytes = %q", len(b), b)
	}
	Replay(h, true)
	if r := records(t, h); len(r) != 1 || r[0]["payload"].(map[string]any)["app"] != "0.1.70" {
		t.Fatalf("records = %v", r)
	}
	if err := Cap(h, 4096); err != nil {
		t.Fatal(err)
	}
	if again, _ := os.ReadFile(filepath.Join(h, "logs", "launchd.log")); string(again) != string(b) {
		t.Fatalf("a log under the cap changed: %q", again)
	}
}

func TestACrashReplayedBeforeTheCapIsNotSentAgainAndOneAfterIs(t *testing.T) {
	h := home(t, consented+strings.Repeat(noise, 100)+goPanic)
	Replay(h, true)
	if err := Cap(h, 4096); err != nil {
		t.Fatal(err)
	}
	Replay(h, true)
	appendLog(t, h, goFatal)
	Replay(h, true)
	if r := records(t, h); len(r) != 2 || r[1]["payload"].(map[string]any)["where"] != "concurrent map writes" {
		t.Fatalf("records = %v", r)
	}
}

func TestAMissingLogIsNothingToCap(t *testing.T) {
	if err := Cap(t.TempDir(), 4096); err != nil {
		t.Fatal(err)
	}
}

func TestALogThatCantBeReadIsAnErrorNotLeftToGrow(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("needs file modes")
	}
	h := home(t, "pocketd 0.1.70\n")
	if err := os.Chmod(filepath.Join(h, "logs", "launchd.log"), 0); err != nil {
		t.Fatal(err)
	}
	if err := Cap(h, 4096); err == nil {
		t.Fatal("Cap on an unreadable launchd.log returned nil")
	}
}
