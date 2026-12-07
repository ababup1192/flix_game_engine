package hooks

// 雛形の丸読み（hook-search-first の中）— 新しいゲームの雛形の .flix を cat で何本も並べて読む止め（2 回目以降は一覧なしの短い文言）、
// 宣言の一覧（show へそのまま渡せる Mod.名前）を返す。
//
// WhyNot: 索引（refactor outline）を使わない。開始 20 秒は索引がまだ間に合わず、待つと止めが空振りする。
// WhyNot: Read の 1 本ずつは数えない。1 本は安く、止めると別の道（Read を何本も並べる）が開くだけになる。
// WhyNot: deny でなく additionalContext にしない。結果が文脈へ入った後では、読んだ字はもう減らない。
// WhyNot: commit の数で「雛形のまま」を見ない。ベンチの台は根の commit の上に 1 つ積むので、数で見ると一度も効かない。
// WhyNot: 同じ応答に並んだ cat を見分けない。別の処理でほぼ同時に走り、前の手が止まったかを知る確かな道が無い。

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"unicode/utf8"
)

// StarterRead は雛形の丸読みを止める設定（hooks.json の starterRead）。無い hooks.json では何もしない。
type StarterRead struct {
	// MinFiles・MinLines は止める束の下限（未変更の雛形の .flix の本数と合計の行数）。
	MinFiles int `json:"minFiles"`
	MinLines int `json:"minLines"`
	// MaxNames は 1 ファイルから出す名前の上限・MaxChars は一覧全体の字数の上限。
	MaxNames int `json:"maxNames"`
	MaxChars int `json:"maxChars"`
	// Message は理由の本文（{n}・{lines}・{list} は置き換わる）。
	Message string `json:"message"`
}

// starterReadMark は止めた時の理由の頭に置く決まり文句（記録の中で 2 回目を見分ける）。
const starterReadMark = "[fge 骨組みの一覧]"

// starterRepeatMessage は 2 回目以降の理由（宣言の一覧は 1 回目だけ）。
const starterRepeatMessage = "雛形の丸ごと読みは止めています（Read で 1 本ずつ開いても量は同じです）。配線（App の組み立て・入力→状態→描画）は `bin/fge refactor show Game.app,World.step,View.frame,Controls.update` の 1 手、直す所は `bin/fge refactor show <Mod.名前>`（周りも見るなら `context`）で引いてください。"

var (
	starterMod  = regexp.MustCompile(`^\s*mod\s+([A-Za-z_][A-Za-z0-9_.]*)\s*\{`)
	starterDecl = regexp.MustCompile(`^\s*(pub\s+)?(def|enum|type\s+alias|eff)\s+([A-Za-z_][A-Za-z0-9_]*)`)
	starterDoc  = regexp.MustCompile(`^\s*///\s?(.*)$`)
)

// starterReadReason は雛形の丸読みを止める理由。止めない時は空。
func starterReadReason(p Payload, projectDir string, r *Rules) string {
	cfg, g := r.StarterRead, r.ReadGuard
	if cfg == nil || g == nil || p.str("tool_name") != "Bash" {
		return ""
	}
	if projectDir != "" && isDir(filepath.Join(projectDir, "docs", "api-digest")) {
		return ""
	}
	cmd := p.sub("tool_input").str("command")
	if cmd == "" {
		return ""
	}
	files, project := starterTargets(cmd, p.str("cwd"), g)
	if len(files) < cfg.MinFiles || project == "" {
		return ""
	}
	lines := 0
	for _, f := range files {
		n, ok := countLines(f)
		if !ok {
			return ""
		}
		lines += n
	}
	if lines < cfg.MinLines || !unchangedSinceRoot(r, project, files) {
		return ""
	}
	// WhyNot: 印があっても通さない。一覧を返した 4 秒後に同じ cat を打ち直されて全文を読み切られた。印は文言の出し分けだけに使う。
	if seen, _ := markInTranscript(agentTranscript(p), starterReadMark); seen {
		return starterReadMark + " " + starterRepeatMessage
	}
	return starterReadMark + " " + fill(cfg.Message, map[string]string{
		"n":     strconv.Itoa(len(files)),
		"lines": strconv.Itoa(lines),
		"list":  starterOutline(project, files, cfg),
	})
}

