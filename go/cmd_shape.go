package main

import (
	"fmt"
	"os"
	"os/exec"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/shape"
)

const shapeUsage = "使い方: bin/fge shape [--check] [--stats] [--expand] [--no-render] [--focus <ノード名>]… [--out <glb の置き場>] [--report-dir <絵と report の置き場>] [<file.shape.json|dir> …]（ゲームの根で引数なしなら assets の下の古い物だけ組む・--check は全部を検査・--stats は細かい部品の同じ組み合わせが何回出たかを数える）"

func init() {
	// WhyNot: engineOnly にしないのは、形の JSON を書いて組むのが配った先のゲームだから。
	register("shape",
		"3D の形の JSON（*.shape.json）を検査し、Blender で glb・当たりの .col.glb・4 方向の絵・report.json へ組む（--check は Blender なしで検査だけ）。"+shapeUsage,
		cmdShape)
	// WhyNot: precommit の表の中だけに置かない — 配る一式の照合は検査データが名乗る入口を --list で探し、無いと bundle-zip が止まる。
	register("shape-stale",
		"<file.shape.json|.glb …> の属するゲームで、形の JSON より古い glb があれば止める（precommit の shape-stale と同じ検査）。",
		cmdShapeStale)
}

func cmdShapeStale(out, _ *strings.Builder, rest []string, _ bool) int {
	root, err := os.Getwd()
	if err != nil {
		fmt.Fprintf(out, "shape-stale: %v\n", err)
		return 2
	}
	return shape.StaleGate(out, root, rest)
}

func cmdShape(out, errOut *strings.Builder, rest []string, _ bool) int {
	o, err := parseShapeArgs(rest)
	if err != nil {
		fmt.Fprintf(errOut, "shape: %v\n%s\n", err, shapeUsage)
		return 2
	}
	var n int
	if len(o.Inputs) == 0 {
		var stales int
		n, stales, err = shape.RebuildStale(o.Cwd, o, false, out)
		if err == nil && stales == 0 {
			fmt.Fprintln(out, "shape: assets の下の形は全部新しい")
		}
	} else if o.Stats {
		n, err = shape.Stats(o, out)
	} else {
		n, err = shape.Run(o, out)
	}
	if err != nil {
		fmt.Fprintf(errOut, "shape: %v\n", err)
		return 1
	}
	if n > 0 {
		fmt.Fprintf(errOut, "shape: 誤り %d 件（誤りのある部品は組んでいない）\n", n)
		return 1
	}
	return 0
}

func parseShapeArgs(rest []string) (shape.Options, error) {
	cwd, _ := os.Getwd()
	o := shape.Options{Getenv: os.Getenv, LookPath: exec.LookPath, Cwd: cwd}
	for i := 0; i < len(rest); i++ {
		a := rest[i]
		switch {
		case a == "--check":
			o.CheckOnly = true
		case a == "--stats":
			o.Stats = true
		case a == "--expand":
			o.Expand = true
		case a == "--no-render":
			o.NoRender = true
		case (a == "--out" || a == "--report-dir" || a == "--focus") && i+1 < len(rest):
			switch a {
			case "--out":
				o.OutDir = rest[i+1]
			case "--report-dir":
				o.ReportDir = rest[i+1]
			default:
				o.Focus = append(o.Focus, rest[i+1])
			}
			i++
		case strings.HasPrefix(a, "-"):
			return o, fmt.Errorf("分からない引数 %q", a)
		default:
			o.Inputs = append(o.Inputs, a)
		}
	}
	if len(o.Inputs) > 0 {
		return o, nil
	}
	if shapes, _ := shape.GameShapes(cwd); len(shapes) == 0 {
		return o, fmt.Errorf("形の JSON かフォルダを渡す（ゲームの根の assets の下に *.shape.json が無い）")
	}
	if o.CheckOnly || o.Stats || o.Expand || len(o.Focus) > 0 || o.OutDir != "" || o.ReportDir != "" {
		o.Inputs = []string{"assets"}
	}
	return o, nil
}
