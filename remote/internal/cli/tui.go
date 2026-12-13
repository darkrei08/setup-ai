package cli

import (
	"context"
	"fmt"
	"io"

	"setupai-remote/internal/config"
	"setupai-remote/internal/doctor"
	"setupai-remote/internal/tui"
)

func runTUI(ctx context.Context, w io.Writer) int {
	inv, loadErr := config.Load()
	var hosts []config.Host
	if loadErr == nil {
		hosts = inv.Hosts
	}
	doctorFn := func() (string, error) {
		if loadErr != nil {
			return "", fmt.Errorf("inventory: %w", loadErr)
		}
		for i := range hosts {
			if hosts[i].AuthorizesAuth() {
				r := doctor.Run(ctx, &hosts[i])
				line := fmt.Sprintf("%s: %s", r.Alias, r.Code)
				if r.RemoteOut != "" {
					line += " remote=" + r.RemoteOut
				}
				return line, nil
			}
		}
		return "", fmt.Errorf("no authorized host in inventory (allow_auth=false everywhere)")
	}
	if err := tui.Run(tui.New(hosts, doctorFn)); err != nil {
		fmt.Fprintln(w, err)
		return 4
	}
	return 0
}
