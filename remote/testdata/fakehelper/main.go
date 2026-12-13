// fakehelper is a portable stand-in for ssh / ssh-keyscan in tests.
// Behavior is selected by argv[0] basename and FAKE_* environment:
//
//	ssh:          optional sleep (FAKE_SLEEP_MS), argv log (FAKE_ARGV_LOG),
//	              marker file after sleep (FAKE_MARKER), stdout
//	              (FAKE_STDOUT, default "fake-ok"), stderr (FAKE_STDERR),
//	              exit code (FAKE_EXIT, default 0).
//	ssh-keyscan:  prints FAKE_KEYSCAN_OUT to stdout.
package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

func main() {
	base := filepath.Base(os.Args[0])
	base = strings.TrimSuffix(base, ".exe")
	switch base {
	case "ssh-keyscan":
		fmt.Print(os.Getenv("FAKE_KEYSCAN_OUT"))
		os.Exit(0)
	case "ssh":
		if ms, err := strconv.Atoi(os.Getenv("FAKE_SLEEP_MS")); err == nil && ms > 0 {
			time.Sleep(time.Duration(ms) * time.Millisecond)
			if marker := os.Getenv("FAKE_MARKER"); marker != "" {
				_ = os.WriteFile(marker, []byte("ran\n"), 0o600)
			}
		}
		if log := os.Getenv("FAKE_ARGV_LOG"); log != "" {
			f, err := os.OpenFile(log, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
			if err == nil {
				for _, a := range os.Args[1:] {
					fmt.Fprintln(f, a)
				}
				f.Close()
			}
		}
		if out := os.Getenv("FAKE_STDOUT"); out != "" {
			fmt.Print(out)
		} else {
			fmt.Println("fake-ok")
		}
		if errOut := os.Getenv("FAKE_STDERR"); errOut != "" {
			fmt.Fprint(os.Stderr, errOut)
		}
		code := 0
		if v := os.Getenv("FAKE_EXIT"); v != "" {
			if n, err := strconv.Atoi(v); err == nil {
				code = n
			}
		}
		os.Exit(code)
	default:
		fmt.Fprintln(os.Stderr, "fakehelper: unknown persona "+base)
		os.Exit(99)
	}
}
