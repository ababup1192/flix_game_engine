// Package doclookup は AI が最初に打つ引き物（guide・api・module・src）を持つ。
//
//	guide  … 早見表・モジュール・API・文書・スキルを 1 つの BM25 の索引で引く（guide.go・index.go・query.go・規約は rules.go）
//	api    … engine の docs/api-digest/*.md から Q を含む行（grep -i・最大 40 行）
//	module … engine の docs/modules/*.md から Q を含む行を「分野のファイル:行  本文」の形に（engine.md は最後）
//	src    … ゲームの src/**/*.flix の pub 定義と mod を「ファイル:行: 定義」にし、Q を含む行
//
// 出力は make api・make module・make src（mk/common.mk・mk/game.mk の旧レシピ）と同じ形にそろえる。
//
// WhyNot: awk・sed・find を Git Bash で起こさない — 引くだけの道具に sh を挟むと、Windows の PowerShell から打てない。
package doclookup

import (
	"bufio"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
	"unicode/utf8"

	"github.com/ababup1192/flix_game_engine/go/internal/apidigest"
	"github.com/ababup1192/flix_game_engine/go/internal/suggest"
)

// MaxLines は 1 回に出す行の上限（旧レシピの head -40）。
const MaxLines = 40

// ModMaxLines は Mod の節を説明つきで出す行の上限。超えたら宣言 1 行ずつに畳む。
const ModMaxLines = 60

// maxNearMods は外れた Mod 名に添える近い Mod の数。
const maxNearMods = 5

var (
	// sectionModRe は節の見出しの Mod 名の形。route.go の modShapeRe と違い、末尾の . は許さない。
	sectionModRe = regexp.MustCompile(`^[A-Z][A-Za-z0-9_]*(\.[A-Z][A-Za-z0-9_]*)*$`)
	// apiWordRe は大小違いで Mod を引く時の字の形。
	apiWordRe = regexp.MustCompile(`^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)*$`)
)

// API は engine の根 engine の docs/api-digest から Q を引いて out に書く。
// Q が Mod 名ちょうどならその節の標準の使い方か宣言（all なら畳まず全部）、そうでなければ Mod.名前 か字を含む行。
func API(out io.Writer, engine, q string, all bool) int {
	if q == "" {
		fmt.Fprintln(out, "usage: bin/fge api <関数名やモジュール名>（make api Q=<…> も同じ）")
		return 1
	}
	// WhyNot: 節の一致を Mod.名前（splitQualified）より先に見る — App.RemoteDebug は Mod の App の名前 RemoteDebug にも読める。
	secs := apidigest.Sections(engine)
	if sec, note, ok := apiSectionFor(secs, q); ok {
		writeSection(out, secs, sec, note, all)
		return 0
	}
	if mods := modsNamedLike(secs, q); len(mods) > 0 {
		fmt.Fprintf(out, "[api] Mod 名に '%s' を含む: %s（節ごと: bin/fge api %s）\n", q, strings.Join(mods, "・"), mods[0])
	}
	re := compileGrep(q)
	files, _ := filepath.Glob(filepath.Join(engine, "docs", "api-digest", "*.md"))
	sort.Strings(files)
	var hits, qualified []string
	// 索引は節の見出し（## Water3d）の下に宣言を並べ、宣言の行は名前だけなので、Mod.名前 は節を見て引く。
	if mod, name, ok := splitQualified(q); ok {
		for _, f := range files {
			qualified = append(qualified, qualifiedHits(f, mod, name)...)
		}
		if len(qualified) == 0 {
			if hint := migrationFor(secs, mod, name); hint != "" {
				fmt.Fprintf(out, "[api] %s の移行先は %s\n", q, hint)
				return 0
			}
		}
		hits = qualified
	}
	hidden := map[string]map[int]bool{}
	if !all {
		for _, sec := range secs {
			file := filepath.Base(sec.Digest)
			hidden[file] = renderingRows(sec, hidden[file])
		}
	}
	for _, f := range files {
		rows := hidden[filepath.Base(f)]
		eachLine(f, func(no int, line string) bool {
			if !rows[no] && re.MatchString(line) && !containsLine(qualified, line) {
				hits = append(hits, line)
			}
			return len(hits) < MaxLines
		})
		if len(hits) >= MaxLines {
			break
		}
	}
	if len(hits) == 0 {
		fmt.Fprintf(out, "[api] '%s' に当たりなし。bin/fge module <やりたいこと> で別名を探す\n", q)
		if sectionModRe.MatchString(q) {
			if near := nearSectionMods(secs, q, all); len(near) > 0 {
				fmt.Fprintf(out, "[api] 近い Mod: %s\n", strings.Join(near, " / "))
			}
		}
		return 0
	}
	writeLines(out, hits)
	return 0
}

