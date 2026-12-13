// Package cli is the shared service layer behind both the terminal
// commands and the Bubble Tea TUI (same pattern as gentle-ai: app routes,
// cli serves, tui views injected funcs).
package cli

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strings"
	"time"

	"setupai-remote/internal/config"
	"setupai-remote/internal/doctor"
	"setupai-remote/internal/executor"
	"setupai-remote/internal/provision"
	"setupai-remote/internal/transport"
)

// Version is injectable at build time via -ldflags "-X setupai-remote/internal/cli.Version=X.Y.Z+<sha>" (no spaces: ldflags splits on them).
var Version = "0.1.0"

type command struct {
	path string
	desc string
}

var Commands = []command{
	{"version", "print version"},
	{"hosts list", "list authorized hosts from inventory"},
	{"hosts show HOST", "show one inventory record (no secrets exist to show)"},
	{"config check", "validate inventory schema (secret-free)"},
	{"doctor [HOST|--all]", "staged SSH diagnosis; codes CONFIG_INVALID..VERIFIED/NOT_RUN"},
	{"trust inspect HOST", "compare offered host keys against inventory pins"},
	{"keys status", "public fingerprints of referenced client keys + agent"},
	{"connect HOST", "interactive ssh session (authorized hosts only)"},
	{"exec HOST -- CMD...", "run CMD on HOST, exit code preserved"},
	{"test HOST|--all", "fixed per-shell probe on authorized hosts"},
	{"provision HOST --plan|--inspect|--apply", "OpenSSH provisioning plan/inspect (apply disabled in v1)"},
	{"tui", "Bubble Tea interface over this same service layer"},
}

func HelpText() string {
	var b strings.Builder
	b.WriteString("remote — secure SSH access management (native OpenSSH transport)\n\nUsage: remote <command> [args] [--json]\n\nCommands:\n")
	for _, c := range Commands {
		fmt.Fprintf(&b, "  %-34s %s\n", c.path, c.desc)
	}
	b.WriteString("\nExit codes: 0 ok, 2 usage/config, 3 refused/not-authorized, 4 remote failure\n")
	return b.String()
}

// stripJSON removes the global --json flag, but only before a `--`
// separator: everything after `--` belongs to the remote command
// (e.g. `exec HOST -- echo --json` must preserve the remote argument).
func stripJSON(args []string) ([]string, bool) {
	limit := len(args)
	for i, a := range args {
		if a == "--" {
			limit = i
			break
		}
	}
	out := make([]string, 0, len(args))
	js := false
	for i, a := range args {
		if i < limit && a == "--json" {
			js = true
			continue
		}
		out = append(out, a)
	}
	return out, js
}

func emitJSON(w io.Writer, v interface{}) int {
	data, _ := json.MarshalIndent(v, "", "  ")
	fmt.Fprintln(w, string(data))
	return 0
}

func fail(w io.Writer, js bool, code int, msg string) int {
	if js {
		emitJSON(w, map[string]string{"error": msg})
	} else {
		fmt.Fprintln(w, msg)
	}
	return code
}

// Run dispatches one invocation. Returns the process exit code.
func Run(args []string, stdout, stderr io.Writer) int {
	args, js := stripJSON(args)
	if len(args) == 0 {
		fmt.Fprint(stdout, HelpText())
		return 2
	}
	ctx := context.Background()
	switch args[0] {
	case "version", "--version", "-version":
		if js {
			return emitJSON(stdout, map[string]string{"version": "remote " + Version})
		}
		fmt.Fprintln(stdout, "remote "+Version)
		return 0
	case "help", "--help", "-h":
		fmt.Fprint(stdout, HelpText())
		return 0
	case "hosts":
		return runHosts(args[1:], js, stdout)
	case "config":
		return runConfig(args[1:], js, stdout)
	case "doctor":
		return runDoctor(ctx, args[1:], js, stdout)
	case "trust":
		return runTrust(ctx, args[1:], js, stdout)
	case "keys":
		return runKeys(ctx, args[1:], js, stdout)
	case "connect":
		if js {
			return fail(stdout, js, 2, "connect is interactive and does not support --json")
		}
		return runConnect(ctx, args[1:], stdout)
	case "exec":
		return runExec(ctx, args[1:], js, stdout)
	case "test":
		return runTest(ctx, args[1:], js, stdout)
	case "provision":
		return runProvision(ctx, args[1:], js, stdout)
	case "tui":
		if js {
			return fail(stdout, js, 2, "tui is interactive and does not support --json")
		}
		return runTUI(ctx, stdout)
	default:
		fmt.Fprintf(stderr, "unknown command %q\n", args[0])
		return 2
	}
}

