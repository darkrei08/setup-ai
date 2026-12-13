package transport

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"setupai-remote/internal/config"
	"setupai-remote/internal/testfake"
)

func optValue(args []string, name string) string {
	for i, a := range args {
		if a == "-o" && i+1 < len(args) && strings.HasPrefix(args[i+1], name+"=") {
			return strings.TrimPrefix(args[i+1], name+"=")
		}
		if strings.HasPrefix(a, "-o"+name+"=") {
			return strings.TrimPrefix(a, "-o"+name+"=")
		}
	}
	return ""
}

func TestPolicyOptionsAreIdenticalOnAllPaths(t *testing.T) {
	h := &config.Host{Alias: "x", Hostname: "127.0.0.1", User: "u", Port: 2222, IdentityFile: "/tmp/id_x"}
	for name, args := range map[string][]string{
		"base":   BaseArgs(h),
		"auth":   AuthArgs(h),
		"baseKH": BaseArgsKH(h, "/tmp/kh"),
		"authKH": AuthArgsKH(h, "/tmp/kh"),
	} {
		if args[0] != "-F" || args[1] != "none" {
			t.Fatalf("%s: must start with -F none: %v", name, args)
		}
		for key, want := range map[string]string{
			"BatchMode": "yes", "StrictHostKeyChecking": "yes",
			"UpdateHostKeys": "no", "ProxyJump": "none", "ProxyCommand": "none",
			"PasswordAuthentication": "no", "KbdInteractiveAuthentication": "no",
			"NumberOfPasswordPrompts": "0", "ForwardAgent": "no", "ForwardX11": "no",
			"IdentityAgent": "none", "IdentitiesOnly": "yes",
		} {
			if got := optValue(args, key); got != want {
				t.Fatalf("%s: %s=%q want %q (args=%v)", name, key, got, want, args)
			}
		}
		ukh := optValue(args, "UserKnownHostsFile")
		gkh := optValue(args, "GlobalKnownHostsFile")
		if ukh == "" || ukh != gkh {
			t.Fatalf("%s: UserKnownHostsFile=%q GlobalKnownHostsFile=%q must be identical non-empty", name, ukh, gkh)
		}
	}
	if got := optValue(AuthArgs(h), "PreferredAuthentications"); got != "publickey" {
		t.Fatalf("auth must prefer publickey only, got %q", got)
	}
	joined := strings.Join(AuthArgs(h), " ")
	if !strings.Contains(joined, "-i /tmp/id_x") {
		t.Fatalf("auth must pin identity file: %s", joined)
	}
}

func TestNativeFingerprintMatchesSSHKeygen(t *testing.T) {
	dir := t.TempDir()
	kp := filepath.Join(dir, "k")
	if out, err := exec.Command("ssh-keygen", "-t", "ed25519", "-f", kp, "-N", "", "-q").CombinedOutput(); err != nil {
		t.Skipf("ssh-keygen unavailable: %v %s", err, out)
	}
	pub, _ := os.ReadFile(kp + ".pub")
	line := "127.0.0.1 " + strings.TrimSpace(string(pub))
	fpOut, err := exec.Command("ssh-keygen", "-lf", kp+".pub").Output()
	if err != nil {
		t.Fatal(err)
	}
	want := strings.Fields(string(fpOut))[1]
	if got := fingerprintOfLine(line); got != want {
		t.Fatalf("native fingerprint %q != ssh-keygen %q", got, want)
	}
}

func TestRunReportsTruncation(t *testing.T) {
	bin := testfake.CopyAs(t, t.TempDir(), "ssh")
	t.Setenv("FAKE_STDOUT", strings.Repeat("x", 5000))
	res := Run(context.Background(), bin, []string{"true"}, 10*time.Second, 1024)
	if !res.Truncated {
		t.Fatal("output beyond cap must set Truncated")
	}
	if len(res.Stdout) != 1024 {
		t.Fatalf("stdout len=%d want cap 1024", len(res.Stdout))
	}
	t.Setenv("FAKE_STDOUT", "small\n")
	res = Run(context.Background(), bin, []string{"true"}, 10*time.Second, 1024)
	if res.Truncated {
		t.Fatal("small output must not set Truncated")
	}
}

func TestEffectiveOptionsViaSSH_G(t *testing.T) {
	sshBin := SSHBin()
	h := &config.Host{Alias: "x", Hostname: "127.0.0.1", User: "u", Port: 2222, IdentityFile: "/tmp/id_x"}
	args := append(AuthArgsKH(h, "/tmp/kh-test"), "-G", "u@127.0.0.1")
	out, err := exec.Command(sshBin, args...).Output()
	if err != nil {
		t.Skipf("ssh -G unavailable: %v", err)
	}
	eff := string(out)
	for _, want := range []string{
		"stricthostkeychecking true", // ssh -G renders yes as true
		"identityagent none",
		"identitiesonly yes",
		"passwordauthentication no",
		"batchmode yes",
		"globalknownhostsfile /tmp/kh-test",
		"userknownhostsfile /tmp/kh-test",
		// proxyjump/proxycommand=none are asserted on argv by
		// TestPolicyOptionsAreIdenticalOnAllPaths; ssh -G omits them
		// when set to none.
	} {
		if !strings.Contains(eff, want) {
			t.Fatalf("ssh -G missing effective option %q", want)
		}
	}
}
