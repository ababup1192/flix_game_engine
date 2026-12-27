package main

import (
	"encoding/json"
	"fmt"
	"maps"
	"path"
	"path/filepath"
	"slices"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
	"github.com/ababup1192/flix_game_engine/go/internal/fontcatalog"
)

const fontUsage = `usage: bin/fge font search [語…]                          カタログを引く（通信なし）
       bin/fge font info <id>
       bin/fge font preview <id>…                     見本が載る一覧の絵と位置
       bin/fge font plan --role Body=<id>[:太さ] [--role Strong=… --role Display=… --role Numeric=…]
                                                       取る物の表と plan ID（取らない）
       bin/fge font add --plan <ID> --reason <理由> [--provisional]   表を人に見せて許可を取ってから打つ（取るのはこの形だけ）
       bin/fge font add <id>[:太さ] --role <役割> --reason <理由> [--provisional]   同梱・手元の書体（通信なし）
       bin/fge font add <ファイル> --license <文> --role <役割> --reason <理由> [--pixel <元の大きさ>]
`

func init() {
	register("font", "ゲームの書体を選んで取る。search [語…]・info <id>・preview <id>…・plan --role …・add（手引きは docs/fonts.md）", cmdFont)
}

func cmdFont(out, errOut *strings.Builder, rest []string, asJSON bool) int {
	rest = dropJSONFlag(rest)
	if len(rest) == 0 {
		fmt.Fprint(errOut, fontUsage)
		return 2
	}
	engine, _ := lookupEngine("")
	c := fontcatalog.Load()
	switch rest[0] {
	case "search":
		found := c.Search(rest[1:])
		if asJSON {
			data, _ := json.MarshalIndent(found, "", "  ")
			out.Write(append(data, '\n'))
			return 0
		}
		if len(found) == 0 {
			fmt.Fprintf(out, "当たる書体なし。語を減らすか、bin/fge font search（全 %d 書体）\n", len(c.Fonts))
			return 0
		}
		for _, e := range found {
			fmt.Fprintf(out, "%-20s %-15s %4.1fMB %-15s %s\n", e.ID, strings.Join(e.Weights(), "/"),
				fontcatalog.MB(e.Files[0].Bytes), e.License, strings.Join(e.Moods, "・"))
			fmt.Fprintf(out, "%20s 見本 %s\n", "", sampleLine(c, engine, e.ID))
		}
		return 0
	case "info":
		if len(rest) != 2 {
			fmt.Fprint(errOut, fontUsage)
			return 2
		}
		e, ok := c.Find(rest[1])
		if !ok {
			fmt.Fprintf(errOut, "font: %s はカタログにない。次: bin/fge font search で id を調べる\n", rest[1])
			return 1
		}
		fmt.Fprintf(out, "%s（%s・%s）\n役割 %s\n雰囲気 %s\nライセンス %s", e.ID, e.Name, e.Category,
			strings.Join(e.Roles, "・"), strings.Join(e.Moods, "・"), e.License)
		if e.Reserved != "" {
			fmt.Fprintf(out, "（予約名 %s）", e.Reserved)
		}
		fmt.Fprintln(out)
		if e.Missing != "" {
			fmt.Fprintf(out, "無い字 %s（よく使う記号のうち）\n", e.Missing)
		}
		for _, f := range e.Files {
			from := "engine に同梱"
			if !e.Bundled {
				from = c.URL(f)
			}
			fmt.Fprintf(out, "%-8s %5.1fMB %s\n         git blob %s / SHA-256 %s\n", f.Weight, fontcatalog.MB(f.Bytes), from, f.GitSHA1, f.SHA256)
		}
		fmt.Fprintf(out, "見本 %s\n", sampleLine(c, engine, e.ID))
		return 0
	case "preview":
		if len(rest) < 2 {
			fmt.Fprint(errOut, fontUsage)
			return 2
		}
		lines, err := c.Preview(engine, rest[1:])
		if err != nil {
			fmt.Fprintf(errOut, "font: %v\n", err)
			return 1
		}
		fmt.Fprintln(out, strings.Join(lines, "\n"))
		return 0
	case "plan":
		return fontPlan(out, errOut, fontEnv(c, engine), rest[1:])
	case "add":
		return fontAdd(out, errOut, fontEnv(c, engine), rest[1:])
	}
	fmt.Fprint(errOut, fontUsage)
	return 2
}

// sampleLine は見本が載る一覧の絵の場所と、その中の位置。
func sampleLine(c fontcatalog.Catalog, engine, id string) string {
	file, place := c.Sample(id)
	return filepath.Join(engine, file) + "（" + place + "）"
}

func fontEnv(c fontcatalog.Catalog, engine string) fontcatalog.Env {
	return fontcatalog.Env{Catalog: c, Engine: engine, Home: fgehome.Home(), Game: "."}
}

type fontArgs struct {
	roles                              []string
	plan, reason, license, pixel, what string
	provisional                        bool
}

func parseFontArgs(args []string) (fontArgs, error) {
	var a fontArgs
	values := map[string]*string{"--plan": &a.plan, "--reason": &a.reason, "--license": &a.license, "--pixel": &a.pixel}
	for i := 0; i < len(args); i++ {
		k := args[i]
		switch {
		case k == "--provisional":
			a.provisional = true
		case k == "--role" || values[k] != nil:
			if i+1 >= len(args) {
				return a, fmt.Errorf("%s の値がありません", k)
			}
			i++
			if k == "--role" {
				a.roles = append(a.roles, args[i])
			} else {
				*values[k] = args[i]
			}
		case strings.HasPrefix(k, "-") || a.what != "":
			return a, fmt.Errorf("知らない指定 %s", k)
		default:
			a.what = k
		}
	}
	return a, nil
}

