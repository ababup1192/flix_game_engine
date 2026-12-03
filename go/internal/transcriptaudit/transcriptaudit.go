// Package transcriptaudit は Claude Code の会話の記録（~/.claude/projects/*/<session>.jsonl と
// <session>/subagents/*.jsonl）を読み、エージェントが文書と道具をどう使ったかを数える。
//
// 欄は plans/agent-docs-diet.md の 6.2 の表（入力トークン・最初の 5 呼び出しの後の文脈・大きな結果・
// .flix の丸読み・refactor と grep の比・guide などの回数・hook が効いたマーカー・文書の穴の誤り・親と
// サブエージェントの割合）と、時間の分け方（道具・モデル・人の待ち・不明・サブエージェント待ち）。
//
// WhyNot: 採点の物差し（agenteval.score の stream-json）と読み口を共有しないのは、あちらは
// `claude -p` の出力で、こちらはデスクトップや CLI が残す会話の記録で、行の形が違うため。
// 入力トークンの数え方（入力 + キャッシュに書いた分 + キャッシュから読んだ分）だけをそろえてある。
package transcriptaudit

import (
	"bufio"
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
)

const (
	// idleGap より長い、道具も応答も待っていない間は「不明」（席を外した・落ちた）。
	idleGap = 5 * time.Minute
	// bigResultBytes を超える 1 回の道具の結果は「大きな結果」。
	bigResultBytes = 20 * 1024
	// wholeReadLines を超える行数が返った .flix の読みは「丸読み」。
	wholeReadLines = 150
	// hugeFileLines を超える .flix の丸読みは目当て 0 の側（plans の 6.2）。
	hugeFileLines = 300
	// contextAfterCalls 回の道具の呼び出しの後、最初の応答の文脈の長さを見る。
	contextAfterCalls = 5
)

// humanTools は答えを人が返す道具。結果が返るまでの間は「人の待ち」。
var humanTools = map[string]bool{
	"AskUserQuestion":                 true,
	"ExitPlanMode":                    true,
	"mcp__ccd_session__start_session": true,
}

// Tokens は 1 つの数え方の入力と出力。入力は 3 つの合計（agenteval と同じ）。
type Tokens struct {
	Input      int `json:"input"`
	Output     int `json:"output"`
	CacheWrite int `json:"cacheWrite"`
	CacheRead  int `json:"cacheRead"`
}

// All は入力側の 3 つの合計（agent-eval の InputTokens と同じ）。
func (t Tokens) All() int { return t.Input + t.CacheWrite + t.CacheRead }

func (t *Tokens) add(u usage) {
	t.Input += u.Input
	t.Output += u.Output
	t.CacheWrite += u.CacheCreate
	t.CacheRead += u.CacheRead
}

// Minutes は壁の時計を行と行の間ごとに分けた分。
type Minutes struct {
	Tool         float64 `json:"tool"`
	Model        float64 `json:"model"`
	Human        float64 `json:"human"`
	Unknown      float64 `json:"unknown"`
	SubagentWait float64 `json:"subagentWait"`
}

// Cutoff は始めから Minute 分までに使った親の入力トークン。
type Cutoff struct {
	Minute float64 `json:"minute"`
	Input  int     `json:"input"`
}

// LargeResult は 1 回で 20 KB を超えた道具の結果。
type LargeResult struct {
	Tool   string  `json:"tool"`
	Target string  `json:"target"`
	Bytes  int     `json:"bytes"`
	Minute float64 `json:"minute"`
}

// WholeRead は .flix を範囲なしで読んだ 1 回。Lines は返ってきた行数（ファイルの行数の下限）。
type WholeRead struct {
	How   string `json:"how"`
	Path  string `json:"path"`
	Lines int    `json:"lines"`
	Huge  bool   `json:"huge"`
}

// LongTool は 5 分を超えた道具（承認の待ちが混ざっていないか目で確かめる）。
type LongTool struct {
	Tool    string  `json:"tool"`
	Minutes float64 `json:"minutes"`
}

