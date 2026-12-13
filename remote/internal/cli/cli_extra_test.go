package cli

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"setupai-remote/internal/transport"
)

// fakeEnv installs fake ssh/keyscan binaries and returns a fingerprint
// whose pin matches the fake keyscan output. Restores overrides on cleanup.
func fakeEnv(t *testing.T) (fp string, argvLog string) {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("POSIX sh fakes cannot spawn natively on Windows; Windows runtime is covered by VM136 live runs and the CI build/smoke job")
	}
	dir := t.TempDir()
	keyPath := filepath.Join(dir, "hostkey")
	if out, err := exec.Command("ssh-keygen", "-t", "ed25519", "-f", keyPath, "-N", "", "-q").CombinedOutput(); err != nil {
		t.Skipf("ssh-keygen unavailable: %v %s", err, out)
	}
	pub, _ := os.ReadFile(keyPath + ".pub")
	fpOut, err := exec.Command("ssh-keygen", "-lf", keyPath+".pub").Output()
	if err != nil {
		t.Fatal(err)
	}
	fp = strings.Fields(string(fpOut))[1]
	ksPath := filepath.Join(dir, "ssh-keyscan")
	os.WriteFile(ksPath, []byte("#!/bin/sh\ncat <<'EOF'\n127.0.0.1 "+strings.TrimSpace(string(pub))+"\nEOF\n"), 0o755)
	argvLog = filepath.Join(dir, "argv.log")
	sshPath := filepath.Join(dir, "ssh")
	os.WriteFile(sshPath, []byte("#!/bin/sh\nprintf '%s\\n' \"$@\" > \""+argvLog+"\"\necho fake-ok\nexit 0\n"), 0o755)
	transport.SSHBinOverride = sshPath
	transport.KeyscanBinOverride = ksPath
	t.Cleanup(func() { transport.SSHBinOverride = ""; transport.KeyscanBinOverride = "" })
	return fp, argvLog
}

func invWithPin(fp string, allowAuth bool) string {
	auth := "false"
	if allowAuth {
		auth = "true"
	}
	return fmt.Sprintf(`{"hosts":[{"alias":"fake1","hostname":"127.0.0.1","port":29999,"user":"setupai","os":"windows","shell":"cmd","identity_file":"/tmp/id_ref","trust_zone":"lab","state":"verified","allow_auth":%s,"host_keys":[{"type":"ssh-ed25519","sha256":%q}]}]}`, auth, fp)
}

func TestTrustInspectMatch(t *testing.T) {
	fp, _ := fakeEnv(t)
	writeHosts(t, invWithPin(fp, false))
	code, out, _ := run(t, "trust", "inspect", "fake1", "--json")
	if code != 0 {
		t.Fatalf("trust exit=%d out=%s", code, out)
	}
	var v map[string]interface{}
	if err := json.Unmarshal([]byte(out), &v); err != nil {
		t.Fatalf("trust json: %v", err)
	}
	if v["verdict"] != "MATCH" {
		t.Fatalf("verdict=%v", v["verdict"])
	}
}

func TestConnectRefusePaths(t *testing.T) {
	writeHosts(t, invWithPin("SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", false))
	if code, _, _ := run(t, "connect"); code != 2 {
		t.Fatalf("no host want 2 got %d", code)
	}
	if code, _, _ := run(t, "connect", "ghost"); code != 3 {
		t.Fatalf("unknown want 3 got %d", code)
	}
	if code, _, _ := run(t, "connect", "fake1"); code != 3 {
		t.Fatalf("allow_auth=false want 3 got %d", code)
	}
}

func TestProvisionCLIPaths(t *testing.T) {
	writeHosts(t, invWithPin("SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", false))
	code, out, _ := run(t, "provision", "fake1", "--plan")
	if code != 0 || !strings.Contains(out, "administrators_authorized_keys") {
		t.Fatalf("plan code=%d out=%.80s", code, out)
	}
	if code, _, _ := run(t, "provision", "fake1", "--inspect"); code != 3 {
		t.Fatalf("inspect unauthorized want 3 got %d", code)
	}
	if code, _, _ := run(t, "provision", "fake1", "--apply"); code != 3 {
		t.Fatalf("apply want 3 got %d", code)
	}
}

func TestKeysStatusMissingKey(t *testing.T) {
	writeHosts(t, invWithPin("SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", true))
	code, out, _ := run(t, "keys", "status", "--json")
	if code != 0 {
		t.Fatalf("keys exit=%d", code)
	}
	var v map[string]interface{}
	if err := json.Unmarshal([]byte(out), &v); err != nil {
		t.Fatalf("keys json: %v", err)
	}
	keys, _ := v["keys"].([]interface{})
	if len(keys) != 1 {
		t.Fatalf("want 1 key entry: %v", v)
	}
	first := keys[0].(map[string]interface{})
	if first["present"] != false {
		t.Fatalf("missing pub should be present=false: %v", first)
	}
}

func TestExecJSONFlagPreservedAfterDashDash(t *testing.T) {
	fp, argvLog := fakeEnv(t)
	writeHosts(t, invWithPin(fp, true))
	code, out, _ := run(t, "exec", "fake1", "--json", "--", "echo", "--json")
	if code != 0 {
		t.Fatalf("exec exit=%d out=%s", code, out)
	}
	var r map[string]interface{}
	if err := json.Unmarshal([]byte(out), &r); err != nil {
		t.Fatalf("exec json (global --json must still work): %v\n%s", err, out)
	}
	logged, _ := os.ReadFile(argvLog)
	if !strings.Contains(string(logged), "--json") {
		t.Fatalf("remote --json argument lost:\n%s", logged)
	}
}

func TestExecCmdQuotingRejected(t *testing.T) {
	fp, argvLog := fakeEnv(t)
	writeHosts(t, invWithPin(fp, true))
	code, _, _ := run(t, "exec", "fake1", "--", "echo", `a"b`)
	if code != 3 {
		t.Fatalf("dangerous cmd arg want exit 3 got %d", code)
	}
	if _, err := os.Stat(argvLog); err == nil {
		t.Fatal("fake ssh was invoked despite rejected argument")
	}
	// newline injection likewise
	code, _, _ = run(t, "exec", "fake1", "--", "echo", "a\ncalc")
	if code != 3 {
		t.Fatalf("newline arg want 3 got %d", code)
	}
}

func TestDoctorAllEmptyInventory(t *testing.T) {
	writeHosts(t, `{"hosts":[]}`)
	code, out, _ := run(t, "doctor", "--all", "--json")
	if code != 0 {
		t.Fatalf("empty doctor exit=%d out=%s", code, out)
	}
	if strings.TrimSpace(out) != "[]" {
		t.Fatalf("empty doctor want [] got %s", out)
	}
	code, out, _ = run(t, "test", "--all", "--json")
	if code != 0 || strings.TrimSpace(out) != "[]" {
		t.Fatalf("empty test code=%d out=%s", code, out)
	}
}

func TestTestRefusesUnauthorized(t *testing.T) {
	writeHosts(t, invWithPin("SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", false))
	code, out, _ := run(t, "test", "fake1")
	if code != 3 || !strings.Contains(out, "NOT_RUN") {
		t.Fatalf("test unauthorized code=%d out=%s", code, out)
	}
}
