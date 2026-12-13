// Package transport wraps the native OpenSSH client. No SSH protocol is
// reimplemented: argv-only exec, BatchMode, policy-generated -o set,
// StrictHostKeyChecking=yes, bounded captured output, agent never offered
// (IdentitiesOnly + explicit IdentityFile where auth is allowed).
package transport

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"setupai-remote/internal/config"
)

var (
	SSHBinOverride     string // tests only
	KeyscanBinOverride string // tests only
)

// SSHBin resolves the ssh binary. Environment overrides are honored only
// for absolute paths so a stray relative value cannot shadow the client.
func SSHBin() string {
	if SSHBinOverride != "" {
		return SSHBinOverride
	}
	if v := os.Getenv("SETUPAI_SSH_BIN"); v != "" && filepath.IsAbs(v) {
		return v
	}
	return "ssh"
}

func sshBin() string { return SSHBin() }

func keyscanBin() string {
	if KeyscanBinOverride != "" {
		return KeyscanBinOverride
	}
	if v := os.Getenv("SETUPAI_KEYSCAN_BIN"); v != "" && filepath.IsAbs(v) {
		return v
	}
	return "ssh-keyscan"
}

type Capture struct {
	Stdout   string
	Stderr   string
	ExitCode int
	Ms       int
	// Truncated is true when stdout or stderr exceeded the capture cap
	// and bytes were discarded. Callers must not treat the captured
	// output as complete when it is set.
	Truncated bool
}

// Run executes argv with captured, size-capped output and a hard timeout.
// Environment is scrubbed of askpass helpers so no password prompt can occur.
func Run(ctx context.Context, bin string, args []string, timeout time.Duration, capBytes int) Capture {
	start := time.Now()
	c, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	cmd := exec.CommandContext(c, bin, args...)
	// Bound the wait for inherited stdout/stderr pipes after cancel/exit:
	// a killed child whose grandchild still holds the pipe must not block
	// Run until the grandchild exits on its own.
	cmd.WaitDelay = time.Second
	env := []string{}
	for _, e := range os.Environ() {
		idx := strings.IndexByte(e, '=')
		if idx < 0 {
			continue
		}
		k := e[:idx]
		if k == "SSH_ASKPASS" || k == "SSH_ASKPASS_REQUIRE" {
			continue
		}
		env = append(env, e)
	}
	cmd.Env = env
	cmd.Stdin = nil
	var outBuf, errBuf cappedBuffer
	outBuf.cap = capBytes
	errBuf.cap = capBytes
	cmd.Stdout = &outBuf
	cmd.Stderr = &errBuf
	err := cmd.Run()
	code := 0
	if err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			code = ee.ExitCode()
		} else {
			code = -1
		}
	}
	return Capture{Stdout: outBuf.String(), Stderr: errBuf.String(), ExitCode: code, Ms: int(time.Since(start).Milliseconds()), Truncated: outBuf.overflow || errBuf.overflow}
}

type cappedBuffer struct {
	buf      bytes.Buffer
	cap      int
	overflow bool
}

func (b *cappedBuffer) Write(p []byte) (int, error) {
	if b.buf.Len() < b.cap {
		n := b.cap - b.buf.Len()
		if n > len(p) {
			n = len(p)
		}
		b.buf.Write(p[:n])
		if n < len(p) {
			b.overflow = true
		}
	} else if len(p) > 0 {
		b.overflow = true
	}
	return len(p), nil
}
func (b *cappedBuffer) String() string { return b.buf.String() }

// BaseArgs are the policy-generated ssh options. Never derived from
// inventory strings beyond validated alias/user/host fields.
func defaultKnownHosts() string {
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		home = os.Getenv("HOME")
	}
	return filepath.Join(home, ".ssh", "known_hosts")
}

func BaseArgs(h *config.Host) []string {
	return BaseArgsKH(h, "")
}

func BaseArgsKH(h *config.Host, knownHosts string) []string {
	if knownHosts == "" {
		knownHosts = defaultKnownHosts()
	}
	args := baseArgs(h, knownHosts)
	return args
}

