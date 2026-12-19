package visualfloor

import (
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestVerificationTracksGameInputs(t *testing.T) {
	root := t.TempDir()
	write := func(path, content string) {
		t.Helper()
		if e := os.WriteFile(filepath.Join(root, path), []byte(content), 0644); e != nil {
			t.Fatal(e)
		}
	}
	for _, dir := range []string{"assets", "src"} {
		if e := os.Mkdir(filepath.Join(root, dir), 0755); e != nil {
			t.Fatal(e)
		}
	}
	write("project.json", "{}")
	write("flix.toml", "")
	initial, e := Stamp(root)
	if e != nil || Verify(root, initial) != nil {
		t.Fatal("initial template", e)
	}
	write("src/View.flix", "changed")
	if Verify(root, "") != nil || Verify(root, initial) == nil {
		t.Fatal("only opted-in games should require verification")
	}
	current, e := Stamp(root)
	if e != nil {
		t.Fatal(e)
	}
	if e = Save(root, current, "play", "stats", 4); e != nil {
		t.Fatal(e)
	}
	if e = Verify(root, initial); e != nil {
		t.Fatal(e)
	}
	git := func(args ...string) {
		t.Helper()
		cmd := exec.Command("git", args...)
		cmd.Dir = root
		if b, e := cmd.CombinedOutput(); e != nil {
			t.Fatalf("%v %s", e, b)
		}
	}
	for _, key := range []string{"GIT_INDEX_FILE", "GIT_DIR", "GIT_WORK_TREE"} {
		t.Setenv(key, "")
		os.Unsetenv(key)
	}
	git("init", "-q")
	git("add", "src", "project.json", "flix.toml")
	if VerifyCommit(root, initial) == nil {
		t.Fatal("unstaged report accepted")
	}
	git("add", Receipt)
	if e = VerifyCommit(root, initial); e != nil {
		t.Fatal(e)
	}
	write("assets/art.json", "{}")
	if Verify(root, initial) == nil || Save(root, current, "play", "stats", 4) == nil {
		t.Fatal("stale report accepted")
	}
}
