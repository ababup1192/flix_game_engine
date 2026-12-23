package precommit

// precommit — git commit の直前に走るゲート。
//
// 自分では何も判定せず、同じプロセスの中で検査のハンドラを順に呼んで結果を束ねる。
// 呼ぶ順と条件は bin/lint-rules/precommit.json が持つ。
//
// 出力の並びについて:
// 各検査の出力は Stdout / Stderr へその場で書き、ゲート自身が出す知らせだけを
// out へ貯めて呼び側 (main) に最後へ書かせる。2>&1 でまとめて受けても
// 「検査の出力が全部先・ゲートの知らせが後」の並びになる。

import (
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/cmdhint"
	"github.com/ababup1192/flix_game_engine/go/internal/docsync"
	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
)

// Lint は 1 本の検査の入口。out が stdout・errOut が stderr へ出す分。
type Lint func(out, errOut *strings.Builder, args []string) int

// Options は Run に渡す道具立て。
type Options struct {
	// Root はリポジトリのルート (絶対パスに直してから使う)。
	Root string
	// Args はコマンド名より後ろの引数 (--root は取り除いた後)。
	Args []string
	// Stdout / Stderr は各検査がその場で書く先。
	Stdout io.Writer
	Stderr io.Writer
	// Lints はサブコマンド名から検査の入口を引く表。
	Lints map[string]Lint
	// Images は「過去から追跡されている絵」の検査 (終了コードだけを見る)。
	Images func(root string) int
	// JSON は止めた検査を --json の配列で Stdout へ出す（人向けの知らせは Stderr へ移る）。
	JSON bool
	// Early は commit の前の先出し（early.go）。ステージでなく作業ツリーの変えた物へ、early の検査だけを流す。
	Early bool
	// Fge は project.json の precommit を流す bin/fge の実体。空なら今走っている実行ファイル。
	Fge string
}

type runner struct {
	opts   Options
	rules  *Rules
	root   string
	parent *strings.Builder
	// stops は止めた検査の出力・quiet は止めなかった検査の出力（build/precommit.log へ回す）。
	stops []section
	quiet []section
	final string
}

// ResolveRoot は根を絶対パスに直し、途中の symlink も解く。
// WhyNot: filepath.Abs だけで済ませないのは、macOS の /var → /private/var のような
// symlink の食い違いが残ると、検査が出すパスの見え方が変わるため。
func ResolveRoot(path string) (string, error) {
	abs, err := filepath.Abs(path)
	if err != nil {
		return "", fmt.Errorf("根のパスを解けません: %v", err)
	}
	if real, err := filepath.EvalSymlinks(abs); err == nil {
		return real, nil
	}
	return abs, nil
}

// SeedCommitEnv は make new-game などが「写した物だけの最初の commit」を作る時に付ける印。
// WhyNot: HEAD が無いだけでは省かない — 人の最初の commit まで検査を飛ばしてしまう。省くのは作り手が印を付け、かつ HEAD が無い時だけ。
// WhyNot: 省かずに検査すると、スターターから写した全部の行が「足した行」になり、写し物の古い lint で止まる。
const SeedCommitEnv = "FGE_SEED_COMMIT"

func isSeedCommit(root string) bool {
	if os.Getenv(SeedCommitEnv) != "1" {
		return false
	}
	return exec.Command("git", "-C", root, "rev-parse", "--verify", "-q", "HEAD").Run() != nil
}

