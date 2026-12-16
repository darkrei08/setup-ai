// Package config loads and validates the explicit authorized-host inventory.
// The inventory is secret-free by schema: any credential-shaped field is a
// hard validation error, and only identity *references* (paths, public
// fingerprints) are stored.
package config

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

type HostKeyPin struct {
	Type   string `json:"type"`
	SHA256 string `json:"sha256"`
}

type Host struct {
	Alias          string       `json:"alias"`
	Hostname       string       `json:"hostname"`
	Port           int          `json:"port"`
	User           string       `json:"user"`
	OS             string       `json:"os"`
	Shell          string       `json:"shell"`
	IdentityFile   string       `json:"identity_file"`
	TrustZone      string       `json:"trust_zone"`
	State          string       `json:"state"`
	AllowAuth      bool         `json:"allow_auth"`
	TimeoutSeconds int          `json:"timeout_seconds"`
	HostKeys       []HostKeyPin `json:"host_keys"`
}

type Inventory struct {
	Hosts []Host `json:"hosts"`
}

var (
	hostnameRe = regexp.MustCompile(`^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$`)
	aliasRe    = regexp.MustCompile(`^[a-z0-9][a-z0-9-]{0,62}$`)
	userRe     = regexp.MustCompile(`^[a-z][a-z0-9._-]{0,31}$`)
	shaRe      = regexp.MustCompile(`^SHA256:[A-Za-z0-9+/]{43}=?$`)
	secretK    = map[string]bool{
		"password": true, "passphrase": true, "private_key": true,
		"privatekey": true, "secret": true, "token": true, "api_key": true,
	}
)

var zones = map[string]bool{"personal": true, "lab": true, "institutional": true}
var shells = map[string]bool{"powershell7": true, "powershell": true, "cmd": true, "bash": true}

// Path resolves the inventory file: $SETUPAI_REMOTE_HOSTS, else
// $XDG_CONFIG_HOME/setupai-remote/hosts.json, else ~/.config/...
func Path() string {
	if p := os.Getenv("SETUPAI_REMOTE_HOSTS"); p != "" {
		return p
	}
	base := os.Getenv("XDG_CONFIG_HOME")
	if base == "" {
		home, err := os.UserHomeDir()
		if err != nil || home == "" {
			home = os.Getenv("HOME")
		}
		base = filepath.Join(home, ".config")
	}
	return filepath.Join(base, "setupai-remote", "hosts.json")
}

func rejectSecrets(v interface{}, where string) error {
	switch t := v.(type) {
	case map[string]interface{}:
		for k, val := range t {
			if secretK[strings.ToLower(k)] {
				return fmt.Errorf("forbidden credential field %q in %s: inventory must reference identities, never contain secrets", k, where)
			}
			if err := rejectSecrets(val, where+"."+k); err != nil {
				return err
			}
		}
	case []interface{}:
		for i, e := range t {
			if err := rejectSecrets(e, fmt.Sprintf("%s[%d]", where, i)); err != nil {
				return err
			}
		}
	}
	return nil
}

// AuthorizesAuth reports whether this record may authenticate/execute:
// allow_auth must be set and the host must not be revoked or retired.
func (h *Host) AuthorizesAuth() bool {
	return h.AllowAuth && h.State != "revoked" && h.State != "retired"
}

// VerifiedAuth additionally requires state=verified: exec/test/connect
// and provision inspection only run on hosts that reached VERIFIED.
func (h *Host) VerifiedAuth() bool {
	return h.AuthorizesAuth() && h.State == "verified"
}

