//go:build !windows

package main

import (
	"context"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"os"
	"os/exec"
	"runtime"
	"strings"
	"time"
	"unicode/utf16"
)

func playCommand(parent context.Context, name string, args ...string) error {
	ctx, cancel := context.WithTimeout(parent, 6*time.Second)
	defer cancel()
	return exec.CommandContext(ctx, name, args...).Run()
}

func playSound(path string) error {
	if _, err := os.Stat(path); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 13*time.Second)
	defer cancel()

	if runtime.GOOS == "darwin" && playCommand(ctx, "/usr/bin/afplay", path) == nil {
		return nil
	}
	players := [][]string{
		{"pw-play"},
		{"paplay"},
		{"canberra-gtk-play", "--file"},
		{"aplay"},
		{"ffplay", "-nodisp", "-autoexit", "-loglevel", "error"},
	}
	for _, player := range players {
		if ctx.Err() != nil {
			break
		}
		if playCommand(ctx, player[0], append(player[1:], path)...) == nil {
			return nil
		}
	}
	if runtime.GOOS == "linux" && (os.Getenv("WSL_INTEROP") != "" || os.Getenv("WSL_DISTRO_NAME") != "") {
		if playThroughWSL(ctx, path) == nil {
			return nil
		}
	}
	return errors.New("check the default audio output and available system WAV players")
}

func playThroughWSL(ctx context.Context, path string) error {
	translate, cancel := context.WithTimeout(ctx, time.Second)
	result, err := exec.CommandContext(translate, "wslpath", "-w", path).Output()
	cancel()
	if err != nil {
		return err
	}
	windowsPath := strings.ReplaceAll(strings.TrimRight(string(result), "\r\n"), "'", "''")
	script := "$ErrorActionPreference = 'Stop'\n" +
		"$player = New-Object System.Media.SoundPlayer\n" +
		"$player.SoundLocation = '" + windowsPath + "'\n" +
		"$player.PlaySync()\n"
	units := utf16.Encode([]rune(script))
	encoded := make([]byte, len(units)*2)
	for i, unit := range units {
		binary.LittleEndian.PutUint16(encoded[i*2:], unit)
	}
	return playCommand(ctx, "powershell.exe", "-NoProfile", "-NonInteractive",
		"-EncodedCommand", base64.StdEncoding.EncodeToString(encoded))
}
