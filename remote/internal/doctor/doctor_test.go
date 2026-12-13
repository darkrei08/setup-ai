package doctor

import (
	"context"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"setupai-remote/internal/config"
	"setupai-remote/internal/transport"
)

func TestClassify(t *testing.T) {
	cases := []struct {
		name   string
		stderr string
		exit   int
		stdout string
		want   string
	}{
		{"changed", "REMOTE HOST IDENTIFICATION HAS CHANGED!", 255, "", CodeHostKeyChanged},
		{"unknown", "Host key verification failed.", 255, "", CodeHostKeyUnknown},
		{"kex", "kex_exchange_identification: read: Connection reset by peer", 255, "", CodeKexFailed},
		{"auth denied", "setupai@127.0.0.1: Permission denied (publickey).", 255, "", CodeAuthFailed},
		{"authenticated newer marker", "debug1: Authenticated to 127.0.0.1 ([127.0.0.1]:22).", 0, "7.6.10\n", CodeVerified},
		{"authenticated older marker", "Authentication succeeded (publickey).", 0, "7.6.10\n", CodeVerified},
		{"auth ok command fail", "Authenticated to x (publickey).", 1, "", CodeCommandFailed},
		{"auth ok shell fail", "Authenticated to x (publickey). shell request failed", 255, "", CodeShellFailed},
		{"refused", "connect to host: Connection refused", 255, "", CodePortClosed},
		{"timeout", "connect to host: Connection timed out", 255, "", CodeNetwork},
		{"exit255 alone is not auth", "some unhandled failure", 255, "", CodeCommandFailed},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if got := ClassifySsh(c.stderr, c.exit, c.stdout); got != c.want {
				t.Fatalf("got %s want %s", got, c.want)
			}
		})
	}
}

func TestComparePins(t *testing.T) {
	h := &config.Host{HostKeys: []config.HostKeyPin{{Type: "ssh-ed25519", SHA256: "SHA256:AAA"}}}
	if code, _ := comparePins(h, []string{"ssh-ed25519 SHA256:AAA"}); code != "HOST_KEY_MATCH" {
		t.Fatalf("match: %s", code)
	}
	if code, _ := comparePins(h, []string{"ssh-ed25519 SHA256:BBB"}); code != CodeHostKeyChanged {
		t.Fatalf("changed: %s", code)
	}
	if code, _ := comparePins(h, []string{"ssh-rsa SHA256:AAA"}); code != CodeHostKeyUnknown {
		t.Fatalf("unpinned type: %s", code)
	}
	empty := &config.Host{}
	if code, _ := comparePins(empty, []string{"ssh-ed25519 SHA256:AAA"}); code != CodeHostKeyUnknown {
		t.Fatalf("no pins: %s", code)
	}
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

func TestRunDoctorClosedPort(t *testing.T) {
	h := &config.Host{Alias: "closed1", Hostname: "127.0.0.1", Port: closedPort(t), User: "setupai",
		OS: "windows", Shell: "powershell7", TrustZone: "lab", AllowAuth: false, TimeoutSeconds: 3}
	r := Run(context.Background(), h)
	if r.Code != CodePortClosed {
		t.Fatalf("got %s stages=%+v", r.Code, r.Stages)
	}
}

// bannerServer serves one SSH banner line then closes.
func bannerServer(t *testing.T) int {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ln.Close() })
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go func(c net.Conn) {
				defer c.Close()
				c.SetDeadline(time.Now().Add(2 * time.Second))
				c.Write([]byte("SSH-2.0-TestServer\r\n"))
				buf := make([]byte, 64)
				c.Read(buf)
			}(c)
		}
	}()
	return ln.Addr().(*net.TCPAddr).Port
}

func TestRunDoctorVerifiedWithFakes(t *testing.T) {
	dir := t.TempDir()
	// Real ed25519 host key for keyscan fingerprint realism.
	keyPath := filepath.Join(dir, "hostkey")
	if out, err := exec.Command("ssh-keygen", "-t", "ed25519", "-f", keyPath, "-N", "", "-q").CombinedOutput(); err != nil {
		t.Skipf("ssh-keygen unavailable: %v %s", err, out)
	}
	pub, _ := os.ReadFile(keyPath + ".pub")
	pubLine := fmt.Sprintf("127.0.0.1 %s", strings.TrimSpace(string(pub)))
	fpOut, err := exec.Command("ssh-keygen", "-lf", keyPath+".pub").Output()
	if err != nil {
		t.Fatal(err)
	}
	fp := strings.Fields(string(fpOut))[1]
	// Fake keyscan: emit the canned line.
	keyscanPath := filepath.Join(dir, "ssh-keyscan")
	os.WriteFile(keyscanPath, []byte("#!/bin/sh\ncat <<'EOF'\n"+pubLine+"\nEOF\n"), 0o755)
	// Fake ssh: authenticated marker + version output.
	sshPath := filepath.Join(dir, "ssh")
	os.WriteFile(sshPath, []byte("#!/bin/sh\necho 'debug1: Authenticated to 127.0.0.1 (publickey).' 1>&2\necho 7.6.10\nexit 0\n"), 0o755)
	transport.SSHBinOverride = sshPath
	transport.KeyscanBinOverride = keyscanPath
	defer func() { transport.SSHBinOverride = ""; transport.KeyscanBinOverride = "" }()

	ident := filepath.Join(dir, "id")
	os.WriteFile(ident, []byte("dummy-reference"), 0o600)
	h := &config.Host{
		Alias: "fake1", Hostname: "127.0.0.1", Port: bannerServer(t), User: "setupai",
		OS: "windows", Shell: "powershell7", IdentityFile: ident, TrustZone: "lab",
		AllowAuth: true, TimeoutSeconds: 5,
		HostKeys: []config.HostKeyPin{{Type: "ssh-ed25519", SHA256: fp}},
	}
	r := Run(context.Background(), h)
	if r.Code != CodeVerified {
		t.Fatalf("got %s stages=%+v hostkeys=%v", r.Code, r.Stages, r.HostKeys)
	}
	if r.RemoteOut != "7.6.10" {
		t.Fatalf("remote out %q", r.RemoteOut)
	}
}
