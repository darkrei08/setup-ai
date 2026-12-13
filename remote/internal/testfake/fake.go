// Package testfake builds the portable Go fake-ssh helper once per test
// binary and copies it under persona names (ssh, ssh-keyscan). It replaces
// POSIX shell-script fakes so the suite runs natively on Windows too.
package testfake

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sync"
	"testing"
)

var (
	once     sync.Once
	builtBin string
	builtErr error
)

// HelperPath builds (once) and returns the fakehelper binary path.
func HelperPath(t *testing.T) string {
	t.Helper()
	once.Do(func() {
		_, thisFile, _, ok := runtime.Caller(0)
		if !ok {
			builtErr = &os.PathError{Op: "caller", Path: "?", Err: os.ErrNotExist}
			return
		}
		// internal/testfake -> module root -> testdata/fakehelper
		srcDir := filepath.Join(filepath.Dir(thisFile), "..", "..", "testdata", "fakehelper")
		dir, err := os.MkdirTemp("", "fakehelper-*")
		if err != nil {
			builtErr = err
			return
		}
		dst := filepath.Join(dir, "fakehelper")
		if runtime.GOOS == "windows" {
			dst += ".exe"
		}
		cmd := exec.Command("go", "build", "-o", dst, srcDir)
		if out, err := cmd.CombinedOutput(); err != nil {
			builtErr = fmt.Errorf("build fakehelper %s: %w: %s", srcDir, err, out)
			return
		}
		builtBin = dst
	})
	if builtErr != nil {
		t.Skipf("fakehelper unavailable: %v", builtErr)
	}
	return builtBin
}

// CopyAs copies the helper into dir under name (adding .exe on Windows)
// and returns its path.
func CopyAs(t *testing.T, dir, name string) string {
	t.Helper()
	src := HelperPath(t)
	dst := filepath.Join(dir, name)
	if runtime.GOOS == "windows" {
		dst += ".exe"
	}
	data, err := os.ReadFile(src)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(dst, data, 0o755); err != nil {
		t.Fatal(err)
	}
	return dst
}
