// Package scaffold は新しいゲームをテンプレートから作る（make new-game と fge new の中身）。決まりの本文は plans/windows.md 5 節の #3。
//
// テンプレートを写す → 既定の名前・題・大きさ（と古い版の __NAME__ などの字）を置き換える → lib に engine_full と依存を置く → git init → agents-pack と fge-go を配る →
// check → test → lint-flixlint → render-all を通し、最後に写しの最初の commit を作る。置き換えの規則は前の make new-game の perl の 1 行と同じ。
package scaffold

import (
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
	"github.com/ababup1192/flix_game_engine/go/internal/cmdhint"
	"github.com/ababup1192/flix_game_engine/go/internal/mvncache"
	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
	"github.com/ababup1192/flix_game_engine/go/internal/precommit"
	"github.com/ababup1192/flix_game_engine/go/internal/syncagents"
	"github.com/ababup1192/flix_game_engine/go/internal/visualfloor"
)

// 既定（make new-game の TEMPLATE・W・H の既定と同じ）。
const (
	DefaultTemplate = "game-starter"
	DefaultW        = 480
	DefaultH        = 300
)

// テンプレートが本物として持つ名前と題。make new-game は新しいゲームの名前・題へ置き換える。
// 古い版のテンプレートが持つ __NAME__ などの字は、Tokens の置き換えで引き続き受ける。
const (
	TemplateName  = "mygame"
	TemplateTitle = "My Game"
)

var (
	packageNameRe  = regexp.MustCompile(`^[a-z][a-z0-9_]*$`)
	templateNameRe = regexp.MustCompile(`^[a-z][a-z0-9-]*$`)
	digitsRe       = regexp.MustCompile(`^[0-9]+$`)
	styleHeadRe    = regexp.MustCompile(`^(## この(?:画面|ゲーム)の画風)\s*$`)
)

// generatedDirs はどのテンプレートからも写さない根のフォルダ。
// WhyNot: build を写さない — テンプレ 1 本で 500MB 級に育ち、パッケージ名が変わるのでどのみち使えない。lib は engine_full から置き直す。
var generatedDirs = map[string]bool{
	"lib": true, "build": true, "debug": true, "gallery": true, ".devbox": true, ".test-logs": true,
}

// Request は作るゲーム 1 本の注文。
type Request struct {
	Engine   string
	Game     string
	Name     string
	Title    string
	Template string
	// W・H は人が渡した字のまま（空なら既定）。
	W, H string
	// Topics は project.json の agentDocs.topics を上書きする分野（"3d,web" の形・空ならテンプレートの値のまま）。
	Topics string
	// PackNote は配った engine の時に最後の「配られた物は版上げで上書きされる」の 1 行を出すか（fge new は自分で出すので false）。
	PackNote bool
	// NextSteps は最後の「次にやること」の案内を出すか（fge new は自分で出すので false）。
	NextSteps bool
	GOOS      string
	GOARCH    string
}

// Steps は産声の確認に起こすゲームの作業。
type Steps interface {
	Check(game string) error
	Test(game string) error
	LintFlixlint(game string) error
	RenderAll(game string) error
}

// Deps は外の世界とつなぐ所。テストは差し替える。
type Deps struct {
	OnStep     func(string)
	Out        io.Writer
	Steps      Steps
	Git        func(args ...string) error
	SyncAgents func(engine, game, version string) error
	LinkCache  func(game string) string
	CacheDir   func() string
	// Commit は写した物だけの最初の commit を作る（nil なら作らない）。作らなかった時は false。
	Commit func(game, message string) (bool, error)
}

// DefaultDeps は本物の git・sync-agents・共有の置き場を使う。
func DefaultDeps(out io.Writer, steps Steps) Deps {
	return Deps{
		Out:   out,
		Steps: steps,
		Git: func(args ...string) error {
			c := exec.Command("git", args...)
			c.Stdout, c.Stderr = out, out
			return c.Run()
		},
		SyncAgents: func(engine, game, version string) error {
			return RunSyncAgents(out, engine, game, version)
		},
		LinkCache: mvncache.Link,
		CacheDir: func() string {
			d, _ := mvncache.Dir()
			return d
		},
		Commit: func(game, message string) (bool, error) { return CommitSeed(out, game, message) },
	}
}

