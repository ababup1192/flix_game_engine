package explainerror

// explain-error — flix check / test の出力を要約し、既知のエラーに処方箋 1 行を添える。
//
//	flix check > check.log 2>&1; code=$?
//	bin/fge explain-error --status $code --log check.log < check.log
//
// 成功は 1 行、失敗は「最初のエラー全文 + 残りの file:line 一覧 + 件数 + ログの場所」
// まで絞る。
//
// WhyNot: エラーブロック (`-- ` 見出し) が 1 つも読み取れない失敗出力を要約しないのは、
// 未知の形式を黙って削ると読み手が全文の cat に戻り、絞った意味が消えるため。

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"unicode"
)

// block は 1 つのエラーブロックの見出し。
type block struct {
	index  int    // 見出しの行番号
	label  string // エラー種別 (例: Type Error [E5252])
	path   string // ファイル
	lineno string // 行番号 (読めなければ空)
}

// ParseArgs は --status / --log / --test などを読む。
//
// WhyNot: 知らない引数をエラーにしないのは、この道具がパイプの途中に居て、
// 引数の解釈で落ちると check の結果そのものが読めなくなるため。
func ParseArgs(args []string) Options {
	var o Options
	for i := 0; i < len(args); i++ {
		switch args[i] {
		case "--status":
			i++
			if i < len(args) {
				if n, err := strconv.Atoi(args[i]); err == nil {
					o.Status, o.HasStatus = n, true
				}
			}
		case "--log":
			i++
			if i < len(args) {
				o.LogPath = args[i]
			}
		case "--at":
			i++
			if i < len(args) {
				o.At = args[i]
			}
		case "--json":
			o.JSON = true
		case "--root":
			o.RootOnly = true
		case "--test":
			o.Verb = VerbTest
		}
	}
	return o
}

// Run は標準入力を読んで要約を 1 つ書き出す。--at のときは保存済みのログを読む。
func Run(out io.Writer, root string, args []string, in io.Reader, names Names) (int, error) {
	rules, err := LoadRules(root)
	if err != nil {
		return 2, err
	}
	o := ParseArgs(args)
	o.Names = names
	o.Source = fileSource(root)
	o.EngineRepo = isEngineRoot(root)
	if o.At != "" {
		path := o.LogPath
		if path == "" {
			path = defaultAtLog
		}
		data, err := os.ReadFile(filepath.Join(root, path))
		if err != nil {
			return 2, fmt.Errorf("保存したログを読めません (%s): %v", path, err)
		}
		return runAt(out, rules, string(data), o)
	}
	data, err := io.ReadAll(in)
	if err != nil {
		return 2, fmt.Errorf("標準入力を読めません: %v", err)
	}
	if o.Verb == VerbTest && o.At == "" && !o.JSON {
		o.Cwd = realCwd()
		fmt.Fprint(out, summarizeTestRun(rules, string(data), o))
		return 0, nil
	}
	if o.RootOnly {
		o.Names = nil // 位置だけ欲しい口なので、名前の表を読まない
		if loc := Analyze(rules, string(data), o).RootLocation(); loc != "" {
			fmt.Fprintln(out, loc)
		}
		return 0, nil
	}
	fmt.Fprintln(out, Summarize(rules, string(data), o))
	return 0, nil
}

// fileSource は root からの相対パス file を 1 行ずつ読む（読めなければ nil）。
func fileSource(root string) func(string) []string {
	return func(file string) []string {
		data, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(file)))
		if err != nil {
			return nil
		}
		return strings.Split(string(data), "\n")
	}
}

// isEngineRoot は root が engine のリポ（配り元）か。
func isEngineRoot(root string) bool {
	_, err := os.Stat(filepath.Join(root, "agents-pack", "manifest.json"))
	return err == nil
}

// Summarize は check の出力 1 本を要約した文字列を返す（o.JSON なら checkres の並びの JSON）。
func Summarize(r *Rules, text string, o Options) string {
	rep := Analyze(r, text, o)
	if o.JSON {
		return rep.JSON()
	}
	return rep.Render()
}

// FirstErrorBlock は Flix の出力から最初のエラーブロックだけ抜く。
// 次の見出しか maxLines 行のどちらか早い方で切る。見出しが 1 つも無ければ末尾
// tailLines 行を返す（フックが「何も出せない」で終わらないため）。
func FirstErrorBlock(r *Rules, text string, maxLines, tailLines int) string {
	lines := splitLines(r.Ansi.ReplaceAllString(text, ""))
	start := -1
	for i, l := range lines {
		if strings.HasPrefix(l, "-- ") {
			start = i
			break
		}
	}
	if start < 0 {
		from := len(lines) - tailLines
		if from < 0 {
			from = 0
		}
		return rstrip(strings.Join(lines[from:], "\n"))
	}
	blockLines := []string{lines[start]}
	for _, l := range lines[start+1:] {
		if strings.HasPrefix(l, "-- ") || len(blockLines) >= maxLines {
			break
		}
		blockLines = append(blockLines, l)
	}
	return rstrip(strings.Join(blockLines, "\n"))
}

// Prescribe は本文に最初に当たった処方箋 1 行を返す (無ければ空)。
func Prescribe(r *Rules, text string) string {
	if tip := prescribeReserved(r, text); tip != "" {
		return tip
	}
	for _, p := range r.Prescriptions {
		if strings.Contains(text, p.Key) {
			return p.Tip
		}
	}
	return ""
}

func parseBlocks(r *Rules, lines []string) []block {
	var blocks []block
	for i, line := range lines {
		m := r.Head.FindStringSubmatch(line)
		if m == nil {
			continue
		}
		b := block{index: i, label: strings.TrimSpace(m[1]), path: m[2]}
		end := i + r.HeadLookahead
		if end > len(lines) {
			end = len(lines)
		}
		for _, l := range lines[i+1 : end] {
			if r.Head.MatchString(l) {
				break
			}
			if n := r.Lineno.FindStringSubmatch(l); n != nil {
				b.lineno = n[1]
				break
			}
		}
		blocks = append(blocks, b)
	}
	return blocks
}

func blockText(lines []string, blocks []block, idx int) string {
	start := blocks[idx].index
	end := len(lines)
	if idx+1 < len(blocks) {
		end = blocks[idx+1].index
	}
	return rstrip(strings.Join(lines[start:end], "\n"))
}

func rstrip(s string) string { return strings.TrimRightFunc(s, unicode.IsSpace) }

// splitLines は本文を行に割る。
// WhyNot: 末尾の改行 1 つだけを落とすのは、空行で終わる出力の最後の空行を
// 数え落とさないため。
func splitLines(s string) []string {
	s = strings.ReplaceAll(s, "\r\n", "\n")
	if s == "" {
		return nil
	}
	s = strings.TrimSuffix(s, "\n")
	return strings.Split(s, "\n")
}

// prescribeReserved は「Expected <name> before 'run'」「'spawn' is a keyword」のように予約語を名指しする誤りに、予約語と言い直した 1 行を返す。
// Flix の誤りの文は予約語と言わず、名前が来る所に別の語が来たとしか言わない。
func prescribeReserved(r *Rules, text string) string {
	for _, re := range r.ReservedWord {
		for _, m := range re.FindAllStringSubmatch(text, -1) {
			if hint, ok := r.Reserved[m[1]]; ok {
				return fmt.Sprintf("'%s' は Flix の予約語で、record の欄・変数・関数の名前に使えない（%s）", m[1], hint)
			}
		}
	}
	return ""
}
