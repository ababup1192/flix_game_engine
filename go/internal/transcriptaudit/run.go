package transcriptaudit

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

const usageText = `fge transcript-audit — 会話の記録から、文書と道具の使われ方を数える（engine のリポだけの口・知らせるだけで門ではない）

  fge transcript-audit <session.jsonl…> [--at 10m,22m] [--json]
  fge transcript-audit --marker <字> [--projects <dir>] [--at 10m,22m] [--json]

--marker は最初の依頼にその字を含む記録を ~/.claude/projects/*/*.jsonl から探す（--projects で置き場を替える）。
サブエージェントの記録（<session>/subagents/*.jsonl）も足す。--at は入力トークンを区切る経過時間（既定 10m,22m）。
欄の意味は plans/agent-docs-diet.md の 6.2。
`

// Run は fge transcript-audit の本体。
func Run(out, errOut *strings.Builder, args []string) (int, error) {
	var (
		marker   string
		projects string
		at       = "10m,22m"
		asJSON   bool
		files    []string
	)
	for i := 0; i < len(args); i++ {
		next := func() (string, bool) {
			if i+1 >= len(args) {
				return "", false
			}
			i++
			return args[i], true
		}
		var ok bool
		switch args[i] {
		case "--json":
			asJSON = true
		case "--marker":
			if marker, ok = next(); !ok {
				return 2, fmt.Errorf("--marker には字を渡してください")
			}
		case "--projects":
			if projects, ok = next(); !ok {
				return 2, fmt.Errorf("--projects にはフォルダを渡してください")
			}
		case "--at":
			if at, ok = next(); !ok {
				return 2, fmt.Errorf("--at には 10m,22m のような列を渡してください")
			}
		case "-h", "--help":
			out.WriteString(usageText)
			return 0, nil
		default:
			if strings.HasPrefix(args[i], "--") {
				return 2, fmt.Errorf("知らない旗: %s\n%s", args[i], usageText)
			}
			files = append(files, args[i])
		}
	}
	cutoffs, err := parseCutoffs(at)
	if err != nil {
		return 2, err
	}
	if marker != "" {
		if projects == "" {
			home, _ := os.UserHomeDir()
			projects = filepath.Join(home, ".claude", "projects")
		}
		files = append(files, FindSessions(projects, marker)...)
	}
	if len(files) == 0 {
		return 2, fmt.Errorf("記録が見つからない（記録の .jsonl か --marker を渡す）\n%s", usageText)
	}
	var reports []Report
	for _, f := range files {
		rep, err := Analyze(f, cutoffs)
		if err != nil {
			return 2, err
		}
		reports = append(reports, rep)
	}
	if asJSON {
		data, err := json.MarshalIndent(reports, "", " ")
		if err != nil {
			return 2, err
		}
		out.Write(data)
		out.WriteString("\n")
		return 0, nil
	}
	for _, rep := range reports {
		Render(out, rep)
	}
	return 0, nil
}

func parseCutoffs(s string) ([]time.Duration, error) {
	var out []time.Duration
	for _, p := range strings.Split(s, ",") {
		p = strings.TrimSpace(p)
		if p == "" {
			continue
		}
		d, err := time.ParseDuration(p)
		if err != nil {
			return nil, fmt.Errorf("--at の %q が読めません（10m のように書く）", p)
		}
		out = append(out, d)
	}
	return out, nil
}

func commas(n int) string {
	s := fmt.Sprint(n)
	var b strings.Builder
	for i, r := range s {
		if i > 0 && (len(s)-i)%3 == 0 && s[0] != '-' {
			b.WriteByte(',')
		}
		b.WriteRune(r)
	}
	return b.String()
}

