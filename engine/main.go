package main

import (
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"time"
)

const threshold = 30 * time.Second

type event struct {
	Kind    string `json:"hook_event_name"`
	Session string `json:"session_id"`
	Turn    string `json:"turn_id"`
}

func timerPath(input event, dataDir string, claude bool) string {
	key := input.Session
	if !claude {
		key += "\x00" + input.Turn
	}
	name := fmt.Sprintf("%x", sha256.Sum256([]byte(key)))
	return filepath.Join(dataDir, "timers", name)
}

func startTimer(path string, claude bool) error {
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		return err
	}
	if claude {
		// Claude provides a session ID. Each new prompt replaces its previous timer.
		timer, err := os.CreateTemp(filepath.Dir(path), "new-")
		if err != nil {
			return err
		}
		defer os.Remove(timer.Name())
		if err := timer.Close(); err != nil {
			return err
		}
		return os.Rename(timer.Name(), path)
	}

	// Codex can send another prompt for the same turn. Preserve the first start.
	timer, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if errors.Is(err, fs.ErrExist) {
		return nil
	}
	if err != nil {
		return err
	}
	return timer.Close()
}

func shouldRing(input event, dataDir string, now time.Time, claude bool) (bool, error) {
	if input.Session == "" || (!claude && input.Turn == "") {
		return false, nil
	}
	path := timerPath(input, dataDir, claude)
	switch input.Kind {
	case "UserPromptSubmit":
		return false, startTimer(path, claude)
	case "Stop":
		timer, err := os.Stat(path)
		if errors.Is(err, fs.ErrNotExist) {
			return false, nil
		}
		if err != nil {
			return false, err
		}
		// Only the first stop that removes this timer can trigger playback.
		err = os.Remove(path)
		if errors.Is(err, fs.ErrNotExist) {
			return false, nil
		}
		if err != nil {
			return false, err
		}
		return now.Sub(timer.ModTime()) >= threshold, nil
	}
	return false, nil
}

func run(args []string, in io.Reader, diagnostics io.Writer, play func(string) error) int {
	testSound, claude := false, false
	if len(args) > 0 {
		testSound = len(args) == 1 && args[0] == "--test-sound"
		claude = len(args) == 1 && args[0] == "--claude"
		if !testSound && !claude {
			fmt.Fprintln(diagnostics, "Usage: cooking-done [--test-sound]")
			return 1
		}
	}
	if !testSound {
		var input event
		if err := json.NewDecoder(in).Decode(&input); err != nil {
			fmt.Fprintf(diagnostics, "CookingDone could not read the hook event: %v\n", err)
			return 0
		}
		dataDir := os.Getenv("CLAUDE_PLUGIN_DATA")
		if !claude && os.Getenv("PLUGIN_DATA") != "" {
			dataDir = os.Getenv("PLUGIN_DATA")
		}
		if !filepath.IsAbs(dataDir) {
			fmt.Fprintln(diagnostics, "CookingDone needs an absolute plugin data directory.")
			return 0
		}
		ring, err := shouldRing(input, dataDir, time.Now(), claude)
		if err != nil {
			fmt.Fprintf(diagnostics, "CookingDone could not update its timer: %v\n", err)
		}
		if !ring {
			return 0
		}
	}

	executable, err := os.Executable()
	if err == nil {
		sound := filepath.Join(filepath.Dir(executable), "..", "assets", "microwave.wav")
		err = play(sound)
	}
	if err != nil {
		fmt.Fprintf(diagnostics, "CookingDone could not play the recording: %v\n", err)
		if testSound {
			return 1
		}
	}
	return 0
}

func main() {
	os.Exit(run(os.Args[1:], os.Stdin, os.Stderr, playSound))
}
