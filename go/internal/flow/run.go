package flow

// fge flow の入口: check（JVM なし）・run と vocab（bin/headless-run で E2e.play / E2e.vocab を流す。launcher）。

import (
	"fmt"
	"path/filepath"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
	"github.com/ababup1192/flix_game_engine/go/internal/suggest"
)

const usage = `使い方:
  fge flow check [<flow>...]   読むだけ（JVM なし・速い）。書き間違いを行番号と近い名前の案つきで全部言う。
                               引数が無ければ e2e/*.flow を全部。名前の一覧は e2e/vocab.json（--vocab <パス> で別の所）
  fge flow run <flow>          画面なしで最後まで流す（make flow FLOW=<flow> と同じ。失敗は行番号つきで 1）
  fge flow vocab               e2e/vocab.json を書き直す（make flow-vocab と同じ）`

// Run は fge flow の本体。
func Run(out, errOut *strings.Builder, root string, args []string) (int, error) {
	if len(args) == 0 || args[0] == "--help" || args[0] == "-h" {
		out.WriteString(usage + "\n")
		return 0, nil
	}
	switch args[0] {
	case "check":
		return check(out, errOut, root, args[1:])
	case "run":
		if len(args) != 2 {
			return 2, fmt.Errorf("fge flow run <flow>")
		}
		l, err := launcher.New(root)
		if err != nil {
			return 2, err
		}
		return l.Flow(args[1], nil), nil
	case "vocab":
		l, err := launcher.New(root)
		if err != nil {
			return 2, err
		}
		return l.Headless("E2e.vocab", nil), nil
	}
	return 2, fmt.Errorf("知らない口 %q（check / run / vocab）", args[0])
}

func check(out, errOut *strings.Builder, root string, args []string) (int, error) {
	vocabPath := filepath.Join(root, "e2e", "vocab.json")
	given := false
	var files []string
	for i := 0; i < len(args); i++ {
		if args[i] == "--vocab" && i+1 < len(args) {
			vocabPath = args[i+1]
			given = true
			i++
			continue
		}
		files = append(files, args[i])
	}
	vocab, err := LoadVocab(vocabPath)
	if err != nil {
		return 2, fmt.Errorf("語彙 %s が無い・読めない（make flow-vocab で書き出す）: %w", vocabPath, err)
	}
	if note := suggest.Stale(root, vocabPath, "make flow-vocab"); note != "" && !given {
		errOut.WriteString(note + "\n")
	}
	if len(files) == 0 {
		found, _ := filepath.Glob(filepath.Join(root, "e2e", "*.flow"))
		sort.Strings(found)
		for _, f := range found {
			rel, _ := filepath.Rel(root, f)
			files = append(files, rel)
		}
	}
	if len(files) == 0 {
		out.WriteString("e2e/*.flow が無い\n")
		return 0, nil
	}
	code := 0
	mismatches := settingMismatches(files)
	for _, f := range files {
		problems, steps, notes := CheckFile(vocab, f)
		for _, n := range notes {
			fmt.Fprintf(out, "note %s:%d: %s\n", n.File, n.Number, n.Why)
		}
		if len(problems) > 0 {
			code = 1
			fmt.Fprintf(out, "FAIL %s: %d 行を読めない\n%s\n", f, len(problems), ProblemsText(problems))
		}
		if m := mismatches[f]; len(m) > 0 {
			code = 1
			fmt.Fprintf(out, "FAIL %s: run で入れる親と設定が違う\n%s\n", f, ProblemsText(m))
		}
		if len(problems) == 0 && len(mismatches[f]) == 0 {
			fmt.Fprintf(out, "ok %s: %d 手\n", f, steps)
		}
	}
	return code, nil
}
