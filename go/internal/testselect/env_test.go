package testselect

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func gitIn(t *testing.T, dir string, args ...string) string {
	t.Helper()
	cmd := exec.Command("git", append([]string{"-c", "user.email=t@t", "-c", "user.name=t"}, args...)...)
	cmd.Dir = dir
	out, err := cmd.CombinedOutput()
	if err != nil {
		t.Fatalf("git %v: %v %s", args, err, out)
	}
	return strings.TrimSpace(string(out))
}

// 木のハッシュを base にしても差が出て、jar の pin の行だけの flix.toml を pin の差と読む。
func TestChangesFromTreeReadsJarPinOnly(t *testing.T) {
	dir := t.TempDir()
	pin := func(h string) string {
		return "[jar-dependencies]\n\"fge-gl-" + h + ".jar\" = \"url:https://x/fge-gl-" + h + "/fge-gl-" + h + ".jar\"\n"
	}
	gitIn(t, dir, "init", "-q")
	os.WriteFile(filepath.Join(dir, "flix.toml"), []byte(pin("7f46d84937d1")), 0o644)
	gitIn(t, dir, "add", ".")
	gitIn(t, dir, "commit", "-q", "-m", "a")
	tree := gitIn(t, dir, "rev-parse", "HEAD^{tree}")
	os.WriteFile(filepath.Join(dir, "flix.toml"), []byte(pin("30cbd4f7d1db")), 0o644)
	gitIn(t, dir, "commit", "-qam", "b")
	list, err := ChangesFrom(dir, tree)
	if err != nil || len(list) != 1 || !list[0].JarPinOnly {
		t.Errorf("list=%+v err=%v", list, err)
	}
}