// apiSectionFor は q に当たる節。Mod 名ちょうど、でなければ大小違いで 1 つに決まる時（note に引き直した旨）。
func apiSectionFor(secs []apidigest.Section, q string) (sec apidigest.Section, note string, ok bool) {
	if sectionModRe.MatchString(q) {
		if s, found := apidigest.Find(secs, q); found {
			return s, "", true
		}
	}
	if !apiWordRe.MatchString(q) {
		return apidigest.Section{}, "", false
	}
	var same []apidigest.Section
	for _, s := range secs {
		if strings.EqualFold(s.Mod, q) {
			same = append(same, s)
		}
	}
	if len(same) != 1 {
		return apidigest.Section{}, "", false
	}
	return same[0], fmt.Sprintf("[api] '%s' を %s として引いた", q, same[0].Mod), true
}

// minNamedLikeLen より短い字は Mod 名の一部としては広すぎる。
const minNamedLikeLen = 3

// modsNamedLike は名前に q（大小無視）を含む節の Mod。前方一致を先・次に途中一致、それぞれ宣言の多い順。最大 maxNearMods 個。
// WhyNot: 行の grep だけだと、字を本文に含む無関係な行が api-digest のファイル順で先に 40 行を埋め、名前の合う Mod に着かない。
func modsNamedLike(secs []apidigest.Section, q string) []string {
	if len(q) < minNamedLikeLen || !apiWordRe.MatchString(q) || strings.Contains(q, ".") {
		return nil
	}
	lq := strings.ToLower(q)
	var prefix, inner []apidigest.Section
	for _, s := range secs {
		if strings.Contains(s.Mod, ".") {
			continue
		}
		switch l := strings.ToLower(s.Mod); {
		case strings.HasPrefix(l, lq):
			prefix = append(prefix, s)
		case strings.Contains(l, lq):
			inner = append(inner, s)
		}
	}
	byEntries := func(x []apidigest.Section) {
		sort.SliceStable(x, func(i, j int) bool { return len(x[i].Entries) > len(x[j].Entries) })
	}
	byEntries(prefix)
	byEntries(inner)
	var out []string
	for _, s := range append(prefix, inner...) {
		if len(out) == maxNearMods {
			break
		}
		out = append(out, s.Mod)
	}
	return out
}

func nearSectionMods(secs []apidigest.Section, q string, all bool) []string {
	var out []string
	for _, s := range secs {
		if (all || !renderingAPI(s.Mod, "")) && closeName(q, s.Mod) {
			out = append(out, s.Mod)
		}
	}
	sort.SliceStable(out, func(i, j int) bool { return suggest.Distance(q, out[i]) < suggest.Distance(q, out[j]) })
	if len(out) > maxNearMods {
		out = out[:maxNearMods]
	}
	return out
}

// WhyNot: 描画実装と CPU 展開用の名前を digest や名前表から消さない。
// 完全名・--all・コンパイルエラーの診断には引き続き必要。
var renderingNames = map[string][]string{
	"Scene3d.StaticBatch": nil,
	"Scene3d":             {"instancesOf"},
	"MultiMesh3d":         {"colorAt", "headOf", "textureNamesOf", "toInstances"},
	"MultiMesh2d":         {"valueAt"},
	"PostStack":           {"resolveQuality", "reservedPrefix"},
}

func renderingAPI(mod, name string) bool {
	names, ok := renderingNames[mod]
	return ok && (names == nil || slices.Contains(names, name))
}

