package main

import (
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/doclookup"
	"github.com/ababup1192/flix_game_engine/go/internal/flixlintpin"
	"github.com/ababup1192/flix_game_engine/go/internal/heavy"
	"github.com/ababup1192/flix_game_engine/go/internal/hooks"
	"github.com/ababup1192/flix_game_engine/go/internal/javacmd"
	"github.com/ababup1192/flix_game_engine/go/internal/layers"
	"github.com/ababup1192/flix_game_engine/go/internal/mvncache"
	"github.com/ababup1192/flix_game_engine/go/internal/refactorhost"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
	"github.com/ababup1192/flixlint/go/refactor"
)

func init() {
	// 道具の本体は flixlint（flix-search・flix-refactor）。エンジンの決まり（engine の置き場・doc-refs・呼び方）を差し込む。
	refactor.SetHost(refactorhost.Hooks())
	// WhyNot: engineOnly にしないのは、直したい Flix のコードが配った先のゲームにあるため（engine の src にも効く）。
	register("refactor",
		"Flix の名前の位置の索引（flixlint --spans）で探す（usages: 使われ所・呼び手の階層・--unused）・数える（refs・match-sites・field-sites）・書き換える（expand-wildcard・remove-dead・field-to-accessor・remove-field・fix-construction・rewrite（式を型紙で書き替える）。既定は dry-run）。refactor --help",
		cmdRefactor)
}

func cmdRefactor(out, errOut *strings.Builder, rest []string, asJSON bool) int {
	root, rest, ok := declValueFlag(rest, "--root")
	if !ok {
		root = refactorRoot()
	}
	if layer, r2, ok := declValueFlag(rest, "--layer"); ok {
		return runLayerSearch(out, errOut, root, r2, layer, asJSON)
	}
	if asJSON {
		rest = append(dropJSONFlag(rest), "--json")
	}
	if len(rest) > 0 && rest[0] == "complexity" {
		return runComplexity(out, errOut, root, rest[1:])
	}
	if hasFlag(rest, "--cached") {
		return runCached(out, errOut, root, rest)
	}
	rest, numbered := dropFlag(rest, "--numbered")
	if numbered {
		if op := firstWord(rest); op != "show" || hasFlag(rest, "--json") {
			fmt.Fprintln(errOut, "refactor: --numbered は show だけ（--json は start を持つので要らない）")
			return 2
		}
		var o strings.Builder
		code := cmdRefactorRun(&o, errOut, root, rest)
		out.WriteString(numberShown(o.String()))
		return code
	}
	if firstWord(rest) == "outline" && !isHelp(rest) {
		var o strings.Builder
		code := cmdRefactorRun(&o, errOut, root, rest)
		switch {
		case code != 0:
			out.WriteString(o.String())
		case hasFlag(rest, "--json"):
			out.WriteString(addOutlineDocsJSON(root, o.String()))
		default:
			out.WriteString(addOutlineDocsText(root, o.String()))
		}
		return code
	}
	code := cmdRefactorRun(out, errOut, root, rest)
	if isHelp(rest) {
		out.WriteString(engineRefactorUsage)
	}
	return code
}

// engineRefactorUsage は bin/fge refactor が flixlint の操作の上に足した物の使い方（--help の後ろに出す）。
const engineRefactorUsage = `
  bin/fge が足した口:
  complexity <Module.def | --all> [--depth N] [--limit N] [--json]  AST の操作別計算量。詳細は complexity --help
  usages --receiver T --what pattern                   型 T（record の alias か record を持つ enum の case）を record の
                                                       パターン（let { a = … | _ } = e・case { … } =>）で分解している所を
                                                       欄を問わず全部: file:line:col・囲む def・パターンに出る欄・| _ の有無
                                                       （typed の索引と同じ走行の汎用の AST から。欄の組が同じ別の型があれば、
                                                       型の名前が残っていない所は ? で並べて数えない）。--label x を付けると今まで通り
  search … --layer <役>[:区画]                         答えを役（bin/lint-rules/layers.json・docs/layers.md）で絞る。件数も絞った数。例: --layer shading・--layer renderer:gl
  outline …                                         宣言の行の後ろに /// の 1 行目（あれば。60 字で切る）を「  — 」で付ける。--json は欄 doc
  show … --numbered                                本文の各行の頭に元のファイルの行番号（番号とタブ 1 つ）。--head・--lines と組める
  search・show・outline … --cached                     前に作った宣言の索引（build/refactor/spans-<stage>.decl.tsv）を java を起こさずに読む。
                                                       頭の 1 行に索引を作った時刻と、その後に直したファイルの数。直したファイルの
                                                       答えは今の字から同じ名前を探し直して「直した」と目印を付ける。索引が無ければ
                                                       作りに行かずに止まる。usages などほかの操作では断る（古い答えで直さないように）。
                                                       engine の根では bench・engine_web は引かない
`

