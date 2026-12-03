package syncagents

// syncagents — agents-pack をゲームのリポへ配る。
//
//	fge-go sync-agents --game DIR [--version V]
//	fge-go sync-agents --check-manifest
//	fge-go sync-agents --check-follow-latest   版によらないスキルのコマンドが followLatest.commands にあるか
//	fge-go sync-agents --root DIR      配り元のリポを差し替える
//
// 配る物の一覧は agents-pack/manifest.json を読むだけで、この道具は持たない。

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"syscall"
	"unicode"
	"unicode/utf8"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
	"github.com/ababup1192/flix_game_engine/go/internal/prunetools"
	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
)

// manifest を読む順。並びが配る順になる。
const (
	keyCopy = iota
	keyCopyIfAbsent
	keyCopyDirs
)

// manifestEntry は manifest の 1 項目。src は engine から・dst はゲームからの相対パス。
type manifestEntry struct{ src, dst string }

// Run は配り (または --check-manifest) を走らせて終了コードを返す。
// err が返ったとき呼ぶ側は必ず止まる（配りかけで先へ進ませない）。
func Run(out, errOut *strings.Builder, root string, args []string) (int, error) {
	opts, code, done := parseArgs(out, errOut, args)
	if done {
		return code, nil
	}
	rules, err := LoadRules(root)
	if err != nil {
		return 2, err
	}
	// WhyNot: 渡された根をそのまま使わないのは、symlink を辿った絶対パスにそろえないと
	// 読めなかったファイルの名前を出すときに字面が変わるため。
	root = pyResolve(root)
	if opts.checkManifest {
		return checkManifest(errOut, root, rules)
	}
	if opts.checkFollow {
		return checkFollowLatest(errOut, root, rules)
	}
	if opts.game == "" {
		fmt.Fprintln(errOut, "error: GAME を指定してください (make sync-agents GAME=/path/to/game)")
		return 1, nil
	}
	return syncGame(out, errOut, root, rules, opts.game, opts.version)
}

// loadManifest は manifest を読んで 3 つのキーぶんの項目を返す。
// 返るエラーが *pyErr なら画面へ出して続ける側・そうでなければ止まる側。
func loadManifest(root string, r *Rules) (map[int][]manifestEntry, error) {
	path := pyJoin(root, r.ManifestPath)
	data, err := os.ReadFile(fsPath(path))
	if err != nil {
		return nil, &pyErr{pyOSErrorText(err, path)}
	}
	if !utf8.Valid(data) {
		return nil, fmt.Errorf("%s が UTF-8 として読めません", path)
	}
	v, err := pyJSONLoads(string(data))
	if err != nil {
		return nil, err
	}
	d, ok := v.(*pyDict)
	if !ok {
		return nil, fmt.Errorf("%s の中身が dict ではありません", path)
	}
	m := map[int][]manifestEntry{}
	for i, key := range r.ManifestKeys {
		raw, _ := d.get(key)
		list, ok := raw.(pyList)
		if !ok {
			return nil, &pyErr{fmt.Sprintf("manifest に %s 配列がありません", key)}
		}
		for _, e := range list {
			ed, ok := e.(*pyDict)
			if !ok || !ed.has("src") || !ed.has("dst") {
				return nil, &pyErr{fmt.Sprintf("%s の要素に src / dst がありません: %s", key, pyStr(e))}
			}
			src, _ := ed.get("src")
			dst, _ := ed.get("dst")
			srcS, srcOK := src.(string)
			dstS, dstOK := dst.(string)
			if !srcOK || !dstOK {
				return nil, fmt.Errorf("%s の要素の src / dst が文字列ではありません: %s", key, pyRepr(e))
			}
			m[i] = append(m[i], manifestEntry{src: srcS, dst: dstS})
		}
	}
	return m, nil
}

// checkManifest は manifest が正しい JSON か・src が全部あるかだけを見る。
func checkManifest(errOut *strings.Builder, root string, r *Rules) (int, error) {
	m, err := loadManifest(root, r)
	if err != nil {
		var pe *pyErr
		if errors.As(err, &pe) {
			fmt.Fprintf(errOut, "[sync-agents] NG: agents-pack/manifest.json が読めません: %s\n", pe.text)
			return 1, nil
		}
		return 2, err
	}
	bad := 0
	for i, key := range r.ManifestKeys {
		for _, e := range m[i] {
			if !pyExists(pyJoin(root, e.src)) {
				fmt.Fprintf(errOut, "[sync-agents] NG: manifest の %s が指す %s が engine に実在しません\n", key, e.src)
				bad = 1
			}
		}
	}
	links, err := checkSkillLinks(errOut, root, r)
	if err != nil {
		return 2, err
	}
	heads, err := checkTemplateHeads(errOut, root, r)
	if err != nil {
		return 2, err
	}
	sizes, err := checkDocSizes(errOut, root, r)
	if err != nil {
		return 2, err
	}
	return bad | links | heads | sizes, nil
}

