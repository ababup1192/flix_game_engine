package hooks

// hook-search-nudge (PostToolUse・Grep / Bash) — .flix の名前を字で探した後に、索引で引く道具を案内する。
//
// 当てる形: Grep の道具か、Bash の grep・rg・git grep で、探す字が名前（`def 名前`・`Mod.名前`・camelCase の語）か
// record の欄（`e#x`・`x =`・`{ x =`）で、
// 探す先が .flix（glob・type・パス・--include の .flix か、src/・test/ の下）の物。案内は additionalContext で返し、
// 呼び出しは止めない。担当（セッション × サブエージェント × 記録のファイル）ごとに、名前の字の検索を数え、
// 1 回目と、その後 Every 回ごとに案内する（数は <cache>/fge/search-nudge/<担当のハッシュ> に持つ）。
//
// WhyNot: 止めない（exit 2 にしない）。字で探すのが正しい時（文書の言葉・JSON の値・コメントの語）を見分けられず、
// 止めると正しい探し方まで 1 手増える。
// WhyNot: セッションに 1 回にしない。サブエージェントも、そこから立てた claude -p も同じ session_id を持つので、
// 最初の 1 人が案内を受けると、後の担当は誰も受けない。1 回で終わらせないのは、案内を読み流した担当が
// そのまま grep を続けるため（数を添えて言い直すと、続けていることに気づける）。

