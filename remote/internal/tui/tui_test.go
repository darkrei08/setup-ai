package tui

import (
	"strings"
	"testing"

	tea "github.com/charmbracelet/bubbletea"

	"setupai-remote/internal/config"
)

func TestModelNavigationAndDoctor(t *testing.T) {
	hosts := []config.Host{{Alias: "vm136", OS: "windows", AllowAuth: true}}
	m := New(hosts, func() (string, error) { return "vm136: VERIFIED", nil })
	mi, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("2")})
	m = mi.(Model)
	if !strings.Contains(m.View(), "vm136") {
		t.Fatalf("hosts screen missing alias:\n%s", m.View())
	}
	mi, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("3")})
	m = mi.(Model)
	mi, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("r")})
	m = mi.(Model)
	if !strings.Contains(m.View(), "VERIFIED") {
		t.Fatalf("doctor result missing:\n%s", m.View())
	}
	mi, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("q")})
	if _, ok := mi.(Model); !ok {
		t.Fatal("quit did not return model")
	}
}