// Report は会話 1 本の数え終わり。
type Report struct {
	Session string `json:"session"`
	File    string `json:"file"`
	Started string `json:"started"`
	Ended   string `json:"ended"`

	WallMinutes   float64    `json:"wallMinutes"`
	ActiveMinutes float64    `json:"activeMinutes"`
	Minutes       Minutes    `json:"minutes"`
	LongTools     []LongTool `json:"longTools"`

	ParentTokens  Tokens            `json:"parentTokens"`
	SubTokens     Tokens            `json:"subTokens"`
	TokensByModel map[string]Tokens `json:"tokensByModel"`
	// ParentInputShare は親の入力トークンが全体に占める割合（0〜1）。
	ParentInputShare float64  `json:"parentInputShare"`
	Cutoffs          []Cutoff `json:"cutoffs"`
	// ContextAfter5 は 5 回目の道具の呼び出しの後に返った、最初の親の応答の文脈の長さ（届かなければ 0）。
	ContextAfter5 int `json:"contextAfter5"`

	Responses    int `json:"responses"`
	SubResponses int `json:"subResponses"`
	ToolCalls    int `json:"toolCalls"`
	ToolErrors   int `json:"toolErrors"`
	HumanTexts   int `json:"humanTexts"`

	LargeResults []LargeResult `json:"largeResults"`
	FlixReads    []WholeRead   `json:"flixWholeReads"`
	// FlixHugeReads は FlixReads のうち 300 行を超えた数（目当て 0）。
	FlixHugeReads int `json:"flixHugeReads"`

	RefactorCalls       int `json:"refactorCalls"`
	RefactorIn10Minutes int `json:"refactorIn10Minutes"`
	// GrepSearches は .flix へ向けた grep・rg・Grep ツール。BashFlixReads は Bash の cat・sed・head・tail の .flix。
	GrepSearches  int `json:"grepSearches"`
	BashFlixReads int `json:"bashFlixReads"`
	// RefactorShare は refactor ÷（refactor + grep + Bash の .flix 読み）。分母が 0 なら -1。
	RefactorShare float64 `json:"refactorShare"`

	// DocLookups は guide・module・api・src の回数。DocWholeReads は .md の範囲なしの Read と cat。
	DocLookups    map[string]int `json:"docLookups"`
	DocWholeReads int            `json:"docWholeReads"`

	// HookMarks は hook・道具の出力のマーカーが会話に出た回数（効いたかのマーカー）。
	HookMarks map[string]int `json:"hookMarks"`
	// UndefinedNames は `Undefined name` の誤りの名前。FellBackLines は Doc などを既定値で読んだ行の数。
	UndefinedNames []string `json:"undefinedNames"`
	FellBackLines  int      `json:"fellBackLines"`
}

type usage struct {
	Input       int `json:"input_tokens"`
	Output      int `json:"output_tokens"`
	CacheCreate int `json:"cache_creation_input_tokens"`
	CacheRead   int `json:"cache_read_input_tokens"`
}

func (u usage) context() int { return u.Input + u.CacheCreate + u.CacheRead }

type block struct {
	Type      string          `json:"type"`
	Text      string          `json:"text"`
	Name      string          `json:"name"`
	ID        string          `json:"id"`
	Input     json.RawMessage `json:"input"`
	ToolUseID string          `json:"tool_use_id"`
	IsError   bool            `json:"is_error"`
	Content   json.RawMessage `json:"content"`
}

type row struct {
	Type      string `json:"type"`
	Timestamp string `json:"timestamp"`
	RequestID string `json:"requestId"`
	IsMeta    bool   `json:"isMeta"`
	Message   struct {
		ID      string          `json:"id"`
		Model   string          `json:"model"`
		Content json.RawMessage `json:"content"`
		Usage   *usage          `json:"usage"`
	} `json:"message"`
	Attachment json.RawMessage `json:"attachment"`
	// Content は queue-operation 行の最初の依頼の文。
	Content json.RawMessage `json:"content"`
}

// blocks は message.content を ブロックの列にする。文字列だけの発言は text 1 つに直す。
func (r row) blocks() []block {
	raw := r.Message.Content
	if len(raw) == 0 {
		return nil
	}
	var s string
	if json.Unmarshal(raw, &s) == nil {
		return []block{{Type: "text", Text: s}}
	}
	var bs []block
	if json.Unmarshal(raw, &bs) != nil {
		return nil
	}
	return bs
}

// isHumanText は人が書いた発言（道具の結果でも注入された物でもない）。
func (r row) isHumanText() bool {
	if r.Type != "user" || r.IsMeta {
		return false
	}
	hasText := false
	for _, b := range r.blocks() {
		if b.Type == "tool_result" {
			return false
		}
		if b.Type == "text" {
			if notHumanPrefix(b.Text) {
				return false
			}
			hasText = true
		}
	}
	return hasText
}

// notHumanPrefixes は user の text でも人が書いた物ではない注入（バックグラウンドの終わりの知らせ・スラッシュ
// コマンドの出力・中断の印）の先頭。
var notHumanPrefixes = []string{"<task-notification>", "<command-name>", "<local-command-stdout>", "<local-command-caveat>", "[Request interrupted"}

