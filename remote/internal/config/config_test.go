package config

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const goodFP = "SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

func writeInv(t *testing.T, body string) string {
	t.Helper()
	p := filepath.Join(t.TempDir(), "hosts.json")
	if err := os.WriteFile(p, []byte(body), 0o600); err != nil {
		t.Fatal(err)
	}
	t.Setenv("SETUPAI_REMOTE_HOSTS", p)
	return p
}

func TestLoadValid(t *testing.T) {
	writeInv(t, `{"hosts":[{"alias":"vm136","hostname":"127.0.0.1","port":22,"user":"setupai","os":"windows","shell":"powershell7","identity_file":"/tmp/k","trust_zone":"lab","state":"verified","allow_auth":true,"host_keys":[{"type":"ssh-ed25519","sha256":"`+goodFP+`"}]}]}`)
	inv, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if len(inv.Hosts) != 1 || inv.Hosts[0].User != "setupai" {
		t.Fatalf("unexpected: %+v", inv.Hosts)
	}
}

func TestLoadRejectsSecretField(t *testing.T) {
	writeInv(t, `{"hosts":[{"alias":"x1","hostname":"127.0.0.1","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab","password":"SENTINELSECRETvalue"}]}`)
	_, err := Load()
	if err == nil {
		t.Fatal("expected error")
	}
	if strings.Contains(err.Error(), "SENTINELSECRETvalue") {
		t.Fatal("error leaks sentinel secret value")
	}
}

func TestLoadRejectsBadAliasAndDuplicate(t *testing.T) {
	writeInv(t, `{"hosts":[{"alias":"Bad_Alias","hostname":"127.0.0.1","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab"}]}`)
	if _, err := Load(); err == nil {
		t.Fatal("bad alias accepted")
	}
	writeInv(t, `{"hosts":[{"alias":"dup","hostname":"127.0.0.1","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab"},{"alias":"dup","hostname":"127.0.0.2","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab"}]}`)
	if _, err := Load(); err == nil {
		t.Fatal("duplicate alias accepted")
	}
}

func TestValidateNormalizesUserAndPort(t *testing.T) {
	h := &Host{Alias: "a1", Hostname: "127.0.0.1", User: "SetupAI", OS: "windows", Shell: "bash", TrustZone: "lab", State: "unverified"}
	if err := h.Validate(); err != nil {
		t.Fatal(err)
	}
	if h.User != "setupai" || h.Port != 22 {
		t.Fatalf("got user=%s port=%d", h.User, h.Port)
	}
}

func TestLoadRejectsBadHostnames(t *testing.T) {
	for _, hn := range []string{"-f/etc/passwd", "10.0.0.0/24", "a@b", "", "host name", "a,b"} {
		writeInv(t, `{"hosts":[{"alias":"x1","hostname":"`+hn+`","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab","state":"unverified"}]}`)
		if _, err := Load(); err == nil {
			t.Fatalf("hostname %q accepted", hn)
		}
	}
}

func TestLoadRejectsUnknownFieldAndDupKey(t *testing.T) {
	writeInv(t, `{"hosts":[{"alias":"x1","hostname":"127.0.0.1","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab","state":"unverified","comment":"hi"}]}`)
	if _, err := Load(); err == nil {
		t.Fatal("unknown field accepted")
	}
	writeInv(t, `{"hosts":[{"alias":"x1","alias":"x2","hostname":"127.0.0.1","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab","state":"unverified"}]}`)
	if _, err := Load(); err == nil {
		t.Fatal("duplicate JSON key accepted")
	}
}

func TestLoadRejectsAuthWithoutPins(t *testing.T) {
	writeInv(t, `{"hosts":[{"alias":"x1","hostname":"127.0.0.1","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab","state":"unverified","allow_auth":true,"identity_file":"/tmp/k"}]}`)
	if _, err := Load(); err == nil {
		t.Fatal("allow_auth without pins accepted")
	}
}

func TestComparePinsPadding(t *testing.T) {
	padded := &Host{HostKeys: []HostKeyPin{{Type: "ssh-ed25519", SHA256: goodFP}}}
	code, _ := ComparePins(padded, []string{"ssh-ed25519 SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"})
	if code != "HOST_KEY_MATCH" {
		t.Fatalf("padded pin vs unpadded offered = %s, want HOST_KEY_MATCH", code)
	}
	plain := &Host{HostKeys: []HostKeyPin{{Type: "ssh-ed25519", SHA256: strings.TrimRight(goodFP, "=")}}}
	code, _ = ComparePins(plain, []string{"ssh-ed25519 " + goodFP})
	if code != "HOST_KEY_MATCH" {
		t.Fatalf("unpadded pin vs padded offered = %s, want HOST_KEY_MATCH", code)
	}
	code, _ = ComparePins(padded, []string{"ssh-ed25519 SHA256:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB="})
	if code != "HOST_KEY_CHANGED" {
		t.Fatalf("different fingerprint = %s, want HOST_KEY_CHANGED", code)
	}
}

func TestLoadRejectsRevokedAuthorized(t *testing.T) {
	for _, st := range []string{"revoked", "retired"} {
		writeInv(t, `{"hosts":[{"alias":"x1","hostname":"127.0.0.1","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab","state":"`+st+`","allow_auth":true,"identity_file":"/tmp/k","host_keys":[{"type":"ssh-ed25519","sha256":"`+goodFP+`"}]}]}`)
		if _, err := Load(); err == nil {
			t.Fatalf("state %s with allow_auth accepted", st)
		}
	}
}