// checkDocSizes は核（AGENTS.core.md）と guide/ の 1 ファイルの大きさの上限を見る。早見表の行が 80 字を超える物は
// 数だけ知らせる（止めない）。
//
// WhyNot: 行の長さで止めないのは、1 行に道具の名前と引数を 1 つにまとめるために長くなった行を、
// 切って読みにくくするより、先に核と節の大きさを止める方が効くため（長い行は数を減らしていく側で直す）。
func checkDocSizes(errOut *strings.Builder, root string, r *Rules) (int, error) {
	if r.Limits == nil {
		return 0, nil
	}
	core := pyJoin(root, r.CoreDoc)
	bad := 0
	if info, err := os.Stat(core); err == nil && r.Limits.CoreBytes > 0 && int(info.Size()) > r.Limits.CoreBytes {
		fmt.Fprintf(errOut, "[sync-agents] NG: %s（核）が %d バイトで、上限 %d バイトを超えます（核へ行を足さず guide/ の節へ置く）\n", r.CoreDoc, info.Size(), r.Limits.CoreBytes)
		bad = 1
	}
	guideDir := filepath.Join(filepath.Dir(core), agentdocs.GuideDir)
	entries, _ := os.ReadDir(guideDir)
	for _, e := range entries {
		info, err := e.Info()
		if err != nil || e.IsDir() || r.Limits.GuideBytes <= 0 || int(info.Size()) <= r.Limits.GuideBytes {
			continue
		}
		fmt.Fprintf(errOut, "[sync-agents] NG: agents-pack/%s/%s が %d バイトで、上限 %d バイトを超えます（節を分ける）\n", agentdocs.GuideDir, e.Name(), info.Size(), r.Limits.GuideBytes)
		bad = 1
	}
	if doc, err := agentdocs.LoadCoreFile(core); err == nil {
		long, longest := 0, 0
		for _, sec := range doc.Sections {
			for _, row := range sec.Rows {
				if n := utf8.RuneCountInString(row); n > 80 {
					long++
					if n > longest {
						longest = n
					}
				}
			}
		}
		if long > 0 {
			fmt.Fprintf(errOut, "[sync-agents] 注意: 早見表の行が 80 字を超える物が %d 本（最長 %d 字・知らせるだけで止めない）\n", long, longest)
		}
	}
	return bad, nil
}

// checkTemplateHeads は templates/ のゲームごとに、そのゲームの分野と全部の 2 通りで AGENTS.md を組み、
// 頭に必ず要る物が Codex の読む CodexHeadBytes に収まるかを見る（早見表の節の形が崩れていても止まる）。
func checkTemplateHeads(errOut *strings.Builder, root string, r *Rules) (int, error) {
	tdir := pyJoin(root, "templates")
	if !pyIsDir(tdir) {
		return 0, nil
	}
	if core, err := agentdocs.LoadCoreFile(pyJoin(root, r.CoreDoc)); err != nil || len(core.Sections) == 0 {
		fmt.Fprintf(errOut, "[sync-agents] NG: %s の早見表を節（### 共通 など・guide/ の 1 ファイル 1 節）に分けられません: %v\n", r.CoreDoc, err)
		return 1, nil
	}
	names, err := dirEntryNames(tdir)
	if err != nil {
		return 0, err
	}
	bad := 0
	for _, name := range names {
		game := pyJoin(tdir, name)
		if !pyIsFile(pyJoin(game, r.LocalDoc)) {
			continue
		}
		own := agentdocs.Choose(game, root)
		// 既定の形（index）・そのゲームの分野の形（topic）・前と同じ全部の形（full）の 3 通りで組む。
		topic, full := own, own
		topic.Mode, full.Mode = agentdocs.ModeTopic, agentdocs.ModeFull
		for _, c := range []agentdocs.Choice{own, topic, full, {All: true}} {
			d, err := buildAgentsDoc(root, r, game, "check", c)
			if err != nil {
				fmt.Fprintf(errOut, "[sync-agents] NG: templates/%s の AGENTS.md を組めません: %v\n", name, err)
				bad = 1
				break
			}
			if d.headEnd > CodexHeadBytes {
				fmt.Fprintf(errOut, "[sync-agents] NG: templates/%s（分野 %s）の AGENTS.md の頭に必ず要る物が %d バイトで、Codex の読む %d バイトを超えます\n",
					name, c.Label(), d.headEnd, CodexHeadBytes)
				bad = 1
			}
			// 大きさの上限は既定の形（index）だけに掛ける（topic・full は前の形で、比べのために残してある）。
			if c.Mode == agentdocs.ModeIndex && r.Limits != nil && r.Limits.AgentsMdBytes > 0 && len(d.text)-d.localBytes > r.Limits.AgentsMdBytes {
				fmt.Fprintf(errOut, "[sync-agents] NG: templates/%s の AGENTS.md（既定の形・AGENTS.local.md を除く）が %d バイトで、上限 %d バイトを超えます（核を増やさず guide/ の節へ置く）\n",
					name, len(d.text)-d.localBytes, r.Limits.AgentsMdBytes)
				bad = 1
			}
		}
	}
	return bad, nil
}

