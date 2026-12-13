package tui

import (
	"context"
	"strings"
	"testing"

	tea "github.com/charmbracelet/bubbletea"
)

func key(s string) tea.KeyMsg {
	switch s {
	case "tab":
		return tea.KeyMsg{Type: tea.KeyTab}
	case "down":
		return tea.KeyMsg{Type: tea.KeyDown}
	case "up":
		return tea.KeyMsg{Type: tea.KeyUp}
	default:
		if len(s) == 1 {
			return tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{rune(s[0])}}
		}
		return tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune(s)}
	}
}

func TestNavigationAndSelection(t *testing.T) {
	m := New([]HostInfo{{Alias: "alpha", Authorized: true}, {Alias: "beta"}}, "/tmp/hosts.json")
	upd := func(mm *Model, k string) tea.Cmd {
		next, cmd := mm.Update(key(k))
		*mm = next.(Model)
		return cmd
	}
	upd(&m, "2") // hosts
	if m.scr != scrHosts {
		t.Fatalf("screen=%v want hosts", m.scr)
	}
	upd(&m, "j")
	if m.selectedHost() != "beta" {
		t.Fatalf("selected=%q want beta", m.selectedHost())
	}
	upd(&m, "k")
	if m.selectedHost() != "alpha" {
		t.Fatalf("selected=%q want alpha", m.selectedHost())
	}
	upd(&m, "tab") // detail
	if m.scr != scrDetail {
		t.Fatalf("screen=%v want detail", m.scr)
	}
	upd(&m, "9") // help
	if m.scr != scrHelp || !strings.Contains(m.View(), "never mutates") {
		t.Fatalf("help screen wrong: %q", m.View())
	}
}

func TestDoctorAsyncAndCancel(t *testing.T) {
	m := New([]HostInfo{{Alias: "alpha", Authorized: true}}, "/tmp/hosts.json")
	m.DoctorFn = func(ctx context.Context, alias string) (string, error) {
		<-ctx.Done()
		return "", ctx.Err()
	}
	next, cmd := m.Update(key("4"))
	m = next.(Model)
	next, cmd = m.Update(key("r"))
	m = next.(Model)
	if cmd == nil {
		t.Fatal("doctor run must return a Cmd")
	}
	if !m.doctorRun {
		t.Fatal("doctorRun not set")
	}
	// cancel via 'c', then drive the Cmd to completion synchronously
	next, _ = m.Update(key("c"))
	m = next.(Model)
	msg := cmd()
	next, _ = m.Update(msg)
	m = next.(Model)
	if m.doctorRun {
		t.Fatal("doctor still running after cancel")
	}
	if !strings.Contains(m.View(), "context canceled") {
		t.Fatalf("view missing cancel error: %q", m.View())
	}
}

func TestDashboardCountsAuthorizedOnly(t *testing.T) {
	m := New([]HostInfo{{Alias: "a", Authorized: true}, {Alias: "b"}}, "/tmp/hosts.json")
	if v := m.View(); !strings.Contains(v, "authorized for auth: 1") {
		t.Fatalf("dashboard must count authorized hosts only: %q", v)
	}
}

func TestHelpScrollBeyondEndNoPanic(t *testing.T) {
	m := New([]HostInfo{{Alias: "alpha", Authorized: true}}, "/tmp/hosts.json")
	next, _ := m.Update(key("9"))
	m = next.(Model)
	for i := 0; i < 20; i++ {
		next, _ = m.Update(key("j"))
		m = next.(Model)
		_ = m.View() // must not panic with helpOff past the last line
	}
}

func TestTestScreenRunsAsync(t *testing.T) {
	m := New([]HostInfo{{Alias: "alpha", Authorized: true}}, "/tmp/hosts.json")
	m.TestFn = func(ctx context.Context, alias string) (string, error) {
		return "alpha: exit=0", nil
	}
	next, _ := m.Update(key("6"))
	m = next.(Model)
	next, cmd := m.Update(key("r"))
	m = next.(Model)
	if cmd == nil || !m.testRun {
		t.Fatal("test run must be async via Cmd")
	}
	next, _ = m.Update(cmd())
	m = next.(Model)
	if !strings.Contains(m.View(), "alpha: exit=0") {
		t.Fatalf("test result not shown: %q", m.View())
	}
}

func TestKeysRunAsync(t *testing.T) {
	m := New([]HostInfo{{Alias: "alpha", Authorized: true}}, "/tmp/hosts.json")
	m.KeysFn = func() (string, error) { return "alpha: present=true fingerprint=SHA256:x", nil }
	next, _ := m.Update(key("5"))
	m = next.(Model)
	next, cmd := m.Update(key("r"))
	m = next.(Model)
	if cmd == nil || !m.keysRun {
		t.Fatal("keys run must be async via Cmd")
	}
	next, _ = m.Update(cmd())
	m = next.(Model)
	if !strings.Contains(m.View(), "fingerprint=SHA256:x") {
		t.Fatalf("keys result not shown: %q", m.View())
	}
}

func TestStaleDoctorResultDropped(t *testing.T) {
	m := New([]HostInfo{{Alias: "alpha", Authorized: true}, {Alias: "beta", Authorized: true}}, "/tmp/hosts.json")
	m.DoctorFn = func(ctx context.Context, alias string) (string, error) {
		return alias + ": VERIFIED", nil
	}
	next, _ := m.Update(key("4"))
	m = next.(Model)
	next, cmd := m.Update(key("r"))
	m = next.(Model)
	msg := cmd()   // doctor for alpha completes...
	m.selected = 1 // ...but user selected beta meanwhile
	next, _ = m.Update(msg)
	m = next.(Model)
	if strings.Contains(m.View(), "alpha: VERIFIED") {
		t.Fatalf("stale alpha result shown for beta selection: %q", m.View())
	}
	if m.doctorRun {
		t.Fatal("discarded stale result must clear doctorRun so a new run can start")
	}
}

func TestSmallTerminalGuard(t *testing.T) {
	m := New([]HostInfo{{Alias: "a"}}, "/tmp/hosts.json")
	next, _ := m.Update(tea.WindowSizeMsg{Width: 30, Height: 10})
	m = next.(Model)
	if v := m.View(); !strings.Contains(v, "terminal too small") {
		t.Fatalf("small terminal guard missing: %q", v)
	}
}

func TestDoctorSuccessAndDisabledProvision(t *testing.T) {
	m := New([]HostInfo{{Alias: "alpha", Authorized: true}}, "/tmp/hosts.json")
	m.DoctorFn = func(ctx context.Context, alias string) (string, error) { return "alpha: VERIFIED", nil }
	m.PlanFn = func(alias string) (string, error) { return "plan for " + alias, nil }
	next, _ := m.Update(key("4"))
	m = next.(Model)
	next, cmd := m.Update(key("r"))
	m = next.(Model)
	next, _ = m.Update(cmd())
	m = next.(Model)
	if !strings.Contains(m.View(), "alpha: VERIFIED") {
		t.Fatalf("doctor result not shown: %q", m.View())
	}
	next, _ = m.Update(key("8"))
	m = next.(Model)
	if !strings.Contains(m.View(), "DISABLED") {
		t.Fatalf("provision screen must show disabled apply: %q", m.View())
	}
	next, _ = m.Update(key("r"))
	m = next.(Model)
	if !strings.Contains(m.View(), "plan for alpha") {
		t.Fatalf("plan not shown: %q", m.View())
	}
}
