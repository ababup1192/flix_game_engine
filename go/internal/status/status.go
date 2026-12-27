package status

// status — セッション開始の現状 1 画面。
//
//	fge-go status                 いまのカレントを見る
//	fge-go status --root DIR      見に行く先を差し替える
//	fge-go status --now 1770000000  「いま」を差し替える（比較用。既定は実時刻）
//
// 散らばった記録 (git / .test-logs / スナップショット / 注釈チケット / NOTES.md) を集めて
// 30 行前後に要約する。何も実行しない・何も変更しない・必ず exit 0。

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"math"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
	"github.com/ababup1192/flix_game_engine/go/internal/agenteval"
	"github.com/ababup1192/flix_game_engine/go/internal/cmdhint"
	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
	"github.com/ababup1192/flix_game_engine/go/internal/fontgate"
	"github.com/ababup1192/flix_game_engine/go/internal/fpkgstore"
	"github.com/ababup1192/flix_game_engine/go/internal/mvncache"
	"github.com/ababup1192/flix_game_engine/go/internal/posts"
	"github.com/ababup1192/flix_game_engine/go/internal/renderbudget"
	"github.com/ababup1192/flix_game_engine/go/internal/shotsdir"
	"github.com/ababup1192/flix_game_engine/go/internal/syncagents"
)

// ctx は 1 回の組み立てが見る世界。root がすべての相対パスの基準。
type ctx struct {
	rules *Rules
	// root は見に行く先の絶対パス。symlink をたどった実体の側にそろえる。
	root string
	// now は「いま」。age と見出しの時刻がここから出る。
	now time.Time
}

// ---- 小物 ----------------------------------------------------------------

func (c *ctx) abs(rel string) string { return filepath.Join(c.root, filepath.FromSlash(rel)) }

func (c *ctx) isDir(rel string) bool {
	info, err := os.Stat(c.abs(rel))
	return err == nil && info.IsDir()
}

func (c *ctx) isFile(rel string) bool {
	info, err := os.Stat(c.abs(rel))
	return err == nil && info.Mode().IsRegular()
}

func (c *ctx) glob(pattern string) []string { return pyGlob(c.root, pattern) }

// mtime は最後に書かれた時刻。読めなければ ok=false。
func (c *ctx) mtime(rel string) (float64, bool) {
	info, err := os.Stat(c.abs(rel))
	if err != nil {
		return 0, false
	}
	return float64(info.ModTime().UnixNano()) / 1e9, true
}

// age は更新からの経過を「3分前」「2時間前」「5日前」で返す。
func (c *ctx) age(rel string) string {
	m, ok := c.mtime(rel)
	if !ok {
		return "?"
	}
	sec := float64(c.now.UnixNano())/1e9 - m
	r := c.rules
	if sec < r.AgeJustNowSeconds {
		return "たった今"
	}
	if sec < r.AgeMinuteSeconds {
		return fmt.Sprintf("%d分前", int64(math.Floor(sec/60)))
	}
	if sec < r.AgeHourSeconds {
		return fmt.Sprintf("%d時間前", int64(math.Floor(sec/3600)))
	}
	return fmt.Sprintf("%d日前", int64(math.Floor(sec/86400)))
}

// git は git を root で走らせて stdout を返す。失敗・異常終了は空文字。
func (c *ctx) git(args ...string) string {
	runCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	cmd := exec.CommandContext(runCtx, "git", args...)
	cmd.Dir = c.root
	var out, errOut strings.Builder
	cmd.Stdout = &out
	cmd.Stderr = &errOut
	if err := cmd.Run(); err != nil {
		return ""
	}
	return pyStrip(universalNewlines(decodeReplace([]byte(out.String()))))
}

// firstLine は最初の中身のある行（先頭の "#" を落として前後を詰めた物）。
func (c *ctx) firstLine(rel string) string {
	text, err := readTextPy(c.abs(rel))
	if err != nil {
		return ""
	}
	for _, line := range pyFileLines(text) {
		s := pyStrip(pyLStripHash(pyStrip(line)))
		if s != "" {
			return s
		}
	}
	return ""
}