// CommitSeed は game の作業ツリー（.gitignore の物は除く）を 1 つの commit にする。git の名前か email が無い機械では作らず 1 行言って false を返す。
// WhyNot: フックを飛ばさない — pre-commit は通す。ただし写した全部の行が「足した行」になって検査が止まるので、
// 作り手の印（precommit.SeedCommitEnv）を付ける。印はまだ commit が無い時にだけ効く。
// 写した部品だけの commit（addon add）からも使えるよう、new-game から切り出してある。
func CommitSeed(out io.Writer, game, message string) (bool, error) {
	for _, key := range []string{"user.name", "user.email"} {
		v, err := exec.Command("git", "-C", game, "config", key).Output()
		if err != nil || strings.TrimSpace(string(v)) == "" {
			fmt.Fprintf(out, "[new-game] ゲームは作成済みです。変更履歴を Git に保存する場合は %s を設定してください\n", key)
			return false, nil
		}
	}
	for _, args := range [][]string{{"add", "-A"}, {"commit", "-q", "-m", message}} {
		c := exec.Command("git", append([]string{"-C", game}, args...)...)
		c.Env = append(os.Environ(), precommit.SeedCommitEnv+"=1")
		c.Stdout, c.Stderr = out, out
		if err := c.Run(); err != nil {
			return false, fmt.Errorf("git %s: %v", args[0], err)
		}
	}
	return true, nil
}

// RunSyncAgents は agents-pack をゲームに配る（make sync-agents の Go の半分）。
func RunSyncAgents(out io.Writer, engine, game, version string) error {
	var o, e strings.Builder
	code, err := syncagents.Run(&o, &e, engine, []string{"--game", game, "--version", version})
	io.WriteString(out, e.String())
	io.WriteString(out, o.String())
	if err != nil {
		return fmt.Errorf("sync-agents: %v", err)
	}
	if code != 0 {
		return fmt.Errorf("sync-agents が %d で終わりました", code)
	}
	return nil
}

// Validate は注文を確かめ、既定を埋めた物を返す（make new-game の頭の検査と同じ）。
func Validate(r Request) (Request, error) {
	if r.Game == "" {
		return r, fmt.Errorf("GAME を指定してください (make new-game GAME=/abs/path NAME=mygame TITLE=題名 W=240 H=320)")
	}
	if !filepath.IsAbs(r.Game) {
		return r, fmt.Errorf("GAME は絶対パスで指定してください: %s", r.Game)
	}
	if _, err := os.Lstat(r.Game); err == nil {
		return r, fmt.Errorf("生成先が既に存在します: %s", r.Game)
	}
	if r.Name == "" {
		return r, fmt.Errorf("NAME を指定してください（Flix パッケージ名）")
	}
	if !packageNameRe.MatchString(r.Name) {
		return r, fmt.Errorf("NAME が不正です: %s（小文字英字はじまり・英小文字/数字/_ のみ）", r.Name)
	}
	if r.W != "" && !digitsRe.MatchString(r.W) {
		return r, fmt.Errorf("W が数値ではありません: %s", r.W)
	}
	if r.H != "" && !digitsRe.MatchString(r.H) {
		return r, fmt.Errorf("H が数値ではありません: %s", r.H)
	}
	if r.Template == "" {
		r.Template = DefaultTemplate
	}
	if !templateNameRe.MatchString(r.Template) {
		return r, fmt.Errorf("TEMPLATE が不正です: %s", r.Template)
	}
	if info, err := os.Stat(filepath.Join(r.Engine, "templates", r.Template)); err != nil || !info.IsDir() {
		return r, fmt.Errorf("templates/%s がありません", r.Template)
	}
	if r.Title == "" {
		r.Title = r.Name
	}
	if r.Topics != "" {
		if _, err := agentdocs.ParseTopicsFlag(r.Topics); err != nil {
			return r, fmt.Errorf("TOPICS: %v", err)
		}
	}
	return r, nil
}

// Tokens は置き換える字と値（この順に置き換える。__WW__ を __W__ より先にしないと __W__ が W の 2 字を食う）。
func Tokens(name, title string, w, h int) [][2]string {
	return [][2]string{
		{"__NAME__", name},
		{"__TITLE__", title},
		{"__WW__", strconv.Itoa(w * 2)},
		{"__WH__", strconv.Itoa(h * 2)},
		{"__W__", strconv.Itoa(w)},
		{"__H__", strconv.Itoa(h)},
	}
}

