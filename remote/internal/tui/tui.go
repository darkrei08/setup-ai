// Package tui renders the Bubble Tea interface. Views hold no business
// logic: every operation is delegated to injected functions that the CLI
// wires to the same services used by the command line.
package tui

import (
	"context"
	"fmt"
	"os"
	"strings"

	"github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
)

type screen int

const (
	scrDashboard screen = iota
	scrHosts
	scrDetail
	scrDoctor
	scrTrust
	scrTest
	scrConfig
	scrProvision
	scrHelp
)

type doctorMsg struct {
	line  string
	err   error
	op    int
	alias string
}

type testMsg struct {
	line  string
	err   error
	op    int
	alias string
}

type keysMsg struct {
	line string
	err  error
	op   int
}

// HostInfo is one inventory row as the TUI sees it: alias plus whether the
// inventory authorizes authentication for it (allow_auth). The dashboard
// counts authorized hosts only, so the authorization boundary is never
// overstated.
type HostInfo struct {
	Alias      string
	Authorized bool
}

// Model is the Bubble Tea model. DoctorFn runs as a tea.Cmd with a
// cancellable context so a hung SSH attempt never freezes the UI.
type Model struct {
	Hosts         []HostInfo
	InventoryPath string
	DoctorFn      func(ctx context.Context, alias string) (string, error)
	KeysFn        func() (string, error)
	TestFn        func(ctx context.Context, alias string) (string, error)
	PlanFn        func(alias string) (string, error)

	selected     int
	scr          screen
	width        int
	height       int
	doctorLine   string
	doctorErr    string
	keysLine     string
	testLine     string
	planLine     string
	doctorRun    bool
	doctorCancel context.CancelFunc
	doctorOp     int
	testRun      bool
	testCancel   context.CancelFunc
	testOp       int
	keysRun      bool
	keysOp       int
	helpOff      int
}

func New(hosts []HostInfo, inventoryPath string) Model {
	return Model{Hosts: hosts, InventoryPath: inventoryPath, scr: scrDashboard, width: 80, height: 24}
}

func (m Model) Init() tea.Cmd { return nil }

// Run starts the Bubble Tea program.
func Run(m Model) error {
	_, err := tea.NewProgram(m).Run()
	return err
}

func (m *Model) selectedHost() string {
	if len(m.Hosts) == 0 || m.selected >= len(m.Hosts) {
		return ""
	}
	return m.Hosts[m.selected].Alias
}

func (m Model) authorizedCount() int {
	n := 0
	for _, h := range m.Hosts {
		if h.Authorized {
			n++
		}
	}
	return n
}