// hooksPathWired は core.hooksPath が root の bin/githooks を指すか。
// 文字列で "bin/githooks" と比べるだけだと、worktree からも効くよう絶対パスで配線した clone を未配線と誤って言う。
func hooksPathWired(root, configured string) bool {
	if configured == "" {
		return false
	}
	if !filepath.IsAbs(configured) {
		configured = filepath.Join(root, configured)
	}
	if r, err := filepath.EvalSymlinks(configured); err == nil {
		configured = r
	}
	want := filepath.Join(root, "bin", "githooks")
	if r, err := filepath.EvalSymlinks(want); err == nil {
		want = r
	}
	return filepath.Clean(configured) == filepath.Clean(want)
}

// ---- 節 ------------------------------------------------------------------

func sectionGit(c *ctx, out *[]string) {
	branch := c.git("rev-parse", "--abbrev-ref", "HEAD")
	if branch == "" {
		return
	}
	dirty := c.git("status", "--porcelain")
	n := 0
	if dirty != "" {
		n = len(pySplitLines(dirty))
	}
	*out = append(*out, fmt.Sprintf("git      ブランチ %s / 変更中 %d ファイル", branch, n))
	for _, line := range pySplitLines(c.git("log", "--oneline", "-"+strconv.Itoa(c.rules.GitLogCount))) {
		*out = append(*out, "  "+line)
	}
	// コミット時のゲートは clone ごとに配線が要る。読むだけの status は知らせるだけ。
	if c.isDir("bin/githooks") && !hooksPathWired(c.root, c.git("config", "core.hooksPath")) {
		*out = append(*out, "  未配線: pre-commit ゲートが効いていません → "+cmdhint.Command("hooks"))
	}
}

func sectionTests(c *ctx, out *[]string) {
	all := c.glob(c.rules.TestLogsDir + "/*.log")
	sort.Strings(all)
	var logs []string
	for _, p := range all {
		if !strings.HasPrefix(pyBasename(p), "render-") {
			logs = append(logs, p)
		}
	}
	if len(logs) == 0 {
		*out = append(*out, "テスト   記録なし ("+cmdhint.Command("test")+" / "+cmdhint.Command("test-<名前>")+" を一度も通していない)")
		return
	}
	*out = append(*out, "テスト   (最終実行の記録から。回し直してはいない)")
	var reds, greens []string
	for _, p := range logs {
		name := pyDropTail(pyBasename(p), 4)
		entry := fmt.Sprintf("%s(%s)", name, c.age(p))
		if c.isFileAny(pyDropTail(p, 4) + ".fail") {
			reds = append(reds, entry)
		} else {
			greens = append(greens, entry)
		}
	}
	if len(greens) > 0 {
		shown := greens
		extra := ""
		if len(greens) > c.rules.GreensShown {
			shown = greens[:c.rules.GreensShown]
			extra = fmt.Sprintf(" 他%d", len(greens)-c.rules.GreensShown)
		}
		*out = append(*out, "  OK: "+strings.Join(shown, " ")+extra)
	}
	for _, r := range reds {
		*out = append(*out, fmt.Sprintf("  NG: %s — 詳細は .test-logs/ の同名ログ", r))
	}
	for _, p := range c.glob(c.rules.TestLogsDir + "/render-*.fail") {
		*out = append(*out, fmt.Sprintf("  NG(render): %s", pyDropTail(pyBasename(p), 5)))
	}
}

// isFileAny は os.path.exists（ディレクトリでも真）。
func (c *ctx) isFileAny(rel string) bool {
	_, err := os.Stat(c.abs(rel))
	return err == nil
}

// referencePair は (名前, reference/SHA256SUMS.txt, ゲームの根) の組。
type referencePair struct{ name, sums, game string }

// shotsOf はゲームの根 game の下で読む描き出しの置き場（c.root からの相対）と、古い置き場 gallery/ に PNG が残っているか。
func (c *ctx) shotsOf(game string) (string, bool) {
	dir, note := shotsdir.Pick(c.abs(game))
	return path.Join(game, dir), note != ""
}

// referencePairs はゲームリポなら自分 1 組、engine リポなら templates 全部。
func (c *ctx) referencePairs() []referencePair {
	if c.isFile("reference/SHA256SUMS.txt") {
		return []referencePair{{".", "reference/SHA256SUMS.txt", "."}}
	}
	sums := c.glob("templates/*/reference/SHA256SUMS.txt")
	sort.Strings(sums)
	var pairs []referencePair
	for _, s := range sums {
		base := pyDirname(pyDirname(s))
		pairs = append(pairs, referencePair{pyBasename(base), s, base})
	}
	return pairs
}