// ApplyTokens は text の字を順に置き換える。
func ApplyTokens(text string, tokens [][2]string) string {
	for _, t := range tokens {
		text = strings.ReplaceAll(text, t[0], t[1])
	}
	return text
}

// ApplyDefaults は text のテンプレート既定の名前と題を、新しいゲームの名前と題へ置き換える。
// 名前を先にする: 題に TemplateName が含まれても、題の中は書き換えない。
func ApplyDefaults(text, name, title string) string {
	text = strings.ReplaceAll(text, TemplateName, name)
	return strings.ReplaceAll(text, TemplateTitle, title)
}

type dimRule struct {
	re     *regexp.Regexp
	window int // 窓の寸法なら 2（design の倍）、そうでなければ 1
	height bool
}

// dimRules はテンプレートの大きさを持つファイルと行。
// WhyNot: 480 や 300 を全ファイルで置換しない — 他の数にも現れる。決めたファイルの決めた行だけを書き換える。
var dimRules = map[string][]dimRule{
	"project.json": {
		{regexp.MustCompile(`("designWidth":\s*)\d+`), 1, false},
		{regexp.MustCompile(`("designHeight":\s*)\d+`), 1, true},
		{regexp.MustCompile(`("windowWidth":\s*)\d+`), 2, false},
		{regexp.MustCompile(`("windowHeight":\s*)\d+`), 2, true},
	},
	"project.schema.json": {
		{regexp.MustCompile(`("designWidth":[^\n]*"default":\s*)\d+`), 1, false},
		{regexp.MustCompile(`("designHeight":[^\n]*"default":\s*)\d+`), 1, true},
		{regexp.MustCompile(`("windowWidth":[^\n]*"default":\s*)\d+`), 2, false},
		{regexp.MustCompile(`("windowHeight":[^\n]*"default":\s*)\d+`), 2, true},
	},
	"src/World.flix": {
		{regexp.MustCompile(`(def designWidth\(\): Int32 = )\d+`), 1, false},
		{regexp.MustCompile(`(def designHeight\(\): Int32 = )\d+`), 1, true},
	},
}

// ApplyDimensions は rel（テンプレートの根からの相対パス）が大きさを持つファイルなら、その行を w×h（窓は 2 倍）へ書き換える。
func ApplyDimensions(rel, text string, w, h int) string {
	for _, r := range dimRules[rel] {
		n := w
		if r.height {
			n = h
		}
		repl := "${1}" + strconv.Itoa(n*r.window)
		text = r.re.ReplaceAllString(text, repl)
	}
	return text
}

// IsTokenTarget は置き換える物か（*.flix *.json *.toml *.md Makefile）。絵や音はそのまま写す。
func IsTokenTarget(base string) bool {
	if base == "Makefile" {
		return true
	}
	for _, ext := range []string{".flix", ".json", ".toml", ".md"} {
		if strings.HasSuffix(base, ext) {
			return true
		}
	}
	return false
}

// ExcludePaths は new-game.exclude の本文から写さないパスを取り出す。1 行に 1 つ・テンプレートの根からの相対・# から行末は注釈。
// WhyNot: / で始まる物と .. を含む物は読み飛ばす — 外す先がゲームのフォルダの外へ出る。
func ExcludePaths(text string) []string {
	var out []string
	for _, line := range strings.Split(text, "\n") {
		if i := strings.Index(line, "#"); i >= 0 {
			line = line[:i]
		}
		line = strings.TrimRight(line, " \t\r\n\v\f")
		if line == "" || strings.HasPrefix(line, "/") || strings.Contains(line, "..") {
			continue
		}
		out = append(out, path.Clean(line))
	}
	return out
}

// WithStyleNote は AGENTS.local.md の「この画面の画風」の見出しの下に、テンプレートの画風の仮置きの 1 行を足す。
//
// WhyNot: 見出しの行の改行ごと置き換える — 前の perl の 1 行（s/^(見出し)\s*$/$1\n\n（…）/）は \s* が行末の改行まで食い、
// 見出しの次の空行が仮置きの行の終わりになる。同じ形にそろえる。
func WithStyleNote(text, template string) string {
	note := "（テンプレ " + template + " の画風の仮置き。**最初に決めて、ここに** 自分の画風を書き直す — 決め方は画風の聞き取りスキル）"
	lines := strings.SplitAfter(text, "\n")
	for i, line := range lines {
		if m := styleHeadRe.FindStringSubmatch(line); m != nil {
			lines[i] = m[1] + "\n\n" + note
		}
	}
	return strings.Join(lines, "")
}

