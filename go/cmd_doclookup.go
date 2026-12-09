package main

import (
	"os"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/doclookup"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
)

func init() {
	register("api", "<名前> [--engine <dir>] で engine API の型・引数を 1 行ずつ引く（docs/api-digest・ソースを読む前にまずこれ）", cmdAPI)
	register("module", "<語> [--engine <dir>] でやりたいこと → engine のモジュールを 1 行ずつ引く（docs/modules）", cmdModule)
	register("src", "<名前> でゲームの src/ の pub 定義を 1 行ずつ引く（.flix を丸読みする前にまずこれ）", cmdSrc)
	register("guide", "<節|語…> [--engine <dir>] [--all] [--kind guide|module|api|doc|skill] で早見表の節を丸ごと・語なら早見表・モジュール・API・文書・スキルから当たりの強い順に引く（BM25。規約は bin/lint-rules/docsearch.json）", cmdGuide)
}

func cmdGuide(out, _ *strings.Builder, rest []string, _ bool) int {
	opt, words := guideFlags(dropJSONFlag(rest))
	given, q := lookupArgs(words)
	engine, prefix := lookupEngine(given)
	opt.Prefix, opt.RulesFallback = prefix, repoRoot()
	// WhyNot: engine の根では game を渡さない — engine の src/ は engine 自身の .flix で、api-digest と二重になる。
	if cwd, _ := os.Getwd(); filepath.Clean(cwd) != filepath.Clean(engine) {
		opt.Game = cwd
	}
	return doclookup.Guide(out, engine, q, opt)
}

// guideFlags は --all と --kind <種類>（いくつでも・, でつないでも）を抜き、残りを返す。
func guideFlags(rest []string) (doclookup.GuideOptions, []string) {
	var opt doclookup.GuideOptions
	var words []string
	addKinds := func(v string) {
		for _, k := range strings.Split(v, ",") {
			if k != "" {
				opt.Kinds = append(opt.Kinds, doclookup.Kind(k))
			}
		}
	}
	for i := 0; i < len(rest); i++ {
		switch {
		case rest[i] == "--all":
			opt.All = true
		case rest[i] == "--kind" && i+1 < len(rest):
			addKinds(rest[i+1])
			i++
		case strings.HasPrefix(rest[i], "--kind="):
			addKinds(strings.TrimPrefix(rest[i], "--kind="))
		default:
			words = append(words, rest[i])
		}
	}
	return opt, words
}

// lookupArgs は --engine <dir> と、残りを空白でつないだ問い（make の Q= と同じ 1 つの字）を分ける。
func lookupArgs(rest []string) (engine, q string) {
	var words []string
	for i := 0; i < len(rest); i++ {
		switch {
		case rest[i] == "--engine" && i+1 < len(rest):
			engine = rest[i+1]
			i++
		case strings.HasPrefix(rest[i], "--engine="):
			engine = strings.TrimPrefix(rest[i], "--engine=")
		case strings.HasPrefix(rest[i], "Q="):
			// WhyNot: Q= を問いの字に含めない — make の形（make api Q=…）をそのまま bin/fge に打っても同じ物を引く。
			words = append(words, strings.TrimPrefix(rest[i], "Q="))
		default:
			words = append(words, rest[i])
		}
	}
	return engine, strings.Join(words, " ")
}

// lookupEngine は引く先の engine の根と、行に付ける前置き（engine の根で打てば空・ゲームでは "<engine>/"）。
// WhyNot: repoRoot() だけで決めない — ゲームの bin/fge-go から見た親はゲームで、docs/ を持たない。
func lookupEngine(given string) (dir, prefix string) {
	if given != "" {
		return given, strings.TrimSuffix(filepath.ToSlash(given), "/") + "/"
	}
	cwd, _ := os.Getwd()
	if engine, self := status.FindEngineDir(cwd, "mk/common.mk"); engine != "" {
		if self {
			return engine, ""
		}
		return engine, strings.TrimSuffix(filepath.ToSlash(engine), "/") + "/"
	}
	return repoRoot(), ""
}

func cmdAPI(out, _ *strings.Builder, rest []string, _ bool) int {
	rest, all := dropFlag(dropJSONFlag(rest), "--all")
	given, q := lookupArgs(rest)
	engine, _ := lookupEngine(given)
	var buf strings.Builder
	code := doclookup.API(&buf, engine, q, all)
	if code == 0 && !strings.Contains(buf.String(), "に当たりなし") {
		out.WriteString(buf.String())
		return 0
	}
	if cwd, err := os.Getwd(); err == nil {
		if _, statErr := os.Stat(filepath.Join(cwd, "src", "Plugin")); statErr == nil {
			var srcBuf strings.Builder
			if doclookup.Src(&srcBuf, cwd, q) == 0 && !strings.Contains(srcBuf.String(), "に当たりなし") {
				out.WriteString(srcBuf.String())
				return 0
			}
		}
	}
	out.WriteString(buf.String())
	return code
}

func cmdModule(out, _ *strings.Builder, rest []string, _ bool) int {
	given, q := lookupArgs(dropJSONFlag(rest))
	engine, prefix := lookupEngine(given)
	return doclookup.Module(out, engine, prefix, q)
}

func cmdSrc(out, _ *strings.Builder, rest []string, _ bool) int {
	_, q := lookupArgs(dropJSONFlag(rest))
	cwd, _ := os.Getwd()
	return doclookup.Src(out, cwd, q)
}