// checkReference は一致した枚数と食い違い一覧を返す。
// err はファイルが読めなかったとき（呼ぶ側はその組を飛ばす）。
func (c *ctx) checkReference(sums, shots string) (int, []string, error) {
	text, err := readTextPy(c.abs(sums))
	if err != nil {
		return 0, nil, err
	}
	// WhyNot: map だけで持たないのは、書いた順に見ないと食い違い一覧の行順が変わるため。
	var order []string
	expected := map[string]string{}
	for _, line := range pyFileLines(text) {
		parts := pySplitWS1(line)
		if len(parts) != 2 {
			continue
		}
		name := pyStrip(parts[1])
		if _, dup := expected[name]; !dup {
			order = append(order, name)
		}
		expected[name] = parts[0]
	}
	actual := map[string]bool{}
	for _, p := range c.glob(shots + "/*.png") {
		actual[pyBasename(p)] = true
	}
	bad := map[string]bool{}
	for name := range expected {
		if !actual[name] {
			bad[name] = true
		}
	}
	for name := range actual {
		if _, ok := expected[name]; !ok {
			bad[name] = true
		}
	}
	ok := 0
	for _, name := range order {
		p := shots + "/" + name
		if !c.isFile(p) {
			continue
		}
		sum, err := sha256File(c.abs(p))
		if err != nil {
			return 0, nil, err
		}
		if sum == expected[name] {
			ok++
		} else {
			bad[name] = true
		}
	}
	list := make([]string, 0, len(bad))
	for name := range bad {
		list = append(list, name)
	}
	sort.Strings(list)
	return ok, list, nil
}

