package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
	"github.com/ababup1192/flix_game_engine/go/internal/scopes"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
)

func init() {
	register("plugin",
		"list（Plugin の名前・種類・summary）・check（plugins/*/plugin.json の検査）・add <名前>（copy は src/Plugin/・test/ へ写し、engine 種類は宣言だけ。project.json の plugins へ宣言）[--force] [--engine <dir>]",
		cmdPlugin)
}

func cmdPlugin(out, errOut *strings.Builder, rest []string, _ bool) int {
	given, rest := pluginEngineFlag(dropJSONFlag(rest))
	force, rest := pluginForceFlag(rest)
	if len(rest) == 0 || (rest[0] != "list" && rest[0] != "check" && rest[0] != "add") {
		fmt.Fprintln(errOut, "usage: bin/fge plugin list|check|add <名前> [--force] [--engine <engine の根>]")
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
		fmt.Fprintln(out, "使い方は各プラグインの頭: bin/fge refactor outline src/Plugin/<Mod>.flix")
		return 0
	case "check":
		m, err := scopes.LoadEngine(engine)
		if err != nil {
			return orAbort(errOut, 0, err)
		}
		problems := append(plugins.Check(m, decls), plugins.CheckCopies(engine, decls)...)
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
		fmt.Fprintln(errOut, "usage: bin/fge plugin add <名前> [--force]")
		return 2
	}
	if msg := pluginEngineMissing(engine); msg != "" {
		fmt.Fprintf(errOut, "[plugin] %s\n", msg)
		return 1
	}
	cwd, _ := os.Getwd()
	res, err := plugins.Add(decls, engine, cwd, rest[1], force)
	if err != nil {
		fmt.Fprintf(errOut, "[plugin] %v\n", err)
		if errors.Is(err, plugins.ErrNotGame) {
			return 2
		}
		return 1
	}
	for _, l := range res.Lines() {
		fmt.Fprintln(out, l)
	}
	return 0
}

// pluginEngineMissing は add が引く engine に plugins/ が無い時の案内（あれば空）。
// 根（mk/common.mk）が見つかったかで、古い engine と engine 自体が無いのを分ける。
func pluginEngineMissing(engine string) string {
	if _, err := os.Stat(filepath.Join(engine, "mk", "common.mk")); err != nil {
		return "engine が見つかりません（--engine <dir> か local.mk の ENGINE）"
	}
	if st, err := os.Stat(filepath.Join(engine, "plugins")); err != nil || !st.IsDir() {
		return fmt.Sprintf("この engine（%s）には plugins/ がありません。bin/fge engine-upgrade で上げてください", status.ReadEngineVersion(engine))
	}
	return ""
}

// pluginForceFlag は --force だけを抜く。
func pluginForceFlag(rest []string) (bool, []string) {
	var words []string
	force := false
	for _, w := range rest {
		if w == "--force" {
			force = true
		} else {
			words = append(words, w)
		}
	}
	return force, words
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