// WhyNot: 同名の別モジュールの関数を除外したり、説明だけを検索結果に残したりしない。
func renderingRows(sec apidigest.Section, rows map[int]bool) map[int]bool {
	if _, ok := renderingNames[sec.Mod]; !ok {
		return rows
	}
	if rows == nil {
		rows = map[int]bool{}
	}
	if renderingAPI(sec.Mod, "") {
		rows[sec.Line] = true
	}
	for _, e := range sec.Entries {
		if renderingAPI(sec.Mod, apidigest.NameOf(e.Decl)) {
			for i := range e.Parts {
				rows[sec.Line+e.Line-1+i] = true
			}
		}
	}
	return rows
}

// 入口の名前だけを選ぶ。古い SDK の digest にない名前やシグネチャを案内しない。
var firstSteps = map[string][]struct{ name, task string }{
	"Scene3d": {
		{"scene", "カメラと画面サイズから場面を作る"},
		{"meshInstance", "固定物も動く物も instances に置く。条件を満たす固定物は自動でまとめる"},
		{"placeMany", "種類と位置の表から固定物を一括配置。読み込み時に一度作り、毎フレーム scene |> addStreet"},
		{"withParent", "親の移動や回転を子に反映する"},
		{"withMaterial", "材質を付ける"},
		{"pointLight", "pointLights に置く。上限を超えると視野と画面中央への近さで自動選択"},
		{"directionalLight", "太陽を置く"},
	},
	"App": {
		{"make", "初期状態を渡す"},
		{"addSystem", "入力と状態から次の状態を作る"},
		{"withView", "表示する物を返す"},
		{"withPostStack", "後がけの設定を返す。描画パスは自動で再利用"},
		{"launch", "ゲームを起動する"},
	},
	"PostStack": {
		{"preset", "読み込み時に仕上げを選ぶ"},
		{"withBloom", "ブルームの強さなどを設定する"},
		{"withExposure", "露出だけを動かす"},
	},
}

func writeFirstSteps(out io.Writer, sec apidigest.Section) bool {
	steps := firstSteps[sec.Mod]
	if len(steps) == 0 || len(sec.Lines) <= ModMaxLines {
		return false
	}
	decls := make(map[string]string)
	for _, entry := range sec.Entries {
		if sig, ok := strings.CutPrefix(entry.Decl, "`pub def "); ok {
			name, _, _ := strings.Cut(sig, "(")
			decls[name] = entry.Decl
		}
	}
	// 古い版に一部しかなければ通常の一覧を返す。
	for _, step := range steps {
		if decls[step.name] == "" {
			return false
		}
	}
	fmt.Fprintf(out, "基本の %d 関数を表示（pub の総数には型も含みます）\n", len(steps))
	for _, step := range steps {
		fmt.Fprintf(out, "- %s\n  %s\n", step.task, decls[step.name])
	}
	fmt.Fprintf(out, "全宣言は bin/fge api %s --all、個別に引くには bin/fge api %s.関数名\n", sec.Mod, sec.Mod)
	return true
}

func writeSection(out io.Writer, secs []apidigest.Section, sec apidigest.Section, note string, all bool) {
	if note != "" {
		fmt.Fprintln(out, note)
	}
	// WhyNot: <ENGINE>/ の前置きを付けない — 担当がそのファイルを cat しに行く道を作らない。
	fmt.Fprintf(out, "[api] %s — %s（pub %d 個）\n", sec.Mod, sec.File, len(sec.Entries))
	if !all && writeFirstSteps(out, sec) {
		return
	}
	lines := ModMaxLines
	if all {
		lines = 0
	} else if rows := renderingRows(sec, nil); len(rows) > 0 {
		sec.Entries = slices.DeleteFunc(slices.Clone(sec.Entries), func(e apidigest.Entry) bool {
			return rows[sec.Line+e.Line-1]
		})
		var body []string
		for i, line := range sec.Lines {
			if !rows[sec.Line+i+1] {
				body = append(body, line)
			}
		}
		sec.Lines = body
		fmt.Fprintf(out, "描画実装・CPU 展開を含む全宣言は bin/fge api %s --all\n", sec.Mod)
	}
	if body := apidigest.Render(sec, lines, 0); body != "" {
		fmt.Fprintln(out, body)
	}
	kids := apidigest.Children(secs, sec.Mod)
	if !all {
		kids = slices.DeleteFunc(kids, func(mod string) bool { return renderingAPI(mod, "") })
	}
	if len(kids) > 0 {
		fmt.Fprintf(out, "子の Mod: %s（bin/fge api %s）\n", strings.Join(kids, "・"), kids[0])
	}
}