func notHumanPrefix(text string) bool {
	t := strings.TrimSpace(text)
	for _, p := range notHumanPrefixes {
		if strings.HasPrefix(t, p) {
			return true
		}
	}
	return false
}

// isTaskNotification はバックグラウンドの担当・道具の終わりの知らせ。この直前の間は人でなく待ちの時間。
func (r row) isTaskNotification() bool {
	if r.Type != "user" {
		return false
	}
	for _, b := range r.blocks() {
		if b.Type == "text" && strings.HasPrefix(strings.TrimSpace(b.Text), "<task-notification>") {
			return true
		}
	}
	return false
}

// resultText は tool_result の本文（文字列でも text ブロックの列でも）。
func resultText(raw json.RawMessage) string {
	var s string
	if json.Unmarshal(raw, &s) == nil {
		return s
	}
	var bs []block
	if json.Unmarshal(raw, &bs) != nil {
		return ""
	}
	var parts []string
	for _, b := range bs {
		if b.Type == "text" {
			parts = append(parts, b.Text)
		}
	}
	return strings.Join(parts, "\n")
}

type event struct {
	at  time.Time
	row row
}

// FirstUserText は記録の最初の依頼の文（最初の limit 行の中で）。--marker が探す所。
func FirstUserText(path string, limit int) string {
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	sc := newScanner(f)
	for i := 0; sc.Scan() && i < limit; i++ {
		var r row
		if json.Unmarshal(sc.Bytes(), &r) != nil {
			continue
		}
		switch r.Type {
		case "user":
			for _, b := range r.blocks() {
				if b.Type == "text" && strings.TrimSpace(b.Text) != "" {
					return b.Text
				}
			}
		case "queue-operation":
			if s := resultText(r.Content); strings.TrimSpace(s) != "" {
				return s
			}
		}
	}
	return ""
}

func newScanner(f *os.File) *bufio.Scanner {
	sc := bufio.NewScanner(f)
	// 1 行に画像や長い結果が入るので既定の 64 KB では足りない。
	sc.Buffer(make([]byte, 1<<20), 256<<20)
	return sc
}

// FindSessions は projectsDir の下から、最初の依頼に marker を含む記録を古い順に返す。
func FindSessions(projectsDir, marker string) []string {
	paths, _ := filepath.Glob(filepath.Join(projectsDir, "*", "*.jsonl"))
	var hits []string
	for _, p := range paths {
		if strings.Contains(FirstUserText(p, 400), marker) {
			hits = append(hits, p)
		}
	}
	sort.Slice(hits, func(i, j int) bool { return modTime(hits[i]).Before(modTime(hits[j])) })
	return hits
}

func modTime(p string) time.Time {
	info, err := os.Stat(p)
	if err != nil {
		return time.Time{}
	}
	return info.ModTime()
}

// readRows は記録 1 本の行を読む。親は sub=false、サブエージェントの記録は sub=true。
func readRows(path string, sub bool, into *[]tagged) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()
	sc := newScanner(f)
	for sc.Scan() {
		var r row
		if json.Unmarshal(sc.Bytes(), &r) != nil {
			continue
		}
		*into = append(*into, tagged{sub: sub, row: r})
	}
	return sc.Err()
}

type tagged struct {
	sub bool
	row row
}

// Analyze は記録 1 本（と <session>/subagents/*.jsonl）を数える。cutoffs は始めからの経過（入力トークンを区切る所）。
func Analyze(path string, cutoffs []time.Duration) (Report, error) {
	var rows []tagged
	if err := readRows(path, false, &rows); err != nil {
		return Report{}, err
	}
	subs, _ := filepath.Glob(filepath.Join(strings.TrimSuffix(path, ".jsonl"), "subagents", "*.jsonl"))
	sort.Strings(subs)
	for _, p := range subs {
		_ = readRows(p, true, &rows)
	}
	a := newAuditor(cutoffs)
	for _, t := range rows {
		a.feed(t)
	}
	return a.finish(path), nil
}

type auditor struct {
	cutoffs []time.Duration

	seen     map[string]bool
	parent   []event
	subTimes []time.Time

	rep Report

	parentResponses []parentResponse
	// parentToolCalls は親が呼んだ道具の数（サブエージェントの分は含めない）。
	parentToolCalls int
	refactorTimes   []time.Time
	largeAt         []largeAt

	calls map[string]call
}

type parentResponse struct {
	at    time.Time
	u     usage
	calls int
}

// call は道具の呼び出し 1 回（結果が返った時に対応づける）。
type call struct {
	name   string
	target string
	// flixRead は .flix を読む形で呼んだ時の見立て（"" なら読みではない）。
	flixRead string
	flixPath string
	docRead  bool
	at       time.Time
}