func baseArgs(h *config.Host, knownHosts string) []string {
	return []string{
		"-F", "none",
		"-o", "BatchMode=yes",
		"-o", "StrictHostKeyChecking=yes",
		"-o", "UserKnownHostsFile=" + knownHosts,
		// Same file for global: the system-wide known_hosts must never
		// widen trust beyond the inventory pins / configured user file.
		"-o", "GlobalKnownHostsFile=" + knownHosts,
		"-o", "UpdateHostKeys=no",
		"-o", "ProxyJump=none",
		"-o", "ProxyCommand=none",
		"-o", "PasswordAuthentication=no",
		"-o", "IdentityAgent=none",
		"-o", "IdentitiesOnly=yes",
		"-o", "KbdInteractiveAuthentication=no",
		"-o", "NumberOfPasswordPrompts=0",
		"-o", "ForwardAgent=no",
		"-o", "ForwardX11=no",
		"-o", "ConnectTimeout=10",
		"-p", strconv.Itoa(h.Port),
	}
}

func AuthArgs(h *config.Host) []string {
	return AuthArgsKH(h, "")
}

func AuthArgsKH(h *config.Host, knownHosts string) []string {
	args := BaseArgsKH(h, knownHosts)
	args = append(args,
		"-i", h.IdentityFile,
		"-o", "PreferredAuthentications=publickey",
	)
	return args
}

func Target(h *config.Host) string { return h.User + "@" + h.Hostname }

func RunSSH(ctx context.Context, h *config.Host, remoteCmd string, useAuth bool, timeout time.Duration) Capture {
	return RunSSHv(ctx, h, remoteCmd, useAuth, timeout, false)
}

// RunSSHv optionally adds -v so callers can classify auth stages from markers.
func RunSSHv(ctx context.Context, h *config.Host, remoteCmd string, useAuth bool, timeout time.Duration, verbose bool) Capture {
	var args []string
	if useAuth {
		args = AuthArgs(h)
	} else {
		args = BaseArgs(h)
	}
	if verbose {
		args = append(args, "-v")
	}
	args = append(args, Target(h))
	if remoteCmd != "" {
		args = append(args, remoteCmd)
	}
	return Run(ctx, sshBin(), args, timeout, 65536)
}

// fingerprintOfLine computes the OpenSSH SHA256 fingerprint of one keyscan
// line with the standard library only: base64(sha256(key blob)) without
// padding, identical to `ssh-keygen -lf` output. No subprocess per key.
func fingerprintOfLine(line string) string {
	parts := strings.Fields(line)
	if len(parts) < 3 {
		return ""
	}
	blob, err := base64.StdEncoding.DecodeString(parts[2])
	if err != nil {
		return ""
	}
	sum := sha256.Sum256(blob)
	return "SHA256:" + base64.RawStdEncoding.EncodeToString(sum[:])
}

// KeyscanOffered performs ONE keyscan and returns the raw lines plus their
// "TYPE SHA256:..." fingerprints. Callers that need both (doctor) must use
// this instead of scanning twice.
func KeyscanOffered(ctx context.Context, h *config.Host, timeout time.Duration) ([]string, []string, Capture) {
	args := []string{"-T", strconv.Itoa(int(timeout.Seconds())), "-t", "ed25519,rsa,ecdsa"}
	if h.Port != 22 {
		args = append(args, "-p", strconv.Itoa(h.Port))
	}
	args = append(args, h.Hostname)
	capRes := Run(ctx, keyscanBin(), args, timeout+5*time.Second, 65536)
	var lines, fps []string
	for _, line := range strings.Split(capRes.Stdout, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		parts := strings.Fields(line)
		if len(parts) < 3 {
			continue
		}
		fp := fingerprintOfLine(line)
		if fp == "" {
			continue
		}
		lines = append(lines, line)
		fps = append(fps, parts[1]+" "+fp)
	}
	return lines, fps, capRes
}

// KeyscanFingerprints returns "TYPE SHA256:..." entries offered by the host.
func KeyscanFingerprints(ctx context.Context, h *config.Host, timeout time.Duration) ([]string, Capture) {
	_, fps, capRes := KeyscanOffered(ctx, h, timeout)
	return fps, capRes
}

// KeyscanLines returns raw known_hosts lines offered by the host.
func KeyscanLines(ctx context.Context, h *config.Host, timeout time.Duration) ([]string, Capture) {
	lines, _, capRes := KeyscanOffered(ctx, h, timeout)
	return lines, capRes
}