// starterTargets は cmd が丸ごと出す .flix のうち、プロジェクトの根の src/・test/ の下の物（glob は展開する）と、その根。
// 根が 2 つ以上に分かれる時と、.flix が src/・test/ の外にある時は何も返さない。
func starterTargets(cmd, cwd string, g *ReadGuard) (files []string, project string) {
	dir := cwd
	for _, seg := range shellSegments(runnableShell(cmd)) {
		if w := shellWords(strings.TrimSpace(seg)); len(w) == 2 && w[0] == "cd" {
			dir = resolveDir(dir, w[1])
		}
	}
	seen := map[string]bool{}
	args := append(WholeCatTargets(cmd, g.CatCommands), BroadReadTargets(cmd, g)...)
	for _, arg := range append(args, loopReadTargets(cmd, g)...) {
		// 変数の残った語（ループの外から見た src/$f.flix）は実在しない 1 本に数えると全体を捨てる。
		if strings.Contains(arg, "$") {
			continue
		}
		paths := []string{resolveDir(dir, arg)}
		if strings.ContainsAny(arg, "*?[") {
			paths, _ = filepath.Glob(resolveDir(dir, arg))
		}
		for _, f := range paths {
			if !strings.HasSuffix(f, g.Suffix) || seen[f] {
				continue
			}
			root := projectRootOf(f)
			if root == "" || project != "" && root != project {
				return nil, ""
			}
			rel, err := filepath.Rel(root, f)
			if err != nil {
				return nil, ""
			}
			rel = filepath.ToSlash(rel)
			if !strings.HasPrefix(rel, "src/") && !strings.HasPrefix(rel, "test/") {
				return nil, ""
			}
			project = root
			seen[f] = true
			files = append(files, f)
		}
	}
	return files, project
}

// unchangedSinceRoot は files が全部、根の commit に入っていて、そこから作業ツリーまで変わっていないか。
// git が無い・読めない時は偽（止めない）。
func unchangedSinceRoot(r *Rules, project string, files []string) bool {
	if r.FlixWork.GitTimeoutSec == nil {
		return false
	}
	roots, ok := git(r, project, "rev-list", "--max-parents=0", "HEAD")
	root := strings.TrimSpace(strings.SplitN(roots, "\n", 2)[0])
	if !ok || root == "" {
		return false
	}
	rels := make([]string, 0, len(files))
	for _, f := range files {
		rel, err := filepath.Rel(project, f)
		if err != nil {
			return false
		}
		rels = append(rels, filepath.ToSlash(rel))
	}
	inRoot, ok := git(r, project, append([]string{"ls-tree", "-r", "--name-only", root, "--"}, rels...)...)
	if !ok || len(strings.Fields(inRoot)) != len(rels) {
		return false
	}
	// WhyNot: git status を別に見ない。diff <根> は作業ツリーと比べるので、まだ commit していない変更も拾う。
	changed, ok := git(r, project, append([]string{"diff", "--name-only", root, "--"}, rels...)...)
	return ok && strings.TrimSpace(changed) == ""
}

type starterName struct {
	name, doc string
	pub       bool
}

