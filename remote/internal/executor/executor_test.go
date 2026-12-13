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
	"setupai-remote/internal/testfake"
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
	r, err := BuildRemoteE("powershell7", []string{"echo", "x'; Remove-Item C:\\", "two words"})
	if err != nil {
		t.Fatal(err)
	}
	wantPrefix := "pwsh -NoProfile -Command \"echo 'x''; Remove-Item C:\\' 'two words'\""
	if r != wantPrefix {
		t.Fatalf("remote:\n got %s\nwant %s", r, wantPrefix)
	}
	// PowerShell path argv0 with spaces must be invoked via &.
	r2, err := BuildRemoteE("powershell7", []string{`C:\my tools\prog.exe`, "x"})
	if err != nil {
		t.Fatal(err)
	}
	want2 := "pwsh -NoProfile -Command \"& 'C:\\my tools\\prog.exe' 'x'\""
	if r2 != want2 {
		t.Fatalf("ps argv0 invocation:\n got %s\nwant %s", r2, want2)
	}
	// cmd.exe rejects unquotable arguments before any ssh spawn.
	for _, bad := range []string{`a"b`, "a\rb", "a\nb", "100%", `C:\dir\`} {
		if _, err := BuildRemoteE("cmd", []string{"echo", bad}); err == nil {
			t.Fatalf("cmd arg %q must be rejected", bad)
		}
	}
}

func TestExecRefusesUnauthorizedAndPassesArgv(t *testing.T) {
	dir := t.TempDir()
	log := filepath.Join(dir, "argv.log")
	fake := testfake.CopyAs(t, dir, "ssh")
	t.Setenv("FAKE_ARGV_LOG", log)
	t.Setenv("FAKE_STDOUT", "remote-out\n")
	t.Setenv("FAKE_EXIT", "3")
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
	ksPath := testfake.CopyAs(t, dir, "ssh-keyscan")
	t.Setenv("FAKE_KEYSCAN_OUT", "127.0.0.1 "+strings.TrimSpace(string(pub))+"\n")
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