// ComparePins compares offered "TYPE SHA256:..." entries against pins.
// Returns HOST_KEY_MATCH, HOST_KEY_UNKNOWN, or HOST_KEY_CHANGED.
func ComparePins(h *Host, offered []string) (string, string) {
	pins := map[string]string{}
	for _, p := range h.HostKeys {
		// Pins may carry base64 '=' padding (ssh-keygen style); offered
		// fingerprints are raw (unpadded). Normalize both sides.
		pins[p.Type] = strings.TrimRight(p.SHA256, "=")
	}
	if len(pins) == 0 {
		return "HOST_KEY_UNKNOWN", "no pinned host keys in inventory"
	}
	matched, missing := 0, 0
	for _, o := range offered {
		parts := strings.Fields(o)
		if len(parts) != 2 {
			continue
		}
		pin, has := pins[parts[0]]
		switch {
		case !has:
			missing++
		case pin != strings.TrimRight(parts[1], "="):
			return "HOST_KEY_CHANGED", "offered " + parts[0] + " fingerprint differs from pin"
		default:
			matched++
		}
	}
	if missing > 0 {
		return "HOST_KEY_UNKNOWN", "unpinned host key type offered"
	}
	if matched == 0 {
		return "HOST_KEY_UNKNOWN", "no offered key matches a pin"
	}
	return "HOST_KEY_MATCH", fmt.Sprintf("%d pinned key(s) match", matched)
}

func (h *Host) Validate() error {
	if !aliasRe.MatchString(h.Alias) {
		return fmt.Errorf("host %q: alias must match %s", h.Alias, aliasRe)
	}
	if len(h.Hostname) > 253 || !hostnameRe.MatchString(h.Hostname) {
		return fmt.Errorf("host %s: hostname must be an IP or DNS name (no CIDR, options, or shell characters)", h.Alias)
	}
	if h.Port == 0 {
		h.Port = 22
	}
	if h.Port < 1 || h.Port > 65535 {
		return fmt.Errorf("host %s: port out of range", h.Alias)
	}
	u := strings.ToLower(h.User)
	if !userRe.MatchString(u) {
		return fmt.Errorf("host %s: invalid user %q", h.Alias, h.User)
	}
	h.User = u
	if !zones[h.TrustZone] {
		return fmt.Errorf("host %s: trust_zone must be personal|lab|institutional", h.Alias)
	}
	if !shells[h.Shell] {
		return fmt.Errorf("host %s: shell must be powershell7|powershell|cmd|bash", h.Alias)
	}
	if h.TimeoutSeconds == 0 {
		h.TimeoutSeconds = 10
	}
	if h.TimeoutSeconds < 1 || h.TimeoutSeconds > 120 {
		return fmt.Errorf("host %s: timeout_seconds out of range 1..120", h.Alias)
	}
	seenPin := map[string]bool{}
	for _, pin := range h.HostKeys {
		if !shaRe.MatchString(pin.SHA256) {
			return fmt.Errorf("host %s: host key fingerprint %q malformed", h.Alias, pin.SHA256)
		}
		if seenPin[pin.Type] {
			return fmt.Errorf("host %s: duplicate host key pin type %q", h.Alias, pin.Type)
		}
		seenPin[pin.Type] = true
	}
	switch h.OS {
	case "windows", "linux", "macos":
	default:
		return fmt.Errorf("host %s: os must be windows|linux|macos", h.Alias)
	}
	switch h.State {
	case "unverified", "enrolled", "verified", "revoked", "retired":
	default:
		return fmt.Errorf("host %s: state must be unverified|enrolled|verified|revoked|retired", h.Alias)
	}
	if strings.ContainsAny(h.IdentityFile, " \t\r\n") {
		return fmt.Errorf("host %s: identity_file must be a plain path reference", h.Alias)
	}
	if h.AllowAuth && h.IdentityFile == "" {
		return fmt.Errorf("host %s: allow_auth requires identity_file reference", h.Alias)
	}
	if h.AllowAuth && len(h.HostKeys) == 0 {
		return fmt.Errorf("host %s: allow_auth requires at least one pinned host key", h.Alias)
	}
	if h.AllowAuth && (h.State == "revoked" || h.State == "retired") {
		return fmt.Errorf("host %s: revoked/retired hosts cannot authorize authentication", h.Alias)
	}
	return nil
}

var hostFields = map[string]bool{
	"alias": true, "hostname": true, "port": true, "user": true, "os": true,
	"shell": true, "identity_file": true, "trust_zone": true, "state": true,
	"allow_auth": true, "timeout_seconds": true, "host_keys": true,
}

