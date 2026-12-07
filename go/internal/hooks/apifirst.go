package hooks

// api-first — ゲームの担当が engine の .flix を直に読もうとしたら、その Mod の api の節（型と引数）を返して止める。
//
// 持ち主は 1 か所（engineOwner）。hook-search-first と hook-read-guard は別のプロセスで並んで走るので、
// 両方が同じ関数（記録を読む所まで）を呼び、1 回の読みが何度も止まらないようにする。
//
// WhyNot: permissionDecision: allow にしない — 許可の確認を飛ばす形で、hook が許可の仕組みを弱める。
// WhyNot: engine を直す人（CLAUDE_PROJECT_DIR 自身が docs/api-digest を持つ）には何もしない。payload の cwd で決めない —
// ゲームの担当が cd $ENGINE した後の読みが全部「engine の人」になる。
// WhyNot: 歯止め超え・記録が読めない時は持ち主にならない — read guard・lineRead・search-first が全部黙り、大きな engine の cat が一度も止まらなくなる。
// WhyNot: 300 行超の engine のファイルを Read の offset/limit で勧める道は残さない — api の節が先に答えを返し、本文が要る時は同じ読みが通る。

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/apidigest"
)

// ApiFirst は api-first の設定（hooks.json の apiFirst）。無い hooks.json では何もしない。
type ApiFirst struct {
	// MaxLines は節を説明つきで返す行の上限（超えたら宣言 1 行ずつ）。
	MaxLines int `json:"maxLines"`
	// MaxChars は理由の全体の字数の上限（複数 Mod なら Mod の数で割る）。
	MaxChars int `json:"maxChars"`
	// MaxDenies は止める異なる Mod の数の歯止め（記録にこの数の印があれば止めずに今までの止めへ返す）。
	MaxDenies int `json:"maxDenies"`
	// Message は節の後ろに添える案内。
	Message string `json:"message"`
}

const apiMarkPrefix = "[fge api: "

var apiMarkRe = regexp.MustCompile(`\[fge api: ([A-Za-z0-9_.]+)\]`)

// ownerVerdict は engineOwner の答え。owned が偽なら持ち主なし（今までの止めへ）。
type ownerVerdict struct {
	owned bool
	// deny は止める理由（空なら印のある Mod だけの読みで、通す）。
	deny string
	// files は節のある engine の .flix の絶対パス。
	files map[string]bool
}

// ownsRead は read guard が path の読みを何もせず通してよいか。
// 止める回は全部・印の後は Read だけ（Bash で画面へ出す形は read guard が止める）。
func (v ownerVerdict) ownsRead(path string, isRead bool) bool {
	return v.owned && v.files[path] && (v.deny != "" || isRead)
}

// engineOwner はこの呼びの engine の .flix の読みを api-first が持つか決め、持つなら止める理由を作る。
func engineOwner(p Payload, projectDir string, r *Rules) ownerVerdict {
	cfg := r.ApiFirst
	if cfg == nil || projectDir == "" || isDir(filepath.Join(projectDir, "docs", "api-digest")) {
		return ownerVerdict{}
	}
	targets := flixReadTargets(p)
	if len(targets) == 0 {
		return ownerVerdict{}
	}
	type fileMods struct {
		path string
		mods []string
	}
	secsByRoot := map[string][]apidigest.Section{}
	var found []fileMods
	var order []string
	modSec := map[string]apidigest.Section{}
	modFile := map[string]string{}
	files := map[string]bool{}
	for _, t := range targets {
		root := engineRootOf(t)
		if root == "" {
			continue
		}
		secs, ok := secsByRoot[root]
		if !ok {
			secs = apidigest.Sections(root)
			secsByRoot[root] = secs
		}
		rel, err := filepath.Rel(root, t)
		if err != nil {
			continue
		}
		mods := apidigest.ModsOfFile(secs, filepath.ToSlash(rel))
		if len(mods) > 3 {
			mods = mods[:3]
		}
		if len(mods) == 0 {
			continue
		}
		files[t] = true
		found = append(found, fileMods{t, mods})
		for _, m := range mods {
			if _, dup := modSec[m]; !dup {
				sec, _ := apidigest.Find(secs, m)
				modSec[m], modFile[m] = sec, filepath.ToSlash(rel)
				order = append(order, m)
			}
		}
	}
	if len(order) == 0 {
		return ownerVerdict{}
	}
	marks, readable := transcriptMarks(agentTranscript(p), apiMarkRe)
	if !readable {
		return ownerVerdict{}
	}
	var fresh []string
	for _, m := range order {
		if !marks[m] {
			fresh = append(fresh, m)
		}
	}
	if len(fresh) == 0 {
		return ownerVerdict{owned: true, files: files}
	}
	if cfg.MaxDenies > 0 && len(marks) >= cfg.MaxDenies {
		return ownerVerdict{}
	}
	return ownerVerdict{owned: true, files: files, deny: apiFirstReason(cfg, fresh, modSec, modFile)}
}

