package explainerror

// check の出力を Report（根・use 漏れの畳み・本文つきの件・処方箋）にする純関数。
//
// Flix はファイル名順 → 行順に出す。ファイルの中で行が最小の構文エラーが連鎖の元になりやすいので、
// 根はファイルごとに 1 つ選ぶ。出力の形・描画は render.go。

import (
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"
)

// Entry は check の出力のエラー 1 件。
type Entry struct {
	Code  string // E2916（無ければ空）
	Kind  string // Parse・Resolution・Type・その他（見出しの最初の語）
	Label string // 見出しの種別（Parse Error [E6629] など）
	File  string
	Line  int    // 読めなければ 0
	Msg   string // `>>` の最初の 1 文
	Quote string // Msg の最初の '…' の中
	Text  string // ブロックの全文
}

var (
	codeRe  = regexp.MustCompile(`\[(E\d+)\]`)
	quoteRe = regexp.MustCompile(`'([^']+)'`)
)

// NearQuery は近い名前を引く問い。Kind は name・type・access。Mod は空なら Mod なしの名前。
type NearQuery struct {
	Kind  string
	Mod   string
	Ident string
	// RootFiles は構文エラーの根があるファイル（宣言があっても読めていない所）。
	RootFiles map[string]bool
}

// Names は名前の表への口。nil なら近い名前・use 漏れの畳みは出さない。
type Names interface {
	// IsAPIMod は engine の api に mod があるか（use fge::{mod} の漏れか）。
	IsAPIMod(mod string) bool
	HasAPIName(mod, ident string) bool
	// Near は直しの 1 行（無ければ空）。
	Near(q NearQuery) string
}

// Options は要約の引数。
type Options struct {
	Status    int    // check の終了コード
	HasStatus bool   // --status が渡されたか
	LogPath   string // 全文の置き場所として案内するパス (空なら案内しない)
	JSON      bool   // --json
	At        string // --at file[:行]
	RootOnly  bool   // --root（根の file:行 だけを出す。launcher が誤りの行の宣言を引くのに使う）
	// Source は file の中身（1 行ずつ）。読めなければ nil。予約語の行読みと、根のファイルの mod 名に使う。
	Source func(file string) []string
	Names  Names
	// EngineRepo は engine のリポの中か（そこでは use fge:: と言わない）。
	EngineRepo bool
	// Verb は何の出力か（VerbCheck・VerbTest。空は check）。頭の行・最後の行・--at の例の言い方を切り替える。
	Verb string
	// Cwd は test の絶対パスを相対にする根（symlink を解いた物）。SummarizeTest だけが読む。
	Cwd string
}

// Root は構文エラーの根（ファイルごとに 1 つ）。
type Root struct {
	Entry    Entry
	Reserved string // 名指せた予約語（無ければ空）
	Hint     string // 根の直し 1 行（無ければ空）
	Chain    int    // 同じファイルの連鎖の件数
	Unread   int    // 根のファイルの宣言を参照して落ちた他ファイルの件数
	Mod      string // 根のファイルの mod 名
}

// ModCount は Mod ごとの件数。
type ModCount struct {
	Mod   string
	Count int
}

// Body は本文つきで出す件。
type Body struct {
	Entry Entry
	Hint  string
	Same  int      // 同じ本文の件数（自分を含む）
	Where []string // 同じ本文の別の場所
}

// Report は 1 回の check の落ちの要約。
type Report struct {
	Failed         bool
	Count          int // エラーの総数
	LogPath        string
	Roots          []Root
	UseMissing     []ModCount // use 漏れ（Mod ごと・件数の多い順）
	DepsUnreadable bool       // 依存が読めていない疑い
	Bodies         []Body     // 本文つきの件（ファイルごと・行順）
	FileKinds      map[string]string
	Tips           []Tip
	EngineRepo     bool
	Verb           string
	Entries        []Entry
	passthrough    string
}

// Tip は当たった処方箋 1 本。
type Tip struct{ Key, Text string }

// Analyze は check の出力 1 本を Report にする。
func Analyze(r *Rules, text string, o Options) Report {
	lines := splitLines(r.Ansi.ReplaceAllString(text, ""))
	blocks := parseBlocks(r, lines)
	entries := make([]Entry, len(blocks))
	for i, b := range blocks {
		entries[i] = makeEntry(lines, blocks, i, b)
	}
	failed := len(entries) > 0
	if o.HasStatus {
		failed = o.Status != 0
	}
	rep := Report{Failed: failed, Count: len(entries), LogPath: o.LogPath, EngineRepo: o.EngineRepo, Verb: o.Verb, Entries: entries}
	if !failed {
		return rep
	}
	if len(entries) == 0 {
		rep.passthrough = rstrip(text)
		return rep
	}
	a := analyzer{r: r, o: o, rep: &rep}
	a.run()
	return rep
}

