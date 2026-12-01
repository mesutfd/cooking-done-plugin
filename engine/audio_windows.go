package main

import (
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"syscall"
	"unsafe"
)

func playSound(path string) error {
	if _, err := os.Stat(path); err != nil {
		return err
	}
	filename, err := syscall.UTF16PtrFromString(path)
	if err != nil {
		return err
	}
	winmm := syscall.NewLazyDLL(filepath.Join(os.Getenv("SystemRoot"), "System32", "winmm.dll"))
	play := winmm.NewProc("PlaySoundW")
	if err := play.Find(); err != nil {
		return err
	}
	const filenameFlag, noDefault = 0x20000, 0x0002
	result, _, _ := play.Call(uintptr(unsafe.Pointer(filename)), 0, filenameFlag|noDefault)
	runtime.KeepAlive(filename)
	if result == 0 {
		return errors.New("Windows audio could not play the WAV file through the default output")
	}
	return nil
}
