package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/capturesize"
	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
	"github.com/ababup1192/flix_game_engine/go/internal/shape"
	"github.com/ababup1192/flix_game_engine/go/internal/visualfloor"
	"github.com/ababup1192/flix_game_engine/go/internal/windowrun"
)

// ゲームの根で流す作業（make の run・debug・render・render-all・check・test と、project.json の tasks）。
// make のターゲットはここを呼ぶ 1 行の別名で、Windows では make 無しでこれを打つ（plans/windows.md の 5 節 #4〜#6）。
//
// WhyNot: 出力を out・errOut に溜めない — ゲームのウィンドウ・描き出し・テストは数分走るので、溜めると終わるまで何も見えない。
// 子の出力は端末へそのまま流す。

const launchUsage = `使い方（ゲームの根で）:
  bin/fge run [SHOT=<場面>] [K=V…]        ゲームを起動する（SHOT は描き出しの 1 枚と同じ World から F8 で止めた状態で開く）
  bin/fge debug [K=V…]                    保存即反映（watchFile）と F8 を有効にして起動する
    --seconds N は run・debug を N 秒で終える（起動して確かめるだけの時。後片付けが済んだと確かめられなければ 124）
  bin/fge render <場面>… [--resolution WxH] [K=V…]           見る 1 枚ずつ debug/<場面>.png へ GPU で塗る（GPU が使えなければ止まる。FGE_GPU=off と書いた時だけ CPU）
                                          2 場面以上は並べた 1 枚 debug/sheet.png も書く（左上の番号が並び順）
  bin/fge render --at <秒>,<秒>… [--video <名前>] [--resolution WxH] [K=V…]   project.json の videos の、その時刻の絵を debug/at/ へ GPU で塗る
  bin/fge render --all [--resolution WxH] [K=V…]             比べる全場面を build/shots/ へ描き出す（GPU が既定・使えなければ CPU・FGE_GPU=off で CPU）
    --resolution WxH は project.json の設計サイズの整数倍（例 1920x1200、各辺8192まで）
  bin/fge render --list                   場面の名前（project.json の shots）
  bin/fge headless <Mod.entry> [K=V…]     ヘッドレスの入口を 1 つ流す（K=V は環境変数）
  bin/fge task [<名前> [K=V…]]            project.json の tasks を流す（名前なしで一覧）
  bin/fge check [QUIET=0]                 型検査だけ（全文は .test-logs/check.log）
  bin/fge test                            テストを headless で流す（記録は .test-logs/）
`

func init() {
	register("run", "ゲームを起動する（make run。SHOT=<場面> で F8 で止めた場面から）", launchCmd(runPlay(false)))
	register("debug", "保存即反映と F8 を有効にして起動する（make debug）", launchCmd(runPlay(true)))
	register("render", "場面を描き出す（--resolution WxH で設計サイズの整数倍）: <場面>… は debug/・--all は build/shots/（make render・render-all）", launchCmd(runRender))
	register("headless", "ヘッドレスの入口を 1 つ流す: <Mod.entry> [K=V…]（make の HEADLESS_RUN と同じ）", launchCmd(runHeadless))
	register("task", "project.json の tasks（ゲーム固有の作業）を流す: <名前> [K=V…]・名前なしで一覧", launchCmd(runTask))
	register("lint-flixlint", "lint/rules.flix の規則を型つきの AST で見る（make lint-flixlint・FLIXLINT_STAGE=typed）", launchCmd(func(l *launcher.Launcher, args []string) int {
		vars, rest := launcher.SplitVars(args)
		if len(rest) > 0 {
			fmt.Fprint(os.Stderr, launchUsage)
			return 2
		}
		return l.LintFlixlint(vars)
	}))
	register("test", "テストを headless で流す（make test・記録は .test-logs/）", launchCmd(func(l *launcher.Launcher, args []string) int {
		vars, rest := launcher.SplitVars(args)
		if len(rest) > 0 {
			fmt.Fprint(os.Stderr, launchUsage)
			return 2
		}
		return l.Test(vars)
	}))
}

// launchCmd はゲームの根（今の場所）で Launcher を作って fn を流す Handler。
//
// WhyNot: repoRoot（fge-go の置き場）を根にしない — engine の中のテンプレートで流すと engine の根を指す。make と同じく今の場所で流す。
func launchCmd(fn func(*launcher.Launcher, []string) int) Handler {
	return func(_, errOut *strings.Builder, rest []string, _ bool) int {
		if hasFlag(rest, "--help") || hasFlag(rest, "-h") {
			fmt.Fprint(os.Stdout, launchUsage)
			return 0
		}
		root, err := os.Getwd()
		if err != nil {
			return orAbort(errOut, 2, err)
		}
		l, err := launcher.New(root)
		if err != nil {
			return orAbort(errOut, 2, err)
		}
		return fn(l, rest)
	}
}

func runPlay(debug bool) func(*launcher.Launcher, []string) int {
	return func(l *launcher.Launcher, args []string) int {
		seconds, args, err := splitSeconds(args)
		if err != nil {
			fmt.Fprintln(os.Stderr, "run:", err)
			return 2
		}
		vars, rest := launcher.SplitVars(args)
		if len(rest) > 0 {
			fmt.Fprint(os.Stderr, launchUsage)
			return 2
		}
		// WhyNot: 見守られている中では見守りを重ねない — 内側が別のフォルダを渡すと、外側は started も done も受け取れない。
		if seconds > 0 || os.Getenv(windowrun.ControlEnv) == "" {
			command := "run"
			if debug {
				command = "debug"
			}
			return l.RunFor(seconds, command, args)
		}
		if code := rebuildShapes(l.Root); code != 0 {
			return code
		}
		shot := vars["SHOT"]
		delete(vars, "SHOT")
		return l.Play(shot, debug, vars)
	}
}