// LocalMk は作業コピーの engine から作った時に置く local.mk の本文。
// WhyNot: Windows の \ を / に直す — make と sh のクォートは \ と相性が悪く、java は / のパスを受け付ける。
func LocalMk(engine string) string {
	return "# このマシンの実行環境 (git には入れない — .gitignore 済み)。make new-game が生成。\n" +
		"# ?= なのは Studio が環境変数 ENGINE で渡してくる同梱 engine を勝たせるため。\n" +
		"ENGINE ?= " + filepath.ToSlash(engine) + "\n"
}

func (d Deps) printf(format string, args ...any) {
	fmt.Fprintf(d.Out, format, args...)
}

// Create はゲームを 1 本作る。途中で止まった時の作りかけは消さない（呼ぶ側が決める）。
func Create(r Request, d Deps) error {
	r, err := Validate(r)
	if err != nil {
		return err
	}
	version, err := EngineVersion(r.Engine)
	if err != nil {
		return err
	}
	ef, err := EngineFullFiles(r.Engine, version)
	if err != nil {
		return err
	}
	tplDir := filepath.Join(r.Engine, "templates", r.Template)
	w, h := DefaultW, DefaultH
	if r.W != "" {
		w, _ = strconv.Atoi(r.W)
	}
	if r.H != "" {
		h, _ = strconv.Atoi(r.H)
	}
	d.printf("[new-game] %s を作成します (NAME=%s TITLE=%s design=%dx%d TEMPLATE=%s)\n", r.Game, r.Name, r.Title, w, h, r.Template)

	if err := copyTemplate(tplDir, r.Game); err != nil {
		return err
	}
	for _, sub := range []string{"reference", "debug", "atelier"} {
		if err := os.MkdirAll(filepath.Join(r.Game, sub), 0o755); err != nil {
			return err
		}
	}
	if err := renameNameAssets(r.Game, r.Name); err != nil {
		return err
	}
	if err := replaceTokens(r.Game, Tokens(r.Name, r.Title, w, h)); err != nil {
		return err
	}
	if err := applyDefaults(r.Game, r.Name, r.Title, w, h); err != nil {
		return err
	}
	if err := rewriteFile(filepath.Join(r.Game, "AGENTS.local.md"), func(s string) string { return WithStyleNote(s, r.Template) }); err != nil {
		return err
	}
	if r.Topics != "" {
		if err := writeTopics(filepath.Join(r.Game, "project.json"), r.Topics); err != nil {
			return err
		}
	}
	// WhyNot: 配った engine では local.mk を書かない — ENGINE はゲームの Makefile が flix.toml の版から決める（版を上げると一緒に替わる）。
	if !IsBundle(r.Engine) {
		if err := os.WriteFile(filepath.Join(r.Game, "local.mk"), []byte(LocalMk(r.Engine)), 0o644); err != nil {
			return err
		}
	}
	if err := seedLib(r, ef, d); err != nil {
		return err
	}
	if err := d.Git("-C", r.Game, "init", "-q"); err != nil {
		return fmt.Errorf("git init: %v", err)
	}
	if err := d.Git("-C", r.Game, "config", "core.hooksPath", "bin/githooks"); err != nil {
		return fmt.Errorf("git config: %v", err)
	}
	if err := d.SyncAgents(r.Engine, r.Game, version); err != nil {
		return err
	}
	stamp, e := visualfloor.Stamp(r.Game)
	if e != nil {
		return e
	}
	visualInitial := ""
	if r.Template == DefaultTemplate {
		visualInitial = stamp
	}
	if e := plugins.StartTemplate(r.Game, plugins.Initials{Visual: visualInitial, Bgm: stamp, Catalog: stamp}); e != nil {
		return e
	}
	line, err := SyncFgeGo(r.Engine, r.Game, r.GOOS, r.GOARCH)
	if err != nil {
		return err
	}
	d.printf("%s\n", line)

	d.printf("[new-game] 産声の確認: check → test → lint-flixlint → render-all\n")
	for _, step := range []struct {
		name string
		run  func(string) error
	}{
		{"check", d.Steps.Check}, {"test", d.Steps.Test}, {"lint-flixlint", d.Steps.LintFlixlint}, {"render-all", d.Steps.RenderAll},
	} {
		if d.OnStep != nil {
			d.OnStep(step.name)
		}
		if err := step.run(r.Game); err != nil {
			return fmt.Errorf("産声の確認の %s で止まりました: %v", step.name, err)
		}
	}
	committed := false
	if d.Commit != nil {
		if committed, err = d.Commit(r.Game, r.Template+" から作った最初の版"); err != nil {
			return fmt.Errorf("最初の commit で止まりました（写した物に古い検査に触れる所があるはず。上の出力を読む）: %v", err)
		}
	}
	// 索引は産声の確認の後に裏で作り始める（最初の refactor が待たないように）。作る口を持たない Steps（テスト）では何もしない。
	if w, ok := d.Steps.(interface{ WarmIndex(game string) }); ok {
		w.WarmIndex(r.Game)
	}
	// WhyNot: fge new から呼ばれた時に案内を出さない — fge new が自分の「次にやること」を最後に出すので、2 回並ぶ。
	if r.NextSteps {
		printNext(r, d, committed)
	}
	return nil
}