func (m Model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.KeyMsg:
		switch msg.String() {
		case "ctrl+c", "q":
			if m.doctorCancel != nil {
				m.doctorCancel()
			}
			if m.testCancel != nil {
				m.testCancel()
			}
			return m, tea.Quit
		case "tab":
			m.scr = (m.scr + 1) % 9
		case "1", "2", "3", "4", "5", "6", "7", "8", "9":
			m.scr = screen(msg.String()[0] - '1')
		case "j", "down":
			if (m.scr == scrHosts || m.scr == scrDetail) && m.selected < len(m.Hosts)-1 {
				m.selected++
			} else if m.scr == scrHelp && m.helpOff < 7 {
				m.helpOff++
			}
		case "k", "up":
			if (m.scr == scrHosts || m.scr == scrDetail) && m.selected > 0 {
				m.selected--
			} else if m.scr == scrHelp && m.helpOff > 0 {
				m.helpOff--
			}
		case "r":
			switch m.scr {
			case scrDoctor:
				if m.DoctorFn != nil && !m.doctorRun {
					ctx, cancel := context.WithCancel(context.Background())
					m.doctorCancel = cancel
					m.doctorRun = true
					m.doctorOp++
					m.doctorLine, m.doctorErr = "running doctor...", ""
					fn := m.DoctorFn
					alias := m.selectedHost()
					op := m.doctorOp
					return m, func() tea.Msg {
						line, err := fn(ctx, alias)
						return doctorMsg{line: line, err: err, op: op, alias: alias}
					}
				}
			case scrTrust:
				if m.KeysFn != nil && !m.keysRun {
					m.keysRun = true
					m.keysOp++
					m.keysLine = "loading key status..."
					fn := m.KeysFn
					op := m.keysOp
					return m, func() tea.Msg {
						line, err := fn()
						return keysMsg{line: line, err: err, op: op}
					}
				}
			case scrTest:
				if m.TestFn != nil && !m.testRun {
					ctx, cancel := context.WithCancel(context.Background())
					m.testCancel = cancel
					m.testRun = true
					m.testOp++
					m.testLine = "running test..."
					fn := m.TestFn
					alias := m.selectedHost()
					op := m.testOp
					return m, func() tea.Msg {
						line, err := fn(ctx, alias)
						return testMsg{line: line, err: err, op: op, alias: alias}
					}
				}
			case scrProvision:
				if m.PlanFn != nil {
					if line, err := m.PlanFn(m.selectedHost()); err != nil {
						m.planLine = "error: " + err.Error()
					} else {
						m.planLine = line
					}
				}
			}
		case "c":
			if m.scr == scrDoctor && m.doctorCancel != nil {
				m.doctorCancel()
				m.doctorLine = "cancelling..."
			}
			if m.scr == scrTest && m.testCancel != nil {
				m.testCancel()
				m.testLine = "cancelling..."
			}
		}
	case testMsg:
		// Stale guard: a superseded op must never overwrite newer state
		// (the newer op owns testRun/testCancel). A result for a different
		// selected host is discarded but frees the running state.
		if msg.op != m.testOp {
			return m, nil
		}
		if msg.alias != m.selectedHost() {
			m.testRun = false
			m.testCancel = nil
			m.testLine = "result discarded (host changed)"
			return m, nil
		}
		m.testRun = false
		m.testCancel = nil
		if msg.err != nil {
			m.testLine = "error: " + msg.err.Error()
		} else {
			m.testLine = msg.line
		}
	case keysMsg:
		if msg.op != m.keysOp {
			return m, nil
		}
		m.keysRun = false
		if msg.err != nil {
			m.keysLine = "error: " + msg.err.Error()
		} else {
			m.keysLine = msg.line
		}
	case doctorMsg:
		if msg.op != m.doctorOp {
			return m, nil
		}
		if msg.alias != m.selectedHost() {
			m.doctorRun = false
			m.doctorCancel = nil
			m.doctorLine = "result discarded (host changed)"
			m.doctorErr = ""
			return m, nil
		}
		m.doctorRun = false
		m.doctorCancel = nil
		m.doctorLine = msg.line
		if msg.err != nil {
			m.doctorErr = msg.err.Error()
		} else {
			m.doctorErr = ""
		}
	case tea.WindowSizeMsg:
		m.width, m.height = msg.Width, msg.Height
	}
	return m, nil
}

// Rosé Pine palette (https://rosepinetheme.com): rose #ebbcba, foam
// #9ccfd8, love #eb6f92, muted #908caa. NO_COLOR (https://no-color.org)
// disables all styling for plain-text terminals.
var noColor = os.Getenv("NO_COLOR") != ""

func styled(bold bool, color string) lipgloss.Style {
	st := lipgloss.NewStyle()
	if noColor {
		return st
	}
	if bold {
		st = st.Bold(true)
	}
	return st.Foreground(lipgloss.Color(color))
}

var (
	titleStyle = styled(true, "#ebbcba")
	selStyle   = styled(true, "#9ccfd8")
	errStyle   = styled(false, "#eb6f92")
	dimStyle   = styled(false, "#908caa")
)