var qualifiedRe = regexp.MustCompile(`^([A-Z][A-Za-z0-9_]*(?:\.[A-Z][A-Za-z0-9_]*)*)\.([A-Za-z_][A-Za-z0-9_]*)$`)

// splitQualified は "Water3d.material" を ("Water3d", "material") に分ける。"Scene3d.BakedShadows.foo" の mod は "Scene3d.BakedShadows"。
func splitQualified(q string) (mod, name string, ok bool) {
	m := qualifiedRe.FindStringSubmatch(q)
	if m == nil {
		return "", "", false
	}
	return m[1], m[2], true
}

func containsLine(lines []string, l string) bool {
	for _, x := range lines {
		if x == l {
			return true
		}
	}
	return false
}

// 現行の宣言を優先し、旧版で使えた名前だけを移行案内の対象にする。
// 使用中の SDK にある関数だけを案内する。Backend に移した関数名を二重管理しない。
func migrationFor(secs []apidigest.Section, mod, name string) string {
	hasDef := func(module, fn string) bool {
		sec, ok := apidigest.Find(secs, module)
		if !ok {
			return false
		}
		for _, e := range sec.Entries {
			if strings.HasPrefix(e.Decl, "`pub def "+fn+"(") {
				return true
			}
		}
		return false
	}
	if mod == "Scene3d" {
		if hint := sceneUpdateHint(secs, name); hint != "" {
			return hint
		}
	}
	target, hint := migrationHint(mod, name)
	if target != "" {
		if hasDef(mod, target) {
			return hint
		}
		name = target
	}
	if mod == "Scene3d" && hasDef("Scene3d.Backend", name) {
		if hint != "" {
			return strings.ReplaceAll(hint, "Scene3d."+name, "Scene3d.Backend."+name)
		}
		return "Scene3d.Backend." + name + " です（描画バックエンド用）。"
	}
	return ""
}

// Scene3dCmd の単純な更新は、使用中の型に該当欄がある場合だけ案内する。
func sceneUpdateHint(secs []apidigest.Section, name string) string {
	var field, value string
	switch name {
	case "withLightUnits":
		field, value = "lightUnits", "units"
	case "withUnitsPerMeter":
		field, value = "unitsPerMeter", "scale"
	case "withPointShadows":
		field, value = "pointShadows", "Some(shadowMap)"
	case "withPsx":
		field, value = "psx", "look"
	default:
		return ""
	}
	scene, ok := apidigest.Find(secs, "Scene3d")
	if ok {
		for _, entry := range scene.Entries {
			if strings.HasPrefix(entry.Decl, "`pub type alias Scene3dCmd = {") && strings.Contains(entry.Decl, " "+field+" = ") {
				return "{ " + field + " = " + value + " | scene } です。複数の設定は同時に更新できます。"
			}
		}
	}
	return ""
}