func makeEntry(lines []string, blocks []block, i int, b block) Entry {
	e := Entry{Label: b.label, File: b.path, Text: blockText(lines, blocks, i)}
	if m := codeRe.FindStringSubmatch(b.label); m != nil {
		e.Code = m[1]
	}
	e.Kind = strings.Fields(b.label + " ")[0]
	e.Line, _ = strconv.Atoi(b.lineno)
	for _, l := range strings.Split(e.Text, "\n") {
		if m, ok := strings.CutPrefix(l, ">> "); ok {
			e.Msg = strings.TrimSpace(m)
			break
		}
	}
	if m := quoteRe.FindStringSubmatch(e.Msg); m != nil {
		e.Quote = m[1]
	}
	return e
}

type analyzer struct {
	r   *Rules
	o   Options
	rep *Report
}

const (
	roleBody = iota
	roleRoot
	roleChain
	roleUnread
	roleUseMiss
	roleDeps
)

// modOfQuote は 'Texture3d.fromArgb' の Texture3d（最後の . の手前。無ければ空）。
func modOfQuote(q string) (mod, ident string) {
	i := strings.LastIndex(q, ".")
	if i <= 0 {
		return "", q
	}
	return q[:i], q[i+1:]
}

func isRef(e Entry) bool {
	return strings.HasPrefix(e.Msg, "Undefined name") || strings.HasPrefix(e.Msg, "Undefined type")
}

func (a *analyzer) src(file string) []string {
	if a.o.Source == nil {
		return nil
	}
	return a.o.Source(file)
}

// fileMod はファイルの最初の `mod X`（読めなければファイル名の語幹）。
func (a *analyzer) fileMod(file string) string {
	for _, l := range cleanSource(a.src(file)) {
		f := strings.Fields(l)
		for i := 0; i+1 < len(f); i++ {
			if f[i] == "mod" {
				return strings.TrimSuffix(f[i+1], "{")
			}
		}
	}
	base := file
	if i := strings.LastIndex(base, "/"); i >= 0 {
		base = base[i+1:]
	}
	return strings.TrimSuffix(base, ".flix")
}