func newAuditor(cutoffs []time.Duration) *auditor {
	return &auditor{
		cutoffs: cutoffs,
		seen:    map[string]bool{},
		calls:   map[string]call{},
		rep: Report{
			TokensByModel: map[string]Tokens{},
			DocLookups:    map[string]int{"guide": 0, "module": 0, "api": 0, "src": 0},
			HookMarks:     map[string]int{},
			RefactorShare: -1,
		},
	}
}

func parseTime(s string) (time.Time, bool) {
	t, err := time.Parse(time.RFC3339Nano, s)
	return t, err == nil
}

func (a *auditor) feed(t tagged) {
	r := t.row
	at, hasTime := parseTime(r.Timestamp)
	if hasTime {
		if t.sub {
			a.subTimes = append(a.subTimes, at)
		} else {
			a.parent = append(a.parent, event{at: at, row: r})
		}
	}
	switch r.Type {
	case "assistant":
		a.feedAssistant(t.sub, at, r)
	case "user":
		a.feedUser(t.sub, at, r)
	case "attachment":
		a.scanMarks(string(r.Attachment))
	}
}

func (a *auditor) feedAssistant(sub bool, at time.Time, r row) {
	callsBefore := a.parentToolCalls
	for _, b := range r.blocks() {
		if b.Type != "tool_use" {
			continue
		}
		a.rep.ToolCalls++
		if !sub {
			a.parentToolCalls++
		}
		a.noteCall(at, b)
	}
	u := r.Message.Usage
	key := r.Message.ID + "/" + r.RequestID
	if u == nil || a.seen[key] {
		return
	}
	a.seen[key] = true
	model := r.Message.Model
	if model == "" {
		model = "?"
	}
	bt := a.rep.TokensByModel[model]
	bt.add(*u)
	a.rep.TokensByModel[model] = bt
	if sub {
		a.rep.SubResponses++
		a.rep.SubTokens.add(*u)
		return
	}
	a.rep.Responses++
	a.rep.ParentTokens.add(*u)
	a.parentResponses = append(a.parentResponses, parentResponse{at: at, u: *u, calls: callsBefore})
}

func (a *auditor) feedUser(sub bool, at time.Time, r row) {
	if !sub && r.isHumanText() {
		a.rep.HumanTexts++
	}
	for _, b := range r.blocks() {
		if b.Type != "tool_result" {
			continue
		}
		if b.IsError && !sub {
			a.rep.ToolErrors++
		}
		a.noteResult(at, b)
	}
}

var (
	reRefactor = regexp.MustCompile(`\bfge(?:-go)?\s+refactor\b`)
	reLookup   = regexp.MustCompile(`\bfge(?:-go)?\s+(guide|module|api|src)\b`)
	reGrep     = regexp.MustCompile(`(^|[\s|;&(])(grep|rg|egrep|ag|ack)\s`)
	reFlixRead = regexp.MustCompile(`(^|[\s|;&(])(cat|sed|head|tail|less|bat|awk)\s[^|;&]*?([^\s|;&'"]+\.flix)\b`)
	reDocCat   = regexp.MustCompile(`(^|[\s|;&(])cat\s+[^|;&]*?([^\s|;&'"]+\.md)\b`)
	reFlixName = regexp.MustCompile(`\.flix\b|\bsrc/|\bengine_[a-z0-9_]+/`)
)

// noteCall は道具の呼び出し 1 回を分ける。結果が返った時に使うので、呼びの見立てを覚えておく。
func (a *auditor) noteCall(at time.Time, b block) {
	var in struct {
		FilePath string `json:"file_path"`
		Command  string `json:"command"`
		Limit    *int   `json:"limit"`
		Offset   *int   `json:"offset"`
		Glob     string `json:"glob"`
		Type     string `json:"type"`
		Path     string `json:"path"`
		Pattern  string `json:"pattern"`
	}
	_ = json.Unmarshal(b.Input, &in)
	c := call{name: b.Name, at: at}
	switch b.Name {
	case "Read":
		c.target = in.FilePath
		wholeRead := in.Limit == nil && in.Offset == nil
		if wholeRead && strings.HasSuffix(in.FilePath, ".flix") {
			c.flixRead, c.flixPath = "Read", in.FilePath
		}
		if wholeRead && strings.HasSuffix(in.FilePath, ".md") {
			c.docRead = true
		}
	case "Grep":
		c.target = in.Pattern
		if grepTargetsFlix(in.Glob, in.Type, in.Path) {
			a.rep.GrepSearches++
		}
	case "Bash":
		c.target = shorten(in.Command, 100)
		a.noteBash(&c, in.Command)
	default:
		c.target = b.Name
	}
	a.calls[b.ID] = c
}

