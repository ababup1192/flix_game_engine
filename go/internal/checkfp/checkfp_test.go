package checkfp

import (
	"os"
	"path/filepath"
	"strconv"
	"testing"
	"time"
)

func put(t *testing.T, root, rel, body string) {
	t.Helper()
	p := filepath.Join(root, filepath.FromSlash(rel))
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func game(t *testing.T) string {
	root := t.TempDir()
	put(t, root, "flix.toml", "[package]\n")
	put(t, root, "src/A.flix", "mod A {}\n")
	put(t, root, "test/T.flix", "mod T {}\n")
	return root
}

func sigOf(root string) string { return Sig(root, Scan(root, nil), filepath.Join(root, "bin", "flix")) }

func TestMtimeOnlyChangeKeepsSig(t *testing.T) {
	root := game(t)
	before := sigOf(root)
	later := time.Now().Add(time.Hour)
	os.Chtimes(filepath.Join(root, "src", "A.flix"), later, later)
	if got := sigOf(root); got != before {
		t.Errorf("同じ中身の mtime だけの変化で sig が変わった")
	}
}

func TestOneCharChangesSig(t *testing.T) {
	root := game(t)
	before := sigOf(root)
	put(t, root, "src/A.flix", "mod B {}\n")
	if sigOf(root) == before {
		t.Errorf("中身が変わったのに sig が同じ")
	}
}

func TestBuildDirIsIgnored(t *testing.T) {
	root := game(t)
	before := Scan(root, nil)
	put(t, root, "build/X.flix", "x")
	put(t, root, ".test-logs/Y.flix", "y")
	put(t, root, ".git/Z.flix", "z")
	if d := Scan(root, nil).Diff(before); len(d) != 0 {
		t.Errorf("build・.git・.test-logs を見ている: %v", d)
	}
}

func TestAddedAndRemovedCountAsChanges(t *testing.T) {
	root := game(t)
	before := Scan(root, nil)
	put(t, root, "src/New.flix", "n")
	os.Remove(filepath.Join(root, "test", "T.flix"))
	d := Scan(root, nil).Diff(before)
	if len(d) != 2 || d[0] != "src/New.flix" || d[1] != "test/T.flix" {
		t.Errorf("新規と削除が差に出ない: %v", d)
	}
}

func TestChildPackageIsNotInParent(t *testing.T) {
	root := game(t)
	before := Scan(root, nil)
	put(t, root, "pkg/flix.toml", "[package]\n")
	put(t, root, "pkg/src/P.flix", "p")
	if d := Scan(root, nil).Diff(before); len(d) != 0 {
		t.Errorf("別の flix.toml を持つ子 dir を親に入れた: %v", d)
	}
}

func TestLibFpkgSwapChangesSig(t *testing.T) {
	root := game(t)
	put(t, root, "lib/github/fge.fpkg", "v1")
	before := sigOf(root)
	put(t, root, "lib/github/fge.fpkg", "v2-bigger")
	if sigOf(root) == before {
		t.Errorf("lib の fpkg の入れ替えで sig が変わらない")
	}
}

func TestLibCacheIsNotFollowed(t *testing.T) {
	root := game(t)
	shared := t.TempDir()
	put(t, shared, "a.jar", "1")
	os.MkdirAll(filepath.Join(root, "lib"), 0o755)
	if err := os.Symlink(shared, filepath.Join(root, "lib", "cache")); err != nil {
		t.Skip("symlink が作れない")
	}
	before := sigOf(root)
	put(t, shared, "b.jar", "2")
	if sigOf(root) != before {
		t.Errorf("lib/cache の先の変化で sig が変わった")
	}
}

func TestLayerSymlinkTargetAndLinkSetChangeSig(t *testing.T) {
	root := t.TempDir()
	real := t.TempDir()
	put(t, real, "L.flix", "1")
	put(t, root, "flix.toml", "x")
	os.MkdirAll(filepath.Join(root, "src"), 0o755)
	if err := os.Symlink(filepath.Join(real, "L.flix"), filepath.Join(root, "src", "L.flix")); err != nil {
		t.Skip("symlink が作れない")
	}
	before := sigOf(root)
	put(t, real, "L.flix", "22")
	mid := sigOf(root)
	if mid == before {
		t.Errorf("リンクの先の中身が変わっても sig が同じ")
	}
	put(t, real, "M.flix", "m")
	os.Symlink(filepath.Join(real, "M.flix"), filepath.Join(root, "src", "M.flix"))
	if sigOf(root) == mid {
		t.Errorf("リンクが足されても sig が同じ")
	}
}

func TestFlixJarNextToBinChangesSig(t *testing.T) {
	root := game(t)
	bin := filepath.Join(root, "bin", "flix")
	put(t, root, "bin/flix.jar", "j1")
	before := Sig(root, Scan(root, nil), bin)
	put(t, root, "bin/flix.jar", "j2-bigger")
	if Sig(root, Scan(root, nil), bin) == before {
		t.Errorf("使う bin/flix の flix.jar が変わっても sig が同じ")
	}
	other := filepath.Join(t.TempDir(), "bin", "flix")
	put(t, filepath.Dir(filepath.Dir(other)), "bin/flix.jar", "x")
	a := Sig(root, Scan(root, nil), bin)
	put(t, filepath.Dir(filepath.Dir(other)), "bin/flix.jar", "xyz")
	if Sig(root, Scan(root, nil), bin) != a {
		t.Errorf("使わない bin/flix の jar で sig が変わった")
	}
}

func TestRecordRoundTripAndPerDir(t *testing.T) {
	root := game(t)
	WriteRecord(root, root, &Record{Dir: root, Sig: "s1", Code: 1})
	pkg := filepath.Join(root, "pkg")
	if ReadRecord(root, pkg) != nil {
		t.Errorf("別の dir の記録を返した")
	}
	if r := ReadRecord(root, root); r == nil || r.Sig != "s1" || r.Code != 1 {
		t.Errorf("記録が読み戻せない: %v", r)
	}
}

func TestLockIsExclusiveAndDeadOwnerIsTaken(t *testing.T) {
	root := t.TempDir()
	a, ok := TryLock(root)
	if !ok {
		t.Fatal("最初の鍵が取れない")
	}
	if _, ok := TryLock(root); ok {
		t.Errorf("取られている鍵が取れた")
	}
	if !LockHeld(root) {
		t.Errorf("持たれている鍵が持たれていないと見える")
	}
	a.Release()
	os.MkdirAll(filepath.Dir(lockPath(root)), 0o755)
	os.WriteFile(lockPath(root), []byte("999999 "+itoa(time.Now().Unix())+"\n"), 0o644)
	b, ok := TryLock(root)
	if !ok {
		t.Errorf("死んだ持ち主の鍵を奪えない")
	}
	b.Release()
}

func itoa(n int64) string { return strconv.FormatInt(n, 10) }
