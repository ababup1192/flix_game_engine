package teximport

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// Usage は引数の誤りの時に出す使い方。
const Usage = `使い方: bin/fge texture-import <フォルダか zip> [--out <dir>] [--name <名前>] [--license <規約>] [--url <元の頁>] [--author <作者>]... [--id <id>] [--credits <CREDITS.md>]
        bin/fge texture-import --check [--out <材質の置き場の根>] [--credits <CREDITS.md>]
  どこで落とした PBR の絵（色・法線・粗さ・AO・金属。arm・orm の詰めた物も）でも albedo.png・normal.png（GL 向き）・orm.png に揃える。
  出典（名前・作者・規約・元の頁）は引数か、--out の中に先に手で書いた source.json から引き継ぐ。
  辺が 4096 を超える絵は止める（--force で取り込む）。--credits が無ければゲームの根（flix.toml のある所）の CREDITS.md。`

func rootOrFail() (string, bool) {
	wd, err := os.Getwd()
	if err != nil {
		return "", false
	}
	return FindGameRoot(wd)
}

// DefaultPaths は --out・--credits が無い時の置き場を、ゲームの根（flix.toml）から決める。
// 根が見つからない時は、今いるフォルダに黙って書かず ok = false を返す。
func DefaultPaths(out, credits, id string) (string, string, bool) {
	if out != "" && credits != "" {
		return out, credits, true
	}
	root, ok := rootOrFail()
	if !ok {
		return out, credits, false
	}
	if out == "" {
		out = filepath.Join(root, "assets", "textures", id)
	}
	if credits == "" {
		credits = filepath.Join(root, "CREDITS.md")
	}
	return out, credits, true
}

// Run は texture-import の本体。終了コードを返す。
func Run(args []string, out, errOut io.Writer, now func() time.Time) int {
	var (
		input, outDir, credits = "", "", ""
		meta                   Meta
		check, force           bool
	)
	fail := func(msg string) int {
		fmt.Fprintf(errOut, "texture-import: %s\n%s\n", msg, Usage)
		return 2
	}
	for i := 0; i < len(args); i++ {
		a := args[i]
		value := func() string {
			if i+1 >= len(args) {
				i = len(args)
				return ""
			}
			i++
			return args[i]
		}
		switch a {
		case "--out":
			outDir = value()
		case "--credits":
			credits = value()
		case "--name":
			meta.Name = value()
		case "--license":
			meta.License = value()
		case "--url":
			meta.Page = value()
		case "--id":
			meta.ID = value()
		case "--author":
			if v := value(); v != "" {
				if meta.Authors == nil {
					meta.Authors = map[string]string{}
				}
				meta.Authors[v] = ""
			}
		case "--check":
			check = true
		case "--force":
			force = true
		default:
			if strings.HasPrefix(a, "-") || input != "" {
				return fail(fmt.Sprintf("分からない引数 %q", a))
			}
			input = a
		}
	}
	if check {
		if outDir == "" {
			root, ok := rootOrFail()
			if !ok {
				return fail("--out を渡す（ゲームの根 flix.toml が見つからない）")
			}
			outDir = filepath.Join(root, "assets", "textures")
		}
		if credits == "" {
			root, ok := rootOrFail()
			if !ok {
				return fail("--credits を渡す（ゲームの根 flix.toml が見つからない）")
			}
			credits = filepath.Join(root, "CREDITS.md")
		}
		n, missing := Check(outDir, credits)
		if len(missing) > 0 {
			fmt.Fprintf(errOut, "texture-import --check: 出典の書き忘れ:\n  %s\n", strings.Join(missing, "\n  "))
			return 1
		}
		fmt.Fprintf(out, "texture-import --check: source.json %d 件、すべて %s に書いてある\n", n, credits)
		return 0
	}
	if input == "" {
		return fail("取り込む元のフォルダか zip を渡す")
	}
	if outDir == "" {
		return fail("--out を渡す（置き場。例 assets/textures/rock）")
	}
	if credits == "" {
		root, ok := rootOrFail()
		if !ok {
			return fail("--credits を渡す（ゲームの根 flix.toml が見つからない）")
		}
		credits = filepath.Join(root, "CREDITS.md")
	}
	info, err := os.Stat(input)
	if err != nil {
		fmt.Fprintf(errOut, "texture-import: %v\n", err)
		return 1
	}
	var files []File
	if info.IsDir() {
		files, err = LoadFolder(input)
	} else {
		files, err = LoadZip(input)
	}
	if err != nil {
		fmt.Fprintf(errOut, "texture-import: %v\n", err)
		return 1
	}
	meta.FetchedAt = now().Format("2006-01-02")
	res, err := Import(files, Options{OutDir: outDir, CreditsPath: credits, AllowLarge: force}, meta)
	if err != nil {
		fmt.Fprintf(errOut, "texture-import: %v\n", err)
		return 1
	}
	s := res.Source
	fmt.Fprintf(out, "%s: albedo.png・normal.png・orm.png・source.json を書いた（%s から）\n", outDir, filepath.Base(input))
	fmt.Fprintf(out, "  %s\n  %s\n", s.Packing, s.NormalConvention)
	fmt.Fprintf(out, "  出典: %s に 1 行足した（規約: %s）\n", credits, s.License)
	for _, c := range res.Choices {
		fmt.Fprintf(out, "  選んだ絵: %s\n", c)
	}
	for _, w := range res.Warnings {
		fmt.Fprintf(out, "  注意: %s\n", w)
	}
	fmt.Fprint(out, Snippet(outDir))
	return 0
}