func (a *analyzer) run() {
	es := a.rep.Entries
	// 1. ファイルごとの根（構文エラーの行が最小の 1 件。同じ行なら先に出た方）。
	rootAt := map[string]int{}
	var files []string
	for i, e := range es {
		if e.Kind != "Parse" {
			continue
		}
		j, ok := rootAt[e.File]
		if !ok {
			files = append(files, e.File)
		}
		if !ok || (e.Line > 0 && (es[j].Line == 0 || e.Line < es[j].Line)) {
			rootAt[e.File] = i
		}
	}
	rootIdx := map[int]int{} // entry index → a.rep.Roots index
	rootMods := map[string]int{}
	for _, f := range files {
		i := rootAt[f]
		root := Root{Entry: es[i], Mod: a.fileMod(f)}
		rootIdx[i] = len(a.rep.Roots)
		rootMods[root.Mod] = len(a.rep.Roots)
		a.rep.Roots = append(a.rep.Roots, root)
	}
	rootFiles := map[string]bool{}
	for _, rt := range a.rep.Roots {
		rootFiles[rt.Entry.File] = true
	}

	// 2. 役割の振り分け。
	role := make([]int, len(es))
	useMiss := map[string]int{}
	depsSignal := false
	for i, e := range es {
		if _, ok := rootIdx[i]; ok {
			role[i] = roleRoot
			continue
		}
		if ri, ok := rootAt[e.File]; ok && (e.Kind == "Parse" || (e.Line > 0 && e.Line >= es[ri].Line)) {
			role[i] = roleChain
			a.rep.Roots[rootIdx[ri]].Chain++
			continue
		}
		mod, ident := modOfQuote(e.Quote)
		if isRef(e) && mod != "" {
			if ri, ok := rootMods[mod]; ok {
				role[i] = roleUnread
				a.rep.Roots[ri].Unread++
				continue
			}
			if m := a.apiMod(mod); m != "" && (a.o.Names != nil || e.Code == "E2916" || e.Code == "E2136") {
				// WhyNot: Mod があるだけで use 漏れに畳むと、廃止済みの関数や打ち間違いまで隠れる。
				// 大文字の列挙子は個別に索引されないので従来の判定を使う。
				if a.o.Names != nil && ident != "" && ident[0] >= 'a' && ident[0] <= 'z' && !a.o.Names.HasAPIName(mod, ident) {
					continue
				}
				role[i] = roleUseMiss
				useMiss[m]++
				continue
			}
		}
		if e.Code == "E1803" || strings.HasPrefix(e.Msg, "Undefined use") {
			role[i] = roleDeps
			depsSignal = true
		}
	}
	for m, n := range useMiss {
		a.rep.UseMissing = append(a.rep.UseMissing, ModCount{m, n})
	}
	sort.Slice(a.rep.UseMissing, func(i, j int) bool {
		x, y := a.rep.UseMissing[i], a.rep.UseMissing[j]
		if x.Count != y.Count {
			return x.Count > y.Count
		}
		return x.Mod < y.Mod
	})
	a.rep.DepsUnreadable = depsSignal || len(useMiss) >= 5

	// 3. 根の直し 1 行（予約語・閉じ忘れ）。
	for i := range a.rep.Roots {
		a.hintRoot(&a.rep.Roots[i])
	}
	sort.SliceStable(a.rep.Roots, func(i, j int) bool {
		x, y := a.rep.Roots[i], a.rep.Roots[j]
		if (x.Reserved != "") != (y.Reserved != "") {
			return x.Reserved != ""
		}
		return false
	})

	// 4. 本文つきの件（同じ本文は 1 件に畳む）。
	byMsg := map[string]int{}
	for i, e := range es {
		if role[i] != roleBody {
			continue
		}
		// 同じ本文の畳みはファイルごと（ファイルの見出しの件数と、:行 の案内を合わせるため）。
		key := e.File + "\x00" + e.Msg
		if e.Msg == "" {
			key = fmt.Sprintf("%s:%d:%s", e.File, e.Line, e.Label)
		}
		if bi, ok := byMsg[key]; ok {
			b := &a.rep.Bodies[bi]
			b.Same++
			b.Where = append(b.Where, fmt.Sprintf(":%d", e.Line))
			continue
		}
		byMsg[key] = len(a.rep.Bodies)
		a.rep.Bodies = append(a.rep.Bodies, Body{Entry: e, Same: 1, Hint: a.nearHint(e, rootFiles)})
	}
	a.rep.Tips = a.tips(role)
}

// apiMod は quote の Mod 部分（全体か最初の語）が engine の api にある mod ならその名前。
func (a *analyzer) apiMod(mod string) string {
	if a.o.Names == nil {
		return mod
	}
	if a.o.Names.IsAPIMod(mod) {
		return mod
	}
	if first, _, ok := strings.Cut(mod, "."); ok && a.o.Names.IsAPIMod(first) {
		return first
	}
	return ""
}

// WhyNot: 要素の型が長いと短縮表示では実際の List の段数が切れる。
// 引数が同じ関数の戻り値、または値そのものの外側だけを比べる。
func listDepthHint(msg string) string {
	body, ok := strings.CutPrefix(msg, "Unexpected argument: expected '")
	if !ok {
		return ""
	}
	want, rest, ok := strings.Cut(body, "', got '")
	if !ok {
		return ""
	}
	got, _, ok := strings.Cut(rest, "'")
	if !ok {
		return ""
	}
	left, w, fn := strings.Cut(want, " -> ")
	right, g, fnGot := strings.Cut(got, " -> ")
	if fn != fnGot || (fn && left != right) {
		return ""
	}
	if !fn {
		w, g = want, got
	}
	depth := func(s string) int {
		n := 0
		for strings.HasPrefix(s, "List[") {
			n++
			s = s[len("List["):]
		}
		return n
	}
	a, b := depth(w), depth(g)
	if a > 0 && b == a+1 {
		return "List が1段多い。リスト同士は ::: で連結、リストの列は List.flatten で1段外す"
	}
	return ""
}