// PinnedKnownHostsFile scans the host, verifies offered fingerprints
// against inventory pins, and writes the matching raw keys to a temp
// known_hosts file for use with StrictHostKeyChecking=yes. The caller
// owns cleanup() (removes the temp file).
func PinnedKnownHostsFile(ctx context.Context, h *config.Host) (string, func(), error) {
	lines, _, _ := KeyscanOffered(ctx, h, 8*time.Second)
	return PinnedKnownHostsFileWithLines(h, lines)
}

// PinnedKnownHostsFileWithLines is PinnedKnownHostsFile over already-scanned
// lines (doctor scans once and reuses). Same gate, same filter, same file.
func PinnedKnownHostsFileWithLines(h *config.Host, lines []string) (string, func(), error) {
	noop := func() {}
	if len(lines) == 0 {
		return "", noop, fmt.Errorf("host %s: no host key offered, refusing authenticated operation", h.Alias)
	}
	var fps []string
	for _, l := range lines {
		parts := strings.Fields(l)
		fp := fingerprintOfLine(l)
		if len(parts) < 3 || fp == "" {
			return "", noop, fmt.Errorf("host %s: could not fingerprint offered host keys", h.Alias)
		}
		fps = append(fps, parts[1]+" "+fp)
	}
	// Gate first: ComparePins refuses when ANY offered key type is
	// unpinned (HOST_KEY_UNKNOWN) or differs from its pin
	// (HOST_KEY_CHANGED). The per-line filter when writing the temp file
	// below is defense in depth only, never a substitute for this gate.
	code, detail := config.ComparePins(h, fps)
	if code != "HOST_KEY_MATCH" {
		return "", noop, fmt.Errorf("host %s: %s (%s), refusing authenticated operation", h.Alias, code, detail)
	}
	pinned := map[string]bool{}
	for _, pk := range h.HostKeys {
		// Same normalization as config.ComparePins: pins may carry '=' padding.
		pinned[pk.Type+" "+strings.TrimRight(pk.SHA256, "=")] = true
	}
	f, err := os.CreateTemp("", "remote-known-hosts-*")
	if err != nil {
		return "", noop, err
	}
	path := f.Name()
	wrote := 0
	for i, l := range lines {
		// Defense in depth beyond ComparePins: only lines whose
		// fingerprint exactly matches an inventory pin enter the file
		// that StrictHostKeyChecking=yes will trust.
		if !pinned[fps[i]] {
			continue
		}
		if _, err := f.WriteString(l + "\n"); err != nil {
			f.Close()
			os.Remove(path)
			return "", noop, err
		}
		wrote++
	}
	if wrote == 0 {
		f.Close()
		os.Remove(path)
		return "", noop, fmt.Errorf("host %s: no offered key matches a pin, refusing authenticated operation", h.Alias)
	}
	f.Close()
	cleanup := func() { os.Remove(path) }
	return path, cleanup, nil
}

// RunPinnedSSH runs ssh with StrictHostKeyChecking against a temp
// known_hosts built from pin-verified keyscan output.
func RunPinnedSSH(ctx context.Context, h *config.Host, remoteCmd string, timeout time.Duration, verbose bool) (Capture, error) {
	khPath, cleanup, err := PinnedKnownHostsFile(ctx, h)
	if err != nil {
		return Capture{ExitCode: -1}, err
	}
	defer cleanup()
	return runPinned(ctx, h, khPath, remoteCmd, timeout, verbose)
}

// RunPinnedSSHWithLines is RunPinnedSSH over already-scanned keyscan lines.
func RunPinnedSSHWithLines(ctx context.Context, h *config.Host, lines []string, remoteCmd string, timeout time.Duration, verbose bool) (Capture, error) {
	khPath, cleanup, err := PinnedKnownHostsFileWithLines(h, lines)
	if err != nil {
		return Capture{ExitCode: -1}, err
	}
	defer cleanup()
	return runPinned(ctx, h, khPath, remoteCmd, timeout, verbose)
}

func runPinned(ctx context.Context, h *config.Host, khPath, remoteCmd string, timeout time.Duration, verbose bool) (Capture, error) {
	args := AuthArgsKH(h, khPath)
	if verbose {
		args = append(args, "-v")
	}
	args = append(args, Target(h))
	if remoteCmd != "" {
		args = append(args, remoteCmd)
	}
	return Run(ctx, sshBin(), args, timeout, 65536), nil
}
