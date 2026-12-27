package flow

// fge flow の入口: check（JVM なし）・run と vocab（bin/headless-run で E2e.play / E2e.vocab を流す。launcher）。

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
	"github.com/ababup1192/flix_game_engine/go/internal/suggest"
)

const usage = `使い方:
  fge flow check [<flow>...]   読むだけ（JVM なし・速い）。書き間違いを行番号と近い名前の案つきで全部言う。
                               引数が無ければ e2e/*.flow を全部。名前の一覧は e2e/vocab.json（--vocab <パス> で別の所）
  fge flow run <flow>          画面なしで最後まで流す（失敗は行番号つきで 1）。語彙が古ければ先に書き直し、flow の書き間違い（check の FAIL）だけで流す前に止める
  fge flow vocab               e2e/vocab.json を書き直す（make flow-vocab と同じ）

.flow の動詞（1 行 1 手・# から後ろはコメント）:
  fps <n> / ready on|off       先頭の設定。fps は 1 秒のフレーム数。ready off は「入力を受けられるまで自動で待つ」と返事の確かめを止める
  start <始まり> [key=値]      幕の頭。ゲームが登録した始まり（App.withStarts）から新しく作った World で始める
  tap <役|キー|点>             1 フレーム押して離す（役 = ゲームが決めた名前・キー = Z・Enter・点 = x,y・ui:名前・表の点 = クリック）
  hold <対象> [秒|Nf]          押しっぱなし。長さを書かなければ release まで
  release <対象>               hold で押した物を離す
  drag <点> to <点> [over 秒|Nf | speed px/秒] [mouse=…]  押す → まっすぐ動かす → 離す（点 = x,y・ui:名前・表の点）
  move <点> [over 秒|Nf]       マウスだけを動かす（押しっぱなしの物はそのまま）
  wait <秒|Nf>                 何も触らず待つ（押しっぱなしの物はそのまま）
  until <問い> max <秒>        問いが立つまで待つ。max は必須で、当たったら失敗
  expect <問い>                ここで問いが立っていなければ失敗（フレームを進めない）
  drive <名前> until <問い> max <秒>  ゲームが宣言した操作（App.withFlow の drives）に任せて、問いが立つまで進める
  mark <名前>                  今のフレームに名前を付ける（動画の切り出しの印）
  run <別.flow>                別の flow の手をここへ入れる（同じフォルダ・8 段まで）
  saveload                     セーブして読み直した World で続ける（表に saveRoundTrip がある時だけ）
  walk <場所> [max <秒>]       一人称の体を場所へ歩かせる（表に walker がある時だけ）
  face <場所>                  向きだけ場所へ合わせる（歩かない）
問い: 名前・!名前・A&B・名前=文字・名前<数（< <= = >= > !=）・fp=指紋・near=場所。名前はゲームの probes
詳しくは bin/fge guide flow`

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
		if code := refreshVocab(root, l); code != 0 {
			return code, nil
		}
		if code := checkBeforeRun(out, root, args[1]); code != 0 {
			return code, nil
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

// refreshVocab は vocab.json が無い・src の .flix より古い時に E2e.vocab を流して書き直す。
// WhyNot: 「古い」そのもので run を止めない — src の .flix を 1 つでも直せば立つので、ゲームを直し続ける間は毎回誤って止まる。止めるのは checkBeforeRun の FAIL だけ。
func refreshVocab(root string, l *launcher.Launcher) int {
	vocabPath := filepath.Join(root, "e2e", "vocab.json")
	_, statErr := os.Stat(vocabPath)
	if statErr == nil && suggest.Stale(root, vocabPath, "") == "" {
		return 0
	}
	fmt.Fprintln(os.Stderr, "[fge] e2e/vocab.json を書き直す（E2e.vocab）")
	if code := l.Headless("E2e.vocab", nil); code != 0 {
		return code
	}
	// WhyNot: 時刻を新しくする — E2e.vocab は中身が同じなら書き直さないので、そのままだと src より古いまま毎回流し直す。
	now := time.Now()
	_ = os.Chtimes(vocabPath, now, now)
	return 0
}

// checkBeforeRun は flow を流す前に check（JVM なし）を通し、FAIL だけを出して止める。
// 読めない flow をゲームの起動（数十秒）まで持ち込まない。flow の置き場が分からない時は E2e.play に任せる。
func checkBeforeRun(out *strings.Builder, root, flowArg string) int {
	rel := flowArg
	if _, err := os.Stat(filepath.Join(root, rel)); err != nil {
		rel = filepath.Join("e2e", flowArg)
		if !strings.HasSuffix(rel, ".flow") {
			rel += ".flow"
		}
		if _, err := os.Stat(filepath.Join(root, rel)); err != nil {
			return 0
		}
	}
	var sub, subErr strings.Builder
	code, err := check(&sub, &subErr, root, []string{rel})
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 2
	}
	if code == 0 {
		return 0
	}
	// 語彙は今書き直した後なので、「宣言済みなら make flow-vocab」は直し方にならない。
	text := strings.ReplaceAll(sub.String(), "宣言済みなら make flow-vocab", "語彙は書き直し済み・App.withFlow に足す")
	out.WriteString(text)
	return code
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
