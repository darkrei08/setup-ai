// Package executor runs authorized remote commands over native ssh.
// Arguments are always argv elements locally; the remote command string
// is built with shell-correct quoting per target shell kind. No password
// fallback, exit codes preserved, output bounded by transport capture.
package executor

import (
	"context"
	"fmt"
	"regexp"
	"strings"
	"time"

	"setupai-remote/internal/config"
	"setupai-remote/internal/doctor"
	"setupai-remote/internal/transport"
)

// QuoteBash single-quotes one argument for POSIX shells.
func QuoteBash(arg string) string {
	return "'" + strings.ReplaceAll(arg, "'", `'\''`) + "'"
}

// QuotePowerShell single-quotes one argument for PowerShell (” escape).
func QuotePowerShell(arg string) string {
	return "'" + strings.ReplaceAll(arg, "'", "''") + "'"
}

// QuoteCmd double-quotes one argument for cmd.exe. cmd.exe has no reliable
// general quoting (backslash does not escape quotes), so callers must route
// dangerous arguments through CheckCmdArg and refuse them.
func QuoteCmd(arg string) string {
	if arg == "" {
		return `""`
	}
	if !strings.ContainsAny(arg, " \t\"&|<>^%") {
		return arg
	}
	return "\"" + strings.ReplaceAll(arg, "\"", `\"`) + "\""
}

// CheckCmdArg rejects arguments that cannot be represented safely inside a
// cmd.exe remote command string: embedded quotes toggle cmd's in-quote
// state (breaking out into separate commands), CR/LF start a new command
// line, %VAR% expands even inside quotes, trailing backslash corrupts
// CRT re-parsing of the closing quote.
func CheckCmdArg(arg string) error {
	switch {
	case strings.ContainsAny(arg, "\"\r\n%"):
		return fmt.Errorf("cmd shell: argument contains quote/CR/LF/percent and cannot be quoted safely: %q", arg)
	case strings.HasSuffix(arg, "\\"):
		return fmt.Errorf("cmd shell: argument ends with backslash and cannot be quoted safely: %q", arg)
	}
	return nil
}

func Quote(shell, arg string) string {
	switch shell {
	case "powershell7", "powershell":
		return QuotePowerShell(arg)
	case "cmd":
		return QuoteCmd(arg)
	default:
		return QuoteBash(arg)
	}
}

var simpleToken = regexp.MustCompile(`^[A-Za-z0-9_./\\-]+$`)

// BuildRemote joins argv into one remote command string for the target shell.
// argv[0] is left raw when it is a simple token: quoting the program name
// breaks cmd.exe (the Windows OpenSSH default shell).
func BuildRemote(shell string, argv []string) string {
	s, _ := BuildRemoteE(shell, argv)
	return s
}

// BuildRemoteE is BuildRemote with validation: cmd arguments that cannot
// be quoted safely produce an error instead of a string.
func BuildRemoteE(shell string, argv []string) (string, error) {
	if shell == "cmd" {
		for _, a := range argv {
			if err := CheckCmdArg(a); err != nil {
				return "", err
			}
		}
	}
	parts := make([]string, len(argv))
	for i, a := range argv {
		if i == 0 && simpleToken.MatchString(a) {
			parts[i] = a
			continue
		}
		parts[i] = Quote(shell, a)
	}
	return strings.Join(parts, " "), nil
}

type Result struct {
	ExitCode int    `json:"exit_code"`
	Stdout   string `json:"stdout"`
	Stderr   string `json:"stderr"`
	Ms       int    `json:"ms"`
}

func toResult(c transport.Capture) Result {
	return Result{ExitCode: c.ExitCode, Stdout: c.Stdout, Stderr: c.Stderr, Ms: c.Ms}
}

// Exec runs argv on the host. Requires inventory authorization (AllowAuth).
func Exec(ctx context.Context, h *config.Host, argv []string, timeout time.Duration) (Result, error) {
	if !h.VerifiedAuth() {
		return Result{}, fmt.Errorf("host %s: not verified (allow_auth/state), refusing exec — run `remote doctor %s` first", h.Alias, h.Alias)
	}
	if len(argv) == 0 {
		return Result{}, fmt.Errorf("empty command")
	}
	if timeout <= 0 {
		timeout = time.Duration(h.TimeoutSeconds) * time.Second
		if timeout <= 0 {
			timeout = 30 * time.Second
		}
	}
	remote, err := BuildRemoteE(h.Shell, argv)
	if err != nil {
		return Result{}, err
	}
	capRes, err := transport.RunPinnedSSH(ctx, h, remote, timeout, false)
	if err != nil {
		return Result{}, err
	}
	return toResult(capRes), nil
}

// ExecRemoteString runs a fixed, compile-time-constant remote command
// string (doctor/provision probes only — never user input) after the
// same pin check as Exec.
func ExecRemoteString(ctx context.Context, h *config.Host, remoteCmd string, timeout time.Duration) (Result, error) {
	if !h.VerifiedAuth() {
		return Result{}, fmt.Errorf("host %s: not verified (allow_auth/state), refusing test — run `remote doctor %s` first", h.Alias, h.Alias)
	}
	if timeout <= 0 {
		timeout = 30 * time.Second
	}
	capRes, err := transport.RunPinnedSSH(ctx, h, remoteCmd, timeout, false)
	if err != nil {
		return Result{}, err
	}
	return toResult(capRes), nil
}

// Test runs the fixed per-shell probe used by doctor stage 10.
func Test(ctx context.Context, h *config.Host) (Result, error) {
	if !h.VerifiedAuth() {
		return Result{}, fmt.Errorf("host %s: not verified (allow_auth/state), refusing test probe", h.Alias)
	}
	remote := doctor.ProbeForHost(h)
	timeout := time.Duration(h.TimeoutSeconds) * time.Second
	if timeout <= 0 {
		timeout = 30 * time.Second
	}
	capRes, err := transport.RunPinnedSSH(ctx, h, remote, timeout, false)
	if err != nil {
		return Result{}, err
	}
	return toResult(capRes), nil
}