// checkSkillLinks は配る markdown が指す .claude/skills/<名前>/ が実在するかを見る。
func checkSkillLinks(errOut *strings.Builder, root string, r *Rules) (int, error) {
	names, err := skillDirNames(root, r)
	if err != nil {
		return 0, err
	}
	have := map[string]bool{}
	for _, n := range names {
		have[n] = true
	}
	bad := 0
	for _, rel := range r.SkillLinkRoots {
		dir := pyJoin(root, rel)
		if !pyIsDir(dir) {
			continue
		}
		files, err := mdFilesSorted(dir)
		if err != nil {
			return 0, err
		}
		for _, f := range files {
			text, err := readTextStrict(pyJoin(dir, f))
			if err != nil {
				return 0, err
			}
			for _, name := range linkedSkills(r, text) {
				if have[name] {
					continue
				}
				fmt.Fprintf(errOut, "[sync-agents] NG: %s が指す .claude/skills/%s/ は agents-pack/skills に実在しません\n",
					pyJoin(rel, f), name)
				bad = 1
			}
		}
	}
	return bad, nil
}

// linkedSkills は本文が指している skill の名前を重複なし・名前順で返す。
func linkedSkills(r *Rules, text string) []string {
	seen := map[string]bool{}
	var names []string
	for _, m := range r.SkillLink.FindAllStringSubmatch(text, -1) {
		if !seen[m[1]] {
			seen[m[1]] = true
			names = append(names, m[1])
		}
	}
	sort.Strings(names)
	return names
}

