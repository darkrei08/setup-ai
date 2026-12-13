package cli

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

func TestConfigCheckMissingInventory(t *testing.T) {
	t.Setenv("SETUPAI_REMOTE_HOSTS", filepath.Join(t.TempDir(), "nope.json"))
	code, _, _ := run(t, "config", "check")
	if code != 2 {
		t.Fatalf("code=%d want 2", code)
	}
}

func TestConfigCheckMalformedJSON(t *testing.T) {
	p := filepath.Join(t.TempDir(), "bad.json")
	if err := os.WriteFile(p, []byte("{not json"), 0o600); err != nil {
		t.Fatal(err)
	}
	t.Setenv("SETUPAI_REMOTE_HOSTS", p)
	code, _, _ := run(t, "config", "check")
	if code != 2 {
		t.Fatalf("code=%d want 2", code)
	}
}

func TestProvisionPlanJSON(t *testing.T) {
	fp, _ := fakeEnv(t)
	writeHosts(t, invWithPin(fp, false))
	code, out, _ := run(t, "provision", "fake1", "--plan", "--json")
	if code != 0 {
		t.Fatalf("code=%d out=%s", code, out)
	}
	var v map[string]interface{}
	if err := json.Unmarshal([]byte(out), &v); err != nil {
		t.Fatalf("plan json: %v\n%s", err, out)
	}
	if v["alias"] != "fake1" || v["plan"] == nil {
		t.Fatalf("plan JSON missing fields: %v", v)
	}
}

func TestProvisionApplyJSON(t *testing.T) {
	fp, _ := fakeEnv(t)
	writeHosts(t, invWithPin(fp, false))
	code, out, _ := run(t, "provision", "fake1", "--apply", "--json")
	if code != 3 {
		t.Fatalf("code=%d want 3 (disabled)", code)
	}
	var v map[string]string
	if err := json.Unmarshal([]byte(out), &v); err != nil || v["error"] == "" {
		t.Fatalf("apply JSON wants error field: %v out=%s", err, out)
	}
}