func loadInv(js bool, w io.Writer) (*config.Inventory, int) {
	inv, err := config.Load()
	if err != nil {
		return nil, fail(w, js, 2, err.Error())
	}
	return inv, 0
}

func runHosts(args []string, js bool, w io.Writer) int {
	if len(args) == 0 {
		return fail(w, js, 2, "hosts: expected list|show")
	}
	inv, code := loadInv(js, w)
	if inv == nil {
		return code
	}
	switch args[0] {
	case "list":
		if js {
			return emitJSON(w, inv.Hosts)
		}
		for _, h := range inv.Hosts {
			fmt.Fprintf(w, "%-24s %-20s %s@%s:%d zone=%s auth=%v state=%s\n",
				h.Alias, h.OS, h.User, h.Hostname, h.Port, h.TrustZone, h.AllowAuth, h.State)
		}
		return 0
	case "show":
		if len(args) < 2 {
			return fail(w, js, 2, "hosts show: HOST required")
		}
		h, ok := inv.Find(args[1])
		if !ok {
			return fail(w, js, 3, "host not in inventory: "+args[1])
		}
		if js {
			return emitJSON(w, h)
		}
		fmt.Fprintf(w, "alias=%s host=%s:%d user=%s os=%s shell=%s zone=%s state=%s allow_auth=%v identity=%s pins=%d\n",
			h.Alias, h.Hostname, h.Port, h.User, h.OS, h.Shell, h.TrustZone, h.State, h.AllowAuth, h.IdentityFile, len(h.HostKeys))
		return 0
	default:
		return fail(w, js, 2, "hosts: unknown subcommand "+args[0])
	}
}

func runConfig(args []string, js bool, w io.Writer) int {
	if len(args) == 0 || args[0] != "check" {
		return fail(w, js, 2, "config: expected check")
	}
	inv, code := loadInv(js, w)
	if inv == nil {
		return code
	}
	if js {
		return emitJSON(w, map[string]interface{}{"valid": true, "hosts": len(inv.Hosts), "path": config.Path()})
	}
	fmt.Fprintf(w, "inventory OK: %s (%d hosts, secret-free schema)\n", config.Path(), len(inv.Hosts))
	return 0
}

func runDoctor(ctx context.Context, args []string, js bool, w io.Writer) int {
	inv, code := loadInv(js, w)
	if inv == nil {
		return code
	}
	var hosts []config.Host
	all := len(args) == 0 || (len(args) > 0 && args[0] == "--all")
	if all {
		hosts = inv.Hosts
	} else {
		h, ok := inv.Find(args[0])
		if !ok {
			return fail(w, js, 3, "host not in inventory: "+args[0])
		}
		hosts = []config.Host{*h}
	}
	results := []doctor.Result{}
	worst := 0
	for i := range hosts {
		r := doctor.Run(ctx, &hosts[i])
		results = append(results, r)
		if r.Code != doctor.CodeVerified && worst == 0 {
			worst = 4
		}
	}
	if js {
		if all {
			emitJSON(w, results)
		} else {
			emitJSON(w, results[0])
		}
		return worst
	}
	for _, r := range results {
		fmt.Fprintf(w, "%s: %s", r.Alias, r.Code)
		if r.Banner != "" {
			fmt.Fprintf(w, " [%s]", r.Banner)
		}
		if r.RemoteOut != "" {
			fmt.Fprintf(w, " remote=%s", r.RemoteOut)
		}
		fmt.Fprintln(w)
		for _, s := range r.Stages {
			mark := "ok"
			if !s.OK {
				mark = "STOP"
			}
			if s.Detail != "" {
				fmt.Fprintf(w, "  [%s] %s %s (%dms) %s\n", mark, s.Stage, s.Code, s.Ms, s.Detail)
			} else {
				fmt.Fprintf(w, "  [%s] %s %s (%dms)\n", mark, s.Stage, s.Code, s.Ms)
			}
		}
	}
	return worst
}

