// Package transport wraps the native OpenSSH client. No SSH protocol is
// reimplemented: argv-only exec, BatchMode, policy-generated -o set,
// StrictHostKeyChecking=yes, bounded captured output, agent never offered
// (IdentitiesOnly + explicit IdentityFile where auth is allowed).
package transport

import (
	"bytes"
	"context"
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
	return Capture{Stdout: outBuf.String(), Stderr: errBuf.String(), ExitCode: code, Ms: int(time.Since(start).Milliseconds())}
}

type cappedBuffer struct {
	buf bytes.Buffer
	cap int
}

func (b *cappedBuffer) Write(p []byte) (int, error) {
	if b.buf.Len() < b.cap {
		n := b.cap - b.buf.Len()
		if n > len(p) {
			n = len(p)
		}
		b.buf.Write(p[:n])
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
		"-o", "IdentitiesOnly=yes",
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

// KeyscanFingerprints returns "TYPE SHA256:..." entries offered by the host.
func KeyscanFingerprints(ctx context.Context, h *config.Host, timeout time.Duration) ([]string, Capture) {
	args := []string{"-T", strconv.Itoa(int(timeout.Seconds())), "-t", "ed25519,rsa,ecdsa"}
	if h.Port != 22 {
		args = append(args, "-p", strconv.Itoa(h.Port))
	}
	args = append(args, h.Hostname)
	capRes := Run(ctx, keyscanBin(), args, timeout+5*time.Second, 65536)
	var fps []string
	var tmpPaths []string
	defer func() {
		for _, tp := range tmpPaths {
			os.Remove(tp)
		}
	}()
	for _, line := range strings.Split(capRes.Stdout, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		parts := strings.Fields(line)
		if len(parts) < 3 {
			continue
		}
		f, err := os.CreateTemp("", "remote-keyscan-*.pub")
		if err != nil {
			return nil, capRes
		}
		pubPath := f.Name()
		tmpPaths = append(tmpPaths, pubPath)
		if _, err := f.WriteString(line + "\n"); err != nil {
			f.Close()
			return nil, capRes
		}
		f.Close()
		g := Run(ctx, "ssh-keygen", []string{"-lf", pubPath}, 10*time.Second, 4096)
		if g.ExitCode == 0 {
			out := strings.Fields(g.Stdout)
			if len(out) >= 2 {
				fps = append(fps, parts[1]+" "+out[1])
			}
		}
	}
	return fps, capRes
}

// KeyscanLines returns raw known_hosts lines offered by the host.
func KeyscanLines(ctx context.Context, h *config.Host, timeout time.Duration) ([]string, Capture) {
	args := []string{"-T", strconv.Itoa(int(timeout.Seconds())), "-t", "ed25519,rsa,ecdsa"}
	if h.Port != 22 {
		args = append(args, "-p", strconv.Itoa(h.Port))
	}
	args = append(args, h.Hostname)
	capRes := Run(ctx, keyscanBin(), args, timeout+5*time.Second, 65536)
	var lines []string
	for _, line := range strings.Split(capRes.Stdout, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if len(strings.Fields(line)) >= 3 {
			lines = append(lines, line)
		}
	}
	return lines, capRes
}

func fingerprintsFromLines(ctx context.Context, lines []string) ([]string, bool) {
	var fps []string
	var tmpPaths []string
	defer func() {
		for _, tp := range tmpPaths {
			os.Remove(tp)
		}
	}()
	for _, line := range lines {
		parts := strings.Fields(line)
		if len(parts) < 3 {
			continue
		}
		f, err := os.CreateTemp("", "remote-fp-*.pub")
		if err != nil {
			return nil, false
		}
		tmpPaths = append(tmpPaths, f.Name())
		if _, err := f.WriteString(line + "\n"); err != nil {
			f.Close()
			return nil, false
		}
		f.Close()
		g := Run(ctx, "ssh-keygen", []string{"-lf", f.Name()}, 10*time.Second, 4096)
		if g.ExitCode == 0 {
			out := strings.Fields(g.Stdout)
			if len(out) >= 2 {
				fps = append(fps, parts[1]+" "+out[1])
			}
		}
	}
	return fps, true
}

// fingerprintOfLine returns the SHA256 fingerprint ("SHA256:...") of one
// keyscan line, or "" when it cannot be derived.
func fingerprintOfLine(ctx context.Context, line string) string {
	f, err := os.CreateTemp("", "remote-fp-*")
	if err != nil {
		return ""
	}
	defer os.Remove(f.Name())
	if _, err := f.WriteString(line + "\n"); err != nil {
		f.Close()
		return ""
	}
	f.Close()
	g := Run(ctx, "ssh-keygen", []string{"-lf", f.Name()}, 10*time.Second, 4096)
	if g.ExitCode != 0 {
		return ""
	}
	out := strings.Fields(g.Stdout)
	if len(out) >= 2 {
		return out[1]
	}
	return ""
}

// PinnedKnownHostsFile scans the host, verifies offered fingerprints
// against inventory pins, and writes the matching raw keys to a temp
// known_hosts file for use with StrictHostKeyChecking=yes. The caller
// owns cleanup() (removes the temp file).
func PinnedKnownHostsFile(ctx context.Context, h *config.Host) (string, func(), error) {
	noop := func() {}
	lines, _ := KeyscanLines(ctx, h, 8*time.Second)
	if len(lines) == 0 {
		return "", noop, fmt.Errorf("host %s: no host key offered, refusing authenticated operation", h.Alias)
	}
	fps, ok := fingerprintsFromLines(ctx, lines)
	if !ok || len(fps) == 0 {
		return "", noop, fmt.Errorf("host %s: could not fingerprint offered host keys", h.Alias)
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
		pinned[pk.Type+" "+pk.SHA256] = true
	}
	f, err := os.CreateTemp("", "remote-known-hosts-*")
	if err != nil {
		return "", noop, err
	}
	path := f.Name()
	wrote := 0
	for _, l := range lines {
		// Defense in depth beyond ComparePins: only lines whose
		// fingerprint exactly matches an inventory pin enter the file
		// that StrictHostKeyChecking=yes will trust.
		parts := strings.Fields(l)
		if len(parts) < 3 || !pinned[parts[1]+" "+fingerprintOfLine(ctx, l)] {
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
