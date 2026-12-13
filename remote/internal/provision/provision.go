// Package provision plans and inspects OpenSSH server provisioning.
// v1 is read-only: Inspect runs fixed probes on an authorized host,
// Plan prints the steps an operator would run locally. Apply is
// deliberately disabled and returns an explicit error.
package provision

import (
	"context"
	"fmt"
	"strings"

	"setupai-remote/internal/config"
	"setupai-remote/internal/executor"
)

func planWindows() string {
	return strings.Join([]string{
		"1. Verify OpenSSH Server capability/service: Get-WindowsCapability -Online | findstr OpenSSH; Get-Service sshd",
		"2. Effective config (after any edit, restart sshd): C:\\Windows\\System32\\OpenSSH\\sshd.exe -T -C user=<user>,host=<host>,addr=<peer>",
		"3. Authorized keys file depends on group membership (Microsoft docs):",
		"   - Administrators group: %ProgramData%\\ssh\\administrators_authorized_keys",
		"     ACL must be SYSTEM:F and BUILTIN\\Administrators:F only:",
		"     icacls C:\\ProgramData\\ssh\\administrators_authorized_keys /inheritance:r /grant \"Administrators:F\" /grant \"SYSTEM:F\"",
		"   - Standard user: %USERPROFILE%\\.ssh\\authorized_keys, owner-only ACL (icacls /inheritance:r /grant:r \"%USERNAME%:F\")",
		"4. sshd_config: PubkeyAuthentication yes; AllowUsers <dedicated-user>; PasswordAuthentication no only AFTER a verified key login + recovery path",
		"5. Firewall: keep/create the OpenSSH-Server-In-TCP rule scoped to LAN/Tailscale addresses; do not widen",
		"6. Restart-Service sshd, then verify from the client with `remote doctor <host>`",
	}, "\n")
}

func planLinux() string {
	return strings.Join([]string{
		"1. Verify service: systemctl status ssh (or sshd)",
		"2. Effective config: sshd -T -C user=<user>,host=<host>,addr=<peer>",
		"3. Authorized keys: ~/.ssh/authorized_keys with mode 600, ~/.ssh mode 700, owned by the login user",
		"4. sshd_config: PubkeyAuthentication yes; AllowUsers <dedicated-user>; PasswordAuthentication no only AFTER a verified key login + recovery path",
		"5. Firewall: ufw/nftables rule for the ssh port scoped to LAN/Tailscale sources only; preserve existing rules",
		"6. systemctl reload ssh, then verify from the client with `remote doctor <host>`",
	}, "\n")
}

// Plan returns the operator-run steps for the host OS. It runs nothing.
func Plan(h *config.Host) string {
	if h.OS == "windows" {
		return planWindows()
	}
	return planLinux()
}

// Inspect runs fixed read-only probes on an authorized host. Probes are
// compile-time constant remote strings (never user input); any non-zero
// probe exit is reported in the output and returned as an error.
func Inspect(ctx context.Context, h *config.Host) (string, error) {
	if !h.VerifiedAuth() {
		return "", fmt.Errorf("host %s: not verified (allow_auth/state), inspect NOT_RUN — run `remote doctor %s` first", h.Alias, h.Alias)
	}
	var probes []string
	switch h.Shell {
	case "powershell7", "powershell":
		probes = []string{"(Get-Service sshd -ErrorAction Stop).Status", "whoami", "hostname"}
	case "cmd":
		probes = []string{"whoami", "hostname"}
	default:
		probes = []string{"whoami", "hostname", "systemctl is-active ssh || systemctl is-active sshd"}
	}
	var b strings.Builder
	failed := false
	for _, probe := range probes {
		r, err := executor.ExecRemoteString(ctx, h, probe, 0)
		if err != nil {
			return b.String(), err
		}
		fmt.Fprintf(&b, "$ %s\nexit=%d\n%s\n", probe, r.ExitCode, strings.TrimSpace(r.Stdout))
		if r.ExitCode != 0 {
			failed = true
		}
	}
	if failed {
		return b.String(), fmt.Errorf("host %s: one or more inspect probes failed (see output)", h.Alias)
	}
	return b.String(), nil
}

// Apply is intentionally unimplemented in v1.
func Apply(h *config.Host) error {
	return fmt.Errorf("provision apply disabled in v1: run `remote provision %s --plan` locally with administrator authorization, then verify with `remote doctor %s`", h.Alias, h.Alias)
}