// syncGame は 1 本のゲームへ配る。
func syncGame(out, errOut *strings.Builder, root string, r *Rules, gameArg, version string) (int, error) {
	game := pyPath(gameArg)
	if !pyIsDir(game) {
		fmt.Fprintf(errOut, "error: ゲームのフォルダが見つかりません: %s\n", game)
		return 1, nil
	}
	m, err := loadManifest(root, r)
	if err != nil {
		return 2, err
	}

	choice := agentdocs.Choose(game, root)
	doc, err := buildAgentsDoc(root, r, game, version, choice)
	if err != nil {
		return 2, err
	}
	fmt.Fprintf(out, "[sync-agents] 分野: %s（%s）\n", choice.Label(), choiceSource(choice))
	if len(choice.Unknown) > 0 {
		fmt.Fprintf(out, "[sync-agents] project.json の agentDocs.topics の知らない名前を読み飛ばしました: %s（書けるのは %s・all）\n",
			strings.Join(choice.Unknown, " "), strings.Join(agentdocs.Names, " "))
	}
	if doc.headEnd > CodexHeadBytes {
		fmt.Fprintf(out, "[sync-agents] 注意: AGENTS.md の頭に必ず要る物が %d バイトで、Codex の読む %d バイトを超えます（AGENTS.local.md の「画風」の節を短くする）\n",
			doc.headEnd, CodexHeadBytes)
	}
	if err := writeTextLF(pyJoin(game, r.AgentsMd), doc.text); err != nil {
		return 2, err
	}
	if err := writeTextLF(pyJoin(game, r.ClaudeMd), r.ClaudeMdBody); err != nil {
		return 2, err
	}

	// copyDirs の配り先で消すのは「前の回に engine が配って、今回の配り元に無い物」だけ。
	// 一覧 (ledger) に載っていない物はゲームが自分で置いた物として残す。
	ledgerPath := pyJoin(game, r.LedgerPath)
	prevLedger, hasLedger := loadLedgerFile(ledgerPath)
	prev := prevLedger.Dirs
	follow, err := loadFollowLatest(root, r)
	if err != nil {
		return 2, err
	}
	held := heldBack(follow, prevLedger.FollowLatest, version)
	byVersion := map[string][]string{}
	var recs []string
	for _, name := range follow.Skills {
		if rec, ok := held[name]; ok {
			if len(byVersion[rec]) == 0 {
				recs = append(recs, rec)
			}
			byVersion[rec] = append(byVersion[rec], name)
		}
	}
	for _, rec := range recs {
		fmt.Fprintf(out, "[sync-agents] skill: %s は engine %s の物を持っているので、古い %s の物で戻しません\n",
			strings.Join(byVersion[rec], "・"), rec, version)
	}
	if !hasLedger {
		// WhyNot: 一覧の無い初回 (旧版から上がってきたゲーム) で消さないのは、どれを
		// engine が配ったか見分けられないため。今回の配りで一覧を書き、次の回から消し込む。
		fmt.Fprintf(out, "[sync-agents] %s が無いので今回は消し込みを飛ばします (配った物の一覧を書きます)\n", r.LedgerPath)
	}
	next := map[string][]string{}
	for _, e := range m[keyCopyDirs] {
		src, dst := pyJoin(root, e.src), pyJoin(game, e.dst)
		if err := os.MkdirAll(fsPath(dst), 0o777); err != nil {
			return 2, err
		}
		files, err := filesUnder(src)
		if err != nil {
			return 2, err
		}
		skip := map[string]string{}
		if isSkillsEntry(r, e) {
			skip = held
			files = unionSorted(filterTop(files, skip, false), filterTop(prev[e.dst], skip, true))
		}
		if !canPrune(game, src, dst) {
			// 消し込めない回は前の一覧も持ち越す (配り元が戻ったときに消し忘れない)。
			next[e.dst] = unionSorted(prev[e.dst], files)
		} else {
			if hasLedger {
				if err := pruneDistributed(out, game, dst, prev[e.dst], files); err != nil {
					return 2, err
				}
			}
			next[e.dst] = files
		}
		if err := copyDirExcept(src, dst, skip); err != nil {
			return 2, err
		}
	}
	if err := writeLedger(ledgerPath, next, nextFollowLatest(root, r, follow, prevLedger.FollowLatest, held, version), choice.Detected.Counts()); err != nil {
		return 2, err
	}
	skills, err := skillDirNames(root, r)
	if err != nil {
		return 2, err
	}
	for _, name := range skills {
		fmt.Fprintf(out, "[sync-agents] skill: %s\n", name)
	}

	for _, e := range m[keyCopy] {
		if err := copyFile(pyJoin(root, e.src), pyJoin(game, e.dst)); err != nil {
			return 2, err
		}
	}

	for _, e := range m[keyCopyIfAbsent] {
		dst := pyJoin(game, e.dst)
		if pyExists(dst) {
			continue
		}
		if err := copyFile(pyJoin(root, e.src), dst); err != nil {
			return 2, err
		}
		fmt.Fprintf(out, "[sync-agents] hooks: %s を配りました (既存があるときは上書きしない)\n", e.dst)
	}
	// settings.json と .codex/hooks.json は上書きしないので、廃止したフックの呼び出しはここで直す
	// （ゲームが足したフックは残る）。同じ理由で、engine が新しく配線したフックもここで足す。
	for _, rel := range prunetools.HookFiles {
		if fixed, err := prunetools.RewriteHookCalls(pyJoin(game, rel)); err != nil {
			return 2, err
		} else if fixed > 0 {
			fmt.Fprintf(out, "[sync-agents] hooks: %s の古い・廃止した呼び口 %d 件を直しました\n", rel, fixed)
		}
		for _, e := range m[keyCopyIfAbsent] {
			if e.dst != rel {
				continue
			}
			if n, err := prunetools.AddMissingHooks(pyJoin(game, e.dst), pyJoin(root, e.src)); err != nil {
				return 2, err
			} else if n > 0 {
				fmt.Fprintf(out, "[sync-agents] hooks: %s に engine が新しく配線したフック %d 件を足しました\n", rel, n)
			}
		}
	}

	ruleNames, err := dirEntryNames(pyJoin(root, r.RulesDir))
	if err != nil {
		return 2, err
	}
	fmt.Fprintf(out, "[sync-agents] rules: %s\n", strings.Join(ruleNames, " "))
	var lints []string
	for _, e := range m[keyCopy] {
		if strings.HasPrefix(pyName(e.dst), r.LintPrefix) {
			lints = append(lints, e.dst)
		}
	}
	// WhyNot: 空でも 1 行出す、をやめたのは、検査が全て bin/fge の中へ移って
	// この一覧が常に空になったため。空の見出しは「配り漏れた」と読める。
	if len(lints) > 0 {
		fmt.Fprintf(out, "[sync-agents] lint: %s\n", strings.Join(lints, " "))
	}
	fmt.Fprintln(out, "[sync-agents] 型検査のフック: bin/fge hook-flix-touch / hook-flix-work (bin/flix check)")
	fmt.Fprintln(out, "[sync-agents] 呼び口: bin/fge (検査・要約はここへ委譲。一覧は bin/fge)")
	fmt.Fprintln(out, "[sync-agents] ゲート: bin/fge precommit + bin/githooks/pre-commit (配線は make hooks)")
	fmt.Fprintf(out, "[sync-agents] wrote %s/AGENTS.md + CLAUDE.md\n", game)
	return 0, nil
}