// runLayerSearch は search の答えを役（役:区画）で絞る。役の表は bin/lint-rules/layers.json。
// WhyNot: show・usages などには付けない — 宣言の場所を引く search だけが「役の探し物」で、usages の呼び手を役で絞ると直し漏れを作る。
func runLayerSearch(out, errOut *strings.Builder, root string, rest []string, layer string, asJSON bool) int {
	if firstWord(rest) != "search" || asJSON {
		fmt.Fprintln(errOut, "refactor: --layer は search だけ（--json とは組めない）")
		return 2
	}
	m, err := layers.Load(root)
	if err != nil {
		fmt.Fprintf(errOut, "refactor: --layer: %v\n", err)
		return 2
	}
	// 絞る前に切られないよう、中の search には --all を付けて全件を受け、切るのはこちらで（既定は 30 件）。
	userAll := hasFlag(rest, "--all")
	inner := append([]string{"--root", root}, rest...)
	if !userAll {
		inner = append(inner, "--all")
	}
	var o strings.Builder
	code := cmdRefactor(&o, errOut, inner, false)
	if code != 0 {
		out.WriteString(o.String())
		return code
	}
	limit := 30
	if userAll {
		limit = 0
	}
	text, err := layers.FilterSearch(root, m, layer, o.String(), limit)
	if err != nil {
		fmt.Fprintf(errOut, "refactor: %v\n", err)
		return 2
	}
	out.WriteString(text)
	return 0
}

func dropFlag(rest []string, flag string) ([]string, bool) {
	out := make([]string, 0, len(rest))
	found := false
	for _, x := range rest {
		if x == flag {
			found = true
			continue
		}
		out = append(out, x)
	}
	return out, found
}

func firstWord(rest []string) string {
	for _, x := range rest {
		if !strings.HasPrefix(x, "-") {
			return x
		}
	}
	return ""
}

func isHelp(rest []string) bool {
	return len(rest) == 0 || rest[0] == "help" || hasFlag(rest, "--help") || hasFlag(rest, "-h")
}

func cmdRefactorRun(out, errOut *strings.Builder, root string, rest []string) int {
	code := runRefactor(out, errOut, root, rest)
	if code != 0 {
		addEngineAPIHint(errOut, root, rest)
	}
	return code
}

// addEngineAPIHint は show・usages が「索引にありません」で外れた名前が engine の Mod.名前 なら、api で引く 1 行を足す。
// WhyNot: ゲームの根の refactor に engine の索引を作らない — engine の名前を読むだけなら api の節で足りる。
func addEngineAPIHint(errOut *strings.Builder, root string, rest []string) {
	q, ok := parseTreeQuery(rest)
	if !ok || q.target == "" || (q.op != "show" && q.op != "usages") || !strings.Contains(errOut.String(), "索引にありません") {
		return
	}
	engine, _ := lookupEngine("")
	if filepath.Clean(engine) == filepath.Clean(root) {
		return
	}
	if hint := doclookup.APIHint(engine, q.target); hint != "" {
		fmt.Fprintln(errOut, hint)
	}
}