func printNext(r Request, d Deps, committed bool) {
	run, refUpdate := cmdhint.CommandFor(r.GOOS, "run"), cmdhint.CommandFor(r.GOOS, "reference-update")
	d.printf("\n")
	d.printf("新しいゲームが産まれました: %s\n", r.Game)
	if cmdhint.UnderClaudeCode() {
		cwd, _ := os.Getwd()
		for _, line := range cmdhint.NewGameHookNote(filepath.Base(r.Game), cmdhint.WorkspaceHooksWired(cwd)) {
			d.printf("%s\n", line)
		}
	}
	d.printf("  次にやること:\n")
	d.printf("    cd %s && %s              … ウィンドウを開いて遊ぶ（矢印キーで移動）\n", r.Game, run)
	d.printf("    %s                 … いまの絵をリファレンス画像(基準)にする\n", refUpdate)
	d.printf("    %s              … ダッシュボードを開く（AI が置いた絵・案を選んで返す）\n", cmdhint.CommandFor(r.GOOS, "dashboard"))
	if _, err := os.Stat(filepath.Join(r.Game, "src", "Main.flix")); err == nil {
		d.printf("    cd %s && bin/fge refactor outline src/Main.flix   … このゲームの .flix の目次（索引は裏で作成済み・.flix は cat せずこれで読む）\n", r.Game)
	}
	if b, err := os.ReadFile(filepath.Join(r.Game, "AGENTS.local.md")); err == nil && strings.Contains(string(b), "## 見本の部分") {
		d.printf("    外せる見本の部分がある。外す順と目印は AGENTS.local.md の「見本の部分」\n")
	}
	// WhyNot: fge new から呼ばれた時に上書きの 1 行を出さない — fge new が同じ 1 行を最後に出すので、2 回並ぶ。
	if IsBundle(r.Engine) && r.PackNote {
		d.printf("  配られた skills・rules・AGENTS.md の共通部は版上げで上書きされる。ゲーム用に変えたい時は AGENTS.local.md に書くか、別の名前のスキルを足す。\n")
	}
	if committed {
		d.printf("  git init 済み・スターターの写しを最初の commit にしてあります。\n")
	} else {
		d.printf("  git init 済み・未コミットです。最初のコミットは自分の手で（make tape などは commit が要る）。\n")
	}
}

