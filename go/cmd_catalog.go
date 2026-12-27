package main

import (
	"fmt"
	"os"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/catalog"
	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
)

const catalogUsage = `usage: bin/fge catalog build [語] | check | find <語>
  build       一覧を書き出し、無いか古い場面を描き、build/catalog/index.html を作って check を流す
  build <語>  絵と動く説明は、項目の ID に語を含む物だけを描き直す（ほかは前の絵のまま）
  check       名前と絵の書き忘れ・無い物を指す値やつながり・古い一覧を止める（JVM なし）
  check --required  新しいゲームと同じ強さで見る（載せ忘れも止める。スターターを直した時に使う）
  find <語>   名前・ID・説明で探し、値と直す所（ファイル:行）・使う所・出る画面・つながりを出す（JVM なし）
`

const catalogTaskHelp = `catalog: project.json の tasks に catalog がありません。src/dev/catalog/CatalogBook.flix に入口を書いて、次を足します（書き方は bin/fge guide カタログ）
  "catalog": { "entry": "CatalogBook.write", "about": "ゲームの一覧を build/catalog.json に書く" }`

func init() {
	register("catalog",
		"ゲームの一覧（画面の部品・ルール・素材の名前・値・直す所）: build（ページを作る）・check（書き忘れを止める）・find <語>（名前から直す所を引く）",
		cmdCatalog)
}

func cmdCatalog(out, errOut *strings.Builder, rest []string, _ bool) int {
	if len(rest) == 0 || hasFlag(rest, "--help") || hasFlag(rest, "-h") {
		fmt.Fprint(out, catalogUsage)
		if len(rest) == 0 {
			return 2
		}
		return 0
	}
	// WhyNot: repoRoot を根にしない — engine の中のテンプレートで流すと engine の根を指す。
	root, err := os.Getwd()
	if err != nil {
		return orAbort(errOut, 2, err)
	}
	switch {
	case rest[0] == "check" && len(rest) == 1:
		code, err := catalog.Check(out, errOut, root)
		return orAbort(errOut, code, err)
	case rest[0] == "check" && len(rest) == 2 && rest[1] == "--required":
		code, err := catalog.CheckRequired(out, errOut, root)
		return orAbort(errOut, code, err)
	case rest[0] == "check" && len(rest) == 2 && rest[1] == "--lint":
		code, err := catalog.CheckLint(out, errOut, root)
		return orAbort(errOut, code, err)
	case rest[0] == "find" && len(rest) > 1:
		code, err := catalog.Find(out, errOut, root, strings.Join(rest[1:], " "))
		return orAbort(errOut, code, err)
	case rest[0] == "build" && len(rest) <= 2:
		l, err := launcher.New(root)
		if err != nil {
			return orAbort(errOut, 2, err)
		}
		if _, ok := l.Project.Tasks["catalog"]; !ok {
			fmt.Fprintln(errOut, catalogTaskHelp)
			return 2
		}
		// 書き出しと描き出しの出力は子がすぐ画面へ出すので、まとめて後で出す out と混ぜない。
		code, err := catalog.Build(os.Stdout, os.Stderr, root, catalog.Runner{
			Prebuild: l.RunPrebuild,
			Write:    func() int { return l.Task("catalog", nil) },
			Render:   func(shots []string) int { return l.Render(shots, nil) },
		}, strings.Join(rest[1:], ""))
		return orAbort(errOut, code, err)
	}
	fmt.Fprint(errOut, catalogUsage)
	return 2
}