func runRefactor(out, errOut *strings.Builder, root string, rest []string) int {
	if _, self := status.FindEngineDir(root, "mk/game.mk"); self {
		reportRootSrcSync(root)
	}
	useEngineFlixlint(root, rest)
	useEngineJava(engineDirOf(repoRoot()))
	opts := refactor.Options{Run: heavyRunner, Verify: heavyVerify, Log: os.Stderr, Shared: sharedServer(root), Launcher: engineFlixlint}
	if pq, ok, msg := parsePatternQuery(rest); msg != "" {
		fmt.Fprintln(errOut, msg)
		return 2
	} else if ok {
		return runPatternUsages(out, errOut, root, pq, opts)
	}
	q, ok := parseTreeQuery(rest)
	trees, notes := refactorTrees(root)
	gate := treeGate{path: filepath.Join(root, "build", "refactor", "trees-skip.json"), stamp: treeStamp, run: runTreeRefactor, mu: &sync.Mutex{}, ran: indexLogSince}
	if !ok || (len(trees) == 0 && len(notes) == 0) {
		return runGuarded(out, errOut, root, rest, opts)
	}
	runRoot := func(rest []string) (string, string, int) {
		var o, e strings.Builder
		code := runGuarded(&o, &e, root, rest, opts)
		return o.String(), e.String(), code
	}
	r := treeRefactor{
		runRoot:  runRoot,
		gate:     gate,
		readRows: readTreeRows,
		lastUsage: func(since time.Time) (io.ReadCloser, error) {
			return openFresh(filepath.Join(root, "build", "refactor", "last-usages.txt"), since)
		},
		mentions: treeMentions,
	}
	return r.run(out, errOut, rest, hasFlag(rest, "--json"), q, trees, notes)
}

// reportRootSrcSync は engine のルートで索引を作る前に、ルートの src/（索引の元）を各パッケージの src に追いつかせる。
// WhyNot: make sync-root-src-missing を呼ばない。make の無い所（Windows の素の shell）でも refactor は流れる。
func reportRootSrcSync(root string) {
	added, removed, err := syncRootSrc(root)
	if err != nil {
		fmt.Fprintf(os.Stderr, "[refactor] ルートの src/ の symlink を張り直せない: %v（make sync-root-src で張り直す）\n", err)
		return
	}
	if added+removed > 0 {
		fmt.Fprintf(os.Stderr, "[refactor] ルートの src/ の symlink を %d 本足し %d 本消した（git に入れる）\n", added, removed)
	}
}

// useEngineFlixlint は、ゲームが flixlint を名指ししていない時（submodule・--flixlint・FGE_FLIXLINT・FLIXLINT_BIN・
// refactor.local.json の flixlint・PATH のどれも無い）に、make lint-flixlint と同じ hooks.json の版の flixlint を使わせる。
// WhyNot: テンプレートから作ったゲームは flixlint を submodule で持たないので、これが無いと索引を作れず止まる。
func useEngineFlixlint(root string, rest []string) {
	if _, _, given := declValueFlag(rest, "--flixlint"); given || os.Getenv("FGE_FLIXLINT") != "" || os.Getenv("FLIXLINT_BIN") != "" {
		return
	}
	if _, err := os.Stat(filepath.Join(root, "flixlint", "bin", "flixlint")); err == nil {
		return
	}
	if localNamesFlixlint(root) {
		return
	}
	if refactor.LookPath("flixlint") != "" {
		return
	}
	// WhyNot: FGE_FLIXLINT を立てない — 子へ引き継がれ、別の flixlint を探す道（bin/flix-search など）まで engine の物に差し替わる。
	// 索引の shim の jar は sharedServer が渡す。
	if dir, shim, err := prepareFlixlint(repoRoot()); err == nil {
		self, err := os.Executable()
		if err != nil {
			return
		}
		engineFlixlint = &refactor.Launcher{Cmd: flixlintpin.Cmd(self, dir, engineDirOf(repoRoot())), Home: dir}
		engineFlixlintShim = shim
	}
}

// engineFlixlint は useEngineFlixlint が決めた、fge-go 自身の中の flixlint（無ければ nil で、flixlint を探す決まりに任せる）。
var engineFlixlint *refactor.Launcher

// engineFlixlintShim は engineFlixlint が使う shim の jar（ソースツリーの索引へ渡す。無ければ空）。
var engineFlixlintShim string

// findFlixlint は refactor が使う flixlint の起こし方。engine の物が決まっていればそれ、無ければ探す。
func findFlixlint(root string, cfg refactor.Config) (refactor.Launcher, error) {
	if engineFlixlint != nil {
		return *engineFlixlint, nil
	}
	return refactor.FindFlixlint(root, "", cfg)
}

// localNamesFlixlint は bin/lint-rules/refactor.local.json が flixlint の欄を書いているか。
// WhyNot: ファイルが在るだけで見ない。verify だけを書いた設定でも、既定の flixlint の探し方が止まっていた。
func localNamesFlixlint(root string) bool {
	b, err := os.ReadFile(filepath.Join(root, "bin", "lint-rules", "refactor.local.json"))
	if err != nil {
		return false
	}
	var c struct {
		Flixlint string `json:"flixlint"`
	}
	// WhyNot: 読めない JSON を「名指し無し」と取らない。flixlint の設定も同じファイルを読んで止まるので、別の flixlint を
	// 差し込むと止まった理由が見えなくなる。
	if json.Unmarshal(b, &c) != nil {
		return true
	}
	return strings.TrimSpace(c.Flixlint) != ""
}