// CodexHeadBytes は Codex が AGENTS.md から読む頭の量（project_doc_max_bytes の既定）。
// 頭に必ず要る物（名前を探す表・判断の向き・画風・スキルの一覧・guide の案内）はこの中に収める。
const CodexHeadBytes = 32768

// agentsDoc は組んだ AGENTS.md と、頭に必ず要る物の終わり（バイト）。
type agentsDoc struct {
	text    string
	headEnd int
	// localBytes はゲーム固有の部分（AGENTS.local.md）の大きさ。配る側が増やす分の上限からは除く。
	localBytes int
	choice     agentdocs.Choice
}

// buildAgentsMD は AGENTS.md の全文を組む。
func buildAgentsMD(root string, r *Rules, game, version string) (string, error) {
	d, err := buildAgentsDoc(root, r, game, version, agentdocs.Choose(game, root))
	return d.text, err
}

// buildAgentsDoc は AGENTS.md を「頭に必ず要る物 → ゲーム固有の残り → 早見表の節」の並びで組む。
// WhyNot: 早見表を頭に置かない — Codex は頭の 32 KiB で切るので、後ろに置いた画風とスキルの一覧が届かなかった。
func buildAgentsDoc(root string, r *Rules, game, version string, choice agentdocs.Choice) (agentsDoc, error) {
	core, err := agentdocs.LoadCoreFile(pyJoin(root, r.CoreDoc))
	if err != nil {
		return agentsDoc{}, err
	}
	// guide/ の無い古い engine は全部の節が AGENTS.core.md の中にあるので、前と同じ全部の形で組む。
	if !core.Split {
		choice.Mode = agentdocs.ModeFull
	}
	stamp := ""
	if s := choice.Stamp(); s != "" {
		stamp = " " + s + "."
	}
	parts := []string{
		fmt.Sprintf("<!-- generated by flix_game_engine agents-pack (engine v%s).%s"+
			" 編集しないで。共通部は engine の agents-pack/AGENTS.core.md、"+
			"ゲーム固有部は AGENTS.local.md を編集して再 sync -->", version, stamp),
		"",
	}
	// WhyNot: TrimSuffix ではなく TrimRight なのは、末尾の改行を 1 つだけでなく
	// 全部落とすため。
	parts = append(parts, strings.TrimRight(core.Head, "\n"))
	style, rest := "", ""
	local := pyJoin(game, r.LocalDoc)
	if pyIsFile(local) {
		text, err := readTextStrict(local)
		if err != nil {
			return agentsDoc{}, err
		}
		style, rest = splitStyle(strings.TrimRight(text, "\n"))
	}
	if style != "" {
		parts = append(parts, "", style)
	}
	parts = append(parts, "", "## 配られているスキル（sync-agents が自動生成。手で編集しない）", "")
	skills, err := skillDirNames(root, r)
	if err != nil {
		return agentsDoc{}, err
	}
	skillsDir := pyJoin(root, r.SkillsDir)
	for _, name := range skills {
		desc, err := skillDescription(pyJoin(pyJoin(skillsDir, name), r.SkillFile))
		if err != nil {
			return agentsDoc{}, err
		}
		parts = append(parts, fmt.Sprintf("- `%s` — %s", name, shortTrigger(r, triggerSentence(r, desc))))
	}
	parts = append(parts, "", guideNote(core, choice))
	head := strings.Join(parts, "\n") + "\n"
	text := head
	for _, block := range []string{rest, core.Table(choice)} {
		if block != "" {
			text += "\n" + block + "\n"
		}
	}
	return agentsDoc{text: text, headEnd: len(head), choice: choice, localBytes: len(rest) + len(style)}, nil
}