// copyTemplate はテンプレートをゲームへ写す（生成物と new-game.exclude の物は写さない）。
//
// WhyNot: 写した後に書けるようにする（u+w）— 配った engine は読み取り専用で開くので、そのまま写すとゲームのファイルまで
// 読み取り専用になり、AI も人も直せない。
func copyTemplate(tplDir, game string) error {
	var excludes []string
	if b, err := os.ReadFile(filepath.Join(tplDir, "new-game.exclude")); err == nil {
		excludes = ExcludePaths(string(b))
	}
	skip := func(rel string) bool {
		top := strings.SplitN(rel, "/", 2)[0]
		if generatedDirs[top] {
			return true
		}
		for _, p := range excludes {
			if rel == p || strings.HasPrefix(rel, p+"/") {
				return true
			}
		}
		return false
	}
	if err := os.MkdirAll(game, 0o755); err != nil {
		return err
	}
	return filepath.WalkDir(tplDir, func(p string, de fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(tplDir, p)
		if rel == "." {
			return nil
		}
		rel = filepath.ToSlash(rel)
		if skip(rel) {
			if de.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		dest := filepath.Join(game, filepath.FromSlash(rel))
		info, err := os.Lstat(p)
		if err != nil {
			return err
		}
		switch {
		case info.Mode()&fs.ModeSymlink != 0:
			return copySymlink(p, dest)
		case info.IsDir():
			return os.MkdirAll(dest, info.Mode().Perm()|0o700)
		default:
			return copyFile(p, dest, info.Mode().Perm()|0o200)
		}
	})
}

// copySymlink は symlink を symlink のまま写す（cp -R と同じ）。張れない機械（Windows）では指す先の中身を写す。
func copySymlink(src, dest string) error {
	target, err := os.Readlink(src)
	if err != nil {
		return err
	}
	if os.Symlink(target, dest) == nil {
		return nil
	}
	info, err := os.Stat(src)
	if err != nil {
		return nil
	}
	if info.IsDir() {
		return copyTree(src, dest)
	}
	return copyFile(src, dest, info.Mode().Perm()|0o200)
}

func copyFile(src, dest string, perm fs.FileMode) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
		return err
	}
	out, err := os.OpenFile(dest, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, perm)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		return err
	}
	if err := out.Close(); err != nil {
		return err
	}
	return os.Chmod(dest, perm)
}

// copyTree はフォルダを中身ごと写す（cp -R。symlink は指す先の中身を写す）。
func copyTree(src, dest string) error {
	return filepath.WalkDir(src, func(p string, de fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(src, p)
		to := filepath.Join(dest, rel)
		info, err := os.Stat(p)
		if err != nil {
			return err
		}
		if info.IsDir() {
			return os.MkdirAll(to, info.Mode().Perm()|0o700)
		}
		return copyFile(p, to, info.Mode().Perm()|0o200)
	})
}

// renameNameAssets は assets/mygame.*（古い版のテンプレートは assets/__NAME__.*）を assets/<名前>.* に替える。
func renameNameAssets(game, name string) error {
	dir := filepath.Join(game, "assets")
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	for _, e := range entries {
		rest, ok := strings.CutPrefix(e.Name(), "__NAME__.")
		if !ok {
			rest, ok = strings.CutPrefix(e.Name(), TemplateName+".")
		}
		if !ok || name == TemplateName {
			continue
		}
		if err := os.Rename(filepath.Join(dir, e.Name()), filepath.Join(dir, name+"."+rest)); err != nil {
			return err
		}
	}
	return nil
}

func applyDefaults(game, name, title string, w, h int) error {
	return filepath.WalkDir(game, func(p string, de fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if !de.Type().IsRegular() || !IsTokenTarget(de.Name()) {
			return nil
		}
		rel, _ := filepath.Rel(game, p)
		rel = filepath.ToSlash(rel)
		return rewriteFile(p, func(s string) string { return ApplyDimensions(rel, ApplyDefaults(s, name, title), w, h) })
	})
}

func replaceTokens(game string, tokens [][2]string) error {
	return filepath.WalkDir(game, func(p string, de fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if !de.Type().IsRegular() || !IsTokenTarget(de.Name()) {
			return nil
		}
		return rewriteFile(p, func(s string) string { return ApplyTokens(s, tokens) })
	})
}

// rewriteFile はファイルを fn で書き換える（無ければ何もしない・変わらなければ書かない）。
// writeTopics は産んだゲームの project.json の agentDocs.topics を topics（"3d,web"）に替える。
func writeTopics(p, topics string) error {
	list, err := agentdocs.ParseTopicsFlag(topics)
	if err != nil {
		return err
	}
	b, err := os.ReadFile(p)
	if err != nil {
		return fmt.Errorf("--topics を書く project.json が読めません: %v", err)
	}
	after, err := agentdocs.WithTopics(string(b), list)
	if err != nil {
		return err
	}
	return os.WriteFile(p, []byte(after), 0o644)
}

func rewriteFile(p string, fn func(string) string) error {
	b, err := os.ReadFile(p)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	after := fn(string(b))
	if after == string(b) {
		return nil
	}
	info, err := os.Stat(p)
	if err != nil {
		return err
	}
	return os.WriteFile(p, []byte(after), info.Mode().Perm())
}