// useEngineJava は、配った engine の時はいつも、ほかは PATH の java が動かない時に、engine の java の bin を PATH の先頭へ足す
// （bin/flix と同じ決め方）。
// WhyNot: flixlint へ java のパスを渡す口は無く、flixlint は PATH の java を起こす。macOS の /usr/bin/java は
// jdk の無い入口なので、engine の外（ゲーム・templates/*）で流すと索引を作れずに止まっていた。
// WhyNot: 配った engine で PATH の java が動くからと足さずに済ませない — mk/jdk.mk の JDK と違う java で索引と check が動く。
func useEngineJava(engine string) {
	if !javacmd.IsBundle(engine) && javacmd.PathWorks() {
		return
	}
	if path, ok := pathWithEngineJava(os.Getenv("PATH"), engine); ok {
		os.Setenv("PATH", path)
	}
}

// engineDirOf は root から engine の置き場（mk/game.mk のある所）を引く。生成したゲームでは status.ResolveEngineDir の決まりで辿る。
// WhyNot: repoRoot のままにしない — 生成したゲームでは bin/fge-go がゲームの bin に写されていて、repoRoot はゲームの根になる。
func engineDirOf(root string) string {
	if dir, _ := status.FindEngineDir(root, "mk/game.mk"); dir != "" {
		return dir
	}
	return root
}

// pathWithEngineJava は engine の java の bin（配った engine は置き場の JDK・javacmd.BundleBin、ほかは devbox の物・
// javacmd.DevboxBin）がある時だけ、それを先頭に足した PATH を返す。
func pathWithEngineJava(path, engine string) (string, bool) {
	bin, ok := javacmd.BundleBin(engine)
	if !ok {
		bin = javacmd.DevboxBin(engine)
	}
	if bin == "" {
		return path, false
	}
	if path == "" {
		return bin, true
	}
	return bin + string(os.PathListSeparator) + path, true
}

// sharedServer は索引に使う flix.jar と、hooks.json の flixlint 節の版の shim の jar（make lint-flixlint と同じ）。
// ゲームの hooks.json に flixlint 節が無いか jar を用意できなければ空（flixlint の既定の jar）。
// WhyNot: HeapMB・IdleMinutes を渡さない。常駐を立てないので、flixlint は 1 回きりの JVM の既定のヒープで流れる。
func sharedServer(root string) refactor.Shared {
	if msg := mvncache.Link(root); msg != "" {
		fmt.Fprintln(os.Stderr, msg)
	}
	r, err := hooks.LoadRules(root)
	if err != nil {
		return refactor.Shared{}
	}
	shim, err := flixlintpin.ShimJar(r)
	if err != nil {
		return refactor.Shared{}
	}
	jar, err := flixlintpin.FlixJar(repoRoot(), root)
	if err != nil {
		return refactor.Shared{}
	}
	return refactor.Shared{FlixJar: jar, ShimJar: shim}
}

// refactorRoot は --root が無い時の根: FGE_ROOT → 今の所から上へ flix.toml のある所 → repoRoot（bin/fge-go の親の親）。
// WhyNot: repoRoot だけにしないのは、engine の bin/fge-go を名指しして流すと engine の根になり、ゲームの中で
// 打っても --root が要ったため。
func refactorRoot() string {
	if v := os.Getenv("FGE_ROOT"); v != "" {
		return v
	}
	if dir, err := os.Getwd(); err == nil {
		for d := dir; ; d = filepath.Dir(d) {
			if info, err := os.Stat(filepath.Join(d, "flix.toml")); err == nil && !info.IsDir() {
				return d
			}
			if filepath.Dir(d) == d {
				break
			}
		}
	}
	return repoRoot()
}