func migrationHint(mod, name string) (target, hint string) {
	switch mod {
	case "Scene3d.StaticBatch":
		const mode = "。従来の設定は mode = { vertexTints = false, sharedShapes = false } です。通常の配置は scene の instances を使います。"
		switch name {
		case "planOf":
			return "planFromKeysWith", "Scene3d.StaticBatch.planFromKeysWith(mode, Vector.map(Scene3d.StaticBatch.keysWith(mode), all), all) です。all は List.toVector(items) です" + mode
		case "instanceOf":
			return "instanceWith", "Scene3d.StaticBatch.instanceWith(mode, entry) です" + mode
		case "combineAll", "combine":
			return name + "With", "Scene3d.StaticBatch." + name + "With(mode, items) です" + mode
		}
	case "App":
		if name == "withPostStackParams" || name == "withPostStackParamsFor" {
			return "withPostStack", "App.withPostStack(w -> stack) です。毎フレーム変わる値も同じ Stack に設定します。"
		}
	case "PostStack":
		switch name {
		case "noParams", "PostParams":
			return "preset", "PostStack.preset などで作った Stack です。別のパラメータは不要です。"
		case "withParamsTime":
			return "withTime", "PostStack.withTime(time, stack) です。"
		case "withParamsExposure":
			return "withExposure", "PostStack.withExposure(stops, stack) です。"
		case "withParamsBloomStrength":
			return "withBloom", "PostStack.withBloom(Some({ strength = value | bloom }), stack) です。"
		case "withParamsVignetteStrength":
			return "withVignette", "PostStack.withVignette(Some({ strength = value | vignette }), stack) です。"
		case "withParamsFocusDistance", "withParamsFStop":
			return "withDepthOfField", "PostStack.withDepthOfField です。ピントと絞りは Physical の focusDistance と fStop で設定します。"
		case "withParamsFloat", "withParamsFloats":
			return "withCustomParams", "PostStack.withCustomParams(values, stack) です。値は Map[String, Float64] で渡します。"
		case "isFxaa":
			name = "fxaa"
		case "exposureOf", "viewTransformOf", "bloomOf", "colorGradeOf", "vignetteOf",
			"depthOfFieldOf", "qualityOf", "msaaOf", "debugViewOf", "customOf", "backgroundOf",
			"distortionOf", "heightFogOf", "crtOf", "ambientOcclusionOf", "timeOf":
			name = strings.TrimSuffix(name, "Of")
		default:
			return "", ""
		}
		return "fieldsOf", "PostStack.fieldsOf(stack)#" + name + " です。全項目は bin/fge api PostStack.Fields で確認できます。"
	case "Scene3d":
		switch name {
		case "nameOf", "ditherOpacityOf":
			return "instanceFieldsOf", "Scene3d.instanceFieldsOf(instance)#" + strings.TrimSuffix(name, "Of") + " です。"
		case "cutoutThresholdOf", "metallicRoughnessOf", "occlusionOf", "clearcoatOf":
			return "materialFieldsOf", "Scene3d.materialFieldsOf(material)#" + strings.TrimSuffix(name, "Of") + " です。"
		case "skyContributionOf", "irradianceOf":
			return "environmentMapFieldsOf", "Scene3d.environmentMapFieldsOf(env)#" + strings.TrimSuffix(name, "Of") + " です。"
		case "hasBumpField":
			return "materialFieldsOf", "Option.nonEmpty(fields#bumpField) です。fields は Scene3d.materialFieldsOf(material) で取得します。"
		case "maxShadowMapSize":
			return "shadowLimits", "Scene3d.shadowLimits()#mapSize です。"
		case "maxShadowPcfRadius":
			return "shadowLimits", "Scene3d.shadowLimits()#pcfRadius です。"
		case "maxShadowedPointLights":
			return "shadowLimits", "Scene3d.shadowLimits()#pointLights です。"
		case "spotInnerRatio":
			return "spotConeOf", "既定の比率を使う場合は 0.8 です。描画用の cos は Scene3d.spotConeOf(spot) で取得します。"
		case "pbrParamMetallic", "pbrParamRoughness":
			return "withMetallicRoughness", "Scene3d.withMetallicRoughness(metallic, roughness, material) です。名前を文字列で返す公開関数は廃止しました。"
		case "pbrParamOcclusion":
			return "withOcclusionTexture", "Scene3d.withOcclusionTexture(texture, strength, material) です。名前を文字列で返す公開関数は廃止しました。"
		}
	}
	return "", ""
}

