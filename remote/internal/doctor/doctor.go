// Package doctor implements the staged SSH diagnostic pipeline.
// Fail-fast: a terminal stage code ends the run; at most one
// authentication attempt per run, publickey only; unknown or changed
// host keys stop the run before any auth.
package doctor

import (
	"context"
	"fmt"
	"net"
	"os"
	"strings"
	"time"

	"setupai-remote/internal/config"
	"setupai-remote/internal/transport"
)

const (
	CodeConfigInvalid  = "CONFIG_INVALID"
	CodeNotAuthorized  = "HOST_NOT_AUTHORIZED"
	CodeNetwork        = "NETWORK_UNREACHABLE"
	CodePortClosed     = "PORT_CLOSED"
	CodeBannerFailed   = "SSH_BANNER_FAILED"
	CodeKexFailed      = "KEX_FAILED"
	CodeHostKeyUnknown = "HOST_KEY_UNKNOWN"
	CodeHostKeyChanged = "HOST_KEY_CHANGED"
	CodeAuthFailed     = "AUTH_FAILED"
	CodeShellFailed    = "SHELL_FAILED"
	CodeCommandFailed  = "COMMAND_FAILED"
	CodeVerified       = "VERIFIED"
	CodeNotRun         = "NOT_RUN"
)

type Stage struct {
	Stage  string `json:"stage"`
	Code   string `json:"code"`
	OK     bool   `json:"ok"`
	Detail string `json:"detail,omitempty"`
	Ms     int    `json:"ms"`
}

type Result struct {
	Alias     string   `json:"alias"`
	Code      string   `json:"code"`
	Stages    []Stage  `json:"stages"`
	Banner    string   `json:"banner,omitempty"`
	HostKeys  []string `json:"host_keys,omitempty"`
	RemoteOut string   `json:"remote_output,omitempty"`
	Ms        int      `json:"ms"`
}

// ProbeFor returns the fixed, parameter-free stage-10 command per shell.
func ProbeFor(shell string) string {
	switch shell {
	case "powershell7":
		return `pwsh -NoProfile -Command "$PSVersionTable.PSVersion.ToString()"`
	case "powershell":
		return `powershell -NoProfile -Command "$PSVersionTable.PSVersion.ToString()"`
	case "cmd":
		return `cmd /c ver`
	default: // bash
		return `uname -srm`
	}
}

// ProbeForHost picks the fixed probe: Windows hosts use the pwsh version
// probe even when sshd's shell is cmd.exe (pwsh is invoked BY that shell).
func ProbeForHost(h *config.Host) string {
	if h.OS == "windows" && h.Shell == "cmd" {
		return ProbeFor("powershell7")
	}
	return ProbeFor(h.Shell)
}

// ClassifySsh maps a verbose ssh capture to a stage code. Ordering matters:
// host-key and kex markers precede any auth marker. Exit code 255 alone is
// never mapped to AUTH_FAILED.
func ClassifySsh(stderr string, exitCode int, stdout string) string {
	has := func(s string) bool { return strings.Contains(stderr, s) }
	if has("REMOTE HOST IDENTIFICATION HAS CHANGED") {
		return CodeHostKeyChanged
	}
	if has("Host key verification failed") {
		return CodeHostKeyUnknown
	}
	if has("kex_exchange_identification") {
		return CodeKexFailed
	}
	if has("Permission denied (publickey") {
		return CodeAuthFailed
	}
	if has("Authenticated to ") || has("Authentication succeeded (publickey)") {
		if exitCode == 0 && strings.TrimSpace(stdout) != "" {
			return CodeVerified
		}
		if has("shell request failed") || has("channel open failed") {
			return CodeShellFailed
		}
		return CodeCommandFailed
	}
	if has("Connection refused") {
		return CodePortClosed
	}
	if has("Connection timed out") || has("No route to host") ||
		has("Name or service not known") || has("Temporary failure in name resolution") {
		return CodeNetwork
	}
	return CodeCommandFailed
}