func (m Model) screenTitle() string {
	names := []string{"Dashboard", "Hosts", "Host Detail", "SSH Doctor", "Trust & Keys", "Test Center", "Configuration", "Provisioning Plan", "Help"}
	if int(m.scr) < len(names) {
		return names[m.scr]
	}
	return "?"
}

func (m Model) View() string {
	if m.width > 0 && m.height > 0 && (m.width < 40 || m.height < 12) {
		return fmt.Sprintf("terminal too small (%dx%d, minimum 40x12) — resize or use the CLI\n", m.width, m.height)
	}
	var b strings.Builder
	b.WriteString(titleStyle.Render("setup-ai remote — "+m.screenTitle()) + "\n")
	b.WriteString(dimStyle.Render("1-9 screens · tab next · j/k select or scroll · r run · c cancel doctor · q quit") + "\n\n")
	switch m.scr {
	case scrDashboard:
		fmt.Fprintf(&b, "Configured hosts: %d (authorized for auth: %d)\n", len(m.Hosts), m.authorizedCount())
		fmt.Fprintf(&b, "Inventory: %s\n", m.InventoryPath)
		b.WriteString("Use SSH Doctor to verify connectivity and trust.\n")
	case scrHosts:
		if len(m.Hosts) == 0 {
			b.WriteString("(no hosts configured)\n")
		} else if m.authorizedCount() == 0 {
			b.WriteString("(no authorized hosts configured — allow_auth=false everywhere)\n")
		}
		for i, h := range m.Hosts {
			name := h.Alias
			if !h.Authorized {
				name += " (diagnostics only)"
			}
			if i == m.selected {
				b.WriteString(selStyle.Render("▸ "+name) + "\n")
			} else {
				b.WriteString("  " + name + "\n")
			}
		}
	case scrDetail:
		if h := m.selectedHost(); h != "" {
			fmt.Fprintf(&b, "Host: %s\n", (h))
			b.WriteString("Press 4 (SSH Doctor) or 6 (Test Center) to run checks against the selected host.\n")
		} else {
			b.WriteString("(no host selected)\n")
		}
	case scrDoctor:
		b.WriteString("Press r to run doctor (one public-key attempt per host). Press c to cancel.\n")
		if m.doctorLine != "" {
			b.WriteString(m.doctorLine + "\n")
		}
		if m.doctorErr != "" {
			b.WriteString(errStyle.Render(m.doctorErr) + "\n")
		}
	case scrTrust:
		b.WriteString("Press r to show key status (public fingerprints only).\n")
		b.WriteString(m.keysLine + "\n")
	case scrTest:
		fmt.Fprintf(&b, "Selected host: %s\nPress r to run the connection test.\n", m.selectedHost())
		b.WriteString(m.testLine + "\n")
	case scrConfig:
		fmt.Fprintf(&b, "Inventory path: %s\nConfigured hosts: %d (authorized for auth: %d)\n", m.InventoryPath, len(m.Hosts), m.authorizedCount())
		b.WriteString("Validation runs via `remote config check` (same services).\n")
	case scrProvision:
		fmt.Fprintf(&b, "Selected host: %s\nPress r to show the provisioning plan.\n", m.selectedHost())
		b.WriteString(dimStyle.Render("apply: DISABLED in v1 — no changes are ever made from the TUI") + "\n")
		b.WriteString(m.planLine + "\n")
	case scrHelp:
		lines := []string{"setup-ai remote", "", "Screens: 1 Dashboard, 2 Hosts, 3 Host Detail, 4 SSH Doctor,", "5 Trust & Keys, 6 Test Center, 7 Configuration, 8 Provisioning Plan, 9 Help.", "", "The TUI never mutates remote systems. Provisioning apply is disabled", "in v1. Doctor runs in the background and can be cancelled with c.", "j/k scrolls this help text."}
		start := min(max(0, m.helpOff), len(lines))
		end := min(len(lines), start+max(1, m.height-6))
		for _, l := range lines[start:end] {
			b.WriteString(l + "\n")
		}
	}
	return b.String()
}