func sha256File(p string) (string, error) {
	f, err := os.Open(p)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

func sectionReference(c *ctx, out *[]string) {
	pairs := c.referencePairs()
	if len(pairs) == 0 {
		return
	}
	var oks, legacy []string
	for _, pair := range pairs {
		shots, hasLegacy := c.shotsOf(pair.game)
		if hasLegacy {
			legacy = append(legacy, pair.name)
		}
		if !c.isDir(shots) {
			continue // 未生成は「情報なし」。生成してから比べる
		}
		ok, bad, err := c.checkReference(pair.sums, shots)
		if err != nil {
			continue
		}
		if len(bad) > 0 {
			shown := bad
			extra := ""
			if len(bad) > c.rules.ReferenceBadShown {
				shown = bad[:c.rules.ReferenceBadShown]
				extra = fmt.Sprintf(" 他%d", len(bad)-c.rules.ReferenceBadShown)
			}
			*out = append(*out, fmt.Sprintf(
				"reference NG %s: %s%s (意図した変更なら %s で更新)",
				pair.name, strings.Join(shown, " "), extra, cmdhint.Command("reference-update")))
			continue
		}
		oks = append(oks, fmt.Sprintf("%s(%d枚)", pair.name, ok))
	}
	if len(oks) > 0 {
		*out = append(*out, "reference OK: "+strings.Join(oks, " "))
	}
	// WhyNot: gallery/ を status が消さないのは、人が置いた絵が混ざりうるから（片付けは人の rm -rf gallery）。
	if len(legacy) > 0 {
		*out = append(*out, "gallery/ が残っています: "+strings.Join(legacy, " ")+
			" — 比べる描き出しは build/shots/ へ移りました（SceneRender の allShots を HeadlessRender.shotsDir() へ）。gallery/ は消してかまいません")
	}
}

func sectionBudget(c *ctx, out *[]string) {
	if c.isDir("templates") {
		return // engine リポ自身。テンプレごとの判定は make reference-check の仕事
	}
	if shots, _ := c.shotsOf("."); !c.isDir(shots) {
		return
	}
	engine := gameEngineDir(c.root)
	if engine == "" {
		return
	}
	var body, errBody strings.Builder
	code, err := renderbudget.Run(&body, &errBody, engine, []string{c.root, "--brief"})
	if err != nil {
		return // 規約データが読めない = 検査が動かなかった。status は黙る
	}
	if code == 0 {
		for _, s := range pySplitLines(body.String()) {
			if strings.HasPrefix(s, "budget OK") {
				*out = append(*out, s)
				break
			}
		}
		return
	}
	*out = append(*out, "budget NG: 絵の値段が予算を超えています")
	shown := 0
	for _, s := range pySplitLines(errBody.String()) {
		if !strings.HasPrefix(s, "  ") {
			continue
		}
		if shown >= c.rules.BudgetDetailLines {
			break
		}
		*out = append(*out, s)
		shown++
	}
}

func sectionTickets(c *ctx, out *[]string) {
	cands := append(c.glob("debug/annotations/*"),
		c.glob("templates/*/debug/annotations/*")...)
	var dirs []string
	for _, d := range cands {
		if c.isDir(d) {
			dirs = append(dirs, d)
		}
	}
	if len(dirs) == 0 {
		return
	}
	mtimes := make(map[string]float64, len(dirs))
	for _, d := range dirs {
		m, _ := c.mtime(d)
		mtimes[d] = m
	}
	// WhyNot: sort.Slice にしないのは、mtime が同着のとき並びが崩れるため。
	sort.SliceStable(dirs, func(i, j int) bool { return mtimes[dirs[i]] > mtimes[dirs[j]] })
	*out = append(*out, fmt.Sprintf("チケット 注釈 %d 件 (新しい順):", len(dirs)))
	for i, d := range dirs {
		if i >= c.rules.TicketsShown {
			break
		}
		summary := c.firstLine(d + "/README.md")
		*out = append(*out, fmt.Sprintf("  %s (%s) %s",
			pyBasename(d), c.age(d), pyHead(summary, c.rules.TicketSummaryWidth)))
	}
}

// sectionDashboard は、この worktree から置いた post に人の返事が来ていれば 1 行（0 件なら出さない）。
func sectionDashboard(c *ctx, out *[]string) {
	roots := posts.Resolve(filepath.FromSlash(c.root))
	if n := len(posts.Inbox(posts.List(roots.PostsDir()), roots.Worktree, false)); n > 0 {
		*out = append(*out, fmt.Sprintf("ダッシュボードに返事 %d 件 → bin/fge dashboard inbox", n))
	}
}

func sectionStyle(c *ctx, out *[]string) {
	// WhyNot: 節を足さない — 規約（status.json）に新しい節の名前を書くと、組み直す前の bin/fge-go が「知らない節」で落ちる。
	if r := fontgate.Check(c.root); r.State == fontgate.Provisional {
		*out = append(*out, "[書体] "+fontgate.ProvisionalLabel+"（配布物は作れない） → 人に聞いてから bin/fge font add")
	}
	// engine リポ自身にはルート AGENTS.local.md が無く、素朴に検査すると毎回誤発火する。
	if c.isDir("templates") {
		return
	}
	hint := "[画風] AGENTS.local.md の「この画面の画風」が未定（無い/仮置きのまま） → 絵を描く前に /style-interview"
	text, err := readTextPy(c.abs("AGENTS.local.md"))
	if err != nil {
		*out = append(*out, hint)
		return
	}
	// 全問おまかせでも聞き取り済みと分かるように、痕跡コメントを節より優先して見る
	if strings.Contains(text, "style-interview") {
		return
	}
	hasHeading := false
	for _, line := range pySplitLines(text) {
		if strings.HasPrefix(line, "## この") && strings.Contains(line, "画風") {
			hasHeading = true
			break
		}
	}
	if hasHeading && !strings.Contains(text, "最初に決めて、ここに") {
		return
	}
	*out = append(*out, hint)
}

var packStampRe = regexp.MustCompile(`agents-pack \(engine v([0-9][0-9A-Za-z.\-]*)\)`)

func sectionPack(c *ctx, out *[]string) {
	if c.isDir("templates") {
		return // engine リポ自身。AGENTS.md は pack の生成物ではない
	}
	followLatestPending(c, out)
	text, err := readTextPy(c.abs("AGENTS.md"))
	if err != nil {
		return
	}
	head := pyHead(text, 400)
	m := packStampRe.FindStringSubmatch(head)
	if m == nil {
		return
	}
	engine := gameEngineDir(c.root)
	topicsGrown(c, head, engine, out)
	if engine == "" {
		return
	}
	cur := ReadEngineVersion(engine)
	if cur != "" && cur != m[1] {
		*out = append(*out, fmt.Sprintf(
			"pack     古い (この AGENTS.md は engine v%s / いまの engine は v%s)。"+
				"engine 側で %s を再実行", m[1], cur, cmdhint.Command("sync-agents", `GAME="`+c.root+`"`)))
	}
}

// topicsGrown は、AGENTS.md に載せていない分野の目印が前の配りより増えていれば 1 行ずつ出す。
// WhyNot: 目印があるだけでは言わない — 人が project.json でわざと外した分野を毎回言うことになる。前の配りより増えた時だけ。
// WhyNot: 減った方向は言わない — 載せ過ぎは誤りにならない。
func topicsGrown(c *ctx, head, engine string, out *[]string) {
	stamp := agentdocs.StampTopics(head)
	if stamp.All {
		return
	}
	prev, ok := syncagents.ReadDetected(c.root, c.root)
	if !ok {
		return
	}
	det := agentdocs.Detect(c.root, engine)
	for _, t := range agentdocs.Names {
		if stamp.Has(t) || det.Count(t) <= prev[t] {
			continue
		}
		*out = append(*out, fmt.Sprintf(
			"pack     %s の目印が増えた（%s）→ project.json の agentDocs.topics に %s を足して make sync-agents（それまでは bin/fge guide %s）",
			t, det.Describe(t), t, t))
	}
}

var enginePinRe = compilePySpace(
	`"github:ababup1192/flix_game_engine"\s*=\s*\{[^}]*version\s*=\s*"([0-9][0-9A-Za-z.\-]*)"`)

func sectionEngineDrift(c *ctx, out *[]string) {
	if c.isDir("templates") {
		return // engine リポ自身
	}
	text, err := readTextPy(c.abs("flix.toml"))
	if err != nil {
		return
	}
	m := enginePinRe.FindStringSubmatch(text)
	if m == nil {
		return
	}
	if set, orig, ok := UseEnginePin(c.root); ok {
		*out = append(*out, fmt.Sprintf(
			"engine   use-engine で flix.toml を v%s に向けています（元は v%s・commit は pre-commit が止める）"+
				" → 終わったら bin/fge use-engine --restore", set, orig))
	}
	engine := gameEngineDir(c.root)
	if engine == "" {
		return
	}
	if engine == fgehome.EngineDir(m[1]) && !isRegularFile(filepath.Join(engine, "mk", "game.mk")) {
		*out = append(*out, fmt.Sprintf(
			"engine   engine %s が手元にありません → fge engines install %s", m[1], m[1]))
		return
	}
	if latest, ok := fgehome.ReadLatest(); ok && fgehome.IsBundle(engine) && engineVersionLess(m[1], latest.Version) {
		*out = append(*out, fmt.Sprintf(
			"engine   engine %s が出ています → %s", latest.Version, cmdhint.Command("engine-upgrade", "TO="+latest.Version)))
	}
	cur := ReadEngineVersion(engine)
	if cur != "" && cur != m[1] {
		*out = append(*out, fmt.Sprintf(
			"engine   バージョンズレ (このゲームは v%s / いまの engine は v%s)。"+
				"%s や docs は v%s の物なので、無い API を引く恐れ → %s で追随",
			m[1], cur, cmdhint.Command("api"), cur, cmdhint.Command("engine-upgrade")))
	}
}

// gameEngineDir はゲームの engine の根（ResolveEngineDir）。根自身が engine なら空（ゲームの行を出さない）。
func gameEngineDir(root string) string {
	dir, self := ResolveEngineDir(root)
	if self {
		return ""
	}
	return dir
}

// engineVersionLess は "0.108.9" < "0.108.10" のように数の並びで比べる（数でない所は字の順）。
func engineVersionLess(a, b string) bool {
	as, bs := strings.Split(a, "."), strings.Split(b, ".")
	for i := 0; i < len(as) && i < len(bs); i++ {
		x, errX := strconv.Atoi(as[i])
		y, errY := strconv.Atoi(bs[i])
		if errX != nil || errY != nil {
			if as[i] != bs[i] {
				return as[i] < bs[i]
			}
			continue
		}
		if x != y {
			return x < y
		}
	}
	return len(as) < len(bs)
}

// countCapped は path 配下のファイル数。上限に達したら歩くのをやめる。
func countCapped(root, rel string, limit int) int {
	n := 0
	stack := []string{path.Join(root, rel)}
	for len(stack) > 0 {
		dir := stack[len(stack)-1]
		stack = stack[:len(stack)-1]
		f, err := os.Open(dir)
		if err != nil {
			continue
		}
		entries, err := f.ReadDir(-1)
		f.Close()
		if err != nil {
			continue
		}
		for _, e := range entries {
			if e.IsDir() {
				stack = append(stack, path.Join(dir, e.Name()))
				continue
			}
			n++
			if n >= limit {
				return n
			}
		}
	}
	return n
}

func sectionBuilds(c *ctx, out *[]string) {
	var cands []string
	for _, g := range c.rules.BuildGlobs {
		cands = append(cands, c.glob(g)...)
	}
	for _, p := range c.rules.BuildDirs {
		cands = append(cands, p+"/build")
	}
	sort.Strings(cands)
	heavy := 0
	for _, d := range cands {
		if countCapped(c.root, d, c.rules.BuildWarnEntries) >= c.rules.BuildWarnEntries {
			heavy++
		}
	}
	if heavy == 0 {
		return
	}
	*out = append(*out, fmt.Sprintf("build     %d プロジェクトにコンパイル成果物が溜まっている "+
		"(複製と glob が遅くなる。消しても再生成される) → %s", heavy, cmdhint.Command("clean-game-builds")))
}

// sectionMvnCache は共有の置き場を向いていない lib/cache を 1 行で知らせる（直すのは人。status は何も変えない）。
// パッケージは git が知る flix.toml と、make が組み立てる build/*/flix.toml（lib/ を持つ物だけ。bin/flix-packages.sh と同じ）。
func sectionMvnCache(c *ctx, out *[]string) {
	// WhyNot: Windows では言わない — symlink は開発者モードでないと張れず、mk/game.mk も張らないので毎回の小言になる。
	if runtime.GOOS == "windows" {
		return
	}
	tomls := strings.Split(c.git("ls-files", "--", "flix.toml", "*/flix.toml"), "\n")
	tomls = append(tomls, c.glob("build/*/flix.toml")...)
	if c.isFile("flix.toml") {
		tomls = append(tomls, "flix.toml")
	}
	seen := map[string]bool{}
	var off []string
	for _, t := range tomls {
		t = strings.TrimSpace(t)
		if t == "" {
			continue
		}
		pkg := path.Dir(t)
		if seen[pkg] || !c.isDir(path.Join(pkg, "lib")) {
			continue
		}
		seen[pkg] = true
		if how := mvncache.Off(c.abs(pkg)); how != "" {
			off = append(off, path.Join(pkg, "lib/cache")+"（"+how+"）")
		}
	}
	if len(off) == 0 {
		return
	}
	sort.Strings(off)
	more := ""
	if len(off) > 1 {
		more = " ほか"
	}
	*out = append(*out, fmt.Sprintf("mvn      共有の置き場を向いていない lib/cache が %d 個（%s%s）→ %s",
		len(off), off[0], more, cmdhint.Command("mvn-cache-share")))
}

// sectionFpkgStore は engine の束が置き場（build/fpkg-store）の形になっていない所を 1 行で知らせる（直すのは人。status は何も変えない）。
// engine の作業場では、今の版の templates・bench の lib の束が置き場を指していない数。
// ゲームでは、同じ版のまま engine の束が新しくなっているか、packages.lock の sha が lib の束と合わないか。
func sectionFpkgStore(c *ctx, out *[]string) {
	if c.isDir("templates") {
		fpkgStoreEngineLine(c, out)
		return
	}
	fpkgStoreGameLine(c, out)
}

func fpkgStoreEngineLine(c *ctx, out *[]string) {
	v := ReadEngineVersion(c.root)
	if v == "" || runtime.GOOS == "windows" {
		return
	}
	rel := "lib/github/ababup1192/flix_game_engine/" + v + "/flix_game_engine-" + v + ".fpkg"
	var old []string
	for _, pkg := range append(c.glob("templates/*"), c.glob("bench/*")...) {
		p := path.Join(pkg, rel)
		info, err := os.Lstat(c.abs(p))
		if err != nil || info.Mode()&os.ModeSymlink == 0 {
			continue
		}
		if !fpkgstore.IsInStore(c.root, c.abs(p)) {
			old = append(old, pkg)
		}
	}
	if len(old) == 0 {
		return
	}
	sort.Strings(old)
	more := ""
	if len(old) > 1 {
		more = " ほか"
	}
	*out = append(*out, fmt.Sprintf("fpkg     engine の束を置き場（build/fpkg-store）でなく直に指す lib が %d 個（%s%s）→ %s",
		len(old), old[0], more, cmdhint.Command("sync-engine-full")))
}

func fpkgStoreGameLine(c *ctx, out *[]string) {
	text, err := readTextPy(c.abs("flix.toml"))
	if err != nil {
		return
	}
	m := enginePinRe.FindStringSubmatch(text)
	if m == nil {
		return
	}
	v := m[1]
	have, err := fpkgstore.Sha256File(c.abs("lib/github/ababup1192/flix_game_engine/" + v + "/flix_game_engine-" + v + ".fpkg"))
	if err != nil {
		return
	}
	var why []string
	if engine := gameEngineDir(c.root); engine != "" && ReadEngineVersion(engine) == v {
		if entry, ok := fpkgstore.Current(engine, fpkgstore.EngineFull); ok {
			if want, err := fpkgstore.Sha256File(filepath.Join(entry, "package.fpkg")); err == nil && want != have {
				why = append(why, "同じ v"+v+" のまま engine の束が新しくなっている")
			}
		}
	}
	if lock, err := readTextPy(c.abs("packages.lock")); err == nil {
		if _, fpkgSum, ok := fpkgstore.EngineLockSums(lock, v); ok && fpkgSum != "" && fpkgSum != have {
			why = append(why, "packages.lock の fpkg の sha が lib の束と合わない")
		}
	}
	if len(why) == 0 {
		return
	}
	*out = append(*out, "engine   "+strings.Join(why, "・")+" → "+cmdhint.Command("engine-upgrade")+"（版が同じでも中身で入れ替える）")
}

// sectionAgentEval は版ごとの agent-eval の記録（make agent-eval-release が書く）の最新を 1 行。
// 記録が無いゲームでは黙る（測るかどうかは任意）。
func sectionAgentEval(c *ctx, out *[]string) {
	if line := agenteval.StatusLine(c.abs("agent-eval/history")); line != "" {
		*out = append(*out, line)
	}
}

func sectionNotes(c *ctx, out *[]string) {
	if !c.isFile("NOTES.md") {
		*out = append(*out, "引き継ぎ NOTES.md なし (セッションの終わりに「次やること」を 3 行残すと次が安い)")
		return
	}
	*out = append(*out, fmt.Sprintf("引き継ぎ NOTES.md (%s):", c.age("NOTES.md")))
	text, err := readTextPy(c.abs("NOTES.md"))
	if err != nil {
		return
	}
	shown := 0
	for _, line := range pyFileLines(text) {
		s := pyRStrip(line)
		if pyStrip(s) == "" {
			continue
		}
		*out = append(*out, "  "+pyHead(s, c.rules.NotesWidth))
		shown++
		if shown >= c.rules.NotesShown {
			break
		}
	}
}

// ---- 入口 ----------------------------------------------------------------

// sectionHitches は DEBUG 実行が書いたヒッチの記録（debug/perf/hitches/<起動時刻>/f<コマ>/hitch.md）の
// いちばん新しい実行だけを数え、件数と先頭の数件の見出しを出す。記録の無いゲームでは黙る。
func sectionHitches(c *ctx, out *[]string) {
	runs := append(c.glob("debug/perf/hitches/*"), c.glob("templates/*/debug/perf/hitches/*")...)
	latest := ""
	latestTime := 0.0
	for _, r := range runs {
		if !c.isDir(r) {
			continue
		}
		if m, _ := c.mtime(r); m > latestTime {
			latest, latestTime = r, m
		}
	}
	if latest == "" {
		return
	}
	var files []string
	for _, f := range c.glob(latest + "/*/hitch.md") {
		if c.isFile(f) {
			files = append(files, f)
		}
	}
	if len(files) == 0 {
		return
	}
	sort.Strings(files)
	*out = append(*out, fmt.Sprintf("ヒッチ %d 件 (%s・%s。直す前に hitch.md を読む):", len(files), latest, c.age(latest)))
	for i, f := range files {
		if i >= c.rules.TicketsShown {
			break
		}
		*out = append(*out, "  "+f+" "+pyHead(c.firstLine(f), c.rules.TicketSummaryWidth))
	}
}

var sectionsByName = map[string]func(*ctx, *[]string){
	"section_hitches":       sectionHitches,
	"section_git":           sectionGit,
	"section_tests":         sectionTests,
	"section_reference":     sectionReference,
	"section_budget":        sectionBudget,
	"section_tickets":       sectionTickets,
	"section_dashboard":     sectionDashboard,
	"section_style":         sectionStyle,
	"section_pack":          sectionPack,
	"section_engine_drift":  sectionEngineDrift,
	"section_close_request": sectionCloseRequest,
	"section_builds":        sectionBuilds,
	"section_agent_eval":    sectionAgentEval,
	"section_notes":         sectionNotes,
	"section_mvn_cache":     sectionMvnCache,
	"section_fpkg_store":    sectionFpkgStore,
	"section_disk":          sectionDisk,
}

// Options は Run の付加情報。
type Options struct {
	// Root は見に行く先。空なら実行時のカレント。
	Root string
	// Now は「いま」。ゼロ値なら実時刻。
	Now time.Time
}

// Run は 1 画面を組んで out へ書く。必ず 0 で返る（status は知らせるだけ）。
// err は検査そのものが動かなかったとき（規約データが読めない等）だけ。
func Run(out, errOut *strings.Builder, rulesRoot string, args []string, opts Options) (int, error) {
	rules, err := LoadRules(rulesRoot)
	if err != nil {
		return 2, err
	}
	root := opts.Root
	if root == "" {
		root, _ = os.Getwd()
	}
	root = resolveRoot(root)
	now := opts.Now
	if now.IsZero() {
		now = time.Now()
	}
	c := &ctx{rules: rules, root: root, now: now}

	lines := []string{fmt.Sprintf("== %s 状態 %s ==", pyBasename(root), now.Format("01-02 15:04"))}
	for _, name := range rules.Sections {
		fn, known := sectionsByName[name]
		if !known {
			return 2, fmt.Errorf("規約ファイルの sections に知らない節があります: %s", name)
		}
		runSection(c, name, fn, &lines)
	}
	if len(lines) > rules.MaxLines {
		lines = append(lines[:rules.MaxLines],
			"  … (長すぎるので切った。bin/fge status で全文)")
	}
	out.WriteString(strings.Join(lines, "\n"))
	out.WriteString("\n")
	return 0, nil
}

// runSection は 1 つの節を走らせる。
// WhyNot: panic を握るのは、「1 区画が転んでも残りは出す」を守るため。
// ここで落とすと画面が丸ごと消える。
func runSection(c *ctx, name string, fn func(*ctx, *[]string), lines *[]string) {
	defer func() {
		if r := recover(); r != nil {
			*lines = append(*lines, fmt.Sprintf("(status: %s 区画で失敗 %T)", name, r))
		}
	}()
	fn(c, lines)
}

// resolveRoot は絶対・symlink をたどった実体の字面にそろえる。
func resolveRoot(root string) string {
	abs, err := filepath.Abs(root)
	if err != nil {
		abs = filepath.Clean(root)
	}
	if real, err := filepath.EvalSymlinks(abs); err == nil {
		abs = real
	}
	return filepath.ToSlash(abs)
}

// ParseNow は --now の値（Unix 秒。小数可）を時刻にする。
func ParseNow(s string) (time.Time, error) {
	v, err := strconv.ParseFloat(strings.TrimSpace(s), 64)
	if err != nil {
		return time.Time{}, fmt.Errorf("--now には Unix 秒を渡してください: %s", s)
	}
	sec := math.Floor(v)
	return time.Unix(int64(sec), int64(math.Round((v-sec)*1e9))), nil
}
