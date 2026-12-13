package executor

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"setupai-remote/internal/config"
	"setupai-remote/internal/transport"
)

func TestQuoting(t *testing.T) {
	if got := QuoteBash("a'b"); got != `'a'\''b'` {
		t.Fatalf("bash: %s", got)
	}
	if got := QuotePowerShell("a'b"); got != `'a''b'` {
		t.Fatalf("pwsh: %s", got)
	}
	if got := QuoteCmd("plain"); got != "plain" {
		t.Fatalf("cmd plain: %s", got)
	}
	if got := QuoteCmd(`a"b`); got != `"a\"b"` {
		t.Fatalf("cmd quote: %s", got)
	}
	r := BuildRemote("powershell7", []string{"echo", "x'; Remove-Item C:\\", "two words"})
	if !strings.HasPrefix(r, "echo 'x''; Remove-Item C:\\' 'two words'") {
		t.Fatalf("remote: %s", r)
	}
}

func TestExecRefusesUnauthorizedAndPassesArgv(t *testing.T) {
	dir := t.TempDir()
	log := filepath.Join(dir, "argv.log")
	fake := filepath.Join(dir, "ssh")
	os.WriteFile(fake, []byte("#!/bin/sh\nprintf '%s\\n' \"$@\" > \""+log+"\"\necho remote-out\nexit 3\n"), 0o755)
	transport.SSHBinOverride = fake
	defer func() { transport.SSHBinOverride = "" }()
	// Pin enforcement: real key + fake keyscan emitting its line.
	keyPath := filepath.Join(dir, "hostkey")
	if out, err := exec.Command("ssh-keygen", "-t", "ed25519", "-f", keyPath, "-N", "", "-q").CombinedOutput(); err != nil {
		t.Skipf("ssh-keygen unavailable: %v %s", err, out)
	}
	pub, _ := os.ReadFile(keyPath + ".pub")
	fpOut, _ := exec.Command("ssh-keygen", "-lf", keyPath+".pub").Output()
	fp := strings.Fields(string(fpOut))[1]
	ksPath := filepath.Join(dir, "ssh-keyscan")
	os.WriteFile(ksPath, []byte("#!/bin/sh\ncat <<'EOF'\n127.0.0.1 "+strings.TrimSpace(string(pub))+"\nEOF\n"), 0o755)
	transport.KeyscanBinOverride = ksPath
	defer func() { transport.KeyscanBinOverride = "" }()
	_ = fmt.Sprint()

	h := &config.Host{Alias: "fake1", Hostname: "127.0.0.1", User: "setupai", OS: "windows",
		Shell: "powershell7", TrustZone: "lab", AllowAuth: false, State: "verified"}
	if _, err := Exec(context.Background(), h, []string{"whoami"}, 0); err == nil {
		t.Fatal("unauthorized host executed")
	}

	h.AllowAuth = true
	h.IdentityFile = filepath.Join(dir, "id")
	h.HostKeys = []config.HostKeyPin{{Type: "ssh-ed25519", SHA256: fp}}
	r, err := Exec(context.Background(), h, []string{"echo", "a b; rm -rf /"}, 0)
	if err != nil {
		t.Fatal(err)
	}
	if r.ExitCode != 3 {
		t.Fatalf("exit code not preserved: %d", r.ExitCode)
	}
	logged, _ := os.ReadFile(log)
	// The injection-shaped argument must travel as ONE quoted remote argument,
	// never as a local shell string: fake ssh receives it inside the remote cmd.
	if !strings.Contains(string(logged), "'a b; rm -rf /'") {
		t.Fatalf("argv log missing quoted arg:\n%s", logged)
	}
	if !strings.Contains(string(logged), "StrictHostKeyChecking=yes") {
		t.Fatalf("strict host key checking missing:\n%s", logged)
	}
	if !strings.Contains(string(logged), "BatchMode=yes") {
		t.Fatalf("batch mode missing:\n%s", logged)
	}
}
