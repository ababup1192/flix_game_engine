package webpages

import (
	"bytes"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

type fixture struct {
	game, src string
	out       bytes.Buffer
	calls     []string
	failOn    string
}

func newFixture(t *testing.T) *fixture {
	t.Helper()
	t.Setenv("GIT_AUTHOR_NAME", "t")
	t.Setenv("GIT_AUTHOR_EMAIL", "t@example.invalid")
	t.Setenv("GIT_COMMITTER_NAME", "t")
	t.Setenv("GIT_COMMITTER_EMAIL", "t@example.invalid")
	f := &fixture{game: t.TempDir(), src: t.TempDir()}
	put(t, f.game, ".gitignore", "build/\n")
	for _, args := range [][]string{{"init", "-q"}, {"add", "-A"}, {"commit", "-qm", "t"}, {"remote", "add", "origin", "https://github.com/me/game.git"}} {
		if _, err := git(f.game, args...); err != nil {
			t.Fatal(err)
		}
	}
	put(t, f.src, "index.html", "1")
	put(t, f.src, "old.txt", "1")
	put(t, f.src, "bundle.json", "{}")
	return f
}

func put(t *testing.T, dir, name, body string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(dir, name), []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func (f *fixture) run(change func(*Options)) int {
	f.out.Reset()
	f.calls = nil
	o := Options{Game: f.game, Dest: "play", Src: f.src, Out: &f.out, Err: &f.out, Fge: func(args ...string) error {
		f.calls = append(f.calls, args[0])
		if args[0] == f.failOn {
			return errors.New("x")
		}
		return nil
	}}
	if change != nil {
		change(&o)
	}
	return Run(o)
}

func (f *fixture) page(name string) bool {
	_, err := os.Stat(filepath.Join(f.game, "build", "gh-pages", "play", name))
	return err == nil
}

func (f *fixture) commits(t *testing.T) string {
	t.Helper()
	n, err := git(f.game, "rev-list", "--count", "gh-pages")
	if err != nil {
		t.Fatal(err)
	}
	return n
}

func TestStageCommitsOnceAndReplacesFiles(t *testing.T) {
	f := newFixture(t)
	if code := f.run(nil); code != 0 || !f.page("old.txt") || f.commits(t) != "1" {
		t.Fatalf("終了コード %d\n%s", code, f.out.String())
	}
	if !strings.Contains(f.out.String(), "https://me.github.io/game/play/") || !strings.Contains(f.out.String(), "push origin gh-pages") {
		t.Fatalf("次に打つ物が出ていない\n%s", f.out.String())
	}
	if code := f.run(nil); code != 0 || f.commits(t) != "1" {
		t.Fatalf("同じ中身なのにコミットした（終了コード %d）", code)
	}
	_ = os.Remove(filepath.Join(f.src, "old.txt"))
	if code := f.run(nil); code != 0 || f.page("old.txt") || f.commits(t) != "2" {
		t.Fatalf("消えたファイルが残っている（終了コード %d）\n%s", code, f.out.String())
	}
}

func TestStageStopsOnAudio(t *testing.T) {
	f := newFixture(t)
	put(t, f.src, "bundle.json", `{"sounds":[{"name":"bgm","path":"a.ogg"}]}`)
	if code := f.run(nil); code != 1 || f.page("index.html") {
		t.Fatalf("終了コード %d", code)
	}
	if code := f.run(func(o *Options) { o.AudioOK = true }); code != 0 {
		t.Fatalf("AUDIO=ok で終了コード %d\n%s", code, f.out.String())
	}
}

func TestStageStopsBeforeTouchingTheBranch(t *testing.T) {
	f := newFixture(t)
	f.failOn = "web-check"
	if code := f.run(nil); code != 1 || f.page("index.html") {
		t.Fatalf("終了コード %d", code)
	}
}

func TestStageRefusesDirtyWorktree(t *testing.T) {
	f := newFixture(t)
	f.run(nil)
	put(t, filepath.Join(f.game, "build", "gh-pages"), "mine.txt", "x")
	if code := f.run(nil); code != 1 || !strings.Contains(f.out.String(), "未コミット") {
		t.Fatalf("終了コード %d\n%s", code, f.out.String())
	}
}

func TestStageRefusesOverlap(t *testing.T) {
	f := newFixture(t)
	f.run(nil)
	page := filepath.Join(f.game, "build", "gh-pages", "play")
	if code := f.run(func(o *Options) { o.Src = page }); code != 1 || !f.page("index.html") {
		t.Fatalf("終了コード %d・置いた頁が消えた", code)
	}
}

func TestDestMustStayInside(t *testing.T) {
	for _, bad := range []string{"", ".", "/x", "../x", "a/../..", "./x", ".git"} {
		if _, err := cleanDest(bad); err == nil {
			t.Errorf("%q を受けた", bad)
		}
	}
	if got, err := cleanDest("a/b/"); err != nil || got != "a/b" {
		t.Errorf("%q %v", got, err)
	}
}
