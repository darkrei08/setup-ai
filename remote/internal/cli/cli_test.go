package cli

import (
	"bytes"
	"context"
	"encoding/json"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"setupai-remote/internal/doctor"
)

func run(t *testing.T, args ...string) (int, string, string) {
	t.Helper()
	var out, errB bytes.Buffer
	code := Run(args, &out, &errB)
	return code, out.String(), errB.String()
}

func closedPort(t *testing.T) int {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	port := ln.Addr().(*net.TCPAddr).Port
	ln.Close()
	return port
}

func writeHosts(t *testing.T, body string) {
	t.Helper()
	p := filepath.Join(t.TempDir(), "hosts.json")
	os.WriteFile(p, []byte(body), 0o600)
	t.Setenv("SETUPAI_REMOTE_HOSTS", p)
}

const invTmpl = `{"hosts":[{"alias":"closed1","hostname":"127.0.0.1","port":%d,"user":"setupai","os":"windows","shell":"powershell7","trust_zone":"lab","state":"unverified","allow_auth":false,"timeout_seconds":3}]}`

func TestVersionHelpUnknown(t *testing.T) {
	if code, out, _ := run(t, "version"); code != 0 || !strings.Contains(out, "remote") {
		t.Fatalf("version code=%d out=%q", code, out)
	}
	if code, out, _ := run(t, "--help"); code != 0 || !strings.Contains(out, "doctor") {
		t.Fatalf("help code=%d", code)
	}
	if code, _, errOut := run(t, "bogus"); code != 2 || !strings.Contains(errOut, "unknown command") {
		t.Fatalf("unknown code=%d err=%q", code, errOut)
	}
	// Every registered command appears in help (SSH-10 command inventory).
	code, out, _ := run(t, "--help")
	if code != 0 {
		t.Fatal(code)
	}
	for _, c := range Commands {
		head := strings.Fields(c.path)[0]
		if !strings.Contains(out, head) {
			t.Fatalf("command %s missing from help", c.path)
		}
	}
}

func TestConfigCheckAndHostsListJSON(t *testing.T) {
	writeHosts(t, strings.Replace(invTmpl, "%d", "29999", 1))
	if code, out, _ := run(t, "config", "check"); code != 0 || !strings.Contains(out, "OK") {
		t.Fatalf("config check code=%d out=%q", code, out)
	}
	code, out, _ := run(t, "hosts", "list", "--json")
	if code != 0 {
		t.Fatalf("hosts list code=%d", code)
	}
	var hosts []map[string]interface{}
	if err := json.Unmarshal([]byte(out), &hosts); err != nil || len(hosts) != 1 {
		t.Fatalf("json hosts err=%v body=%s", err, out)
	}
}

func TestDoctorClosedPort(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	_ = ctx
	writeHosts(t, strings.Replace(invTmpl, "%d", itoa2(closedPort(t)), 1))
	code, out, _ := run(t, "doctor", "closed1", "--json")
	if code != 4 {
		t.Fatalf("doctor exit=%d want 4 out=%s", code, out)
	}
	var r doctor.Result
	if err := json.Unmarshal([]byte(out), &r); err != nil {
		t.Fatalf("doctor json: %v\n%s", err, out)
	}
	if r.Code != doctor.CodePortClosed {
		t.Fatalf("code=%s", r.Code)
	}
}

func TestConfigRejectsSecretSentinel(t *testing.T) {
	writeHosts(t, `{"hosts":[{"alias":"x1","hostname":"127.0.0.1","user":"setupai","os":"windows","shell":"bash","trust_zone":"lab","password":"SENTINELSECRETvalue"}]}`)
	code, out, errOut := run(t, "config", "check")
	if code != 2 {
		t.Fatalf("expected exit 2 got %d", code)
	}
	if strings.Contains(out+errOut, "SENTINELSECRETvalue") {
		t.Fatal("sentinel leaked into CLI output")
	}
}

func TestHostsShowUnknown(t *testing.T) {
	writeHosts(t, strings.Replace(invTmpl, "%d", "29999", 1))
	if code, _, _ := run(t, "hosts", "show", "nope"); code != 3 {
		t.Fatalf("want 3 got %d", code)
	}
	if code, _, _ := run(t, "exec", "closed1"); code != 2 {
		t.Fatalf("exec without -- want 2 got %d", code)
	}
}

func itoa2(n int) string {
	return strings.TrimSpace(strings.Repeat("", 0) + sprint(n))
}

func sprint(n int) string {
	if n == 0 {
		return "0"
	}
	s := ""
	for n > 0 {
		s = string(rune('0'+n%10)) + s
		n /= 10
	}
	return s
}