func (r *Result) add(stage, code string, ok bool, detail string, ms int) {
	r.Stages = append(r.Stages, Stage{Stage: stage, Code: code, OK: ok, Detail: detail, Ms: ms})
}

func timeoutFor(h *config.Host, def time.Duration) time.Duration {
	if h.TimeoutSeconds > 0 && time.Duration(h.TimeoutSeconds)*time.Second < def {
		return time.Duration(h.TimeoutSeconds) * time.Second
	}
	return def
}

func stageNameOf() string { return "auth/shell/command" }

// Run executes stages 0-10 for one host. With AllowAuth=false it stops
// after host-key comparison: auth stages are NOT_RUN, never attempted.
func Run(ctx context.Context, h *config.Host) Result {
	res := Result{Alias: h.Alias}
	start := time.Now()
	finish := func(code string) Result {
		res.Code = code
		res.Ms = int(time.Since(start).Milliseconds())
		return res
	}

	// Stage 0: configuration (record already schema-validated at load;
	// re-check identity reference existence when auth is allowed).
	t0 := time.Now()
	if h.AuthorizesAuth() {
		if _, err := os.Stat(h.IdentityFile); err != nil {
			res.add("config", CodeConfigInvalid, false, "identity_file not accessible", int(time.Since(t0).Milliseconds()))
			return finish(CodeConfigInvalid)
		}
	}
	res.add("config", CodeConfigInvalid, true, "schema ok", int(time.Since(t0).Milliseconds()))

	// Stage 1: authorization boundary.
	t0 = time.Now()
	if !h.AuthorizesAuth() {
		res.add("authorized", CodeNotAuthorized, false, "allow_auth=false or revoked/retired in inventory: connectivity stages only", int(time.Since(t0).Milliseconds()))
	} else {
		res.add("authorized", CodeNotAuthorized, true, "inventory authorizes diagnostics for this host", int(time.Since(t0).Milliseconds()))
	}

	// Stages 2-3: reachability + TCP.
	t0 = time.Now()
	dialTimeout := timeoutFor(h, 5*time.Second)
	addr := net.JoinHostPort(h.Hostname, fmt.Sprint(h.Port))
	dialCtx, dialCancel := context.WithTimeout(ctx, dialTimeout)
	defer dialCancel()
	dialer := net.Dialer{Timeout: dialTimeout}
	conn, err := dialer.DialContext(dialCtx, "tcp", addr)
	if err != nil {
		code := CodePortClosed
		msg := err.Error()
		if strings.Contains(msg, "no such host") || strings.Contains(msg, "Name or service not known") ||
			strings.Contains(msg, "i/o timeout") && !resolveOK(h.Hostname) {
			code = CodeNetwork
		}
		res.add("network", code, false, sanitize(msg), int(time.Since(t0).Milliseconds()))
		return finish(code)
	}
	res.add("network", CodeNetwork, true, "tcp connect ok", int(time.Since(t0).Milliseconds()))

	// Stage 4: banner (deadline bounded by both the stage timeout and ctx).
	t0 = time.Now()
	bannerDeadline := time.Now().Add(dialTimeout)
	if dl, ok := ctx.Deadline(); ok && dl.Before(bannerDeadline) {
		bannerDeadline = dl
	}
	_ = conn.SetReadDeadline(bannerDeadline)
	buf := make([]byte, 256)
	n, rerr := conn.Read(buf)
	_ = conn.Close()
	if rerr != nil || n == 0 || !strings.HasPrefix(string(buf[:n]), "SSH-") {
		detail := "no SSH banner"
		if rerr != nil {
			detail = sanitize(rerr.Error())
		}
		res.add("banner", CodeBannerFailed, false, detail, int(time.Since(t0).Milliseconds()))
		return finish(CodeBannerFailed)
	}
	res.Banner = sanitize(strings.TrimSpace(string(buf[:n])))
	res.add("banner", CodeBannerFailed, true, res.Banner, int(time.Since(t0).Milliseconds()))

	// Stages 5-7: kex + host key carry (native keyscan performs KEXINIT).
	t0 = time.Now()
	lines, fps, _ := transport.KeyscanOffered(ctx, h, timeoutFor(h, 8*time.Second))
	res.HostKeys = fps
	if len(fps) == 0 {
		res.add("kex/hostkey", CodeKexFailed, false, "no host key offered", int(time.Since(t0).Milliseconds()))
		return finish(CodeKexFailed)
	}
	code, detail := comparePins(h, fps)
	res.add("kex/hostkey", code, code == "HOST_KEY_MATCH", detail, int(time.Since(t0).Milliseconds()))
	if code != "HOST_KEY_MATCH" {
		return finish(code)
	}

	// Auth boundary: no authorized identity on file -> NOT_RUN.
	if !h.AuthorizesAuth() {
		res.add("auth", CodeNotRun, false, "NOT_RUN: no auth attempt without inventory authorization", 0)
		return finish(CodeNotRun)
	}

	// Stages 8-10: the single auth attempt runs the fixed probe.
	t0 = time.Now()
	capRes, pinErr := transport.RunPinnedSSHWithLines(ctx, h, lines, ProbeForHost(h), timeoutFor(h, 20*time.Second), true)
	if pinErr != nil {
		res.add(stageNameOf(), CodeHostKeyUnknown, false, pinErr.Error(), int(time.Since(t0).Milliseconds()))
		return finish(CodeHostKeyUnknown)
	}
	if ctx.Err() != nil {
		res.add(stageNameOf(), CodeCommandFailed, false, "cancelled: "+ctx.Err().Error(), int(time.Since(t0).Milliseconds()))
		return finish(CodeCommandFailed)
	}
	cls := ClassifySsh(capRes.Stderr, capRes.ExitCode, capRes.Stdout)
	stageName := "auth/shell/command"
	ok := cls == CodeVerified
	detail = fmt.Sprintf("exit=%d", capRes.ExitCode)
	res.add(stageName, cls, ok, detail, int(time.Since(t0).Milliseconds()))
	if !ok {
		return finish(cls)
	}
	res.RemoteOut = firstLine(capRes.Stdout)
	return finish(CodeVerified)
}