// guideNote は早見表の引き方の節。外した節ごとに 1 行（index の形では全部の節の目次）。
func guideNote(core agentdocs.CoreDoc, choice agentdocs.Choice) string {
	lines := []string{"## 早見表の引き方（bin/fge guide）", ""}
	omitted := core.Omitted(choice)
	switch {
	case choice.Mode == agentdocs.ModeIndex:
		lines = append(lines, "下の早見表は共通の核だけです。分野ごとの行は節に分けて engine に置いてあります。**文書を丸ごと読まず**、語で引く: "+
			"`bin/fge guide <語>`（全部の節から語を含む行・語は空白で区切れる）・`bin/fge guide <節>`（節ごと）。")
		lines = append(lines, fmt.Sprintf("このゲームの分野は %s（%s）。", choice.Label(), choiceSource(choice)))
	case choice.All:
		lines = append(lines, "下の早見表は全部の分野の節を載せています。長いので、読み切れない時は語で引く: `bin/fge guide <語>`（節ごとは `bin/fge guide <分野>`）。")
	default:
		lines = append(lines, fmt.Sprintf("このゲームの分野は %s（%s）。下の早見表は共通とこの分野の節だけです。", choice.Label(), choiceSource(choice)))
	}
	for _, s := range omitted {
		if choice.Mode == agentdocs.ModeIndex {
			lines = append(lines, tocLine(s, choice))
			continue
		}
		lines = append(lines, fmt.Sprintf("- %sの行（%d 行）は外しています: `bin/fge guide %s`", s.Heading, len(s.Rows), s.ID))
	}
	if len(omitted) > 0 && choice.Mode != agentdocs.ModeIndex {
		lines = append(lines, "語で全部の節から引く: `bin/fge guide <語>`。")
	}
	lines = append(lines, "分野を決める・変える: project.json の `agentDocs.topics`（例 `[\"3d\",\"web\"]`・全部は `[\"all\"]`）を直して `make sync-agents`。")
	return strings.Join(lines, "\n")
}

// tocLine は節 1 つの目次の 1 行（summary が無ければ見出し）。そのゲームの分野の節には印を付ける。
func tocLine(s agentdocs.CoreSection, choice agentdocs.Choice) string {
	what := s.Summary
	if what == "" {
		what = s.Heading
	}
	line := fmt.Sprintf("- `bin/fge guide %s` — %s（%d 行）", s.ID, what, len(s.Rows))
	if s.Keywords != "" {
		line += "。語: " + s.Keywords
	}
	if !s.Always && !s.Split && choice.Has(s.Section.Owner()) {
		line += "（このゲームの分野）"
	}
	return line
}

func choiceSource(c agentdocs.Choice) string {
	if c.Source == "project.json" {
		return "project.json の agentDocs.topics"
	}
	return "素材の目印から自動で判定"
}

// splitStyle は AGENTS.local.md から「この画面の画風」の節（`## この…画風` から次の `## ` の前まで）を抜き出し、残りと分けて返す。
func splitStyle(text string) (style, rest string) {
	lines := strings.Split(text, "\n")
	start, end := -1, len(lines)
	inFence := false
	for i, l := range lines {
		if strings.HasPrefix(l, "```") {
			inFence = !inFence
		}
		if inFence {
			continue
		}
		if start < 0 && strings.HasPrefix(l, "## この") && strings.Contains(l, "画風") {
			start = i
			continue
		}
		if start >= 0 && strings.HasPrefix(l, "## ") {
			end = i
			break
		}
	}
	if start < 0 {
		return "", text
	}
	style = strings.TrimRight(strings.Join(lines[start:end], "\n"), "\n")
	restLines := append(append([]string{}, lines[:start]...), lines[end:]...)
	return style, strings.Trim(strings.Join(restLines, "\n"), "\n")
}

// skillDescription は frontmatter の description: の 1 行目（囲みの " は外す）を返す。
// 読めない SKILL.md は空文字にする。
func skillDescription(path string) (string, error) {
	data, err := os.ReadFile(fsPath(path))
	if err != nil {
		return "", nil
	}
	if !utf8.Valid(data) {
		return "", fmt.Errorf("%s が UTF-8 として読めません", path)
	}
	const head = "description:"
	for _, line := range pxlib.SplitLines(string(data)) {
		if !strings.HasPrefix(line, head) {
			continue
		}
		desc := pyStrip(line[len(head):])
		desc = strings.TrimPrefix(desc, `"`)
		desc = strings.TrimSuffix(desc, `"`)
		return desc, nil
	}
	return "", nil
}

// triggerSentence は description から「いつ使うか」の 1 文だけを取り出す。
func triggerSentence(r *Rules, desc string) string {
	var parts []string
	for _, s := range strings.Split(desc, r.SentenceSep) {
		if pyStrip(s) != "" {
			parts = append(parts, s)
		}
	}
	if len(parts) == 0 {
		return desc
	}
	for _, s := range parts {
		if strings.HasSuffix(pyRStrip(s), r.TriggerSuffix) {
			return pyStrip(s) + r.SentenceSep
		}
	}
	return pyStrip(parts[0]) + r.SentenceSep
}