// Run はゲートを走らせる。out には親が出す知らせだけが入る (呼び側が最後に書く)。
func Run(out *strings.Builder, opts Options) (int, error) {
	root, err := ResolveRoot(opts.Root)
	if err != nil {
		return 2, err
	}
	rules, err := LoadRules(root)
	if err != nil {
		return 2, err
	}
	r := &runner{opts: opts, rules: rules, root: root, parent: out}
	if isSeedCommit(root) {
		fmt.Fprintln(opts.Stderr, "[pre-commit] 写したスターターの最初の commit なので検査を省く（"+SeedCommitEnv+" と HEAD の無さの両方がそろった時だけ）")
		return 0, nil
	}

	// WhyNot: 根へ移ってから走らせるのは、検査が受け取るパスを根からの相対のままに
	// しておくため。移らないと出力に絶対パスが混ざる。
	old, err := os.Getwd()
	if err != nil {
		return 2, fmt.Errorf("いまの場所を取れません: %v", err)
	}
	if err := os.Chdir(root); err != nil {
		return 2, fmt.Errorf("根へ移れません: %v", err)
	}
	defer func() { _ = os.Chdir(old) }()

	if opts.Early {
		return r.runEarly(), nil
	}
	staged, err := r.stagedFiles()
	if err != nil {
		return 2, err
	}
	code, err := r.gate(staged)
	if err != nil {
		return code, err
	}
	// WhyNot: 塊を gate の中で書かないのは、画像・絵の差など r.parent へ貯める止めより前に出して並びを決めるため。
	note := r.writeTail()
	if r.opts.JSON {
		io.WriteString(r.opts.Stderr, r.parent.String())
		r.parent.Reset()
		io.WriteString(r.opts.Stderr, note+r.final)
		return code, nil
	}
	// WhyNot: 止めた知らせを最後に置くのは、読み手が末尾の 1 行で止まったかを見分けるため（log の知らせはその前）。
	r.parent.WriteString(note + r.final)
	return code, nil
}

// stagedFiles は今回ステージしたパス。--files が来ていればそちらを使う。
func (r *runner) stagedFiles() ([]string, error) {
	args := r.opts.Args
	// WhyNot: len(args) > 1 を見るのは、「--files だけ」で中身が空のときに
	// 「対象なし」と取らず、ステージを読みに行かせるため。
	if len(args) > 1 && args[0] == "--files" {
		return r.splitFiles(args[1:]), nil
	}
	cmd := exec.Command("git", "-C", r.root, "diff", "--cached",
		"--name-only", "--diff-filter=ACMR", "-z")
	out, err := cmd.Output()
	if err != nil {
		return nil, fmt.Errorf("git diff --cached が失敗しました: %v", err)
	}
	var paths []string
	for _, p := range strings.Split(string(out), "\x00") {
		if p != "" && !pxlib.InTestdata(p) {
			paths = append(paths, p)
		}
	}
	return paths, nil
}

// splitFiles は --files の後ろを 1 つずつのパスにする（a b・a,b・"a b" のどれでも）。
// 1 つの引数は、そのままでは在らず、空白とコンマで分けた物が全部在る時だけ分ける。
// WhyNot: いつも分けないのは、空白や $( を含む名前のファイルもそのまま口へ届けるため（ステージの物は在る）。
func (r *runner) splitFiles(args []string) []string {
	var out []string
	for _, a := range args {
		parts := strings.FieldsFunc(a, func(c rune) bool { return c == ',' || c == ' ' || c == '\t' || c == '\n' })
		if len(parts) > 1 && !exists(a) && allExist(parts) {
			out = append(out, parts...)
			continue
		}
		if len(parts) > 1 && !exists(a) && r.opts.Stderr != nil {
			fmt.Fprintf(r.opts.Stderr, "[pre-commit] --files の %q は在るパスでも、分けて全部在るパスでもない（1 つの名前として渡す）\n", a)
		}
		out = append(out, strings.TrimSuffix(a, ","))
	}
	return out
}

func exists(p string) bool {
	_, err := os.Stat(p)
	return err == nil
}

func allExist(ps []string) bool {
	for _, p := range ps {
		if !exists(p) {
			return false
		}
	}
	return true
}

