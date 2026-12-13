package transport

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"

	"setupai-remote/internal/config"
)

func sleepScript(t *testing.T, marker string) string {
	t.Helper()
	if testing.Short() {
		t.Skip("slow process test")
	}
	p := filepath.Join(t.TempDir(), "sleep-ssh")
	script := "#!/bin/sh\nsleep 5\ntouch " + marker + "\n"
	if err := os.WriteFile(p, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	return p
}

func TestRunSSHTimesOutAndKillsChild(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("POSIX sh helper cannot spawn natively on Windows")
	}
	marker := filepath.Join(t.TempDir(), "ran")
	SSHBinOverride = sleepScript(t, marker)
	defer func() { SSHBinOverride = "" }()
	h := &config.Host{Alias: "x", Hostname: "127.0.0.1", User: "u", Port: 22, IdentityFile: "/nonexistent/key"}
	start := time.Now()
	res := RunSSH(context.Background(), h, "true", false, 200*time.Millisecond)
	if time.Since(start) > 3*time.Second {
		t.Fatalf("timeout not enforced: %v", time.Since(start))
	}
	if res.ExitCode == 0 {
		t.Fatal("timed-out run must not report exit 0")
	}
	// Wait past the helper's full 5s sleep: if the shell had survived the
	// timeout kill, the marker would be written by now.
	if rem := 5*time.Second + 500*time.Millisecond - time.Since(start); rem > 0 {
		time.Sleep(rem)
	}
	if _, err := os.Stat(marker); err == nil {
		t.Fatal("child process survived cancellation (marker written)")
	}
}

func TestRunSSHMissingBinary(t *testing.T) {
	SSHBinOverride = "/nonexistent/ssh-binary-xyz"
	defer func() { SSHBinOverride = "" }()
	h := &config.Host{Alias: "x", Hostname: "127.0.0.1", User: "u", Port: 22, IdentityFile: "/nonexistent/key"}
	res := RunSSH(context.Background(), h, "true", false, time.Second)
	if res.ExitCode != -1 {
		t.Fatalf("exit=%d want -1 (spawn failure, no panic)", res.ExitCode)
	}
}

func TestPinnedKnownHostsFileRejectsUnpinnedType(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("POSIX sh helper cannot spawn natively on Windows")
	}
	dir := t.TempDir()
	gen := func(name, typ string) (string, string) {
		kp := filepath.Join(dir, name)
		if out, err := exec.Command("ssh-keygen", "-t", typ, "-f", kp, "-N", "", "-q").CombinedOutput(); err != nil {
			t.Skipf("ssh-keygen unavailable: %v %s", err, out)
		}
		pub, _ := os.ReadFile(kp + ".pub")
		fpOut, err := exec.Command("ssh-keygen", "-lf", kp+".pub").Output()
		if err != nil {
			t.Fatal(err)
		}
		return strings.TrimSpace(string(pub)), strings.Fields(string(fpOut))[1]
	}
	edPub, edFP := gen("ed", "ed25519")
	rsaPub, rsaFP := gen("rsa", "rsa")
	ks := filepath.Join(dir, "ssh-keyscan")
	script := "#!/bin/sh\ncat <<'EOF'\n127.0.0.1 " + edPub + "\n127.0.0.1 " + rsaPub + "\nEOF\n"
	if err := os.WriteFile(ks, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	KeyscanBinOverride = ks
	defer func() { KeyscanBinOverride = "" }()

	// Only ed25519 pinned: offered RSA is unpinned -> refuse entirely.
	h := &config.Host{Alias: "x", Hostname: "127.0.0.1", User: "u", Port: 22,
		HostKeys: []config.HostKeyPin{{Type: "ssh-ed25519", SHA256: edFP}}}
	if _, _, err := PinnedKnownHostsFile(context.Background(), h); err == nil || !strings.Contains(err.Error(), "HOST_KEY_UNKNOWN") {
		t.Fatalf("unpinned offered key type must refuse with HOST_KEY_UNKNOWN, got err=%v", err)
	}

	// Both pinned: temp file contains exactly the two offered lines.
	h.HostKeys = append(h.HostKeys, config.HostKeyPin{Type: "ssh-rsa", SHA256: rsaFP})
	path, cleanup, err := PinnedKnownHostsFile(context.Background(), h)
	if err != nil {
		t.Fatal(err)
	}
	defer cleanup()
	data, _ := os.ReadFile(path)
	if n := len(strings.Split(strings.TrimSpace(string(data)), "\n")); n != 2 {
		t.Fatalf("pinned file lines=%d want 2; content=%q", n, data)
	}
	if info, _ := os.Stat(path); info.Mode().Perm() != 0o600 {
		t.Fatalf("temp known_hosts perm=%v want 0600", info.Mode().Perm())
	}
}
