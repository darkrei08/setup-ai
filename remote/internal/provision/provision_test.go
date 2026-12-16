package provision

import (
	"strings"
	"testing"

	"setupai-remote/internal/config"
)

func TestPlanWindowsAdminFork(t *testing.T) {
	h := &config.Host{Alias: "w1", OS: "windows", Shell: "powershell7"}
	plan := Plan(h)
	for _, want := range []string{"administrators_authorized_keys", "icacls", "/inheritance:r", "Restart-Service sshd"} {
		if !strings.Contains(plan, want) {
			t.Fatalf("windows plan missing %q", want)
		}
	}
}

func TestPlanLinux(t *testing.T) {
	h := &config.Host{Alias: "l1", OS: "linux", Shell: "bash"}
	plan := Plan(h)
	for _, want := range []string{"systemctl", "authorized_keys", "600"} {
		if !strings.Contains(plan, want) {
			t.Fatalf("linux plan missing %q", want)
		}
	}
}

func TestApplyDisabled(t *testing.T) {
	h := &config.Host{Alias: "w1", OS: "windows"}
	err := Apply(h)
	if err == nil || !strings.Contains(err.Error(), "disabled") {
		t.Fatalf("apply err=%v", err)
	}
}
