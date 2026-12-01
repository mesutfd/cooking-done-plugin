package main

import (
	"bytes"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestCodexTurnRingsOnce(t *testing.T) {
	dir := t.TempDir()
	start := event{Kind: "UserPromptSubmit", Session: "session", Turn: "turn"}
	check := func(e event, elapsed time.Duration, want bool) {
		t.Helper()
		if got, err := shouldRing(e, dir, time.Now().Add(elapsed), false); err != nil || got != want {
			t.Fatalf("shouldRing(%+v) = %v, %v; want %v", e, got, err, want)
		}
	}
	check(start, 0, false)
	stop := event{Kind: "Stop", Session: start.Session, Turn: start.Turn}
	unrelated := stop
	unrelated.Turn = "different-turn"
	check(unrelated, 31*time.Second, false)
	check(stop, 31*time.Second, true)
	check(stop, 31*time.Second, false)
}

func TestShortTurnConsumesTimer(t *testing.T) {
	dir := t.TempDir()
	start := event{Kind: "UserPromptSubmit", Session: "session", Turn: "turn"}
	if _, err := shouldRing(start, dir, time.Now(), false); err != nil {
		t.Fatal(err)
	}
	start.Kind = "Stop"
	for _, delay := range []time.Duration{0, 31 * time.Second} {
		if ring, err := shouldRing(start, dir, time.Now().Add(delay), false); err != nil || ring {
			t.Fatalf("Stop at %s = %v, %v; want false", delay, ring, err)
		}
	}
}

func TestClaudeNewPromptResetsSessionTimer(t *testing.T) {
	dir := t.TempDir()
	start := event{Kind: "UserPromptSubmit", Session: "session"}
	if _, err := shouldRing(start, dir, time.Now(), true); err != nil {
		t.Fatal(err)
	}
	path := timerPath(start, dir, true)
	past := time.Now().Add(-time.Minute)
	if err := os.Chtimes(path, past, past); err != nil {
		t.Fatal(err)
	}
	if _, err := shouldRing(start, dir, time.Now(), true); err != nil {
		t.Fatal(err)
	}
	start.Kind = "Stop"
	if ring, err := shouldRing(start, dir, time.Now(), true); err != nil || ring {
		t.Fatalf("Stop after resubmit = %v, %v; want false", ring, err)
	}
}

func TestClaudeHookUsesItsOwnDataAndPlaysAtTheThreshold(t *testing.T) {
	temp := t.TempDir()
	data := filepath.Join(temp, "Claude data")
	codexData := filepath.Join(temp, "Codex data")
	t.Setenv("CLAUDE_PLUGIN_DATA", data)
	t.Setenv("PLUGIN_DATA", codexData)
	var diagnostics bytes.Buffer
	if code := run([]string{"--claude"}, strings.NewReader(
		`{"hook_event_name":"UserPromptSubmit","session_id":"séance"}`,
	), &diagnostics, nil); code != 0 || diagnostics.Len() != 0 {
		t.Fatalf("submit returned %d and %q", code, diagnostics.String())
	}
	path := timerPath(event{Session: "séance"}, data, true)
	started := time.Now().Add(-30 * time.Second)
	if err := os.Chtimes(path, started, started); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(codexData); !os.IsNotExist(err) {
		t.Fatalf("Codex data should not be used, got %v", err)
	}
	var recording string
	play := func(path string) error {
		recording = path
		return nil
	}
	if code := run([]string{"--claude"}, strings.NewReader(
		`{"hook_event_name":"Stop","session_id":"séance"}`,
	), &diagnostics, play); code != 0 || diagnostics.Len() != 0 {
		t.Fatalf("stop returned %d and %q", code, diagnostics.String())
	}
	if filepath.Base(recording) != "microwave.wav" {
		t.Fatalf("played %q; want the bundled WAV", recording)
	}
}

func TestConcurrentStopsOnlyRingOnce(t *testing.T) {
	dir := t.TempDir()
	input := event{Kind: "UserPromptSubmit", Session: "session", Turn: "turn"}
	if _, err := shouldRing(input, dir, time.Now(), false); err != nil {
		t.Fatal(err)
	}
	input.Kind = "Stop"
	var count atomic.Int32
	var workers sync.WaitGroup
	for range 8 {
		workers.Add(1)
		go func() {
			defer workers.Done()
			ring, err := shouldRing(input, dir, time.Now().Add(31*time.Second), false)
			if err != nil {
				t.Error(err)
			}
			if ring {
				count.Add(1)
			}
		}()
	}
	workers.Wait()
	if count.Load() != 1 {
		t.Fatalf("rang %d times; want once", count.Load())
	}
}

func TestHookFailureIsNonblockingAndSoundCheckReportsFailure(t *testing.T) {
	var diagnostic bytes.Buffer
	if code := run(nil, strings.NewReader("{"), &diagnostic, nil); code != 0 || !strings.Contains(diagnostic.String(), "could not read") {
		t.Fatalf("malformed event returned %d and %q", code, diagnostic.String())
	}
	diagnostic.Reset()
	play := func(string) error { return errors.New("no audio output") }
	if code := run([]string{"--test-sound"}, nil, &diagnostic, play); code != 1 || !strings.Contains(diagnostic.String(), "no audio output") {
		t.Fatalf("sound check returned %d and %q", code, diagnostic.String())
	}
}
