package launcher

import (
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// lintStep は軽い検査 1 つ（fge-go を args で流す）。
type lintStep struct {
	name string
	args []string
}

// lintSteps は `bin/fge lint` が流す engine の検査（mk/game.mk の lint と同じ並び）。
var lintSteps = []lintStep{
	{"text-audit", []string{"text-audit", "--root", "."}},
	{"z-audit", []string{"z-audit", "--root", "."}},
	{"video-entries", []string{"video-entries", "--check", "--root", "."}},
	{"doc-refs", []string{"doc-refs", "--root", "."}},
	{"record-wrap", []string{"record-wrap", "--all", "--root", "."}},
	{"bgm", []string{"bgm", "check"}},
	{"forbid", []string{"forbid", "--all", "--root", "."}},
}

// Lint は engine の軽い検査と project.json の lint の作業を全部流し、落ちた名前を最後に並べる。
func (l *Launcher) Lint(vars map[string]string) int {
	if err := l.linkRules(); err != nil {
		fmt.Fprintln(l.Stderr, "lint:", err)
		return 2
	}
	var failed []string
	note := func(name string, code int) {
		if code != 0 {
			failed = append(failed, name)
		}
	}
	for _, s := range lintSteps {
		cmd := l.wire(exec.Command(l.Self, s.args...))
		cmd.Env = withEnv(os.Environ(), vars)
		note(s.name, runCode(cmd))
	}
	exists := func(p string) bool {
		_, err := os.Stat(filepath.Join(l.Root, filepath.FromSlash(p)))
		return err == nil
	}
	// WhyNot: flixlint を submodule で持つゲームでは流さない — 上限の取り方まで自前で持っていて、そのゲームの Makefile が流す。
	if exists("lint/rules.flix") && !exists("flixlint/bin/flixlint") {
		note("lint-flixlint", l.LintFlixlint(vars))
	}
	for _, name := range l.Project.Lint {
		note(name, l.Task(name, vars))
	}
	// WhyNot: lintSteps に入れない — ほかの指摘で src を直すと絵が古くなるので、最後に見て、直し終えてから 1 回だけ描かせる。
	cmd := l.wire(exec.Command(l.Self, "catalog", "check", "--lint"))
	cmd.Env = withEnv(os.Environ(), vars)
	if runCode(cmd) != 0 {
		if len(failed) > 0 {
			fmt.Fprintln(l.Stderr, "[lint] カタログは、ほかの指摘を全部直してから bin/fge catalog build を 1 回流す")
		}
		failed = append(failed, "catalog")
	}
	if len(failed) > 0 {
		fmt.Fprintf(l.Stderr, "[lint] 落ちた物: %s\n", strings.Join(failed, " "))
		return 1
	}
	return 0
}

// linkRules は engine のリポの中のテンプレートにだけ、無い規約（bin/lint-rules/*.json）を engine の物へつなぐ。
// 産んだゲームには new-game が写すので要らない。
//
// WhyNot: 写さずにリンクにする — 写すと engine の規約を直しても古いまま残る。リンクを張れない Windows だけ写す。
func (l *Launcher) linkRules() error {
	rel, err := filepath.Rel(filepath.Join(l.Engine, "templates"), l.Root)
	if err != nil || rel == "." || strings.HasPrefix(rel, "..") {
		return nil
	}
	rules, err := filepath.Glob(filepath.Join(l.Engine, "bin", "lint-rules", "*.json"))
	if err != nil {
		return err
	}
	dir := filepath.Join(l.Root, "bin", "lint-rules")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	for _, from := range rules {
		to := filepath.Join(dir, filepath.Base(from))
		if strings.HasSuffix(from, ".local.json") {
			continue
		}
		if _, err := os.Stat(to); err == nil {
			continue
		}
		if os.Symlink(from, to) == nil {
			continue
		}
		if err := copyTo(from, to); err != nil {
			return err
		}
	}
	return nil
}

func copyTo(from, to string) error {
	in, err := os.Open(from)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.Create(to)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}

// GallerySounds は効果音を debug/sounds/ へ集め、波形とスペクトログラムを debug/sounds.png（BGM は debug/music.png）に描く。
//
// WhyNot: build/shots/ へ書かない — そこは比べる描き出しの置き場で、reference-check が名前の集合を突き合わせる。
func (l *Launcher) GallerySounds() int {
	glob := func(patterns ...string) []string {
		var out []string
		for _, p := range patterns {
			found, _ := filepath.Glob(filepath.Join(l.Root, filepath.FromSlash(p)))
			out = append(out, found...)
		}
		return out
	}
	sfx := glob("assets/sfx/*.wav")
	if len(sfx) == 0 {
		fmt.Fprintln(l.Stderr, "[gallery-sounds] assets/sfx/*.wav がありません（効果音を持つゲームなら先に bin/fge render --all）")
		return 1
	}
	dir := filepath.Join(l.Root, "debug", "sounds")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		fmt.Fprintln(l.Stderr, "[gallery-sounds]", err)
		return 1
	}
	for _, f := range sfx {
		if err := copyTo(f, filepath.Join(dir, filepath.Base(f))); err != nil {
			fmt.Fprintln(l.Stderr, "[gallery-sounds]", err)
			return 1
		}
	}
	draw := func(out string, from ...string) int {
		return runCode(l.wire(exec.Command(l.Self, append(append([]string{"waveform"}, from...), "--out", out)...)))
	}
	if draw("debug/sounds.png", "debug/sounds") != 0 {
		return 1
	}
	music := glob("assets/music/*.wav", "assets/bgm/*.wav")
	if len(music) == 0 {
		fmt.Fprintln(l.Stdout, "[gallery-sounds] BGM の WAV が無いので music.png は作りません")
		return 0
	}
	if draw("debug/music.png", music...) != 0 {
		return 1
	}
	return 0
}
