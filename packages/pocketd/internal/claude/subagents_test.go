package claude

import (
	"context"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"sync"
	"testing"

	"pocketd/internal/proto"
	"pocketd/internal/timeline"
)

func write(t *testing.T, path string, lines ...string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(strings.Join(lines, "\n")+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestSidechainLinesCarryTheirTaskToolUseID(t *testing.T) {
	dir := t.TempDir()
	subs := filepath.Join(dir, "s1", "subagents")
	write(t, filepath.Join(subs, "agent-a1.meta.json"), `{"agentType":"Explore","description":"Find it","toolUseId":"toolu_spawn"}`)
	write(t, filepath.Join(subs, "agent-a1.jsonl"),
		`{"type":"user","isSidechain":true,"agentId":"a1","message":{"role":"user","content":"Find the parser"}}`,
		`{"type":"assistant","isSidechain":true,"agentId":"a1","message":{"content":[{"type":"tool_use","id":"toolu_grep","name":"Grep","input":{"pattern":"parse"}}]}}`,
		`{"type":"user","isSidechain":true,"agentId":"a1","message":{"content":[{"type":"tool_result","tool_use_id":"toolu_grep","content":"parser.go"}]}}`,
		`{"type":"user","isSidechain":true,"isMeta":true,"agentId":"a1","message":{"content":"x"}}`,
		`{"type":"assistant","isSidechain":true,"agentId":"a1","message":{"content":[{"type":"text","text":"It is in parser.go"}]}}`)
	write(t, filepath.Join(subs, "agent-fork.meta.json"), `{"agentType":"fork","isFork":true}`)
	write(t, filepath.Join(subs, "agent-fork.jsonl"), `{"type":"user","isSidechain":true,"message":{"content":"forked"}}`)
	write(t, filepath.Join(subs, "agent-other.meta.json"), `{"toolUseId":"toolu_unseen"}`)
	write(t, filepath.Join(subs, "agent-other.jsonl"), `{"type":"user","isSidechain":true,"message":{"content":"elsewhere"}}`)

	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	var mu sync.Mutex
	var got []timeline.Event
	collect := func(events []timeline.Event) {
		mu.Lock()
		got = append(got, events...)
		mu.Unlock()
	}
	agents := NewSubagents(filepath.Join(dir, "s1.jsonl"))
	agents.Spawned("toolu_spawn", collect)
	agents.Tail(ctx, nil, collect)

	if want := []string{"user", "tool_start", "tool_end", "assistant_text"}; !reflect.DeepEqual(kinds(got), want) {
		t.Fatalf("got %v want %v", kinds(got), want)
	}
	for _, e := range got {
		if e.ParentToolUseID != "toolu_spawn" {
			t.Errorf("%s has parent %q", e.Kind, e.ParentToolUseID)
		}
	}
	if got[0].Text != "Find the parser" || got[1].ToolUseID != "toolu_grep" || got[3].Text != "It is in parser.go" {
		t.Errorf("%+v", got)
	}
}

func TestTheMainTranscriptStillDropsSidechainLines(t *testing.T) {
	line := []byte(`{"type":"assistant","isSidechain":true,"message":{"content":[{"type":"text","text":"x"}]}}`)
	if got := Map(line); got != nil {
		t.Fatalf("%+v", got)
	}
	if got := MapSubagent(line, "toolu_spawn"); len(got) != 1 || got[0].ParentToolUseID != "toolu_spawn" {
		t.Fatalf("%+v", got)
	}
}

func TestASubagentsAnswerNamesItsModelOnTheParentsCall(t *testing.T) {
	line := []byte(`{"type":"assistant","isSidechain":true,"message":{"model":"claude-haiku-4-5","content":[{"type":"text","text":"x"}]}}`)
	got := MapSubagent(line, "toolu_spawn")
	if len(got) != 2 || !reflect.DeepEqual(got[0], timeline.Event{Kind: "tool_model", ToolUseID: "toolu_spawn", Name: "claude-haiku-4-5"}) || got[1].ParentToolUseID != "toolu_spawn" {
		t.Fatalf("%+v", got)
	}
	synthetic := []byte(`{"type":"assistant","isSidechain":true,"isApiErrorMessage":true,"message":{"model":"<synthetic>","content":[{"type":"text","text":"Prompt is too long"}]}}`)
	if got := MapSubagent(synthetic, "toolu_spawn"); len(got) != 1 {
		t.Fatalf("%+v", got)
	}
}

func TestASubagentsAnswerCountsTheContextItWasGiven(t *testing.T) {
	line := []byte(`{"type":"assistant","isSidechain":true,"message":{"model":"claude-haiku-4-5","usage":{"input_tokens":3,"cache_creation_input_tokens":900,"cache_read_input_tokens":32000},"content":[{"type":"text","text":"x"}]}}`)
	got := MapSubagent(line, "toolu_spawn")
	if len(got) != 3 || !reflect.DeepEqual(got[1], timeline.Event{Kind: "tool_tokens", ToolUseID: "toolu_spawn", Tokens: 32903}) {
		t.Fatalf("%+v", got)
	}
}

func TestAForkThatReplaysTheCallThatSpawnedItStillEndsThatCall(t *testing.T) {
	tl := timeline.New()
	apply := func(events []timeline.Event) {
		for _, e := range events {
			tl.Apply(e, 1)
		}
	}
	apply([]timeline.Event{{Kind: "tool_start", ToolUseID: "toolu_spawn", Name: "Agent"}})
	apply(MapSubagent([]byte(`{"type":"assistant","isSidechain":true,"message":{"content":[{"type":"tool_use","id":"toolu_spawn","name":"Agent","input":{"subagent_type":"fork"}}]}}`), "toolu_spawn"))
	apply(MapSubagent([]byte(`{"type":"user","isSidechain":true,"message":{"content":[{"type":"tool_result","tool_use_id":"toolu_spawn","content":"Fork started — that fork is you."},{"type":"text","text":"Handle PR 4"}]}}`), "toolu_spawn"))
	apply([]timeline.Event{{Kind: "tool_background", ToolUseID: "toolu_spawn", TaskID: "a1"}})
	apply([]timeline.Event{{Kind: "tool_end", TaskID: "a1", OK: true}})

	items, _ := tl.PageWithSubagents(0, 100)
	var calls []string
	for _, it := range items {
		if it.Call != nil {
			calls = append(calls, it.Call.Status)
		}
	}
	if !reflect.DeepEqual(calls, []string{"ok"}) {
		t.Fatalf("calls %v", calls)
	}
}

func TestTailGoesOnFromTheWholeLinesSpawnedReadWithNoneTwice(t *testing.T) {
	dir := t.TempDir()
	subs := filepath.Join(dir, "s1", "subagents")
	write(t, filepath.Join(subs, "agent-a1.meta.json"), `{"toolUseId":"toolu_spawn"}`)
	line := func(text string) string {
		return `{"type":"user","isSidechain":true,"message":{"role":"user","content":"` + text + `"}}`
	}
	half := len(line("two")) / 2
	os.WriteFile(filepath.Join(subs, "agent-a1.jsonl"), []byte(line("one")+"\n"+line("two")[:half]), 0o644)

	var mu sync.Mutex
	var got []string
	collect := func(events []timeline.Event) {
		mu.Lock()
		defer mu.Unlock()
		for _, e := range events {
			got = append(got, e.Text)
		}
	}
	agents := NewSubagents(filepath.Join(dir, "s1.jsonl"))
	agents.Spawned("toolu_spawn", collect)
	agents.Spawned("toolu_spawn", collect)
	f, _ := os.OpenFile(filepath.Join(subs, "agent-a1.jsonl"), os.O_APPEND|os.O_WRONLY, 0)
	f.WriteString(line("two")[half:] + "\n" + line("three") + "\n")
	f.Close()
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	agents.Tail(ctx, nil, collect)

	if want := []string{"one", "two", "three"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("got %q want %q", got, want)
	}
}

func TestASubagentsNarrationShowsAsText(t *testing.T) {
	line := []byte(`{"type":"assistant","isSidechain":true,"thinkingDisplay":"updates","message":{"content":[{"type":"thinking","thinking":"Reading the parser."}]}}`)
	got := MapSubagent(line, "toolu_spawn")
	if len(got) != 1 || got[0].Kind != "assistant_text" || got[0].Text != "Reading the parser." {
		t.Fatalf("%+v", got)
	}
}

// writeWorkflow lays out a session whose Workflow call toolu_wf launched run wf_1: probe-1 finished, probe-2 still runs.
func writeWorkflow(t *testing.T, dir string) (transcript string) {
	transcript = filepath.Join(dir, "s1.jsonl")
	write(t, transcript,
		`{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_wf","name":"Workflow","input":{"script":"export const meta = {}"}}]}}`,
		`{"type":"user","toolUseResult":{"status":"async_launched","taskId":"w1","taskType":"local_workflow","runId":"wf_1"},"message":{"content":[{"type":"tool_result","tool_use_id":"toolu_wf","content":"Workflow launched in background."}]}}`)
	run := filepath.Join(dir, "s1", "subagents", "workflows", "wf_1")
	write(t, filepath.Join(run, "journal.jsonl"),
		`{"type":"launched"}`,
		`{"type":"started","agentId":"a1","label":"probe-1","phase":"Probe"}`,
		`{"type":"started","agentId":"a2","label":"probe-2","phase":"Probe"}`,
		`{"type":"result","agentId":"a1","result":"ok"}`)
	write(t, filepath.Join(run, "agent-a1.meta.json"), `{"agentType":"workflow-subagent","description":"probe-1","workflowPhase":"Probe"}`)
	write(t, filepath.Join(run, "agent-a1.jsonl"),
		`{"type":"user","isSidechain":true,"agentId":"a1","message":{"role":"user","content":"Run sleep"}}`,
		`{"type":"assistant","isSidechain":true,"agentId":"a1","message":{"content":[{"type":"text","text":"ok"}]}}`)
	write(t, filepath.Join(run, "agent-a2.meta.json"), `{"agentType":"workflow-subagent","description":"probe-2","workflowPhase":"Probe"}`)
	write(t, filepath.Join(run, "agent-a2.jsonl"), `{"type":"user","isSidechain":true,"agentId":"a2","message":{"role":"user","content":"Run echo"}}`)
	return transcript
}

// follow plays the daemon's part: a call's sub-agents are read once it is in, and a workflow's launch names its run.
func follow(subs *Subagents, got *[]timeline.Event, mu *sync.Mutex) func([]timeline.Event) {
	var record func([]timeline.Event)
	record = func(events []timeline.Event) {
		for _, e := range events {
			mu.Lock()
			*got = append(*got, e)
			mu.Unlock()
			if e.Kind == "tool_start" {
				subs.Spawned(e.ToolUseID, record)
			}
			if e.Kind == "tool_background" && e.Run != "" {
				subs.Workflow(e.ToolUseID, e.Run)
			}
		}
	}
	return record
}

func TestAWorkflowsAgentsRunAsSubAgentsUnderItsCall(t *testing.T) {
	transcript := writeWorkflow(t, t.TempDir())
	subs := NewSubagents(transcript)
	var mu sync.Mutex
	var got []timeline.Event
	record := follow(subs, &got, &mu)
	record([]timeline.Event{{Kind: "tool_background", ToolUseID: "toolu_wf", TaskID: "w1", Run: "wf_1"}})
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	subs.Tail(ctx, nil, record)

	type row struct{ Kind, ToolUseID, Parent, Text string }
	var rows []row
	for _, e := range got[1:] {
		r := row{e.Kind, e.ToolUseID, e.ParentToolUseID, e.Text}
		if e.Detail != nil {
			r.Text = e.Detail.Description + "/" + e.Detail.Phase
		}
		if e.Output != nil {
			r.Text = *e.Output
		}
		rows = append(rows, r)
	}
	want := []row{
		{"tool_start", "a1", "toolu_wf", "probe-1/Probe"},
		{"user", "", "a1", "Run sleep"},
		{"assistant_text", "", "a1", "ok"},
		{"tool_start", "a2", "toolu_wf", "probe-2/Probe"},
		{"user", "", "a2", "Run echo"},
		{"tool_end", "a1", "toolu_wf", "ok"},
	}
	if !reflect.DeepEqual(rows, want) {
		t.Fatalf("got  %+v\nwant %+v", rows, want)
	}
}

func TestARestoredWorkflowAddsOnlyTheAgentsItsTimelineDoesNotShow(t *testing.T) {
	transcript := writeWorkflow(t, t.TempDir())
	tl := timeline.New()
	apply := func(events []timeline.Event) {
		for _, e := range events {
			tl.Apply(e, 1)
		}
	}
	// What a timeline showed when pocketd stopped: the run's first agent, started and finished.
	apply([]timeline.Event{
		{Kind: "tool_start", ToolUseID: "toolu_wf", Name: "Workflow"},
		{Kind: "tool_background", ToolUseID: "toolu_wf", TaskID: "w1"},
		{Kind: "tool_start", ToolUseID: "a1", Name: "Agent", Detail: &proto.ToolDetail{Kind: "task", Description: "probe-1", Phase: "Probe"}, ParentToolUseID: "toolu_wf"},
		{Kind: "user", Text: "Run sleep", ParentToolUseID: "a1"},
		{Kind: "assistant_text", Text: "ok", ParentToolUseID: "a1"},
		{Kind: "tool_end", ToolUseID: "a1", OK: true, Output: new("ok")},
	})
	shown, _ := tl.PageWithSubagents(0, 100)

	subs := NewSubagents(transcript)
	var mu sync.Mutex
	var got []timeline.Event
	record := follow(subs, &got, &mu)
	subs.Restored(shown, record)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	subs.Tail(ctx, nil, record)

	var added []string
	for _, e := range got {
		added = append(added, e.Kind+" "+e.ToolUseID+e.ParentToolUseID)
	}
	if want := []string{"tool_start a2toolu_wf", "user a2"}; !reflect.DeepEqual(added, want) {
		t.Fatalf("got %q want %q", added, want)
	}
}

func TestARestoredAgentStoppedWithItsWorkflowTakesItsResultFromTheJournal(t *testing.T) {
	transcript := writeWorkflow(t, t.TempDir())
	tl := timeline.New()
	for _, e := range []timeline.Event{
		{Kind: "tool_start", ToolUseID: "toolu_wf", Name: "Workflow"},
		{Kind: "tool_start", ToolUseID: "a1", Name: "Agent", Detail: &proto.ToolDetail{Kind: "task"}, ParentToolUseID: "toolu_wf"},
		{Kind: "tool_end", ToolUseID: "a1", OK: true, Output: new(timeline.WorkflowStopped)},
		{Kind: "tool_start", ToolUseID: "a2", Name: "Agent", Detail: &proto.ToolDetail{Kind: "task"}, ParentToolUseID: "toolu_wf"},
	} {
		tl.Apply(e, 1)
	}
	shown, _ := tl.PageWithSubagents(0, 100)
	subs := NewSubagents(transcript)
	var mu sync.Mutex
	var got []timeline.Event
	record := follow(subs, &got, &mu)
	subs.Restored(shown, record)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	subs.Tail(ctx, nil, record)
	var ends []string
	for _, e := range got {
		if e.Kind == "tool_end" {
			ends = append(ends, e.ToolUseID+" "+*e.Output)
		}
	}
	if want := []string{"a1 ok"}; !reflect.DeepEqual(ends, want) {
		t.Fatalf("got %q want %q", ends, want)
	}
}

// writeResumed lays out a run that Workflow call toolu_wf launched and toolu_wf2 resumed under the same run id, as
// Claude does: the journal goes on. a1 was served from cache, a2 stopped mid-run and a3 ran its call again.
func writeResumed(t *testing.T, dir string) (transcript string) {
	transcript = filepath.Join(dir, "s1.jsonl")
	launched := func(call, task string) []string {
		return []string{
			`{"type":"assistant","message":{"content":[{"type":"tool_use","id":"` + call + `","name":"Workflow","input":{"script":"export const meta = {}"}}]}}`,
			`{"type":"user","toolUseResult":{"status":"async_launched","taskId":"` + task + `","taskType":"local_workflow","runId":"wf_1"},"message":{"content":[{"type":"tool_result","tool_use_id":"` + call + `","content":"Workflow launched in background."}]}}`,
		}
	}
	write(t, transcript, append(launched("toolu_wf", "w1"), launched("toolu_wf2", "w2")...)...)
	write(t, filepath.Join(dir, "s1", "subagents", "workflows", "wf_1", "journal.jsonl"),
		`{"type":"launched"}`,
		`{"type":"started","key":"k1","agentId":"a1","label":"probe-1","phase":"A"}`,
		`{"type":"result","key":"k1","agentId":"a1","result":"ok"}`,
		`{"type":"started","key":"k2","agentId":"a2","label":"probe-2","phase":"B"}`,
		`{"type":"started","key":"k2","agentId":"a3","label":"probe-2","phase":"B"}`,
		`{"type":"result","key":"k2","agentId":"a3","result":"done"}`)
	return transcript
}

func journaledRows(events []timeline.Event) []string {
	var rows []string
	for _, e := range events {
		if e.ParentToolUseID == "toolu_wf" || e.ParentToolUseID == "toolu_wf2" {
			row := e.ParentToolUseID + " " + e.Kind + " " + e.ToolUseID
			if e.Output != nil {
				row += " " + *e.Output
			}
			rows = append(rows, row)
		}
	}
	return rows
}

func TestAResumedWorkflowShowsTheAgentsItsRunHeldAndTheOneItReran(t *testing.T) {
	transcript := writeResumed(t, t.TempDir())
	subs := NewSubagents(transcript)
	var mu sync.Mutex
	var got []timeline.Event
	record := follow(subs, &got, &mu)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	record([]timeline.Event{{Kind: "tool_background", ToolUseID: "toolu_wf", TaskID: "w1", Run: "wf_1"}})
	subs.Tail(ctx, nil, record)
	got = nil
	record([]timeline.Event{{Kind: "tool_background", ToolUseID: "toolu_wf2", TaskID: "w2", Run: "wf_1"}})
	subs.Tail(ctx, nil, record)

	// The first call showed every agent, so they show under the resume by ids of their own.
	want := []string{
		"toolu_wf2 tool_start a1@toolu_wf2",
		"toolu_wf2 tool_end a1@toolu_wf2 ok",
		"toolu_wf2 tool_start a2@toolu_wf2",
		"toolu_wf2 tool_end a2@toolu_wf2 " + timeline.WorkflowStopped,
		"toolu_wf2 tool_start a3@toolu_wf2",
		"toolu_wf2 tool_end a3@toolu_wf2 done",
	}
	if rows := journaledRows(got); !reflect.DeepEqual(rows, want) {
		t.Fatalf("got  %q\nwant %q", rows, want)
	}
}

func TestAConversationReadFromItsStartShowsAResumedRunsAgentsUnderBothCalls(t *testing.T) {
	transcript := writeResumed(t, t.TempDir())
	subs := NewSubagents(transcript)
	var mu sync.Mutex
	var got []timeline.Event
	record := follow(subs, &got, &mu)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	// Both launches are in before Tail first looks, as when the whole transcript is read at once.
	record([]timeline.Event{{Kind: "tool_background", ToolUseID: "toolu_wf", TaskID: "w1", Run: "wf_1"}})
	record([]timeline.Event{{Kind: "tool_background", ToolUseID: "toolu_wf2", TaskID: "w2", Run: "wf_1"}})
	subs.Tail(ctx, nil, record)

	starts := map[string]int{}
	for _, row := range journaledRows(got) {
		if call, _, ok := strings.Cut(row, " tool_start"); ok {
			starts[call]++
		}
	}
	if starts["toolu_wf"] != 3 || starts["toolu_wf2"] != 3 {
		t.Fatalf("agents started under each call: %v", starts)
	}
}

func TestEachLaunchOfAResumedRunShowsItsAgentsByIdsNoOtherCallUses(t *testing.T) {
	launch := func(call, task string) timeline.Event {
		return timeline.Event{Kind: "tool_background", ToolUseID: call, TaskID: task, Run: "wf_1"}
	}
	for name, scans := range map[string][][]timeline.Event{
		"followed live": {{launch("toolu_wf", "w1")}, {launch("toolu_wf2", "w2")}},
		"read at once":  {{launch("toolu_wf", "w1"), launch("toolu_wf2", "w2")}},
	} {
		transcript := writeResumed(t, t.TempDir())
		subs := NewSubagents(transcript)
		tl := timeline.New()
		var mu sync.Mutex
		var got []timeline.Event
		record := follow(subs, &got, &mu)
		for _, call := range []string{"toolu_wf", "toolu_wf2"} {
			tl.Apply(timeline.Event{Kind: "tool_start", ToolUseID: call, Name: "Workflow"}, 1)
		}
		ctx, cancel := context.WithCancel(context.Background())
		cancel()
		for _, scan := range scans {
			record(scan)
			subs.Tail(ctx, nil, record)
		}
		for _, e := range got {
			tl.Apply(e, 1)
		}
		items, _ := tl.PageWithSubagents(0, 100)
		seen := map[string]string{}
		running := 0
		for _, it := range items {
			if it.Call == nil || it.Call.Name != "Agent" {
				continue
			}
			if parent, twice := seen[it.Call.ToolUseID]; twice {
				t.Fatalf("%s: %s is under both %s and %s", name, it.Call.ToolUseID, parent, it.ParentToolUseID)
			}
			seen[it.Call.ToolUseID] = it.ParentToolUseID
			if it.Call.Status == "running" {
				running++
			}
		}
		if under := len(seen); under != 6 || running != 0 {
			t.Fatalf("%s: %d agents, %d still running: %v", name, under, running, seen)
		}
	}
}

func TestAgentsARunStartsAfterItsResumeShowOnlyUnderTheResumeAndARestartAddsNothing(t *testing.T) {
	for _, tailBetween := range []bool{true, false} {
		agentsAfterAResume(t, tailBetween)
	}
}

// agentsAfterAResume grows the journal after toolu_wf2 resumed the run; tailBetween has Tail follow toolu_wf before.
func agentsAfterAResume(t *testing.T, tailBetween bool) {
	dir := t.TempDir()
	transcript := writeResumed(t, dir)
	run := filepath.Join(dir, "s1", "subagents", "workflows", "wf_1")
	write(t, filepath.Join(run, "journal.jsonl"),
		`{"type":"launched"}`,
		`{"type":"started","key":"k1","agentId":"a1","label":"probe-1","phase":"A"}`,
		`{"type":"result","key":"k1","agentId":"a1","result":"ok"}`,
		`{"type":"started","key":"k2","agentId":"a2","label":"probe-2","phase":"B"}`)
	subs := NewSubagents(transcript)
	var mu sync.Mutex
	var got []timeline.Event
	record := follow(subs, &got, &mu)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	record([]timeline.Event{{Kind: "tool_background", ToolUseID: "toolu_wf", TaskID: "w1", Run: "wf_1"}})
	if tailBetween {
		subs.Tail(ctx, nil, record)
	}
	record([]timeline.Event{{Kind: "tool_background", ToolUseID: "toolu_wf2", TaskID: "w2", Run: "wf_1"}})
	journal, err := os.OpenFile(filepath.Join(run, "journal.jsonl"), os.O_APPEND|os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	_, _ = journal.WriteString(`{"type":"started","key":"k2","agentId":"a3","label":"probe-2","phase":"B"}` + "\n" + `{"type":"result","key":"k2","agentId":"a3","result":"done"}` + "\n")
	_ = journal.Close()
	write(t, filepath.Join(run, "agent-a3.jsonl"), `{"type":"user","isSidechain":true,"agentId":"a3","message":{"role":"user","content":"Run again"}}`)
	subs.Tail(ctx, nil, record)

	tl := timeline.New()
	for _, call := range []string{"toolu_wf", "toolu_wf2"} {
		tl.Apply(timeline.Event{Kind: "tool_start", ToolUseID: call, Name: "Workflow"}, 1)
	}
	var rows []string
	for _, e := range got {
		tl.Apply(e, 1)
		if e.ParentToolUseID != "" && e.Kind != "tool_end" {
			rows = append(rows, e.ParentToolUseID+" "+e.Kind+" "+e.ToolUseID)
		}
	}
	want := []string{
		"toolu_wf tool_start a1",
		"toolu_wf tool_start a2",
		"toolu_wf2 tool_start a1@toolu_wf2",
		"toolu_wf2 tool_start a2@toolu_wf2",
		"toolu_wf2 tool_start a3",
		"a3 user ",
	}
	if !reflect.DeepEqual(rows, want) {
		t.Fatalf("tail between %v: got  %q\nwant %q", tailBetween, rows, want)
	}

	shown, _ := tl.PageWithSubagents(0, 100)
	restored := NewSubagents(transcript)
	var again []timeline.Event
	restored.Restored(shown, follow(restored, &again, &mu))
	restored.Tail(ctx, nil, follow(restored, &again, &mu))
	if len(again) != 0 {
		t.Fatalf("a restart added %+v", again)
	}
}

func TestARestoredResumedWorkflowFillsInTheAgentsItsOwnCallDoesNotShow(t *testing.T) {
	transcript := writeResumed(t, t.TempDir())
	tl := timeline.New()
	// What an older pocketd showed: the first call's agents, and none under the call that resumed its run.
	for _, e := range []timeline.Event{
		{Kind: "tool_start", ToolUseID: "toolu_wf", Name: "Workflow"},
		{Kind: "tool_start", ToolUseID: "a1", Name: "Agent", Detail: &proto.ToolDetail{Kind: "task"}, ParentToolUseID: "toolu_wf"},
		{Kind: "tool_end", ToolUseID: "a1", OK: true, Output: new("ok")},
		{Kind: "tool_end", ToolUseID: "toolu_wf", OK: true},
		{Kind: "tool_start", ToolUseID: "toolu_wf2", Name: "Workflow"},
		{Kind: "tool_end", ToolUseID: "toolu_wf2", OK: true},
	} {
		tl.Apply(e, 1)
	}
	shown, _ := tl.PageWithSubagents(0, 100)
	subs := NewSubagents(transcript)
	var mu sync.Mutex
	var got []timeline.Event
	record := follow(subs, &got, &mu)
	subs.Restored(shown, record)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	subs.Tail(ctx, nil, record)

	rows := journaledRows(got)
	if len(rows) == 0 || rows[0] != "toolu_wf2 tool_start a1@toolu_wf2" || slices.ContainsFunc(rows, func(r string) bool { return strings.HasPrefix(r, "toolu_wf ") }) {
		t.Fatalf("got %q", rows)
	}
}

func TestAnAgentsResultIsItsTextOrTheJSONItAnsweredWith(t *testing.T) {
	subs := NewSubagents(filepath.Join(t.TempDir(), "s.jsonl"))
	for line, want := range map[string]string{
		`{"type":"result","agentId":"a1","result":"found it"}`:         "found it",
		`{"type":"result","agentId":"a1","result":{"files":["a.go"]}}`: "{\n  \"files\": [\n    \"a.go\"\n  ]\n}",
	} {
		got := subs.journaled([]byte(line), "wf", 0)
		if len(got) != 1 || *got[0].Output != want {
			t.Fatalf("%s: got %+v", line, got)
		}
	}
}