// Render は 1 本の数え終わりを人が読む形で出す。
func Render(out *strings.Builder, r Report) {
	fmt.Fprintf(out, "セッション %s（%s 〜 %s）\n", r.Session, r.Started, r.Ended)
	m := r.Minutes
	fmt.Fprintf(out, "  時間: 壁の時計 %.1f 分・動いていた時間 %.1f 分（道具 %.1f・モデル %.1f・サブエージェント待ち %.1f）・引いた分: 人の待ち %.1f・不明 %.1f\n",
		r.WallMinutes, r.ActiveMinutes, m.Tool, m.Model, m.SubagentWait, m.Human, m.Unknown)
	for _, lt := range r.LongTools {
		fmt.Fprintf(out, "    5 分を超えた道具: %s %.1f 分（承認の待ちが混ざっていないか確かめる）\n", lt.Tool, lt.Minutes)
	}
	fmt.Fprintf(out, "  入力トークン（親）: 合計 %s", commas(r.ParentTokens.All()))
	for _, c := range r.Cutoffs {
		fmt.Fprintf(out, "・@%g 分 %s", c.Minute, commas(c.Input))
	}
	fmt.Fprintf(out, "\n  入力トークン（親・サブエージェント）: %s / %s（親 %.0f%%）・出力 親 %s・サブ %s\n",
		commas(r.ParentTokens.All()), commas(r.SubTokens.All()), 100*r.ParentInputShare,
		commas(r.ParentTokens.Output), commas(r.SubTokens.Output))
	models := make([]string, 0, len(r.TokensByModel))
	for k := range r.TokensByModel {
		models = append(models, k)
	}
	sort.Strings(models)
	for _, k := range models {
		t := r.TokensByModel[k]
		fmt.Fprintf(out, "    %s: 出力 %s・入力 %s\n", k, commas(t.Output), commas(t.All()))
	}
	if r.ContextAfter5 > 0 {
		fmt.Fprintf(out, "  最初の 5 呼び出しの後の文脈: %s トークン\n", commas(r.ContextAfter5))
	} else {
		fmt.Fprintf(out, "  最初の 5 呼び出しの後の文脈: （親の道具の呼び出しが 5 回に届かない）\n")
	}
	fmt.Fprintf(out, "  回数: 応答 %d（サブエージェント %d）・道具 %d・道具の誤り %d・人の発言 %d\n",
		r.Responses, r.SubResponses, r.ToolCalls, r.ToolErrors, r.HumanTexts)

	fmt.Fprintf(out, "  大きな結果（%d KB 超）: %d 回\n", bigResultBytes/1024, len(r.LargeResults))
	for _, l := range r.LargeResults {
		fmt.Fprintf(out, "    @%.1f 分 %s %s（%s バイト）\n", l.Minute, l.Tool, l.Target, commas(l.Bytes))
	}
	fmt.Fprintf(out, "  .flix の丸読み（%d 行超）: %d 回（うち %d 行超のファイル %d）\n",
		wholeReadLines, len(r.FlixReads), hugeFileLines, r.FlixHugeReads)
	for _, w := range r.FlixReads {
		fmt.Fprintf(out, "    %s %s（%d 行）\n", w.How, w.Path, w.Lines)
	}
	share := "分母 0"
	if r.RefactorShare >= 0 {
		share = fmt.Sprintf("%.0f%%", 100*r.RefactorShare)
	}
	fmt.Fprintf(out, "  refactor %d 回（最初の 10 分に %d）・.flix の grep %d・Bash の cat・sed・head %d → refactor の比 %s\n",
		r.RefactorCalls, r.RefactorIn10Minutes, r.GrepSearches, r.BashFlixReads, share)
	fmt.Fprintf(out, "  文書を引いた回: guide %d・module %d・api %d・src %d ／ 文書の丸読み（.md の Read・cat）%d\n",
		r.DocLookups["guide"], r.DocLookups["module"], r.DocLookups["api"], r.DocLookups["src"], r.DocWholeReads)
	marks := make([]string, 0, len(r.HookMarks))
	for k := range r.HookMarks {
		marks = append(marks, k)
	}
	sort.Strings(marks)
	if len(marks) == 0 {
		out.WriteString("  hook・道具のマーカー: 出ていない\n")
	} else {
		var parts []string
		for _, k := range marks {
			parts = append(parts, fmt.Sprintf("%s %d", k, r.HookMarks[k]))
		}
		fmt.Fprintf(out, "  hook・道具のマーカー: %s\n", strings.Join(parts, "・"))
	}
	fmt.Fprintf(out, "  文書の穴の誤り: Undefined name %d（%s）・既定値で読んだ行 %d\n",
		len(r.UndefinedNames), strings.Join(r.UndefinedNames, ", "), r.FellBackLines)
}