func runTrust(ctx context.Context, args []string, js bool, w io.Writer) int {
	if len(args) < 2 || args[0] != "inspect" {
		return fail(w, js, 2, "trust: expected inspect HOST")
	}
	inv, code := loadInv(js, w)
	if inv == nil {
		return code
	}
	h, ok := inv.Find(args[1])
	if !ok {
		return fail(w, js, 3, "host not in inventory: "+args[1])
	}
	fps, capRes := transport.KeyscanFingerprints(ctx, h, 8*time.Second)
	verdict := "UNKNOWN"
	if len(fps) == 0 {
		verdict = doctor.CodeKexFailed
	} else {
		code, _ := doctor.ComparePins(h, fps)
		if code == "HOST_KEY_MATCH" {
			verdict = "MATCH"
		} else {
			verdict = code
		}
	}
	out := map[string]interface{}{"alias": h.Alias, "verdict": verdict, "offered": fps, "pinned": h.HostKeys, "keyscan_exit": capRes.ExitCode}
	if js {
		emitJSON(w, out)
	} else {
		fmt.Fprintf(w, "%s: %s\n", h.Alias, verdict)
		for _, f := range fps {
			fmt.Fprintf(w, "  offered %s\n", f)
		}
	}
	if verdict == "MATCH" {
		return 0
	}
	return 4
}

// keyFingerprint returns the SHA256 fingerprint of <identity_file>.pub via
// ssh-keygen -lf, or ("", false) when the public key is missing/unreadable.
// Shared by `keys status` and the TUI trust screen so both show identical data.
func keyFingerprint(ctx context.Context, identityFile string) (string, bool) {
	if identityFile == "" {
		return "", false
	}
	pub := identityFile + ".pub"
	if _, err := os.Stat(pub); err != nil {
		return "", false
	}
	c := transport.Run(ctx, "ssh-keygen", []string{"-lf", pub}, 10*time.Second, 4096)
	fields := strings.Fields(c.Stdout)
	if len(fields) >= 2 {
		return fields[1], true
	}
	return "", false
}

func runKeys(ctx context.Context, args []string, js bool, w io.Writer) int {
	if len(args) == 0 || args[0] != "status" {
		return fail(w, js, 2, "keys: expected status")
	}
	inv, code := loadInv(js, w)
	if inv == nil {
		return code
	}
	type keyInfo struct {
		Alias       string `json:"alias"`
		Fingerprint string `json:"fingerprint,omitempty"`
		Present     bool   `json:"present"`
	}
	var infos []keyInfo
	for _, h := range inv.Hosts {
		if h.IdentityFile == "" {
			continue
		}
		info := keyInfo{Alias: h.Alias}
		if fp, ok := keyFingerprint(ctx, h.IdentityFile); ok {
			info.Fingerprint = fp
			info.Present = true
		}
		infos = append(infos, info)
	}
	agent := ""
	if sock := os.Getenv("SSH_AUTH_SOCK"); sock != "" {
		c := transport.Run(ctx, "ssh-add", []string{"-l"}, 10*time.Second, 4096)
		agent = strings.TrimSpace(firstLine(c.Stdout))
		if agent == "" {
			agent = "agent present, no identities or unavailable"
		}
	}
	if js {
		return emitJSON(w, map[string]interface{}{"keys": infos, "agent": agent})
	}
	for _, i := range infos {
		fmt.Fprintf(w, "%s: present=%v fingerprint=%s\n", i.Alias, i.Present, i.Fingerprint)
	}
	if agent != "" {
		fmt.Fprintf(w, "agent: %s\n", agent)
	}
	return 0
}

func runConnect(ctx context.Context, args []string, w io.Writer) int {
	if len(args) < 1 {
		return fail(w, false, 2, "connect: HOST required")
	}
	inv, code := loadInv(false, w)
	if inv == nil {
		return code
	}
	h, ok := inv.Find(args[0])
	if !ok {
		return fail(w, false, 3, "host not in inventory: "+args[0])
	}
	if !h.VerifiedAuth() {
		return fail(w, false, 3, "host not verified for interactive connect (allow_auth/state) — run `remote doctor "+h.Alias+"` first")
	}
	khPath, cleanup, err := transport.PinnedKnownHostsFile(ctx, h)
	if err != nil {
		return fail(w, false, 3, err.Error())
	}
	defer cleanup()
	cmdArgs := append(transport.AuthArgsKH(h, khPath), transport.Target(h))
	cmd := exec.CommandContext(ctx, transport.SSHBin(), cmdArgs...)
	cmd.Stdin = os.Stdin
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	cmd.Env = scrubEnv(os.Environ())
	if err := cmd.Run(); err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			return ee.ExitCode()
		}
		return 4
	}
	return 0
}