func (a *analyzer) nearHint(e Entry, rootFiles map[string]bool) string {
	if e.Code == "E7685" {
		if h := listDepthHint(e.Msg); h != "" {
			return h
		}
	}
	if a.o.Names == nil || e.Quote == "" {
		return ""
	}
	q := NearQuery{Mod: "", Ident: e.Quote, RootFiles: rootFiles}
	if mod, ident := modOfQuote(e.Quote); mod != "" {
		q.Mod, q.Ident = mod, ident
	}
	switch {
	case strings.HasPrefix(e.Msg, "Undefined name"):
		q.Kind = "name"
	case strings.HasPrefix(e.Msg, "Undefined type"):
		q.Kind = "type"
	case strings.Contains(e.Msg, "is not accessible"):
		q.Kind = "access"
	default:
		return ""
	}
	return a.o.Names.Near(q)
}

// hintRoot は根の直し 1 行を決める。予約語は本文の語 → 行の位置、の順で名指す。
func (a *analyzer) hintRoot(rt *Root) {
	e := rt.Entry
	if w := a.reservedInText(e.Text); w != "" && !a.startsDeclaration(e, w) {
		rt.Reserved = w
	} else if w := a.r.reservedAtLine(a.src(e.File), e.Line); w != "" {
		rt.Reserved = w
	} else {
		// 根が E6405（予約語の名前に Flix が出す、原因の読めない文）で、同じファイルの後続に語を名指す件があれば、それを使う。
		for _, o := range a.rep.Entries {
			if o.File == e.File && o.Kind == "Parse" {
				if w := a.reservedInText(o.Text); w != "" && !a.startsDeclaration(o, w) {
					rt.Reserved = w
					break
				}
			}
		}
	}
	switch {
	case rt.Reserved != "":
		rt.Hint = reservedTip(a.r, rt.Reserved)
	case strings.HasPrefix(e.Msg, "Expected <declaration> before"), a.reservedInText(e.Text) != "":
		rt.Hint = "直前の宣言の閉じ忘れ（} ・)）の疑い"
	}
}

// declStarters は宣言の頭に来る語。直前の宣言の閉じ忘れで「次の宣言の頭の語」が止まり位置になる。
var declStarters = map[string]bool{"pub": true, "def": true, "mod": true, "enum": true, "eff": true, "type": true,
	"trait": true, "instance": true, "struct": true, "use": true, "import": true, "sealed": true}

// startsDeclaration は根の行の先頭の語が w（宣言の頭の語）か。そうなら予約語の誤用でなく閉じ忘れの疑い。
func (a *analyzer) startsDeclaration(e Entry, w string) bool {
	if !declStarters[w] {
		return false
	}
	src := a.src(e.File)
	if e.Line < 1 || e.Line > len(src) {
		return false
	}
	f := strings.Fields(src[e.Line-1])
	return len(f) > 0 && f[0] == w
}

func (a *analyzer) reservedInText(text string) string {
	for _, re := range a.r.ReservedWord {
		for _, m := range re.FindAllStringSubmatch(text, -1) {
			if _, ok := a.r.Reserved[m[1]]; ok {
				return m[1]
			}
		}
	}
	return ""
}

func reservedTip(r *Rules, w string) string {
	return fmt.Sprintf("'%s' は Flix の予約語で、record の欄・変数・関数の名前に使えない（%s）", w, r.Reserved[w])
}

// tips は出す件（根・本文つき）に当たった処方箋を、重複なしで最大 maxTips 本。
func (a *analyzer) tips(role []int) []Tip {
	const maxTips = 5
	var out []Tip
	seen := map[string]bool{}
	add := func(text string) {
		for _, p := range a.r.Prescriptions {
			if strings.Contains(text, p.Key) {
				if !seen[p.Tip] && len(out) < maxTips {
					seen[p.Tip] = true
					out = append(out, Tip{Key: p.Key, Text: p.Tip})
				}
				return
			}
		}
	}
	for _, rt := range a.rep.Roots {
		if rt.Reserved == "" {
			add(rt.Entry.Text)
		}
	}
	for _, b := range a.rep.Bodies {
		add(b.Entry.Text)
	}
	if len(a.rep.UseMissing) > 0 && !a.rep.EngineRepo && !a.rep.DepsUnreadable {
		add("E2916")
	}
	return out
}

// RootLocation は直す最初の位置 file:行（根があれば根、無ければ最初の件。無ければ空）。
func (rep Report) RootLocation() string {
	if !rep.Failed {
		return ""
	}
	if len(rep.Roots) > 0 {
		return atOf(rep.Roots[0].Entry)
	}
	if len(rep.Entries) > 0 {
		return atOf(rep.Entries[0])
	}
	return ""
}