// seedLib はゲームの lib に engine_full の束・lib/external・LWJGL の natives・lib/cache を置く。
func seedLib(r Request, ef EngineFull, d Deps) error {
	destDir := filepath.Join(r.Game, filepath.FromSlash(ef.Subpath))
	if err := os.MkdirAll(destDir, 0o755); err != nil {
		return err
	}
	// WhyNot: 置き場の束の 0444 のまま写さない — 次の engine-upgrade の入れ替えと人の手の差し替えで書けない。
	if err := copyFile(ef.Fpkg, filepath.Join(destDir, ef.FpkgName), 0o644); err != nil {
		return err
	}
	if err := copyFile(ef.Toml, filepath.Join(destDir, ef.TomlName), 0o644); err != nil {
		return err
	}
	ext := filepath.Join(r.Engine, "lib", "external")
	if info, err := os.Stat(ext); err == nil && info.IsDir() {
		if err := copyTree(ext, filepath.Join(r.Game, "lib", "external")); err != nil {
			return err
		}
	}
	// WhyNot: natives と GL の層の jar を手元から写す — flix.toml の jar-dependencies は coursier を通らず lib/cache にも入らないので、
	// 無ければ Flix が 1 本ずつ Maven Central へ取りに行き、続けて作ると 429 で止まる。
	// WhyNot: lib/external を glob で拾わない — gitignore の置き場に版を上げる前の jar が残り、2 つの版の natives が classpath に並ぶ。
	// ゲームへ写す toml が宣言する名前だけを写す。
	copied, missing := 0, 0
	for _, name := range jarDepsOf(ef.Toml) {
		to := filepath.Join(r.Game, "lib", "external", name)
		if _, err := os.Stat(to); err == nil {
			continue
		}
		from := firstNonEmpty(
			filepath.Join(r.Engine, "engine_full", "lib", "external", name),
			filepath.Join(r.Engine, "render_gl", "lib", "external", name),
		)
		if from == "" {
			missing++
			continue
		}
		if err := copyFile(from, to, 0o644); err != nil {
			return err
		}
		copied++
	}
	if copied > 0 || missing > 0 {
		d.printf("[new-game] jar-dependencies を engine の手元から %d 個写しました（手元に無い %d 個は初回ビルドで取りに行く）\n", copied, missing)
	}
	cache := filepath.Join(r.Engine, "lib", "cache")
	if info, err := os.Lstat(cache); err == nil && info.IsDir() {
		if err := copyTree(cache, filepath.Join(r.Game, "lib", "cache")); err != nil {
			return err
		}
	}
	// WhyNot: Windows で lib/cache を共有の置き場への symlink にしない — symlink は開発者モードでないと張れない。今まで通り lib/cache に取る。
	if r.GOOS != "windows" {
		if line := d.LinkCache(r.Game); line != "" {
			d.printf("%s\n", line)
		}
		d.printf("[new-game] lib/ を種付けしました（Maven の取り物は共有の置き場 %s を使う。無い物は初回ビルドで取りに行く）\n", d.CacheDir())
	} else {
		d.printf("[new-game] lib/ を種付けしました（Maven の取り物は lib/cache に取る。無い物は初回ビルドで取りに行く）\n")
	}
	return nil
}

var jarDepKeyRe = regexp.MustCompile(`^\s*"([^"]+\.jar)"\s*=`)

// jarDepsOf は toml の [jar-dependencies] の節が宣言する jar の名前を返す（読めなければ空）。
func jarDepsOf(toml string) []string {
	b, err := os.ReadFile(toml)
	if err != nil {
		return nil
	}
	var names []string
	in := false
	for _, line := range strings.Split(string(b), "\n") {
		t := strings.TrimSpace(line)
		if strings.HasPrefix(t, "[") {
			in = t == "[jar-dependencies]"
			continue
		}
		if m := jarDepKeyRe.FindStringSubmatch(line); in && m != nil {
			names = append(names, m[1])
		}
	}
	return names
}

// firstNonEmpty は paths のうち中身のある最初のファイルを返す（無ければ ""）。
// WhyNot: 大きさ 0 の物を使わない — 取りかけで止まった jar を写すと、Flix は在ると見て取り直さずビルドが落ち続ける。
func firstNonEmpty(paths ...string) string {
	for _, p := range paths {
		if info, err := os.Stat(p); err == nil && info.Mode().IsRegular() && info.Size() > 0 {
			return p
		}
	}
	return ""
}