// grepTargetsFlix は Grep ツールの呼びが .flix の名前探しに当たるか。
// WhyNot: 絞りが無い Grep も数えるのは、ゲームの中の無絞りの grep は .flix に当たるのが普通で、
// 外すと「grep で探した回」を少なく見て refactor の比が良く出てしまうため。
func grepTargetsFlix(glob, typ, path string) bool {
	if glob != "" || typ != "" {
		return strings.Contains(glob, "flix") || strings.Contains(typ, "flix")
	}
	return !strings.HasSuffix(path, ".md") && !strings.HasSuffix(path, ".json")
}

func (a *auditor) noteBash(c *call, cmd string) {
	if reRefactor.MatchString(cmd) {
		a.rep.RefactorCalls++
		a.refactorTimes = append(a.refactorTimes, c.at)
	}
	if m := reLookup.FindStringSubmatch(cmd); m != nil {
		a.rep.DocLookups[m[1]]++
	}
	if reDocCat.MatchString(cmd) {
		c.docRead = true
	}
	if m := reFlixRead.FindStringSubmatch(cmd); m != nil {
		c.flixRead, c.flixPath = m[2], m[3]
		a.rep.BashFlixReads++
		return
	}
	if reGrep.MatchString(cmd) && reFlixName.MatchString(cmd) && !strings.Contains(cmd, "fge ") {
		a.rep.GrepSearches++
	}
}

func shorten(s string, n int) string {
	s = strings.Join(strings.Fields(s), " ")
	r := []rune(s)
	if len(r) > n {
		return string(r[:n]) + "…"
	}
	return s
}

var (
	// 色つきの出力でも名前を読めるように、色の指定は落としてから見る。
	reANSI      = regexp.MustCompile("\x1b\\[[0-9;]*m")
	reUndefined = regexp.MustCompile(`Undefined name '([^']+)'`)
	reFellBack  = regexp.MustCompile(`(?m)^.* fail-open: .*$`)
	// hook・道具の出力のマーカー。plans/agent-docs-diet.md の 6.2「hook が効いたか」の欄。
	hookMarkers = []struct {
		name string
		re   *regexp.Regexp
	}{
		{"索引の答え", regexp.MustCompile(regexp.QuoteMeta("[fge 索引の答え]"))},
		{"宣言の一覧", regexp.MustCompile(regexp.QuoteMeta("[fge 宣言の一覧]"))},
		{"索引待ち", regexp.MustCompile(regexp.QuoteMeta("[fge 索引待ち]"))},
		{"status", regexp.MustCompile(`== .+ 状態 \d\d-\d\d \d\d:\d\d ==`)},
		{"hook が効いていない知らせ", regexp.MustCompile(regexp.QuoteMeta("hook と skills が効いていません"))},
	}
)

func (a *auditor) scanMarks(text string) {
	for _, m := range hookMarkers {
		if n := len(m.re.FindAllStringIndex(text, -1)); n > 0 {
			a.rep.HookMarks[m.name] += n
		}
	}
}

func (a *auditor) noteResult(at time.Time, b block) {
	text := reANSI.ReplaceAllString(resultText(b.Content), "")
	a.scanMarks(text)
	for _, m := range reUndefined.FindAllStringSubmatch(text, -1) {
		a.rep.UndefinedNames = append(a.rep.UndefinedNames, m[1])
	}
	a.rep.FellBackLines += len(reFellBack.FindAllString(text, -1))
	c, ok := a.calls[b.ToolUseID]
	if !ok {
		return
	}
	delete(a.calls, b.ToolUseID)
	if n := len(text); n > bigResultBytes {
		a.largeAt = append(a.largeAt, largeAt{LargeResult{Tool: c.name, Target: c.target, Bytes: n}, at})
	}
	if c.flixRead != "" {
		if lines := lineCount(text); lines > wholeReadLines {
			a.rep.FlixReads = append(a.rep.FlixReads, WholeRead{
				How: c.flixRead, Path: c.flixPath, Lines: lines, Huge: lines > hugeFileLines,
			})
		}
	}
	if c.docRead {
		a.rep.DocWholeReads++
	}
}

type largeAt struct {
	LargeResult
	at time.Time
}

func lineCount(s string) int {
	if s == "" {
		return 0
	}
	return strings.Count(strings.TrimSuffix(s, "\n"), "\n") + 1
}