// shortTrigger は「A とき、B とき、C ときに使う。」を「A ときなど。」へ縮める
// （全文は SKILL.md の description にあり、Claude Code はそちらを別に読む）。
func shortTrigger(r *Rules, s string) string {
	if r.ClauseSep == "" {
		return s
	}
	i := strings.Index(s, r.ClauseSep)
	if i < 0 {
		return s
	}
	return pyStrip(s[:i]) + "など" + r.SentenceSep
}

// skillDirNames は agents-pack/skills の直下にあるフォルダの名前を名前順で返す。
func skillDirNames(root string, r *Rules) ([]string, error) {
	dir := pyJoin(root, r.SkillsDir)
	f, err := os.Open(fsPath(dir))
	if err != nil {
		return nil, err
	}
	entries, err := f.Readdirnames(-1)
	f.Close()
	if err != nil {
		return nil, err
	}
	var names []string
	for _, name := range entries {
		if pyIsDir(pyJoin(dir, name)) {
			names = append(names, name)
		}
	}
	sort.Strings(names)
	return names, nil
}

// dirEntryNames は 1 段だけ読んで名前を名前順で返す（Path.iterdir と同じ範囲）。
func dirEntryNames(dir string) ([]string, error) {
	f, err := os.Open(fsPath(dir))
	if err != nil {
		return nil, err
	}
	names, err := f.Readdirnames(-1)
	f.Close()
	if err != nil {
		return nil, err
	}
	sort.Strings(names)
	return names, nil
}

// mdFilesSorted は dir の下の *.md をパスの要素ごとに比べた並びで返す。
// 返るのは dir からの相対パス。
func mdFilesSorted(dir string) ([]string, error) {
	var found []string
	err := walkRel(dir, "", func(rel string, isDir bool) {
		if !isDir && strings.HasSuffix(rel, ".md") {
			found = append(found, rel)
		}
	})
	if err != nil {
		return nil, err
	}
	// WhyNot: sort.Strings で字面を比べないのは、要素ごとに比べないと並びが変わるため
	// （"a-x/c.md" と "a/b.md" の順が字面比べだと入れ替わる）。
	sort.Slice(found, func(i, j int) bool {
		return partsLess(strings.Split(found[i], "/"), strings.Split(found[j], "/"))
	})
	return found, nil
}

func partsLess(a, b []string) bool {
	for i := 0; i < len(a) && i < len(b); i++ {
		if a[i] != b[i] {
			return a[i] < b[i]
		}
	}
	return len(a) < len(b)
}

// walkRel は root の下を再帰で歩く（symlink のフォルダへは入らない）。
func walkRel(root, rel string, visit func(rel string, isDir bool)) error {
	dir := root
	if rel != "" {
		dir = pyJoin(root, rel)
	}
	f, err := os.Open(fsPath(dir))
	if err != nil {
		return nil
	}
	names, err := f.Readdirnames(-1)
	f.Close()
	if err != nil {
		return nil
	}
	for _, name := range names {
		childRel := name
		if rel != "" {
			childRel = rel + "/" + name
		}
		full := pyJoin(root, childRel)
		isDir := pyIsDir(full)
		visit(childRel, isDir)
		if !isDir || isSymlink(full) {
			continue
		}
		if err := walkRel(root, childRel, visit); err != nil {
			return err
		}
	}
	return nil
}

// canPrune は copyDirs の配り先を消し込んでよいかを見る (消すのは一覧に載った物だけ。ledger.go)。
//
// WhyNot: 配り元が無い / 空のときに消しへ行かないのは、engine 側の取り違え 1 つで
// ゲームのフォルダを空にできてしまうため。配り先が symlink のときも辿らずに残す。
func canPrune(game, src, dst string) bool {
	if !pyIsDir(src) {
		return false
	}
	names, err := dirEntryNames(src)
	if err != nil || len(names) == 0 {
		return false
	}
	if isSymlink(dst) || !pyIsDir(dst) {
		return false
	}
	return isUnder(game, dst)
}

// isUnder は p が base の下にあるか（p 自身は含まない）。
func isUnder(base, p string) bool {
	baseAnchor, baseParts := pxlib.PathParts(base)
	pAnchor, pParts := pxlib.PathParts(p)
	if baseAnchor != pAnchor || len(baseParts) >= len(pParts) {
		return false
	}
	for i := range baseParts {
		if baseParts[i] != pParts[i] {
			return false
		}
	}
	return true
}

// copyDir は src の中身を dst へ重ね書きする。
func copyDir(src, dst string) error {
	var failed error
	err := walkRel(src, "", func(rel string, isDir bool) {
		if failed != nil {
			return
		}
		if isDir {
			failed = os.MkdirAll(fsPath(pyJoin(dst, rel)), 0o777)
			return
		}
		failed = copyFile(pyJoin(src, rel), pyJoin(dst, rel))
	})
	if err != nil {
		return err
	}
	return failed
}

