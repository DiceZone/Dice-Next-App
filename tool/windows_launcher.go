//go:build windows

package main

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	_ "embed"
	"fmt"
	"hash/crc32"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"syscall"
	"unsafe"
)

//go:embed app.zip
var payload []byte

var kernel32 = syscall.NewLazyDLL("kernel32.dll")

func main() {
	if err := run(); err != nil {
		message, _ := syscall.UTF16PtrFromString(err.Error())
		title, _ := syscall.UTF16PtrFromString("Dice!Next App")
		syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(
			0, uintptr(unsafe.Pointer(message)), uintptr(unsafe.Pointer(title)), 0x10,
		)
		os.Exit(1)
	}
}

func run() error {
	archive, err := zip.NewReader(bytes.NewReader(payload), int64(len(payload)))
	if err != nil {
		return err
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		return err
	}
	version := fmt.Sprintf("%x", sha256.Sum256(payload))
	root := filepath.Join(cache, "DiceNext", "App", "runtime", version)
	if err := ensureRuntime(root, version, archive.File); err != nil {
		return err
	}
	launcher, err := os.Executable()
	if err != nil {
		return err
	}
	command := exec.Command(filepath.Join(root, "dice_next_app.exe"), os.Args[1:]...)
	command.Dir = root
	core := filepath.Join(filepath.Dir(launcher), "core")
	if _, err := os.Stat(filepath.Join(core, "dice-next.exe")); err == nil {
		command.Env = append(os.Environ(), "DICENEXT_BUNDLED_CORE_DIR="+core)
	}
	return command.Start()
}

func ensureRuntime(root, version string, entries []*zip.File) error {
	// Windows mutex ownership belongs to the OS thread, not the goroutine.
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	mutexName, err := syscall.UTF16PtrFromString(`Local\DiceNextApp-` + version)
	if err != nil {
		return err
	}
	mutex, _, createErr := kernel32.NewProc("CreateMutexW").Call(0, 0, uintptr(unsafe.Pointer(mutexName)))
	if mutex == 0 {
		return createErr
	}
	defer syscall.CloseHandle(syscall.Handle(mutex))
	result, _, _ := kernel32.NewProc("WaitForSingleObject").Call(mutex, 60000)
	if result != 0 && result != 0x80 { // acquired or abandoned by an interrupted launcher
		return fmt.Errorf("could not lock the App runtime directory")
	}
	defer kernel32.NewProc("ReleaseMutex").Call(mutex)
	if validRuntime(root, entries) {
		return nil
	}
	parent := filepath.Dir(root)
	if err := os.MkdirAll(parent, 0700); err != nil {
		return err
	}
	stage, err := os.MkdirTemp(parent, "extract-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(stage)
	for _, entry := range entries {
		if entry.FileInfo().IsDir() {
			continue
		}
		if err := extract(stage, entry); err != nil {
			return err
		}
	}
	if err := os.RemoveAll(root); err != nil {
		return err
	}
	return os.Rename(stage, root)
}

func validRuntime(root string, entries []*zip.File) bool {
	for _, entry := range entries {
		if entry.FileInfo().IsDir() {
			continue
		}
		file, err := os.Open(filepath.Join(root, filepath.FromSlash(entry.Name)))
		if err != nil {
			return false
		}
		sum := crc32.NewIEEE()
		size, err := io.Copy(sum, file)
		file.Close()
		if err != nil || uint64(size) != entry.UncompressedSize64 || sum.Sum32() != entry.CRC32 {
			return false
		}
	}
	return true
}

func extract(root string, entry *zip.File) error {
	if !filepath.IsLocal(filepath.FromSlash(entry.Name)) || !entry.Mode().IsRegular() {
		return fmt.Errorf("invalid App payload entry %q", entry.Name)
	}
	destination := filepath.Join(root, filepath.FromSlash(entry.Name))
	if err := os.MkdirAll(filepath.Dir(destination), 0700); err != nil {
		return err
	}
	reader, err := entry.Open()
	if err != nil {
		return err
	}
	defer reader.Close()
	file, err := os.Create(destination)
	if err != nil {
		return err
	}
	_, copyErr := io.Copy(file, reader)
	closeErr := file.Close()
	if copyErr != nil {
		return copyErr
	}
	return closeErr
}