func fontPlan(out, errOut *strings.Builder, env fontcatalog.Env, args []string) int {
	a, err := parseFontArgs(args)
	if err != nil || a.what != "" {
		fmt.Fprint(errOut, fontUsage)
		return 2
	}
	p, err := env.MakePlan(a.roles)
	if err != nil {
		return orAbort(errOut, 0, err)
	}
	if err := env.SavePlan(p); err != nil {
		return orAbort(errOut, 0, err)
	}
	fmt.Fprintf(out, "plan %s（まだ何も取っていません）\n", p.ID)
	fetch, err := printPlan(out, env, p)
	if err != nil {
		return orAbort(errOut, 0, err)
	}
	if fetch > 0 {
		fmt.Fprintf(out, "次: この表を人に見せて「次の書体をダウンロードしてよいですか」と聞き、はいなら\n    bin/fge font add --plan %s --reason \"選んだ理由\"\n  （plan ID は許可の証拠ではない。無人の実行は依頼文に許可がある時だけ）\n", p.ID)
	} else {
		fmt.Fprintf(out, "次（通信なし）: bin/fge font add --plan %s --reason \"選んだ理由\"\n", p.ID)
	}
	return 0
}

// printPlan は書く役割とファイルの表を出し、取りに行くバイト数を返す。
func printPlan(out *strings.Builder, env fontcatalog.Env, p fontcatalog.Plan) (int64, error) {
	items, err := env.Items(p)
	if err != nil {
		return 0, err
	}
	for _, role := range []string{"Body", "Strong", "Display", "Numeric"} {
		ch, ok := p.Roles[role]
		switch {
		case !ok:
		case slices.Contains(p.Writes, role):
			fmt.Fprintf(out, "  %-8s %s:%s\n", role, ch.Font, ch.Weight)
		default:
			fmt.Fprintf(out, "  %-8s 変えない（選んだ行があるか、行が無い）\n", role)
		}
	}
	var total, fetch int64
	samples := map[string]bool{}
	for _, it := range items {
		from, state := env.Catalog.URL(it.File), "手元にある"
		if it.Entry.Bundled {
			from = "engine に同梱"
		} else if !env.Cached(it.Entry, it.File) {
			state = "取る"
			fetch += it.File.Bytes + it.Entry.LicenseFile.Bytes
		}
		total += it.File.Bytes
		fmt.Fprintf(out, "%-30s %5.1fMB  %-15s %s\n  %s\n", path.Base(it.File.Path), fontcatalog.MB(it.File.Bytes), it.Entry.License, state, from)
		samples[sampleLine(env.Catalog, env.Engine, it.Entry.ID)] = true
	}
	fmt.Fprintf(out, "合計 %.1fMB（うち取る %.1fMB・ライセンス文を含む）\n", fontcatalog.MB(total), fontcatalog.MB(fetch))
	for _, s := range slices.Sorted(maps.Keys(samples)) {
		fmt.Fprintf(out, "見本 %s\n", s)
	}
	return fetch, nil
}

func fontAdd(out, errOut *strings.Builder, env fontcatalog.Env, args []string) int {
	a, err := parseFontArgs(args)
	if err != nil {
		fmt.Fprintf(errOut, "font add: %v\n%s", err, fontUsage)
		return 2
	}
	opt := fontcatalog.AddOptions{Reason: a.reason, Provisional: a.provisional}
	var rep fontcatalog.Report
	switch {
	case a.plan != "" && a.what == "" && len(a.roles) == 0:
		var p fontcatalog.Plan
		if p, err = env.LoadPlan(a.plan); err == nil {
			opt.Download = true
			rep, err = env.Add(p, opt)
		}
	case a.plan == "" && a.license != "" && a.what != "" && len(a.roles) == 1:
		pixel := 0
		if a.pixel != "" {
			if pixel, err = strconv.Atoi(a.pixel); err != nil {
				return orAbort(errOut, 2, err)
			}
		}
		rep, err = env.AddFile(a.what, a.license, a.roles[0], pixel, opt)
	case a.plan == "" && a.license == "" && a.what != "" && len(a.roles) == 1:
		var p fontcatalog.Plan
		if p, err = env.MakePlan([]string{a.roles[0] + "=" + a.what}); err == nil {
			if _, err = printPlan(out, env, p); err == nil {
				rep, err = env.Add(p, opt)
			}
		}
	default:
		fmt.Fprint(errOut, fontUsage)
		return 2
	}
	if err != nil {
		return orAbort(errOut, 0, err)
	}
	for _, r := range rep.Rows {
		fmt.Fprintf(out, "project.json fonts: %s\n", r)
	}
	for _, line := range []string{rep.ThemeLine, rep.DisplayLine} {
		if line != "" {
			fmt.Fprintf(out, "%s を書き替えました: %s\n", rep.ThemePath, line)
		}
	}
	if a.provisional {
		fmt.Fprintln(out, "仮の書体です。export-web・dist は通りません。")
	}
	for _, w := range rep.Warnings {
		fmt.Fprintf(out, "[注意] %s\n", w)
	}
	return 0
}