func runExec(ctx context.Context, args []string, js bool, w io.Writer) int {
	sep := -1
	for i, a := range args {
		if a == "--" {
			sep = i
			break
		}
	}
	if sep < 1 || sep+1 >= len(args) {
		return fail(w, js, 2, "exec: expected exec HOST -- CMD...")
	}
	inv, code := loadInv(js, w)
	if inv == nil {
		return code
	}
	h, ok := inv.Find(args[0])
	if !ok {
		return fail(w, js, 3, "host not in inventory: "+args[0])
	}
	r, err := executor.Exec(ctx, h, args[sep+1:], 0)
	if err != nil {
		return fail(w, js, 3, err.Error())
	}
	if js {
		emitJSON(w, r)
	} else {
		fmt.Fprint(w, r.Stdout)
		fmt.Fprint(w, r.Stderr)
	}
	return exitOr(r.ExitCode, w)
}

func runTest(ctx context.Context, args []string, js bool, w io.Writer) int {
	inv, code := loadInv(js, w)
	if inv == nil {
		return code
	}
	var hosts []config.Host
	single := len(args) > 0 && args[0] != "--all"
	if single {
		h, ok := inv.Find(args[0])
		if !ok {
			return fail(w, js, 3, "host not in inventory: "+args[0])
		}
		hosts = []config.Host{*h}
	} else {
		hosts = inv.Hosts
	}
	type entry struct {
		Alias    string `json:"alias"`
		ExitCode int    `json:"exit_code"`
		Stdout   string `json:"stdout,omitempty"`
		Error    string `json:"error,omitempty"`
	}
	results := []entry{}
	worst := 0 // severity: 0 ok < 3 refused < 4 remote failure (order-independent)
	for i := range hosts {
		r, err := executor.Test(ctx, &hosts[i])
		if err != nil {
			results = append(results, entry{Alias: hosts[i].Alias, ExitCode: 3, Error: err.Error()})
			if worst < 3 {
				worst = 3
			}
			continue
		}
		results = append(results, entry{Alias: hosts[i].Alias, ExitCode: r.ExitCode, Stdout: strings.TrimSpace(r.Stdout)})
		if r.ExitCode != 0 {
			worst = 4
		}
	}
	if js {
		if single {
			emitJSON(w, results[0])
		} else {
			emitJSON(w, results)
		}
		return worst
	}
	for _, r := range results {
		if r.Error != "" {
			fmt.Fprintf(w, "%s: NOT_RUN %s\n", r.Alias, r.Error)
		} else {
			fmt.Fprintf(w, "%s: exit=%d %s\n", r.Alias, r.ExitCode, firstLine(r.Stdout))
		}
	}
	return worst
}

func runProvision(ctx context.Context, args []string, js bool, w io.Writer) int {
	if len(args) < 1 {
		return fail(w, js, 2, "provision: HOST required")
	}
	inv, code := loadInv(js, w)
	if inv == nil {
		return code
	}
	h, ok := inv.Find(args[0])
	if !ok {
		return fail(w, js, 3, "host not in inventory: "+args[0])
	}
	mode := ""
	if len(args) > 1 {
		mode = args[1]
	}
	switch mode {
	case "--plan":
		if js {
			_ = emitJSON(w, map[string]any{"alias": h.Alias, "os": h.OS, "plan": provision.Plan(h)})
		} else {
			fmt.Fprintln(w, provision.Plan(h))
		}
		return 0
	case "--inspect":
		out, err := provision.Inspect(ctx, h)
		if js {
			if err != nil {
				_ = emitJSON(w, map[string]string{"error": err.Error()})
			} else {
				_ = emitJSON(w, map[string]any{"alias": h.Alias, "output": out})
			}
			if err != nil {
				if out == "" {
					return 3
				}
				return 4
			}
			return 0
		}
		fmt.Fprint(w, out)
		if err != nil {
			if out == "" {
				return fail(w, js, 3, err.Error())
			}
			fmt.Fprintln(w, err.Error())
			return 4
		}
		return 0
	case "--apply":
		return fail(w, js, 3, provision.Apply(h).Error())
	default:
		return fail(w, js, 2, "provision: expected --plan|--inspect|--apply")
	}
}

func scrubEnv(env []string) []string {
	out := make([]string, 0, len(env))
	for _, e := range env {
		if strings.HasPrefix(e, "SSH_ASKPASS=") || strings.HasPrefix(e, "SSH_ASKPASS_REQUIRE=") {
			continue
		}
		out = append(out, e)
	}
	return out
}

func exitOr(remoteExit int, w io.Writer) int {
	if remoteExit == 0 {
		return 0
	}
	if remoteExit < 0 {
		return 4
	}
	return remoteExit
}

func firstLine(s string) string {
	s = strings.TrimSpace(s)
	if i := strings.IndexByte(s, '\n'); i >= 0 {
		return s[:i]
	}
	return s
}