// starterOutline は files の宣言の一覧（1 ファイル 1 行・/// のある宣言を先に・字数の上限で切る）。
func starterOutline(project string, files []string, cfg *StarterRead) string {
	var b strings.Builder
	for _, f := range files {
		rel, _ := filepath.Rel(project, f)
		names, lines := starterNamesOf(f)
		sort.SliceStable(names, func(i, j int) bool {
			return starterRank(names[i]) < starterRank(names[j])
		})
		var parts []string
		for i, n := range names {
			if i == cfg.MaxNames {
				parts = append(parts, fmt.Sprintf("…（ほか %d）", len(names)-i))
				break
			}
			if n.doc != "" {
				parts = append(parts, n.name+"（"+n.doc+"）")
			} else {
				parts = append(parts, n.name)
			}
		}
		line := fmt.Sprintf("  %s（%d 行）: %s\n", filepath.ToSlash(rel), lines, strings.Join(parts, " · "))
		if utf8.RuneCountInString(b.String())+utf8.RuneCountInString(line) > cfg.MaxChars {
			b.WriteString("  …（一覧の残りは bin/fge refactor outline <ファイル>）\n")
			break
		}
		b.WriteString(line)
	}
	return strings.TrimRight(b.String(), "\n")
}

// starterDocRunes は名前に添える /// の字数の上限。
const starterDocRunes = 40

func starterRank(n starterName) int {
	switch {
	case n.doc != "":
		return 0
	case n.pub:
		return 1
	}
	return 2
}

// starterNamesOf は f を行で走査して、宣言の Mod.名前 と直前の /// の 1 行目を拾う。2 つ目は行の数。
func starterNamesOf(f string) ([]starterName, int) {
	fh, err := os.Open(f)
	if err != nil {
		return nil, 0
	}
	defer fh.Close()
	var out []starterName
	mod, doc, lines := "", "", 0
	sc := bufio.NewScanner(fh)
	sc.Buffer(make([]byte, 1<<16), 1<<20)
	for sc.Scan() {
		lines++
		line := sc.Text()
		if m := starterDoc.FindStringSubmatch(line); m != nil {
			if doc == "" {
				doc = strings.TrimSpace(m[1])
			}
			continue
		}
		if t := strings.TrimSpace(line); strings.HasPrefix(t, "@") {
			continue
		}
		if m := starterMod.FindStringSubmatch(line); m != nil {
			mod, doc = m[1], ""
			continue
		}
		if m := starterDecl.FindStringSubmatch(line); m != nil {
			name := m[3]
			if mod != "" {
				name = mod + "." + name
			}
			out = append(out, starterName{name: name, doc: clipRunes(doc, starterDocRunes), pub: m[1] != ""})
		}
		doc = ""
	}
	return out, lines
}

var loopVar = regexp.MustCompile(`^for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+(.*)$`)

// loopReadTargets は `for f in A B; do cat "$f"; done` の形で、本文が丸読み（cat・head・長い sed の範囲など）に当たる時だけ、
// in の後の語を読む対象として返す。
// WhyNot: 本文が wc -l "$f"・grep -n def "$f" のような絞る形なら数えない（画面へ出ないので止める理由が無い）。
// WhyNot: $(…) や変数で作る列は見ない。展開した先をここでは知れない。
func loopReadTargets(cmd string, g *ReadGuard) []string {
	var out []string
	var name string
	var items []string
	for _, seg := range shellSplit.Split(runnableShell(cmd), -1) {
		seg = strings.TrimSpace(seg)
		if m := loopVar.FindStringSubmatch(seg); m != nil {
			name, items = m[1], nil
			if !strings.Contains(m[2], "`") && !strings.Contains(m[2], "$") {
				items = shellWords(m[2])
			}
			continue
		}
		if name == "" || len(items) == 0 {
			continue
		}
		if seg == "done" {
			name, items = "", nil
			continue
		}
		body := strings.TrimSpace(strings.TrimPrefix(seg, "do "))
		// 語ごとに差し替える: 変数がパスの途中にある形（cat src/$f.flix）を、並べた語を 1 本に繋いで壊さないため。
		for _, item := range items {
			one := body
			for _, ref := range []string{"${" + name + "}", "$" + name} {
				one = strings.ReplaceAll(one, ref, item)
			}
			out = append(out, WholeCatTargets(one, g.CatCommands)...)
			out = append(out, BroadReadTargets(one, g)...)
		}
	}
	return out
}