func (r *runner) gate(staged []string) (int, error) {
	if len(staged) == 0 {
		return 0, nil
	}
	failed := false

	if msg := r.checkUseEngineToml(staged); msg != "" {
		failed = true
		fmt.Fprintln(r.parent, msg)
	}

	problems := r.checkStagedImages(staged)
	if len(problems) > 0 {
		failed = true
		fmt.Fprintf(r.parent, "[pre-commit] 画像 %d 件:\n", len(problems))
		for _, m := range problems {
			fmt.Fprintf(r.parent, "  %s\n", m)
		}
	}

	if drift := r.checkReferenceDrift(staged); len(drift) > 0 {
		failed = true
		fmt.Fprintf(r.parent, "[pre-commit] 絵の差 %d 件:\n", len(drift))
		for _, m := range drift {
			fmt.Fprintf(r.parent, "  %s\n", m)
		}
		fmt.Fprintf(r.parent, "  意図しない差なら、コミットせずに止めて報告する（差の中身を見るのは、ゲームなら %s・engine の作業場なら make diff DIR=templates/<名前>）。\n"+
			"  意図した差なら %s（テンプレは make -C templates/<名前> reference-update）で reference/SHA256SUMS.txt を直し、同じコミットに入れる。\n",
			cmdhint.Command("compare", "BASE=HEAD"), cmdhint.Command("reference-update"))
	}

	for _, c := range r.rules.Checks {
		matched := selectPaths(staged, c.When)
		if len(matched) == 0 {
			continue
		}
		var args []string
		args = append(args, c.Flags...)
		if c.Pass == "matched" {
			args = append(args, matched...)
		}
		code, err := r.runLint(c, args)
		if err != nil {
			return 2, err
		}
		if code != 0 {
			failed = true
		}
	}

	if len(selectPaths(staged, r.rules.DocsSync.When)) > 0 && r.runDocsSync() != 0 {
		failed = true
	}

	code, err := r.runLocal(staged)
	if err != nil {
		return 2, err
	}
	if code != 0 {
		failed = true
	}

	if failed {
		// WhyNot: フックを飛ばす書き方を案内しないのは、止めた理由を直さずに通す道を
		// 止めた本人が示すことになるため（エージェントはそのまま使う）。
		r.final = "[pre-commit] 止めました。上の文を読んで直してから再コミット\n"
		return 1, nil
	}
	return 0, nil
}

func selectPaths(staged []string, m Matcher) []string {
	var out []string
	for _, p := range staged {
		if m.Match(p) {
			out = append(out, p)
		}
	}
	return out
}

// runLint は検査を 1 本走らせる。
// WhyNot: 走らせる前に道具の実在を見ないのは、検査の中身がこのバイナリ自身の中に
// あるため。外の道具を呼んでいた頃の実在検査を残すと、常に「無い」と読めて
// 全部の検査がスキップする（ゲートが黙って開く）。
func (r *runner) runLint(c Check, args []string) (int, error) {
	fn := r.opts.Lints[c.Sub]
	if fn == nil {
		return 0, fmt.Errorf("サブコマンド %s の入口がありません (bin/lint-rules/precommit.json)", c.Sub)
	}
	var body, errBody strings.Builder
	code := fn(&body, &errBody, args)
	// WhyNot: stderr を先にするのは、これまで 2>&1 で受けた時と同じ行順にするため。
	r.settle(c.Sub, code, errBody.String()+body.String())
	return code, nil
}

func human(n int64) string {
	if n >= 1024*1024 {
		return fmt.Sprintf("%.1fMB", float64(n)/1024/1024)
	}
	return fmt.Sprintf("%.0fKB", float64(n)/1024)
}

// checkStagedImages は今回ステージした画像だけを、置き場と大きさの決まりに照らす。
func (r *runner) checkStagedImages(staged []string) []string {
	var problems []string
	s := r.rules.StagedImages
	var imgs []string
	for _, p := range staged {
		if s.IsImage(p) {
			imgs = append(imgs, p)
		}
	}
	for _, p := range imgs {
		if !s.Allowed(p) {
			problems = append(problems, p+" — 追跡してよい置き場ではありません。"+
				"生成した絵は git に入れない決まりです。"+
				"人に見せる絵なら docs/gallery/ へ (上限あり)")
			continue
		}
		var size int64
		if info, err := os.Stat(filepath.Join(r.root, p)); err == nil {
			size = info.Size()
		}
		if strings.HasPrefix(p, s.GalleryPrefix) && size > s.GalleryMaxFileBytes {
			problems = append(problems, fmt.Sprintf("%s が %s — 1 枚の上限 %s (docs/gallery/README.md)",
				p, human(size), human(s.GalleryMaxFileBytes)))
		}
	}
	// 過去分の違反はここでは止めない。画像を触るコミットのときだけ 1 行知らせる。
	if len(imgs) > 0 && len(problems) == 0 {
		if r.opts.Images != nil && r.opts.Images(r.root) != 0 {
			fmt.Fprint(r.parent, "[pre-commit] 注意: 過去から追跡されている絵に違反が残っています"+
				" (このコミットは止めません): bin/fge images で一覧\n")
		}
	}
	return problems
}

