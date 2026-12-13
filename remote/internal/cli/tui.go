package cli

import (
	"context"
	"fmt"
	"io"
	"strings"

	"setupai-remote/internal/config"
	"setupai-remote/internal/doctor"
	"setupai-remote/internal/executor"
	"setupai-remote/internal/provision"
	"setupai-remote/internal/tui"
)

func runTUI(ctx context.Context, w io.Writer) int {
	inv, loadErr := config.Load()
	var hosts []config.Host
	var infos []tui.HostInfo
	if loadErr == nil {
		hosts = inv.Hosts
		for _, h := range hosts {
			infos = append(infos, tui.HostInfo{Alias: h.Alias, Authorized: h.AuthorizesAuth()})
		}
	}
	find := func(alias string) *config.Host {
		for i := range hosts {
			if hosts[i].Alias == alias {
				return &hosts[i]
			}
		}
		return nil
	}
	m := tui.New(infos, config.Path())
	m.DoctorFn = func(ctx context.Context, alias string) (string, error) {
		if loadErr != nil {
			return "", fmt.Errorf("inventory: %w", loadErr)
		}
		h := find(alias)
		if h == nil {
			return "", fmt.Errorf("host not in inventory: %s", alias)
		}
		// doctor.Run itself stops before any auth attempt when the host
		// does not authorize it (NOT_RUN), mirroring the CLI pipeline.
		r := doctor.Run(ctx, h)
		line := fmt.Sprintf("%s: %s", r.Alias, r.Code)
		if r.RemoteOut != "" {
			line += " remote=" + r.RemoteOut
		}
		return line, nil
	}
	m.KeysFn = func() (string, error) {
		var b strings.Builder
		for _, h := range hosts {
			if h.IdentityFile == "" {
				continue
			}
			if fp, ok := keyFingerprint(ctx, h.IdentityFile); ok {
				fmt.Fprintf(&b, "%s: present=true fingerprint=%s\n", h.Alias, fp)
			} else {
				fmt.Fprintf(&b, "%s: present=false (no readable public key)\n", h.Alias)
			}
		}
		if b.Len() == 0 {
			return "(no hosts with identity files)", nil
		}
		return b.String(), nil
	}
	m.TestFn = func(fnCtx context.Context, alias string) (string, error) {
		h := find(alias)
		if h == nil {
			return "", fmt.Errorf("host not in inventory: %s", alias)
		}
		r, err := executor.Test(fnCtx, h)
		if err != nil {
			return "", err
		}
		return fmt.Sprintf("%s: exit=%d out=%q", h.Alias, r.ExitCode, r.Stdout), nil
	}
	m.PlanFn = func(alias string) (string, error) {
		h := find(alias)
		if h == nil {
			return "", fmt.Errorf("host not in inventory: %s", alias)
		}
		return provision.Plan(h), nil
	}
	if err := tui.Run(m); err != nil {
		fmt.Fprintln(w, err)
		return 4
	}
	return 0
}