// apiFirstReason は止める理由。字数は cfg.MaxChars を fresh の数で割る。
func apiFirstReason(cfg *ApiFirst, fresh []string, secs map[string]apidigest.Section, file map[string]string) string {
	per := 0
	if cfg.MaxChars > 0 {
		per = cfg.MaxChars / len(fresh)
	}
	var b strings.Builder
	for _, m := range fresh {
		head := fmt.Sprintf("%s%s] %s は engine の物（%s）。型と引数:\n", apiMarkPrefix, m, m, file[m])
		budget := 0
		if per > 0 {
			budget = max(per-len([]rune(head))-1, 200)
		}
		b.WriteString(head)
		b.WriteString(apidigest.Render(secs[m], cfg.MaxLines, budget))
		b.WriteString("\n")
	}
	b.WriteString(cfg.Message)
	return b.String()
}

// transcriptMarks は記録の中の re の最初の括弧の字の集合。2 つ目は読めたか（読めなければ見分けられない）。
// 同じ理由は tool_result と表示用で 2 回入るので、集合で数える。
func transcriptMarks(path string, re *regexp.Regexp) (map[string]bool, bool) {
	if path == "" {
		return nil, false
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, false
	}
	defer f.Close()
	out := map[string]bool{}
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 1<<20), 64<<20)
	for sc.Scan() {
		line := sc.Text()
		if !strings.Contains(line, apiMarkPrefix) {
			continue
		}
		for _, m := range re.FindAllStringSubmatch(line, -1) {
			out[m[1]] = true
		}
	}
	return out, sc.Err() == nil
}

// engineRootOf は file から上へ（最大 8 段）たどって docs/api-digest を持つ最初のフォルダ。
func engineRootOf(file string) string {
	d := filepath.Dir(file)
	for i := 0; i < 8 && d != "" && d != "/" && d != "."; i++ {
		if isDir(filepath.Join(d, "docs", "api-digest")) {
			return d
		}
		d = filepath.Dir(d)
	}
	return ""
}

var flixReaders = map[string]bool{
	"grep": true, "egrep": true, "rg": true, "cat": true, "head": true, "tail": true,
	"sed": true, "awk": true, "less": true, "more": true, "bat": true,
}

// flixReadTargets は呼びが読む .flix の絶対パス（Read の file_path・Grep の path・Bash の読む道具の引数）。
// $ENGINE などの変数・glob は解けないので見ない（通す）。
func flixReadTargets(p Payload) []string {
	ti := p.sub("tool_input")
	cwd := p.str("cwd")
	var out []string
	add := func(dir, s string) {
		if !strings.HasSuffix(s, ".flix") || strings.ContainsAny(s, "$*?[{~`") {
			return
		}
		out = append(out, filepath.Clean(resolveDir(dir, s)))
	}
	if cmd := ti.str("command"); cmd != "" {
		dir := cwd
		for _, seg := range shellSegments(runnableShell(cmd)) {
			w := shellWords(strings.TrimSpace(seg))
			if len(w) == 2 && w[0] == "cd" {
				dir = resolveDir(dir, w[1])
				continue
			}
			if len(w) == 0 || !flixReaders[filepath.Base(w[0])] {
				continue
			}
			for _, a := range w[1:] {
				add(dir, a)
			}
		}
		return out
	}
	if path := ti.str("file_path"); path != "" {
		add(cwd, path)
	} else if path := ti.str("path"); path != "" {
		add(cwd, path)
	}
	return out
}
