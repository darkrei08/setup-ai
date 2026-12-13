// Package tui is a Bubble Tea view over the cli service layer. Views hold
// presentation state only; every check runs through doctor/executor funcs
// injected at construction (same layering as gentle-ai).
package tui

import (
	"fmt"
	"strings"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"

	"setupai-remote/internal/config"
)

// Rosé Pine inspired palette (gentle-ai internal/tui/styles uses the same family).
var (
	colBase    = lipgloss.Color("#191724")
	colSurface = lipgloss.Color("#1f1d2e")
	colText    = lipgloss.Color("#e0def4")
	colMuted   = lipgloss.Color("#6e6a86")
	colAccent  = lipgloss.Color("#ebbcba")
	colGood    = lipgloss.Color("#9ccfd8")
	colBad     = lipgloss.Color("#eb6f92")
)

var (
	styleTitle = lipgloss.NewStyle().Bold(true).Foreground(colAccent)
	styleMuted = lipgloss.NewStyle().Foreground(colMuted)
	styleGood  = lipgloss.NewStyle().Foreground(colGood)
	styleBad   = lipgloss.NewStyle().Foreground(colBad)
	styleFrame = lipgloss.NewStyle().Background(colSurface).Foreground(colText).Padding(0, 1)
	_          = colBase
)

const (
	scrDashboard = iota
	scrHosts
	scrDoctor
	scrHelp
)

type Model struct {
	hosts      []config.Host
	screen     int
	width      int
	height     int
	doctorLine string
	errLine    string
	DoctorFn   func() (string, error)
}

func New(hosts []config.Host, doctorFn func() (string, error)) Model {
	return Model{hosts: hosts, DoctorFn: doctorFn}
}

func (m Model) Init() tea.Cmd { return nil }

func (m Model) Update(msg tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := msg.(type) {
	case tea.WindowSizeMsg:
		m.width, m.height = msg.Width, msg.Height
	case tea.KeyMsg:
		switch msg.String() {
		case "q", "ctrl+c":
			return m, tea.Quit
		case "1":
			m.screen = scrDashboard
		case "2":
			m.screen = scrHosts
		case "3":
			m.screen = scrDoctor
		case "4":
			m.screen = scrHelp
		case "tab", "right":
			m.screen = (m.screen + 1) % 4
		case "shift+tab", "left":
			m.screen = (m.screen + 3) % 4
		case "r":
			if m.screen == scrDoctor && m.DoctorFn != nil {
				line, err := m.DoctorFn()
				if err != nil {
					m.errLine = err.Error()
					m.doctorLine = ""
				} else {
					m.doctorLine = line
					m.errLine = ""
				}
			}
		}
	}
	return m, nil
}

func (m Model) header() string {
	tabs := []string{"1 Dashboard", "2 Hosts", "3 Doctor", "4 Help"}
	parts := make([]string, len(tabs))
	for i, t := range tabs {
		if i == m.screen {
			parts[i] = styleTitle.Render("[" + t + "]")
		} else {
			parts[i] = styleMuted.Render(t)
		}
	}
	return styleTitle.Render("remote") + "  " + strings.Join(parts, "  ") + "\n" + styleMuted.Render("q quit · tab screens · r run doctor")
}

func (m Model) View() string {
	status := func(h config.Host) string {
		if h.AuthorizesAuth() {
			return styleGood.Render("auth authorized")
		}
		return styleMuted.Render("connectivity only")
	}
	var b strings.Builder
	b.WriteString(m.header() + "\n\n")
	switch m.screen {
	case scrDashboard:
		fmt.Fprintf(&b, "%s\n\n", styleTitle.Render("Dashboard"))
		authorized := 0
		for _, h := range m.hosts {
			if h.AuthorizesAuth() {
				authorized++
			}
		}
		fmt.Fprintf(&b, "Authorized hosts: %d (of %d inventoried)\n", authorized, len(m.hosts))
		for _, h := range m.hosts {
			fmt.Fprintf(&b, "  %-24s %s\n", h.Alias, status(h))
		}
		b.WriteString(styleMuted.Render("\nOnline is not verified: run Doctor per host."))
	case scrHosts:
		b.WriteString(styleTitle.Render("Hosts") + "\n\n")
		for _, h := range m.hosts {
			fmt.Fprintf(&b, "%-24s %-10s %s zone=%s state=%s pins=%d\n",
				h.Alias, h.OS, h.User+"@"+h.Hostname, h.TrustZone, h.State, len(h.HostKeys))
		}
	case scrDoctor:
		b.WriteString(styleTitle.Render("SSH Doctor") + "\n\n")
		b.WriteString(styleMuted.Render("Staged codes: CONFIG_INVALID HOST_NOT_AUTHORIZED NETWORK_UNREACHABLE PORT_CLOSED SSH_BANNER_FAILED KEX_FAILED HOST_KEY_UNKNOWN HOST_KEY_CHANGED AUTH_FAILED SHELL_FAILED COMMAND_FAILED VERIFIED NOT_RUN") + "\n\n")
		if m.errLine != "" {
			b.WriteString(styleBad.Render(m.errLine) + "\n")
		}
		if m.doctorLine != "" {
			b.WriteString(styleGood.Render(m.doctorLine) + "\n")
		} else {
			b.WriteString(styleMuted.Render("Press r to run doctor on the first authorized host."))
		}
	case scrHelp:
		b.WriteString(styleTitle.Render("Help") + "\n\n")
		b.WriteString("Keys: 1-4 screens, tab/right next, shift+tab/left previous, r run doctor, q quit.\n")
		b.WriteString("CLI JSON: remote doctor HOST --json. NO_COLOR is honored by the renderer.\n")
		b.WriteString("Auth: one publickey attempt per doctor run; unknown/changed host keys stop the run.\n")
	}
	body := styleFrame.Render(b.String())
	if m.width > 0 {
		body = lipgloss.NewStyle().Width(m.width).Render(body)
	}
	return body
}

func Run(m Model) error {
	p := tea.NewProgram(m)
	_, err := p.Run()
	return err
}
