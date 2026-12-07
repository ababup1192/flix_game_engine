package main

import (
	"fmt"
	"os"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
	"github.com/ababup1192/flix_game_engine/go/internal/scopes"
)

func init() {
	register("plugin",
		"list（Plugin の名前・種類・summary）・check（plugins/*/plugin.json の検査）・add <名前>（engine 種類だけ・project.json の plugins へ宣言）[--engine <dir>]",
		cmdPlugin)
}

func cmdPlugin(out, errOut *strings.Builder, rest []string, _ bool) int {
	given, rest := pluginEngineFlag(dropJSONFlag(rest))
	if len(rest) == 0 || (rest[0] != "list" && rest[0] != "check" && rest[0] != "add") {
		fmt.Fprintln(errOut, "usage: bin/fge plugin list|check|add <名前> [--engine <engine の根>]")
		return 2
	}
	engine, _ := lookupEngine(given)
	decls, err := plugins.Load(engine)
	if err != nil {
		return orAbort(errOut, 0, err)
	}
	switch rest[0] {
	case "list":
		for _, d := range decls {
			fmt.Fprintf(out, "%-16s %-7s %s\n", d.Name, d.Code, d.Summary)
		}
		return 0
	case "check":
		m, err := scopes.LoadEngine(engine)
		if err != nil {
			return orAbort(errOut, 0, err)
		}
		problems := plugins.Check(m, decls)
		for _, p := range problems {
			fmt.Fprintf(errOut, "[plugin] %s\n", p)
		}
		if len(problems) > 0 {
			fmt.Fprintf(errOut, "[plugin] %d 件\n", len(problems))
			return 1
		}
		fmt.Fprintf(out, "[plugin] OK（Plugin %d）\n", len(decls))
		return 0
	}
	if len(rest) != 2 {
		fmt.Fprintln(errOut, "usage: bin/fge plugin add <名前>")
		return 2
	}
	cwd, _ := os.Getwd()
	added, err := plugins.AddEngine(decls, cwd, rest[1])
	if err != nil {
		fmt.Fprintf(errOut, "[plugin] %v\n", err)
		return 1
	}
	if len(added) == 0 {
		fmt.Fprintf(out, "[plugin] %s は宣言済みです\n", rest[1])
		return 0
	}
	fmt.Fprintf(out, "[plugin] project.json の plugins へ宣言しました: %s（src は写しません。engine に入っています）\n", strings.Join(added, "・"))
	return 0
}

// pluginEngineFlag は --engine <dir> だけを抜く。
func pluginEngineFlag(rest []string) (string, []string) {
	var engine string
	var words []string
	for i := 0; i < len(rest); i++ {
		switch {
		case rest[i] == "--engine" && i+1 < len(rest):
			engine = rest[i+1]
			i++
		case strings.HasPrefix(rest[i], "--engine="):
			engine = strings.TrimPrefix(rest[i], "--engine=")
		default:
			words = append(words, rest[i])
		}
	}
	return engine, words
}