func resolveOK(host string) bool {
	if ip := net.ParseIP(host); ip != nil {
		return true
	}
	_, err := net.ResolveIPAddr("ip", host)
	return err == nil
}

// ComparePins is the exported pin comparison shared with trust inspect.
func ComparePins(h *config.Host, offered []string) (string, string) {
	return comparePins(h, offered)
}

func comparePins(h *config.Host, offered []string) (string, string) {
	return config.ComparePins(h, offered)
}

func firstLine(s string) string {
	s = strings.TrimSpace(s)
	if i := strings.IndexByte(s, '\n'); i >= 0 {
		return s[:i]
	}
	return s
}

// CheckPins verifies offered host keys against inventory pins (keyscan
// only, no auth). Exec/Test/Connect call this so the out-of-band pin is
// enforced on every path, not just doctor.
func CheckPins(ctx context.Context, h *config.Host) error {
	if len(h.HostKeys) == 0 {
		return fmt.Errorf("host %s: no pinned host keys in inventory, refusing authenticated operation", h.Alias)
	}
	fps, _ := transport.KeyscanFingerprints(ctx, h, 8*time.Second)
	if len(fps) == 0 {
		return fmt.Errorf("host %s: no host key offered (kex/network failure), refusing authenticated operation", h.Alias)
	}
	code, detail := comparePins(h, fps)
	if code != "HOST_KEY_MATCH" {
		return fmt.Errorf("host %s: %s (%s), refusing authenticated operation", h.Alias, code, detail)
	}
	return nil
}

func sanitize(s string) string {
	s = strings.Map(func(r rune) rune {
		if r == 0x1b || (r < 0x20 && r != '\t') || r == 0x7f {
			return -1
		}
		return r
	}, s)
	s = strings.TrimSpace(s)
	if len(s) > 160 {
		s = s[:160]
	}
	return s
}