func checkAllowlist(v interface{}) error {
	root, ok := v.(map[string]interface{})
	if !ok {
		return fmt.Errorf("inventory root must be an object")
	}
	if _, ok := root["hosts"]; !ok {
		return fmt.Errorf("inventory missing required hosts field")
	}
	for k := range root {
		if k != "hosts" {
			return fmt.Errorf("unknown inventory field %q", k)
		}
	}
	hosts, _ := root["hosts"].([]interface{})
	for _, hv := range hosts {
		hm, ok := hv.(map[string]interface{})
		if !ok {
			return fmt.Errorf("host record must be an object")
		}
		for k := range hm {
			if !hostFields[k] {
				return fmt.Errorf("unknown host field %q", k)
			}
		}
		if pins, ok := hm["host_keys"].([]interface{}); ok {
			for _, pv := range pins {
				pm, ok := pv.(map[string]interface{})
				if !ok {
					return fmt.Errorf("host_keys entry must be an object")
				}
				for k := range pm {
					if k != "type" && k != "sha256" {
						return fmt.Errorf("unknown host_keys field %q", k)
					}
				}
			}
		}
	}
	return nil
}

// rejectDupKeys detects duplicate JSON object keys (Go unmarshal is
// last-wins, which would hide a second allow_auth/hostname value).
func rejectDupKeys(raw []byte) error {
	dec := json.NewDecoder(strings.NewReader(string(raw)))
	var walk func() error
	walk = func() error {
		tok, err := dec.Token()
		if err != nil {
			return err
		}
		switch t := tok.(type) {
		case json.Delim:
			switch t {
			case '{':
				seen := map[string]bool{}
				for dec.More() {
					kt, err := dec.Token()
					if err != nil {
						return err
					}
					key, _ := kt.(string)
					if seen[key] {
						return fmt.Errorf("duplicate JSON key %q", key)
					}
					seen[key] = true
					if err := walk(); err != nil {
						return err
					}
				}
				_, err := dec.Token()
				return err
			case '[':
				for dec.More() {
					if err := walk(); err != nil {
						return err
					}
				}
				_, err := dec.Token()
				return err
			}
		}
		return nil
	}
	return walk()
}

func Load() (*Inventory, error) {
	p := Path()
	raw, err := os.ReadFile(p)
	if err != nil {
		return nil, fmt.Errorf("read inventory %s: %w", p, err)
	}
	var generic interface{}
	if err := json.Unmarshal(raw, &generic); err != nil {
		return nil, fmt.Errorf("parse inventory %s: %w", p, err)
	}
	if err := rejectSecrets(generic, "inventory"); err != nil {
		return nil, err
	}
	if err := checkAllowlist(generic); err != nil {
		return nil, err
	}
	if err := rejectDupKeys(raw); err != nil {
		return nil, fmt.Errorf("parse inventory %s: %w", p, err)
	}
	var inv Inventory
	if err := json.Unmarshal(raw, &inv); err != nil {
		return nil, fmt.Errorf("parse inventory %s: %w", p, err)
	}
	seen := map[string]bool{}
	seenEndpoint := map[string]bool{}
	for i := range inv.Hosts {
		if err := inv.Hosts[i].Validate(); err != nil {
			return nil, err
		}
		if seen[inv.Hosts[i].Alias] {
			return nil, fmt.Errorf("duplicate alias %q", inv.Hosts[i].Alias)
		}
		seen[inv.Hosts[i].Alias] = true
		ep := fmt.Sprintf("%s@%s:%d", inv.Hosts[i].User, inv.Hosts[i].Hostname, inv.Hosts[i].Port)
		if seenEndpoint[ep] {
			return nil, fmt.Errorf("duplicate endpoint %s (aliases must not shadow one another)", ep)
		}
		seenEndpoint[ep] = true
	}
	sort.Slice(inv.Hosts, func(i, j int) bool { return inv.Hosts[i].Alias < inv.Hosts[j].Alias })
	return &inv, nil
}

func (inv *Inventory) Find(alias string) (*Host, bool) {
	for i := range inv.Hosts {
		if inv.Hosts[i].Alias == alias {
			return &inv.Hosts[i], true
		}
	}
	return nil, false
}