// qualifiedHits は索引 1 ファイルの mod の節の中から、名前が name の宣言（と直前の説明の行）を返す。
// 名前は pub def/enum/type の直後の語で引く（別の宣言の引数に出る同じ字は拾わない）。
func qualifiedHits(path, mod, name string) []string {
	declRe := regexp.MustCompile(`^(?:- |\s+)` + "`" + `pub\s+(?:(?:opaque|lawful|sealed)\s+)*(?:def|enum|type(?:\s+alias)?|trait|eff)\s+` + regexp.QuoteMeta(name) + `\b`)
	var hits []string
	inMod := false
	var prev string
	var header string
	eachLine(path, func(_ int, line string) bool {
		if strings.HasPrefix(line, "## ") {
			title := strings.TrimPrefix(line, "## ")
			if i := strings.Index(title, " — "); i >= 0 {
				title = title[:i]
			}
			inMod = title == mod
			header = line
			prev = ""
			return true
		}
		if inMod && declRe.MatchString(line) {
			if header != "" {
				hits = append(hits, header)
				header = ""
			}
			if prev != "" && !strings.HasPrefix(line, "- ") {
				hits = append(hits, prev)
			}
			hits = append(hits, line)
		}
		prev = line
		return true
	})
	return hits
}

// DigestMods は Mod 名 → 節のファイル（api-digest の節の見出し）。
func DigestMods(engine string) map[string]string {
	out := map[string]string{}
	for _, s := range apidigest.Sections(engine) {
		out[s.Mod] = s.File
	}
	return out
}

const (
	apiFooterMax = 5
	// defaultAPIFooter は規約（docsearch.json の messages.apiFooter）が読めない時の字。
	defaultAPIFooter = "[{kind}] 型・引数: bin/fge api {mods}（上の表のファイルは開かない）"
)

var footerModRe = regexp.MustCompile(`[A-Z][A-Za-z0-9]*(?:\.[A-Z][A-Za-z0-9]*)*`)

// apiFooterMods は出た行の本文に出てくる Mod（mods にある物だけ・出てくる順・重なりなし・最大 max 個）。
// 本文に既に bin/fge api がある行と、module の行の `→` の左・`（実例: …）` の中は見ない。
// WhyNot: 実例のパス（templates/…/Page.flix）の Page を Mod と取り違えない。
func apiFooterMods(text []string, mods map[string]string, max int, skip map[string]bool) []string {
	var out []string
	seen := map[string]bool{}
	for _, line := range text {
		if strings.Contains(line, "bin/fge api") {
			continue
		}
		body := line
		if i := strings.Index(body, "  "); i >= 0 && strings.Contains(body[:i], ":") {
			body = body[i+2:]
		}
		if i := strings.Index(body, " → "); i >= 0 {
			body = body[i+len(" → "):]
		}
		if i := strings.Index(body, "（実例:"); i >= 0 {
			body = body[:i]
		}
		for _, tok := range footerModRe.FindAllString(body, -1) {
			if _, ok := mods[tok]; !ok || seen[tok] || skip[tok] {
				continue
			}
			seen[tok] = true
			out = append(out, tok)
			if len(out) == max {
				return out
			}
		}
	}
	return out
}

// apiFooter は出た行の末尾に付ける api への案内 1 行（Mod が 0 なら空）。tmpl は規約の messages.apiFooter。
func apiFooter(tmpl, kind string, text []string, mods map[string]string, skip map[string]bool) string {
	found := apiFooterMods(text, mods, apiFooterMax, skip)
	if len(found) == 0 {
		return ""
	}
	return format(tmpl, map[string]string{"kind": kind, "mods": strings.Join(found, "・")})
}

// APIHint は target（Mod.名前）の Mod が engine の api-digest にあれば、api で引く 1 行（無ければ空）。
func APIHint(engine, target string) string {
	mod, _, ok := splitQualified(target)
	if !ok {
		return ""
	}
	if _, found := DigestMods(engine)[mod]; !found {
		return ""
	}
	return "engine の名前は bin/fge api " + target
}