// runDocsSync は make の配線検査を流して終了コードを返す。ターゲットが無ければ 1 行知らせて 0。
// make が無くて Makefile にターゲットが書いてあるときは、1 行出して 1（止める）。
func (r *runner) runDocsSync() int {
	t := r.rules.DocsSync.Target
	// WhyNot: ゲームでは make を起こさない — make の無い Windows で検査が抜ける。自前のターゲットを書いたゲームだけ make に任せる。
	if docsync.Applies(r.root) && !makefileDefines(r.root, t) {
		bad := docsync.Check(r.root)
		for _, b := range bad {
			fmt.Fprintf(r.parent, "[%s] NG: %s\n", t, b)
		}
		if len(bad) > 0 {
			return 1
		}
		return 0
	}
	if !lookMake() {
		if makefileDefines(r.root, t) {
			r.sayMakeMissing(t)
			return 1
		}
		fmt.Fprintln(r.parent, r.rules.FailOpen.TargetMissing)
		return 0
	}
	cmd := exec.Command("make", "-q", t)
	cmd.Dir = r.root
	_ = cmd.Run()
	if cmd.ProcessState == nil {
		r.sayMakeMissing(t)
		return 1
	}
	if cmd.ProcessState.ExitCode() == r.rules.FailOpen.TargetMissingExitCode {
		fmt.Fprintln(r.parent, r.rules.FailOpen.TargetMissing)
		return 0
	}
	return r.runMake(t, "-s", t)
}

func (r *runner) sayMakeMissing(target string) {
	fmt.Fprintln(r.parent, strings.ReplaceAll(r.rules.FailOpen.MakeMissing, "{target}", target))
}

// lookMake は make を起こせるか（テストが make の無い機械を作るために差し替える）。
var lookMake = func() bool {
	_, err := exec.LookPath("make")
	return err == nil
}

// makefileTargetRe は Makefile の行頭のターゲットの宣言（`name:` か `name: 前提…`）。
var makefileTargetRe = regexp.MustCompile(`^([A-Za-z0-9_.%/-]+(?:\s+[A-Za-z0-9_.%/-]+)*)\s*::?(?:[^=]|$)`)

// makefileDefines は根の Makefile がターゲット target を書いているか。
// WhyNot: include した先（mk/game.mk など）まで追わないのは、make が無い機械でそれを解けないためで、
// engine の mk/game.mk はゲーム固有のターゲット（precommit-local）も配線検査も持たない。
func makefileDefines(root, target string) bool {
	data, err := os.ReadFile(filepath.Join(root, "Makefile"))
	if err != nil {
		return false
	}
	for _, line := range strings.Split(strings.ReplaceAll(string(data), "\r\n", "\n"), "\n") {
		m := makefileTargetRe.FindStringSubmatch(line)
		if m == nil {
			continue
		}
		for _, name := range strings.Fields(m[1]) {
			if name == target {
				return true
			}
		}
	}
	return false
}

// runLocal はゲーム固有の pre-commit の検査を流す。project.json に precommit があればそれを
// bin/fge で、無ければ今までどおり Makefile のターゲット（localGate.target）を make で。
func (r *runner) runLocal(staged []string) (int, error) {
	project, err := readProjectGates(r.root)
	if err != nil {
		return 0, err
	}
	if project.Precommit != nil {
		return r.runProjectSteps(project, staged)
	}
	t := r.rules.LocalGate.Target
	if t == "" {
		return 0, nil
	}
	if !lookMake() {
		if makefileDefines(r.root, t) {
			r.sayMakeMissing(t)
			return 1, nil
		}
		return 0, nil
	}
	if !r.hasTarget(t) {
		return 0, nil
	}
	return r.runLocalGate(t, staged)
}

