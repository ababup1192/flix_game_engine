package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
	"github.com/ababup1192/flix_game_engine/go/internal/scopes"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
)

func init() {
	register("plugin",
		"plan <ID> 名前=役割...・api <名前> [語]・audit [--record]・recommend <責務>... | list [brief|kit|feature|core] [検索語]・info <名前>・check（plugins/*/plugin.json の検査）・add <名前>（copy は src/Plugin/・test/ へ写し、engine 種類は宣言だけ。project.json の plugins へ宣言）[--example] [--force] [--engine <dir>]",
		cmdPlugin)
}

func cmdPlugin(out, errOut *strings.Builder, rest []string, _ bool) int {
	given, rest := pluginEngineFlag(dropJSONFlag(rest))
	force, rest := pluginForceFlag(rest)
	if len(rest) == 0 || !slices.Contains([]string{"plan", "api", "audit", "recommend", "list", "info", "check", "add"}, rest[0]) {
		fmt.Fprintln(errOut, "usage: bin/fge plugin plan <ID> 名前=役割 ... | api <名前> [語] | audit [--record] | recommend <責務>... | list [brief|kit|feature|core] [検索語]|info <名前>|check|add <名前> [--example] [--force] [--engine <engine の根>]")
		return 2
	}
	engine, _ := lookupEngine(given)
	decls, err := plugins.Load(engine)
	if err != nil {
		return orAbort(errOut, 0, err)
	}
	var categories map[string]string
	if rest[0] != "add" {
		categories, err = plugins.Categories(engine, decls)
		if err != nil {
			return orAbort(errOut, 0, err)
		}
	}
	var related map[string][]plugins.Related
	if rest[0] == "info" || rest[0] == "check" {
		related, err = plugins.Suggestions(engine, decls)
		if err != nil {
			return orAbort(errOut, 0, err)
		}
	}
	switch rest[0] {
	case "plan":
		m, e := scopes.LoadEngine(engine)
		if e != nil {
			return orAbort(errOut, 0, e)
		}
		if problems := plugins.Check(m, decls); len(problems) > 0 {
			fmt.Fprintln(errOut, problems[0])
			return 1
		}
		msg, e := plugins.Plan(".", decls, rest[1:])
		if e != nil {
			return orAbort(errOut, 0, e)
		}
		fmt.Fprintln(out, msg)
		return 0
	case "api":
		if len(rest) < 2 || len(rest) > 3 {
			fmt.Fprintln(errOut, "plugin api <名前> [語]")
			return 2
		}
		d, ok := plugins.Find(decls, rest[1])
		if !ok {
			fmt.Fprintln(errOut, "未知のプラグイン", rest[1])
			return 2
		}
		msg, e := plugins.API(engine, d, strings.Join(rest[2:], ""))
		if e != nil {
			return orAbort(errOut, 0, e)
		}
		out.WriteString(msg)
		return 0
	case "audit":
		record := len(rest) == 2 && rest[1] == "--record"
		if len(rest) != 1 && !record {
			return 2
		}
		if e := plugins.VerifySelection(".", engine, ""); e != nil {
			return orAbort(errOut, 0, e)
		}
		needsIndex, e := plugins.HasInstalled(".")
		if e != nil {
			return orAbort(errOut, 0, e)
		}
		if needsIndex {
			var sink strings.Builder
			if code := cmdRefactor(&sink, errOut, []string{"search", ".", "--stage", "resolved", "--limit", "1"}, false); code != 0 {
				return code
			}
		}
		msg, e := plugins.Audit(".", engine, decls, record)
		if e != nil {
			return orAbort(errOut, 0, e)
		}
		out.WriteString(msg)
		return 0
	case "recommend":
		if len(rest) < 2 || strings.TrimSpace(strings.Join(rest[1:], " ")) == "" {
			fmt.Fprintln(errOut, "usage: bin/fge plugin recommend <責務> ...")
			return 2
		}
		picks := plugins.Recommend(decls, rest[1:])
		for _, d := range picks {
			fmt.Fprintf(out, "%s %s  %s\n", categories[d.Name], d.Name, pluginOverview(d))
		}
		if len(picks) == 0 {
			fmt.Fprintln(out, "候補なし。bin/fge plugin list brief で概要を確認してください。")
		}
		return 0
	case "info":
		if len(rest) != 2 {
			fmt.Fprintln(errOut, "usage: bin/fge plugin info <名前>")
			return 2
		}
		d, ok := plugins.Find(decls, rest[1])
		if !ok {
			fmt.Fprintf(errOut, "[plugin] %s が見つかりません\n", rest[1])
			return 1
		}
		fmt.Fprintf(out, "%s %s %s\n%s\nrequires: %v\nusage: %s\n", d.Name, categories[d.Name], d.Code, d.Summary, d.Requires, d.Usage)
		for _, r := range related[d.Name] {
			fmt.Fprintf(out, "関連（任意） %s  %s場合\n", r.Name, r.When)
		}
		if plugins.ExampleName(d) != "" {
			fmt.Fprintf(out, "example: %s\n", filepath.Join(d.Root, "example.flix"))
		}
		return 0
	case "list":
		if len(rest) > 1 {
			category := strings.ToLower(rest[1])
			if len(rest) > 3 || (category != "brief" && category != "kit" && category != "feature" && category != "core") {
				fmt.Fprintln(errOut, "usage: bin/fge plugin recommend <責務>... | list [brief|kit|feature|core] [検索語]")
				return 2
			}
			if categories == nil {
				fmt.Fprintln(errOut, "[plugin] 分類がありません。bin/fge plugin list で一覧を確認してください")
				return 1
			}
			query := ""
			if len(rest) == 3 {
				query = strings.ToLower(rest[2])
			}
			for _, group := range []string{"Kit", "Feature", "Core"} {
				if category != "brief" && !strings.EqualFold(category, group) {
					continue
				}
				header := category == "brief"
				for _, d := range decls {
					if categories[d.Name] != group || !strings.Contains(strings.ToLower(d.Name+" "+d.Summary+" "+d.Brief), query) {
						continue
					}
					if header {
						fmt.Fprintf(out, "[%s]\n", group)
						header = false
					}
					fmt.Fprintf(out, "%s  %s\n", d.Name, pluginOverview(d))
				}
			}
			if category == "brief" && len(rest) == 2 {
				if _, e := os.Stat("project.json"); e == nil {
					fmt.Fprintf(out, "ID %s  plugin plan <ID> 名前=役割 ...\n", plugins.CatalogID(decls))
				}
			}
			return 0
		}
		for _, d := range decls {
			hint := ""
			if plugins.ExampleName(d) != "" {
				hint = "  bin/fge plugin add " + d.Name + " --example"
			}
			label := ""
			if category := categories[d.Name]; category != "" {
				label = fmt.Sprintf("%-7s ", category)
			}
			fmt.Fprintf(out, "%-16s %-7s %s%s%s\n", d.Name, d.Code, label, d.Summary, hint)
		}
		fmt.Fprintln(out, "使い方と依存は bin/fge plugin info <名前>")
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
	example := len(rest) == 3 && rest[2] == "--example"
	if len(rest) != 2 && !example {
		fmt.Fprintln(errOut, "usage: bin/fge plugin add <名前> [--example] [--force]")
		return 2
	}
	if msg := pluginEngineMissing(engine); msg != "" {
		fmt.Fprintf(errOut, "[plugin] %s\n", msg)
		return 1
	}
	cwd, _ := os.Getwd()
	install := plugins.Add
	if example {
		install = plugins.AddWithExample
	}
	res, err := install(decls, engine, cwd, rest[1], force)
	if err != nil {
		fmt.Fprintf(errOut, "[plugin] %v\n", err)
		if errors.Is(err, plugins.ErrNotGame) {
			return 2
		}
		return 1
	}
	if example {
		fmt.Fprintln(out, res.Lines()[0])
		fmt.Fprintf(out, "src/%s.flix を編集できます。\n%s", plugins.ExampleName(res.Asked), res.ExampleUsage)
		fmt.Fprintln(out, "接続後に bin/fge check と make test。実画面で依頼した数・動き・配色を確認してください。")
		if _, err := os.Stat(filepath.Join(cwd, "test", "TestShaderVariants.flix")); err == nil {
			fmt.Fprintln(out, `TestShaderVariants で材質やシェーダーが不足したら、FLIX_GE_SHADER_VARIANTS="$PWD/web/shader-variants.json" make test で記録し、差分を確認してください。`)
		}
		return 0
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

func pluginOverview(d plugins.Decl) string {
	if d.Brief != "" {
		return d.Brief
	}
	return pluginBrief(d.Summary)
}

// 絞り込みは全文で行い、長い説明は info に残す。
func pluginBrief(summary string) string {
	line := strings.Join(strings.Fields(summary), " ")
	if r := []rune(line); len(r) > 60 {
		head := string(r[:59])
		if end := strings.LastIndex(head, "。"); end >= 0 {
			return head[:end] + "。"
		}
		return head + "…"
	}
	return line
}