// Module は engine の docs/modules/*.md から Q を（固定の字として・大小を問わず）引いて out に書く。
// prefix は行の頭に付ける engine の前置き（engine の根で打てば空・ゲームでは "<ENGINE>/"）。
func Module(out io.Writer, engine, prefix, q string) int {
	if q == "" {
		fmt.Fprintln(out, "usage: bin/fge module <やりたいこと・モジュール名の一部>（make module Q=<…> も同じ）")
		return 1
	}
	re := regexp.MustCompile("(?i)" + regexp.QuoteMeta(q))
	dir := filepath.Join(engine, "docs", "modules")
	entries, _ := os.ReadDir(dir)
	var names []string
	hasEngine := false
	for _, e := range entries {
		n := e.Name()
		if e.IsDir() || !strings.HasSuffix(n, ".md") {
			continue
		}
		// WhyNot: engine.md（engine/src の下請け）を最後に引くのは、ゲームが使う engine_world の行を先に見せるため。
		if n == "engine.md" {
			hasEngine = true
			continue
		}
		names = append(names, n)
	}
	sort.Strings(names)
	if hasEngine {
		names = append(names, "engine.md")
	}
	var hits []string
	for _, n := range names {
		shown := prefix + "docs/modules/" + n
		eachLine(filepath.Join(dir, n), func(no int, line string) bool {
			if !re.MatchString(line) {
				return true
			}
			if s, keep := moduleLine(shown, no, line); keep {
				hits = append(hits, s)
			}
			return len(hits) < MaxLines
		})
		if len(hits) >= MaxLines {
			break
		}
	}
	if len(hits) == 0 {
		fmt.Fprintf(out, "[module] '%s' に当たりなし。別の言い方で引き直すか、分野の目次 %sdocs/module-index.md から分野のファイルを開く\n", q, prefix)
		return 0
	}
	writeLines(out, hits)
	tmpl := defaultAPIFooter
	if r, err := LoadRules(engine); err == nil {
		tmpl = *r.Messages.APIFooter
	}
	if f := apiFooter(tmpl, "module", hits, DigestMods(engine), nil); f != "" {
		fmt.Fprintln(out, f)
	}
	return 0
}

var (
	moduleTableRe = regexp.MustCompile(`^\| ([^|]*) \| (.*) \|$`)
	moduleItemRe  = regexp.MustCompile(`^- \*\*([^*]*)\*\*`)
)

// moduleLine は当たった 1 行を読みやすい形にする（旧 mk/module.sed）。見出しの決まり文句は落とす（keep=false）。
func moduleLine(file string, no int, text string) (string, bool) {
	head := fmt.Sprintf("%s:%d", file, no)
	switch {
	case strings.HasPrefix(text, "> "),
		text == "| やりたいこと | モジュール |",
		text == "| 症状 | モジュール |",
		strings.HasPrefix(text, "|---"):
		return "", false
	}
	if m := moduleTableRe.FindStringSubmatch(text); m != nil {
		return head + "  " + m[1] + " → " + m[2], true
	}
	if m := moduleItemRe.FindStringSubmatchIndex(text); m != nil {
		return head + "  " + text[m[2]:m[3]] + text[m[1]:], true
	}
	return head + "  " + text, true
}

// Src はゲームの根 game の src/ から pub 定義を引き、Q を含む行を out に書く。
func Src(out io.Writer, game, q string) int {
	if q == "" {
		fmt.Fprintln(out, "usage: bin/fge src <関数名や型名>（make src Q=<…> も同じ）")
		return 1
	}
	re := compileGrep(q)
	var files []string
	_ = filepath.WalkDir(filepath.Join(game, "src"), func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if !d.IsDir() && strings.HasSuffix(d.Name(), ".flix") {
			rel, rerr := filepath.Rel(game, path)
			if rerr == nil {
				files = append(files, filepath.ToSlash(rel))
			}
		}
		return nil
	})
	sort.Strings(files)
	var hits []string
	for _, f := range files {
		eachLine(filepath.Join(game, filepath.FromSlash(f)), func(no int, line string) bool {
			d, ok := srcDecl(line)
			if !ok {
				return true
			}
			s := fmt.Sprintf("%s:%d: %s", f, no, d)
			if re.MatchString(s) {
				hits = append(hits, s)
			}
			return len(hits) < MaxLines
		})
		if len(hits) >= MaxLines {
			break
		}
	}
	if len(hits) == 0 {
		fmt.Fprintf(out, "[src] '%s' の pub 定義なし。grep -n '%s' -r src で使われ方を探す\n", q, q)
		return 0
	}
	writeLines(out, hits)
	fmt.Fprintln(out, "[src] 本文は bin/fge refactor show <Mod.名前>（ファイルを丸読みしない）")
	return 0
}