// hasTarget はゲームの Makefile に口が在るか（無ければ黙って飛ばす。固有の口は無いのが普通）。
// make -q が 2 を返したとき、口が無いのか Makefile が壊れているのかを make の文で見分け、
// 壊れているときだけ 1 行知らせて飛ばす。
// WhyNot: LC_ALL=C で流すのは、make の文が訳されていると見分けの文字列が当たらないため。
func (r *runner) hasTarget(target string) bool {
	cmd := exec.Command("make", "-q", target)
	cmd.Dir = r.root
	cmd.Env = append(os.Environ(), "LC_ALL=C")
	var stderr strings.Builder
	cmd.Stderr = &stderr
	_ = cmd.Run()
	if cmd.ProcessState == nil {
		return false
	}
	if cmd.ProcessState.ExitCode() != r.rules.FailOpen.TargetMissingExitCode {
		return true
	}
	msg := stderr.String()
	if !strings.Contains(msg, "No rule to make target") || strings.Contains(msg, "needed by") {
		line, _, _ := strings.Cut(strings.TrimSpace(msg), "\n")
		fmt.Fprintf(r.parent, "[pre-commit] make -q %s が失敗したので %s は飛ばします: %s\n", target, target, line)
	}
	return false
}

// runLocalGate はステージしたファイルを 1 行 1 つで一時ファイルに書き、そのパスを
// STAGED_FILE で make の口へ渡して流す。
// WhyNot: ファイル名を make の変数へ直に並べないのは、make が $(...) を展開し、
// 名前の中の " がレシピの引用を壊すため。一時ファイルなら名前は make を通らない。
func (r *runner) runLocalGate(target string, staged []string) (int, error) {
	name, err := writeStagedFile(staged)
	if err != nil {
		return 0, err
	}
	defer os.Remove(name)
	return r.runMake(target, "-s", target, "STAGED_FILE="+name), nil
}

// writeStagedFile はステージしたパスを 1 行 1 つで一時ファイルに書き、そのパスを返す。
func writeStagedFile(staged []string) (string, error) {
	f, err := os.CreateTemp("", "fge-staged-*.txt")
	if err != nil {
		return "", err
	}
	_, werr := f.WriteString(strings.Join(staged, "\n") + "\n")
	if cerr := f.Close(); werr == nil {
		werr = cerr
	}
	if werr != nil {
		os.Remove(f.Name())
		return "", werr
	}
	return f.Name(), nil
}

// runMake は make を流し、出力を id の検査の出力として振り分けて終了コードを返す。
func (r *runner) runMake(id string, args ...string) int {
	cmd := exec.Command("make", args...)
	cmd.Dir = r.root
	var buf strings.Builder
	cmd.Stdout = &buf
	cmd.Stderr = &buf
	_ = cmd.Run()
	code := 1
	if cmd.ProcessState != nil {
		code = cmd.ProcessState.ExitCode()
	}
	r.settle(id, code, buf.String())
	return code
}

// checkUseEngineToml は、use-engine が一時的に書き換えた flix.toml のエンジンの版を
// コミットしようとしていれば知らせを返す（無ければ空）。控え lib/.use-engine/ がある間だけ見る。
// WhyNot: 版だけを見るのは、use-engine の最中に flix.toml の別の行を直してコミットする
// のは止めないため（ステージした中身の版が元へ戻っていれば通す）。
func (r *runner) checkUseEngineToml(staged []string) string {
	set, orig, ok := status.UseEnginePin(r.root)
	if !ok || !containsPath(staged, "flix.toml") {
		return ""
	}
	out, err := exec.Command("git", "-C", r.root, "show", ":flix.toml").Output()
	if err != nil {
		return ""
	}
	if v, ok := status.EnginePinOf(string(out)); !ok || v != set {
		return ""
	}
	return fmt.Sprintf("[pre-commit] flix.toml のエンジンの版 v%s は use-engine が一時的に書いた物です（元は v%s）。\n"+
		"  bin/fge use-engine --restore で戻してからコミットする（版を上げるなら %s）", set, orig, cmdhint.Command("engine-upgrade"))
}

func containsPath(paths []string, want string) bool {
	for _, p := range paths {
		if p == want {
			return true
		}
	}
	return false
}