// copyFile は中身と実行ビットを写す（配った先で bin/fge がそのまま実行できるように）。
func copyFile(src, dst string) error {
	if err := os.MkdirAll(fsPath(pyParent(dst)), 0o777); err != nil {
		return err
	}
	info, err := os.Stat(fsPath(src))
	if err != nil {
		return err
	}
	data, err := os.ReadFile(fsPath(src))
	if err != nil {
		return err
	}
	if err := os.WriteFile(fsPath(dst), data, 0o666); err != nil {
		return err
	}
	return os.Chmod(fsPath(dst), info.Mode().Perm())
}

// writeTextLF は改行を LF のまま書く。
func writeTextLF(path, text string) error {
	return os.WriteFile(fsPath(path), []byte(text), 0o666)
}

// readTextStrict は UTF-8 として読む。壊れたバイトがあれば置き換えずにエラーにする。
func readTextStrict(path string) (string, error) {
	data, err := os.ReadFile(fsPath(path))
	if err != nil {
		return "", err
	}
	if !utf8.Valid(data) {
		return "", fmt.Errorf("%s が UTF-8 として読めません", path)
	}
	return string(data), nil
}

// pyPath は区切りを "/" にそろえたパスの字面。
func pyPath(s string) string { return pxlib.PosixPath(s) }

// pyResolve は絶対・symlink をたどった実体の字面にそろえる。
func pyResolve(s string) string {
	if abs, err := filepath.Abs(fsPath(s)); err == nil {
		s = abs
	}
	if real, err := filepath.EvalSymlinks(fsPath(s)); err == nil {
		s = real
	}
	return pyPath(s)
}

// pyJoin は base の下に rel をつなぐ。rel が絶対なら rel が勝つ。
func pyJoin(base, rel string) string {
	if strings.HasPrefix(rel, "/") {
		return pyPath(rel)
	}
	return pyPath(base + "/" + rel)
}

// pyName は最後の要素の名前。
// WhyNot: filepath.Base を使わないのは、末尾が / のときに親の名前が欲しいのに
// Go は "/" を返すなど食い違うため。
func pyName(p string) string {
	_, parts := pxlib.PathParts(p)
	if len(parts) == 0 {
		return ""
	}
	return parts[len(parts)-1]
}

// pyParent は 1 つ上のディレクトリ。
func pyParent(p string) string {
	anchor, parts := pxlib.PathParts(p)
	if len(parts) > 0 {
		parts = parts[:len(parts)-1]
	}
	joined := strings.Join(parts, "/")
	if anchor == "" {
		if joined == "" {
			return "."
		}
		return joined
	}
	return anchor + joined
}

func fsPath(p string) string { return filepath.FromSlash(p) }

func pyExists(p string) bool {
	_, err := os.Stat(fsPath(p))
	return err == nil
}

func pyIsDir(p string) bool {
	info, err := os.Stat(fsPath(p))
	return err == nil && info.IsDir()
}

func pyIsFile(p string) bool {
	info, err := os.Stat(fsPath(p))
	return err == nil && info.Mode().IsRegular()
}

func isSymlink(p string) bool {
	info, err := os.Lstat(fsPath(p))
	return err == nil && info.Mode()&os.ModeSymlink != 0
}

// pyOSErrorText はファイルを開けなかったときに画面へ出す文面。
// WhyNot: Go の err.Error() をそのまま出せないのは、出す字面が "[Errno 2] No such file
// or directory: 'path'" に決まっていて、頭の大文字とパスの囲みが Go と違うため。
func pyOSErrorText(err error, path string) string {
	var errno syscall.Errno
	if errors.As(err, &errno) {
		text := errno.Error()
		if r := []rune(text); len(r) > 0 {
			text = string(unicode.ToUpper(r[0])) + string(r[1:])
		}
		return fmt.Sprintf("[Errno %d] %s: %s", int(errno), text, pyReprString(path))
	}
	return err.Error()
}

// pyStr は値を画面へ出す字面。文字列だけは pyRepr と違って引用符が付かない。
func pyStr(v pyValue) string {
	if s, ok := v.(string); ok {
		return s
	}
	return pyRepr(v)
}

// pyIsSpace は空白とみなす範囲。
// WhyNot: unicode.IsSpace をそのまま使わないのは、0x1c〜0x1f も空白と数える必要があるため。
func pyIsSpace(r rune) bool {
	if r >= 0x1c && r <= 0x1f {
		return true
	}
	return unicode.IsSpace(r)
}

func pyStrip(s string) string  { return strings.TrimFunc(s, pyIsSpace) }
func pyRStrip(s string) string { return strings.TrimRightFunc(s, pyIsSpace) }