var (
	srcDeclRe  = regexp.MustCompile(`^[ \t]*(pub[ \t]+((opaque|lawful|sealed)[ \t]+)*(def|enum|type|trait|eff|struct)|mod)[ \t]`)
	srcLeadRe  = regexp.MustCompile(`^[ \t]+`)
	srcTrailRe = regexp.MustCompile(`[ \t]*(=|\{)[ \t]*$`)
)

// srcDecl は 1 行が pub 定義か mod なら、頭の空白と末尾の = / { を落とした形を返す（旧 mk/src-index.awk）。
func srcDecl(line string) (string, bool) {
	if !srcDeclRe.MatchString(line) {
		return "", false
	}
	d := srcLeadRe.ReplaceAllString(line, "")
	if loc := srcTrailRe.FindStringIndex(d); loc != nil {
		d = d[:loc[0]]
	}
	if utf8.RuneCountInString(d) > 160 {
		d = string([]rune(d)[:157]) + "..."
	}
	return d, true
}

// eachLine は path を 1 行ずつ（改行を落として・1 から数えて）fn に渡す。fn が false を返したら止める。
func eachLine(path string, fn func(no int, line string) bool) {
	f, err := os.Open(path)
	if err != nil {
		return
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 0, 64*1024), 16*1024*1024)
	for no := 1; sc.Scan(); no++ {
		if !fn(no, sc.Text()) {
			return
		}
	}
}

func writeLines(out io.Writer, lines []string) {
	for _, l := range lines {
		fmt.Fprintln(out, l)
	}
}

// compileGrep は grep -i の基本正規表現 q を Go の正規表現にする。読めなければ q を固定の字として引く。
func compileGrep(q string) *regexp.Regexp {
	if re, err := regexp.Compile("(?i)" + basicToRE2(q)); err == nil {
		return re
	}
	return regexp.MustCompile("(?i)" + regexp.QuoteMeta(q))
}

// basicToRE2 は POSIX の基本正規表現（grep の既定・GNU の \| \+ \? を含む）を RE2 の書き方に替える。
// WhyNot: q を固定の字として引かない — make api Q=draw.*Text のような引き方を旧レシピの grep が受けていた。
func basicToRE2(q string) string {
	var b strings.Builder
	rs := []rune(q)
	atStart := true
	for i := 0; i < len(rs); i++ {
		c := rs[i]
		switch {
		case c == '\\' && i+1 < len(rs):
			i++
			n := rs[i]
			switch n {
			case '(', ')', '{', '}', '|', '+', '?':
				b.WriteRune(n)
				atStart = n == '(' || n == '|'
				continue
			case '<', '>':
				b.WriteString(`\b`)
			case 'w', 'W', 's', 'S', 'b', 'B':
				b.WriteRune('\\')
				b.WriteRune(n)
			default:
				b.WriteString(regexp.QuoteMeta(string(n)))
			}
		case c == '[':
			j := i + 1
			if j < len(rs) && rs[j] == '^' {
				j++
			}
			if j < len(rs) && rs[j] == ']' {
				j++
			}
			for j < len(rs) && rs[j] != ']' {
				if rs[j] == '[' && j+1 < len(rs) && (rs[j+1] == ':' || rs[j+1] == '.' || rs[j+1] == '=') {
					end := strings.Index(string(rs[j+2:]), string(rs[j+1])+"]")
					if end >= 0 {
						j += 2 + len([]rune(string(rs[j+2:])[:end])) + 2
						continue
					}
				}
				j++
			}
			if j >= len(rs) {
				b.WriteString(regexp.QuoteMeta(string(rs[i:])))
				i = len(rs)
				break
			}
			b.WriteString(strings.ReplaceAll(string(rs[i:j+1]), `\`, `\\`))
			i = j
		case c == '*' && atStart:
			b.WriteString(`\*`)
		case c == '^' && atStart:
			b.WriteRune('^')
			continue
		case c == '$' && (i == len(rs)-1 || (i+2 < len(rs) && rs[i+1] == '\\' && (rs[i+2] == ')' || rs[i+2] == '|'))):
			b.WriteRune('$')
		case c == '.' || c == '*':
			b.WriteRune(c)
		default:
			b.WriteString(regexp.QuoteMeta(string(c)))
		}
		atStart = false
	}
	return b.String()
}