// heavyRunner は索引を作る flixlint を heavy の枠の中で、1 回きりの JVM で流す。resolved（2 GB・数秒）は短い物、
// typed（4〜5 GB・20〜60 秒）は長い物。log が空でなければ出力をそのファイルへ書く（--verbose でない時。画面には refactor の 1 行だけ）。
// WhyNot: typed を短い物にしないのは、短い物の枠は make test と同時に走り、5 GB の JVM が 2 本並ぶとマシンが詰まるため。
// WhyNot: flixlint の --resident を通さない。常駐（1 本 3 GB・30 分）が worktree とソースツリーの数だけ残り、並べた担当の数だけ
// 機械を重くした。refactor の本体（flixlint の go/refactor）が付ける --resident と常駐の予算の旗はここで外す。
func heavyRunner(stage refactor.Stage, desc, dir string, cmd []string, log string) int {
	cmd = withoutResident(cmd)
	o := heavy.Options{Long: stage == refactor.Typed, Short: stage != refactor.Typed}
	if log != "" {
		f, err := os.Create(log)
		if err != nil {
			fmt.Fprintf(os.Stderr, "[refactor] %s を書けない: %v\n", log, err)
			return 2
		}
		defer f.Close()
		o.Output = f
	}
	return heavy.Hold(desc, dir, o, func(run heavy.Runner) int {
		return run(dir, cmd...)
	})
}

// heavyVerify は書き換えの後の確かめ（bin/fge check・bin/fge test など）を heavy の枠で流し、出力を全部 log へ書く
// （最初の誤りを拾うため。枠の長短は heavy が名前で決める）。
func heavyVerify(cmd, dir, log string) int {
	fmt.Fprintf(os.Stderr, "[refactor] 確かめ: %s（出力は %s）\n", cmd, log)
	argv, err := splitCommandLine(cmd)
	if err != nil {
		fmt.Fprintf(os.Stderr, "[refactor] 確かめのコマンド %q を読めない: %v\n", cmd, err)
		return 2
	}
	argv = resolveVerifyArgv(argv, isEngineRepo(dir), hasMakeOnPath())
	f, err := os.Create(log)
	if err != nil {
		fmt.Fprintf(os.Stderr, "[refactor] %s を書けない: %v\n", log, err)
		return 2
	}
	defer f.Close()
	return heavy.Hold(cmd, dir, heavy.Options{Output: f}, func(run heavy.Runner) int {
		return run(dir, argv...)
	})
}

// resolveVerifyArgv は verify の bin/fge を、いま走っている fge-go そのものに替える。
// WhyNot: "bin/fge" のまま exec しない — Windows では bin/fge が sh の 1 行で、PowerShell からは起こせない（隣の fge.cmd を探す道も PATHEXT 頼み）。
// WhyNot: engine の根で make があれば bin/fge check・test を make check・test で流す — engine の根の make check・test は
// 全パッケージの確かめで、bin/fge check・test はゲームの 1 パッケージの確かめ。配る既定を bin/fge にしても engine の確かめを細らせない。
func resolveVerifyArgv(argv []string, engineRepo, makeAvailable bool) []string {
	if len(argv) < 2 || (argv[0] != "bin/fge" && argv[0] != `bin\fge`) {
		return argv
	}
	if engineRepo && makeAvailable && len(argv) == 2 && (argv[1] == "check" || argv[1] == "test") {
		return []string{"make", argv[1]}
	}
	if self, err := os.Executable(); err == nil {
		return append([]string{self}, argv[1:]...)
	}
	return argv
}

func hasMakeOnPath() bool {
	_, err := exec.LookPath("make")
	return err == nil
}

// splitCommandLine は refactor.json の verify の 1 行を、空白で区切った語の並びにする（'…' と "…" の中の空白は区切らない）。
// WhyNot: sh -c に渡さない — Windows では sh が Git Bash の中にしか無く、PowerShell から打った refactor が確かめで止まる。
// そのかわり | && ; > < $ ` のようなシェルの書き方は受けず、要るならスクリプトに出してもらう。
func splitCommandLine(line string) ([]string, error) {
	var words []string
	var cur strings.Builder
	inWord := false
	var quote rune
	for _, r := range line {
		switch {
		case quote != 0:
			if r == quote {
				quote = 0
			} else {
				cur.WriteRune(r)
			}
		case r == '\'' || r == '"':
			quote, inWord = r, true
		case r == ' ' || r == '\t':
			if inWord {
				words = append(words, cur.String())
				cur.Reset()
				inWord = false
			}
		case strings.ContainsRune("|&;<>$`(){}*?", r):
			return nil, fmt.Errorf("シェルの書き方（%c）は使えません。1 つのコマンドと引数だけを書くか、スクリプトに出してください", r)
		default:
			cur.WriteRune(r)
			inWord = true
		}
	}
	if quote != 0 {
		return nil, fmt.Errorf("引用符 %c が閉じていません", quote)
	}
	if inWord {
		words = append(words, cur.String())
	}
	if len(words) == 0 {
		return nil, fmt.Errorf("空です")
	}
	return words, nil
}