import (
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// SearchNudge は hook-search-nudge の設定（bin/lint-rules/hooks.json の searchNudge）。
type SearchNudge struct {
	Suffix  string `json:"suffix"`
	Message string `json:"message"`
	// Every は 1 回目の後に何回ごとに言い直すか（0 なら 1 回目だけ）。
	Every int `json:"every"`
	// WriteCommands は書き込む段と見るコマンドの名前（hook-search-first が名前の grep と混ざる時に止めない。`*` で終われば頭の一致）。
	WriteCommands []string `json:"writeCommands"`
}

var (
	nudgeDef       = regexp.MustCompile(`\bdef\b`)
	nudgeQual      = regexp.MustCompile(`\b[A-Z][A-Za-z0-9]*\.[a-z][A-Za-z0-9_]*\b`)
	nudgeCamel     = regexp.MustCompile(`^\\?b?[a-z][a-z0-9]*[A-Z][A-Za-z0-9]*(\\b)?$`)
	nudgeType      = regexp.MustCompile(`\b[A-Z][A-Za-z0-9]*\.[A-Z][A-Za-z0-9_]*\b`)
	nudgeRecursive = regexp.MustCompile(`\s-[a-zA-Z]*[rR]|\s--recursive`)
	nudgeUpper     = regexp.MustCompile(`^\\?b?[A-Z][a-z0-9]+(?:[A-Z][A-Za-z0-9]*)?(\\b)?$`)
	nudgeLower     = regexp.MustCompile(`^\\?b?([a-z_][a-z0-9_]{3,})(\\b)?$`)
	nudgeTool      = regexp.MustCompile(`^(sudo\s+)?(grep|egrep|rg|git\s+grep)\b`)
)

// RunSearchNudge は .flix の名前を字で探した呼び出しの後に、案内を 1 回だけ返す。いつも 0（止めない）。
func RunSearchNudge(out io.Writer, root, fallback string, in io.Reader) int {
	payload, ok := ReadPayload(in)
	if !ok {
		return 0
	}
	r := LoadGuardRules(root, fallback, func(r *Rules) bool { return r.SearchNudge != nil && r.SearchNudge.Message != "" })
	if r == nil {
		return 0
	}
	g := r.SearchNudge
	if !NameSearchOnFlix(payload, g.Suffix) {
		return 0
	}
	n := countNudge(nudgeMark(payload))
	if !nudgeDue(n, g.Every) {
		return 0
	}
	msg := g.Message
	if n > 1 {
		msg = fmt.Sprintf("（.flix の名前を字で探したのはこの担当で %d 回目）%s", n, msg)
	}
	js, _ := json.Marshal(map[string]any{"hookSpecificOutput": map[string]any{
		"hookEventName": "PostToolUse", "additionalContext": msg}})
	fmt.Fprintln(out, string(js))
	return 0
}

// nudgeDue は n 回目の名前の字の検索で案内するか（1 回目と、その後 every 回ごと）。
func nudgeDue(n, every int) bool {
	if n == 1 {
		return true
	}
	return every > 0 && n > 1 && (n-1)%every == 0
}

// countNudge は印の数を 1 つ増やして、増やした後の数を返す。印を置けない時は毎回 1（毎回案内する）。
func countNudge(mark string) int {
	if mark == "" {
		return 1
	}
	n := 0
	if b, err := os.ReadFile(mark); err == nil {
		fmt.Sscanf(strings.TrimSpace(string(b)), "%d", &n)
	}
	n++
	if os.MkdirAll(filepath.Dir(mark), 0o755) == nil {
		os.WriteFile(mark, []byte(fmt.Sprintf("%d\n", n)), 0o644)
	}
	return n
}

// NameSearchOnFlix は呼び出しが .flix の中を名前で字の検索をした物か。
func NameSearchOnFlix(p Payload, suffix string) bool {
	_, _, ok := nameSearchOf(p, suffix)
	return ok
}

// nameSearchOf は .flix の中を名前で字の検索をした呼び出しから、探した字と探した場所を取り出す。
func nameSearchOf(p Payload, suffix string) (pat, dir string, ok bool) {
	ti := p.sub("tool_input")
	cwd := p.str("cwd")
	if pat := ti.str("pattern"); pat != "" && ti.str("command") == "" {
		target := ti.str("glob") + " " + ti.str("path") + " " + ti.str("type")
		at := resolveDir(cwd, ti.str("path"))
		if !nameLike(pat) && fieldLabelOf(pat) == "" && !(lowerNameLike(pat) && namesFlixFile([]string{ti.str("path")}, suffix)) {
			return "", "", false
		}
		if flixTarget(target, suffix) || ti.str("type") == "flix" {
			return pat, at, true
		}
		// glob や type で .flix 以外に絞った検索は、探す先が Flix のプロジェクトでも .flix を見ていない。
		return pat, at, ti.str("glob") == "" && ti.str("type") == "" && flixProjectDir(at)
	}
	cmd := ti.str("command")
	if cmd == "" {
		return "", "", false
	}
	dir = cwd
	// WhyNot: heredoc の本文（python などの script）は見ない。本文の行頭の語を grep と取り違え、壊れた途中で索引を作りに行く。
	for _, seg := range shellSegments(runnableShell(cmd)) {
		seg = strings.TrimSpace(seg)
		if w := shellWords(seg); len(w) == 2 && w[0] == "cd" {
			dir = resolveDir(dir, w[1])
			continue
		}
		if !nudgeTool.MatchString(seg) {
			continue
		}
		words := shellWords(seg)
		pat, rest := "", []string{}
		for _, w := range words[1:] {
			if w == "grep" || strings.HasPrefix(w, "-") && !strings.Contains(w, "=") {
				continue
			}
			if pat == "" && !strings.HasPrefix(w, "--include") {
				pat = w
				continue
			}
			rest = append(rest, w)
		}
		if pat == "" || !nameLike(pat) && fieldLabelOf(pat) == "" && !(lowerNameLike(pat) && namesFlixFile(rest, suffix)) {
			continue
		}
		// WhyNot: 探す字そのものを探す先の手がかりに数えない。`check | grep 'Maps.flix'` は標準入力を読む grep で、
		// 字の中の .flix を探す先と取り違えると、ログを絞るだけの手にまで知らせが付く。
		if flixTarget(strings.Join(rest, " ")+" "+strings.Replace(seg, pat, "", 1), suffix) || searchesFlixProject(seg, rest, dir) {
			at := dir
			for _, w := range rest {
				if !strings.HasPrefix(w, "-") {
					at = resolveDir(dir, w)
					break
				}
			}
			return pat, at, true
		}
	}
	return "", "", false
}

// nameLike は探す字が Flix の名前を探す形か（def の行・Mod.名前・Mod.Type・camelCase か大文字で始まる 1 語）。
// `a\|b`・`a|b` の並びは、どれか 1 つが名前の形なら名前を探す字と見る。並びに文言らしい物（TODO のような大文字だけの語・
// def を含まない空白入りの字）があれば、コメントや文言を探す grep と見て当てない。
func nameLike(pat string) bool {
	alts := strings.Split(strings.ReplaceAll(pat, `\|`, "|"), "|")
	if len(alts) > 1 {
		for _, alt := range alts {
			if proseLike(alt) {
				return false
			}
		}
	}
	for _, alt := range alts {
		// WhyNot: `View.flix` を Mod.名前（nudgeQual）と見ない。ファイルの名前を探す字で、索引には当たらない。
		if fileExt.MatchString(alt) {
			continue
		}
		if nudgeDef.MatchString(alt) || nudgeQual.MatchString(alt) || nudgeType.MatchString(alt) ||
			nudgeCamel.MatchString(alt) || nudgeUpper.MatchString(alt) {
			return true
		}
	}
	return false
}

var (
	fieldHash   = regexp.MustCompile(`#([a-z][A-Za-z0-9_]*)`)
	fieldAssign = regexp.MustCompile(`^\^?\s*(?:[{,]\s*)?([a-z][A-Za-z0-9_]*)\s*=(?:$|[^=>~])`)
	fieldSpace  = strings.NewReplacer(`[[:space:]]*`, " ", `[[:space:]]+`, " ", `[[:space:]]\+`, " ", `\s*`, " ", `\s+`, " ",
		`\s\+`, " ", `\s`, " ", ` *`, " ", ` +`, " ", ` \+`, " ", `\{`, "{", `\#`, "#", `\b`, "", `\=`, "=")
)

// fieldLabelOf は探す字が record の欄を探す形（`e#x`・`#x`・`x =`・`{ x =`・`, x =`）なら欄の名前 x を返す。違えば空。
// WhyNot: `x ==`・`x =>`・`x !=`・`x <=` は欄の形と見ない。比べる式・match の腕・関数の型を探す grep まで止めてしまう。
// WhyNot: 頭が欄の名前でない `let x =`・`def x =` は見ない。局所の名前と def の宣言は欄ではない。
func fieldLabelOf(pat string) string {
	for _, alt := range strings.Split(strings.ReplaceAll(pat, `\|`, "|"), "|") {
		alt = fieldSpace.Replace(alt)
		if m := fieldHash.FindStringSubmatch(alt); m != nil && !flixKeyword[m[1]] {
			return m[1]
		}
		if m := fieldAssign.FindStringSubmatch(alt); m != nil && !flixKeyword[m[1]] && m[1] != "let" {
			return m[1]
		}
	}
	return ""
}

var allCaps = regexp.MustCompile(`^[A-Z][A-Z0-9_]+$`)

func proseLike(alt string) bool {
	alt = strings.TrimSpace(strings.TrimSuffix(strings.TrimPrefix(strings.Trim(alt, "^$"), `\b`), `\b`))
	return allCaps.MatchString(alt) || strings.Contains(alt, " ") && !nudgeDef.MatchString(alt)
}

// lowerNameLike は小文字だけの 1 語（step・render）が名前を探す字か。探す先が .flix のファイルを名指す時だけ見る。
// WhyNot: 探す先を問わずに当てない。小文字の 1 語は文書の言葉やコメントの語と区別できず、src/ を広く探す grep まで拾う。
func lowerNameLike(pat string) bool {
	for _, alt := range strings.Split(strings.ReplaceAll(pat, `\|`, "|"), "|") {
		if m := nudgeLower.FindStringSubmatch(alt); m != nil && !flixKeyword[m[1]] {
			return true
		}
	}
	return false
}

// namesFlixFile は探す先の語のどれかが suffix のファイルを直に名指すか（*.flix の glob は数えない）。
func namesFlixFile(words []string, suffix string) bool {
	for _, w := range words {
		w = strings.Trim(w, `"'`)
		if suffix != "" && strings.HasSuffix(w, suffix) && !strings.ContainsAny(w, "*?=") {
			return true
		}
	}
	return false
}

// searchesFlixProject は grep・rg が Flix のプロジェクトの根か .flix を直に持つフォルダを、中まで探したか。
// 探す先を書かない rg・git grep と grep -r は、今いるフォルダを探す。
func searchesFlixProject(seg string, rest []string, dir string) bool {
	recursive := !strings.HasPrefix(seg, "grep") && !strings.HasPrefix(seg, "egrep") || nudgeRecursive.MatchString(seg)
	if !recursive {
		return false
	}
	paths := 0
	for _, w := range rest {
		if strings.HasPrefix(w, "-") || strings.HasPrefix(w, "--include") {
			continue
		}
		paths++
		if flixProjectDir(resolveDir(dir, w)) {
			return true
		}
	}
	return paths == 0 && flixProjectDir(dir)
}

// flixProjectDir は d が Flix のプロジェクトの根（flix.toml がある）か、.flix を直に持つフォルダか。
// WhyNot: 上へたどって flix.toml を探さない。docs/ のようなプロジェクトの中の .flix の無いフォルダまで拾ってしまう。
func flixProjectDir(d string) bool {
	if d == "" {
		return false
	}
	if st, err := os.Stat(filepath.Join(d, "flix.toml")); err == nil && !st.IsDir() {
		return true
	}
	m, _ := filepath.Glob(filepath.Join(d, "*.flix"))
	return len(m) > 0
}

// resolveDir は dir から見た p の場所（p が空なら dir）。
func resolveDir(dir, p string) string {
	p = strings.Trim(p, `"'`)
	if p == "" {
		return dir
	}
	if filepath.IsAbs(p) || dir == "" {
		return p
	}
	return filepath.Join(dir, p)
}

// flixTarget は探す先が .flix か、src/・test/ の下か。
func flixTarget(s, suffix string) bool {
	if suffix != "" && strings.Contains(s, suffix) {
		return true
	}
	for _, w := range strings.Fields(s) {
		w = strings.Trim(w, `"'`)
		if w == "src" || w == "test" || strings.HasPrefix(w, "src/") || strings.HasPrefix(w, "test/") ||
			strings.Contains(w, "/src/") || strings.HasSuffix(w, "/src") {
			return true
		}
	}
	return false
}

// nudgeKey は担当を見分ける短い印。担当はセッション・サブエージェント（agent_id）・記録のファイルの組で見分ける。取れなければ空。
func nudgeKey(p Payload) string {
	who := p.SessionID() + "\x00" + p.str("agent_id") + "\x00" + p.TranscriptPath()
	if who == "\x00\x00" {
		return ""
	}
	h := sha1.Sum([]byte(who))
	return hex.EncodeToString(h[:8])
}

// nudgeMark は担当ごとの印の置き場。
func nudgeMark(p Payload) string {
	key := nudgeKey(p)
	if key == "" {
		return ""
	}
	dir, err := os.UserCacheDir()
	if err != nil {
		return ""
	}
	return filepath.Join(dir, "fge", "search-nudge", key)
}

// flixKeyword は小文字の 1 語のうち、Flix の予約語（名前でない）。
var flixKeyword = map[string]bool{
	"case": true, "match": true, "else": true, "true": true, "false": true, "with": true, "handler": true,
	"enum": true, "type": true, "alias": true, "import": true, "instance": true, "trait": true, "region": true,
	"unsafe": true, "spawn": true, "lazy": true, "force": true, "foreach": true, "yield": true, "project": true,
	"select": true, "solve": true, "query": true, "inject": true, "without": true, "where": true, "discard": true,
	"checked_cast": true, "unchecked_cast": true, "inline": true, "mod": true, "use": true, "eff": true, "def": true,
	"null": true, "throw": true, "try": true, "catch": true, "resume": true, "struct": true, "static": true,
	"law": true, "pure": true, "impure": true, "override": true, "public": true, "redef": true,
}