// splitSeconds は --seconds N を取り出す（無ければ 0）。
func splitSeconds(args []string) (float64, []string, error) {
	seconds := 0.0
	var rest []string
	for i := 0; i < len(args); i++ {
		value, inline := strings.CutPrefix(args[i], "--seconds=")
		if !inline && args[i] != "--seconds" {
			rest = append(rest, args[i])
			continue
		}
		if !inline {
			if i++; i >= len(args) {
				return 0, nil, errors.New("--seconds の値が無い（例 --seconds 10）")
			}
			value = args[i]
		}
		n, err := strconv.ParseFloat(value, 64)
		if err != nil || !(n > 0) || n > 1e6 {
			return 0, nil, fmt.Errorf("--seconds の %q は 0 より大きい秒数でない", value)
		}
		seconds = n
	}
	return seconds, rest, nil
}

// rebuildShapes は起動の前に、JSON か台本が変わった形だけを Blender で組み直す。
// WhyNot: check と render では組まない — check は速い型検査のままにし、render-all は決まった絵を比べる門で Blender の有無に左右させない。
func rebuildShapes(root string) int {
	o := shape.Options{Getenv: os.Getenv, LookPath: exec.LookPath, Cwd: root}
	n, _, err := shape.RebuildStale(root, o, true, os.Stdout)
	if err != nil {
		fmt.Fprintf(os.Stderr, "shape: %v\n", err)
		return 1
	}
	if n > 0 {
		fmt.Fprintf(os.Stderr, "shape: 誤り %d 件（誤りのある部品は組んでいない・起動は続ける）\n", n)
	}
	return 0
}

func runRender(l *launcher.Launcher, args []string) int {
	size, args, err := capturesize.Split(args)
	if err != nil {
		fmt.Fprintln(l.Stderr, "render:", err)
		return 2
	}
	vars, rest := launcher.SplitVars(args)
	scale, err := size.Scale(l.Root)
	if err != nil {
		fmt.Fprintln(l.Stderr, "render:", err)
		return 2
	}
	if scale != "" {
		vars[capturesize.Env] = scale
	}
	if times, name, rest, ok, err := splitAt(rest); err != nil {
		fmt.Fprintln(l.Stderr, "render:", err)
		return 2
	} else if ok {
		if len(rest) > 0 {
			fmt.Fprint(os.Stderr, launchUsage)
			return 2
		}
		delete(vars, capturesize.Env)
		return renderAt(l, name, times, size, vars)
	}
	switch {
	case hasFlag(rest, "--list"):
		fmt.Println(strings.Join(l.Project.Shots, " "))
		return 0
	case hasFlag(rest, "--all"):
		if len(rest) > 1 {
			fmt.Fprint(os.Stderr, launchUsage)
			return 2
		}
		if code := l.RenderAll(vars); code != 0 {
			return code
		}
		initial, e := plugins.VisualInitial(l.Root)
		if e == nil {
			e = visualfloor.Verify(l.Root, initial)
		}
		if e != nil {
			fmt.Fprintln(l.Stderr, e)
			return 1
		}
		return 0
	}
	shots := rest
	if s := vars["SHOT"]; s != "" {
		shots = append(strings.Fields(s), shots...)
		delete(vars, "SHOT")
	}
	if len(shots) == 0 {
		fmt.Fprintln(os.Stderr, "使い方: bin/fge render <場面>…   見る 1 枚ずつ debug/<場面>.png へ GPU で塗る（GPU が使えなければ止まる）")
		fmt.Fprintln(os.Stderr, "        bin/fge render --at 4.5,9.2   時刻だけで決まる映像の、その時刻の絵を debug/at/ へ")
		fmt.Fprintln(os.Stderr, "        bin/fge render --all     比べる全場面を build/shots/ へ描き出す")
		if len(l.Project.Shots) > 0 {
			fmt.Fprintf(os.Stderr, "  場面: %s\n", strings.Join(l.Project.Shots, " "))
		}
		return 1
	}
	return l.Render(shots, vars)
}

func runHeadless(l *launcher.Launcher, args []string) int {
	vars, rest := launcher.SplitVars(args)
	if len(rest) != 1 || strings.HasPrefix(rest[0], "-") {
		fmt.Fprintln(os.Stderr, "使い方: bin/fge headless <Mod.entry> [K=V…]   例: bin/fge headless SceneRender.all")
		return 2
	}
	return l.Headless(rest[0], vars)
}

func runTask(l *launcher.Launcher, args []string) int {
	vars, rest := launcher.SplitVars(args)
	if len(rest) == 0 {
		fmt.Println("使い方: bin/fge task <名前> [K=V…]   project.json の tasks:")
		l.ListTasks(os.Stdout)
		return 0
	}
	if len(rest) > 1 {
		fmt.Fprint(os.Stderr, launchUsage)
		return 2
	}
	return l.Task(rest[0], vars)
}