// withoutResident は flixlint の引数から --resident と、常駐を起こす時だけ読む旗（--heap-mb・--idle-minutes・--run-limit とその値）を外す。
func withoutResident(cmd []string) []string {
	out := make([]string, 0, len(cmd))
	for i := 0; i < len(cmd); i++ {
		switch cmd[i] {
		case "--resident":
		case "--heap-mb", "--idle-minutes", "--run-limit":
			i++
		default:
			out = append(out, cmd[i])
		}
	}
	return out
}

// runDirect は cmd を dir で流す（heavy の枠の外）。log が空でなければ出力をそのファイルへ、env は足す環境変数。
func runDirect(dir string, cmd []string, log string, env []string) int {
	c := exec.Command(cmd[0], cmd[1:]...)
	c.Dir = dir
	c.Env = append(os.Environ(), env...)
	if log == "" {
		c.Stdout, c.Stderr = os.Stdout, os.Stderr
	} else {
		f, err := os.Create(log)
		if err != nil {
			fmt.Fprintf(os.Stderr, "[refactor] %s を書けない: %v\n", log, err)
			return 2
		}
		defer f.Close()
		c.Stdout, c.Stderr = f, f
	}
	if err := c.Run(); err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			return ee.ExitCode()
		}
		fmt.Fprintf(os.Stderr, "[refactor] %s を起動できない: %v\n", cmd[0], err)
		return 2
	}
	return 0
}

// syncRootSrc は root/src/<名前>/ のうち、パッケージ（root/<名前>/flix.toml と root/<名前>/src）の写しである物を、
// その src の .flix に合わせる: 足りない symlink を相対で張り、先の無い symlink を消す（make sync-root-src-missing と同じ）。
// WhyNot: 写しを丸ごと消して張り直さない。並べて走る make check・別の索引が読んでいる最中のソースが消える。
// WhyNot: 写すパッケージの一覧を Makefile の ROOT_SRC_PKGS から持ってこない。src/ に在る写しから引けば、一覧を 2 か所に持たずに済む。
func syncRootSrc(root string) (added, removed int, err error) {
	entries, err := os.ReadDir(filepath.Join(root, "src"))
	if err != nil {
		return 0, 0, nil
	}
	for _, e := range entries {
		if !e.IsDir() || !isPackageDir(filepath.Join(root, e.Name())) {
			continue
		}
		a, r, err := mirrorFlixTree(filepath.Join(root, e.Name(), "src"), filepath.Join(root, "src", e.Name()))
		added += a
		removed += r
		if err != nil {
			return added, removed, err
		}
	}
	return added, removed, nil
}

func isPackageDir(dir string) bool {
	if info, err := os.Stat(filepath.Join(dir, "flix.toml")); err != nil || info.IsDir() {
		return false
	}
	info, err := os.Stat(filepath.Join(dir, "src"))
	return err == nil && info.IsDir()
}

// mirrorFlixTree は from の下の .flix を to の下へ同じ形の相対 symlink で並べ、to の下の先の無い symlink を消す。
func mirrorFlixTree(from, to string) (added, removed int, err error) {
	err = filepath.WalkDir(from, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(d.Name(), ".flix") {
			return err
		}
		rel, _ := filepath.Rel(from, path)
		link := filepath.Join(to, rel)
		if _, err := os.Lstat(link); err == nil {
			return nil
		}
		if err := os.MkdirAll(filepath.Dir(link), 0o755); err != nil {
			return err
		}
		target, err := filepath.Rel(filepath.Dir(link), path)
		if err != nil {
			return err
		}
		if err := os.Symlink(target, link); err != nil && !os.IsExist(err) {
			return err
		}
		added++
		return nil
	})
	if err != nil {
		return added, removed, err
	}
	err = filepath.WalkDir(to, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.Type()&fs.ModeSymlink == 0 {
			return err
		}
		if _, err := os.Stat(path); err == nil {
			return nil
		}
		if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
			return err
		}
		removed++
		return nil
	})
	return added, removed, err
}
