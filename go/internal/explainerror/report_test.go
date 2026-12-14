package explainerror

import (
	"compress/gzip"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// fakeNames は engine の api の Mod を持つ名前の表の代わり。
type fakeNames struct{ mods map[string]bool }

func (f fakeNames) IsAPIMod(m string) bool            { return f.mods[m] }
func (f fakeNames) HasAPIName(mod, ident string) bool { return f.mods[mod] }
func (f fakeNames) Near(q NearQuery) string {
	if q.Ident == "lastIndexOf" {
		return "近い: String.indexOf（標準）"
	}
	return ""
}

var apiMods = fakeNames{mods: map[string]bool{"Texture3d": true, "Num": true, "Vec3": true, "Mesh3d": true}}

// caseOptions は testdata/cases/<name> を根にした要約の引数。
func caseOptions(name string) Options {
	dir := filepath.Join("testdata", "cases", name)
	return Options{Status: 1, HasStatus: true, LogPath: ".test-logs/check.log", Names: apiMods,
		Source: func(file string) []string {
			data, err := os.ReadFile(filepath.Join(dir, filepath.FromSlash(file)))
			if err != nil {
				return nil
			}
			return strings.Split(string(data), "\n")
		}}
}

func readCase(t *testing.T, name string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join("testdata", "cases", name, "check.log"))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func readWebGPU(t *testing.T) string {
	t.Helper()
	f, err := os.Open(filepath.Join("testdata", "webgpu_v2.check.log.gz"))
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	zr, err := gzip.NewReader(f)
	if err != nil {
		t.Fatal(err)
	}
	data, err := io.ReadAll(zr)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func runes(s string) int { return len([]rune(s)) }

func mustContain(t *testing.T, got string, wants ...string) {
	t.Helper()
	for _, w := range wants {
		if !strings.Contains(got, w) {
			t.Errorf("%q が出ていない:\n%s", w, got)
		}
	}
}

// 予約語を引数名に使った根は予約語と名指しし、同じファイルの連鎖は数だけにする。
func TestRootNamesReservedDef(t *testing.T) {
	got := Summarize(load(t), readCase(t, "reserved-def"), caseOptions("reserved-def"))
	mustContain(t, got, "根 1（src/Battle.flix:2）", "'def' は Flix の予約語", "definition / defn", "連鎖の疑い（数だけ）")
}

const crossFile = `-- Parse Error [E6629] ---- src/Battle.flix

>> Expected ')' before 'def'.

2 |     pub def damage(atk: Int32, def: Int32): Int32 = atk - def

-- Resolution Error [E2136] ---- src/View.flix

>> Undefined name 'Battle.damage'.

4 |     Battle.damage(3, 1)

-- Resolution Error [E2136] ---- src/View.flix

>> Undefined name 'String.lastIndexOf'.

5 |     String.lastIndexOf("a", "b")
`

// 他ファイルの Battle.* の落ちは「根のファイルの宣言が読めていない」に畳み、近い名前を出さない。
func TestCrossFileFoldsToRootMod(t *testing.T) {
	got := Summarize(load(t), crossFile, caseOptions("reserved-def"))
	mustContain(t, got, "他ファイルの 1 件は、このファイル（mod Battle）の宣言が読めていない", "String.lastIndexOf", "近い: String.indexOf（標準）")
	if strings.Contains(got, "Battle.damage") {
		t.Errorf("連鎖の本文が出ている:\n%s", got)
	}
}

func TestRootNamesReservedInOtherForms(t *testing.T) {
	for _, c := range []struct{ name, word string }{{"reserved-run", "run"}, {"reserved-from", "from"}, {"reserved-let", "spawn"}} {
		got := Summarize(load(t), readCase(t, c.name), caseOptions(c.name))
		mustContain(t, got, "'"+c.word+"' は Flix の予約語")
	}
}

// 本文に語が無い構文エラーは、行の名前の位置から予約語を読む。
func TestRootReadsReservedFromSourceLine(t *testing.T) {
	log := "-- Parse Error [E6629] ---- src/Battle.flix\n\n>> Expected <declaration> before ','.\n\n2 |     pub def damage(atk: Int32, def: Int32): Int32 = atk - def\n"
	o := caseOptions("reserved-def")
	got := Summarize(load(t), log, o)
	mustContain(t, got, "'def' は Flix の予約語")
}

// 次の宣言の頭の語（pub）で止まった時は、予約語の誤用でなく閉じ忘れの疑いと言う。
func TestRootClosingBraceIsNotReserved(t *testing.T) {
	got := Summarize(load(t), readCase(t, "closebrace"), caseOptions("closebrace"))
	mustContain(t, got, "根 1（src/Data.flix:6）", "Expected '}' before 'pub'", "閉じ忘れ")
	if strings.Contains(got, "予約語") {
		t.Errorf("予約語と誤読:\n%s", got)
	}
}

// use 漏れは Mod ごとに 1 行へ畳む。
func TestUseMissingFoldsByMod(t *testing.T) {
	got := Summarize(load(t), readCase(t, "usemiss"), caseOptions("usemiss"))
	mustContain(t, got, "use 漏れの疑い", "Texture3d ×3（use fge::{Texture3d}", "Num ×", "use fge::{Num}")
	if strings.Contains(got, "依存") {
		t.Errorf("2 Mod の use 漏れを依存が読めないに畳んだ:\n%s", got)
	}
	mustContain(t, got, "beatOf")
}

// engine の中では use fge:: と言わない。
func TestEngineRepoDoesNotSayUseFge(t *testing.T) {
	o := caseOptions("usemiss")
	o.EngineRepo = true
	got := Summarize(load(t), readCase(t, "usemiss"), o)
	if strings.Contains(got, "use fge::") {
		t.Errorf("engine の中で use fge:: と言っている:\n%s", got)
	}
	mustContain(t, got, "mod の use・パッケージの置き場")
}

// 依存が読めていない見本（webgpu_v2・1,285 件）は 1 行に畳み、2,500 字以下に収める。
func TestWebGPUDepsUnreadableFitsLimit(t *testing.T) {
	log := readWebGPU(t)
	o := Options{Status: 1, HasStatus: true, LogPath: ".test-logs/check.log", Names: webgpuNames()}
	got := Summarize(load(t), log, o)
	if n := runes(got); n > MaxRunes {
		t.Errorf("%d 字 > %d:\n%s", n, MaxRunes, got)
	}
	mustContain(t, got, "NG 1285 件", "依存（engine の package・lib）が読めていない疑い")
	if strings.Contains(got, "use 漏れの疑い") {
		t.Errorf("依存が読めない時は Mod ごとの行を出さない:\n%s", got)
	}
	if lines := strings.Count(got, "\n") + 1; lines > 40 {
		t.Errorf("%d 行は多い:\n%s", lines, got)
	}
}

// webgpuNames は webgpu_v2 の log に出る Mod のうち api にある物（use 漏れの連鎖に見える物）。
func webgpuNames() Names {
	m := map[string]bool{}
	for _, n := range strings.Fields("Texture3d Vec3 Mesh3d Num Vec2 Color Atlas Camera3d Scene3d RenderPaint Render3d ShaderDoc Light Mat4 Quat Draw3d Post Mesh") {
		m[n] = true
	}
	return fakeNames{mods: m}
}

func TestReportBodyUnderLimitOnLargeCascade(t *testing.T) {
	for _, name := range []string{"reserved-def", "reserved-run", "reserved-from", "reserved-let", "usemiss", "closebrace"} {
		got := Summarize(load(t), readCase(t, name), caseOptions(name))
		if n := runes(got); n > MaxRunes {
			t.Errorf("%s: %d 字 > %d", name, n, MaxRunes)
		}
	}
}

// 成功は 1 行。
func TestOkStaysOneLine(t *testing.T) {
	got := Summarize(load(t), "", Options{Status: 0, HasStatus: true})
	if got != "[check] OK" {
		t.Errorf("got %q", got)
	}
}

// --json は checkres の 1 件の並び（code・level・status・where・fix.hint・msg）。
func TestJSONIsCheckresShaped(t *testing.T) {
	o := caseOptions("reserved-def")
	o.JSON = true
	got := Summarize(load(t), readCase(t, "reserved-def"), o)
	var items []struct {
		Code, Level, Status, Msg string
		Where                    *struct {
			File string
			Line int
		}
		Fix *struct{ Hint string }
	}
	if err := json.Unmarshal([]byte(got), &items); err != nil {
		t.Fatalf("%v\n%s", err, got)
	}
	if len(items) == 0 {
		t.Fatal("空")
	}
	for _, it := range items {
		if it.Code != "check.error" || it.Level != "gate" || it.Status != "fail" || it.Msg == "" {
			t.Errorf("形が違う: %+v", it)
		}
	}
	first := items[0]
	if first.Where == nil || first.Where.File != "src/Battle.flix" || first.Fix == nil || !strings.Contains(first.Fix.Hint, "予約語") {
		t.Errorf("根が先頭でない: %+v", first)
	}
}

// 全部の処方箋の tip は 120 字以内（切って出さない）。
func TestTipsFitInOneLine(t *testing.T) {
	for _, p := range load(t).Prescriptions {
		if n := runes(p.Tip); n > 120 {
			t.Errorf("%d 字: [%s] %s", n, p.Key, p.Tip)
		}
	}
}

// --at file:行 はその行のブロックだけを全文で出す。
func TestAtShowsOneBlock(t *testing.T) {
	var sb strings.Builder
	code, err := runAt(&sb, load(t), readCase(t, "usemiss"), Options{At: "src/Atlas.flix:4"})
	if err != nil || code != 0 {
		t.Fatal(code, err)
	}
	mustContain(t, sb.String(), "Num.clamp", "name not found")
	if strings.Contains(sb.String(), "Texture3d.fromArgb") {
		t.Errorf("別のブロックまで出ている:\n%s", sb.String())
	}
}

func TestAtFileShowsAllBlocksWithoutFolding(t *testing.T) {
	var sb strings.Builder
	_, _ = runAt(&sb, load(t), readCase(t, "reserved-def"), Options{At: "src/Battle.flix"})
	if n := strings.Count(sb.String(), "-- Parse Error"); n < 5 {
		t.Errorf("連鎖を畳んでいる: %d ブロック", n)
	}
}

func TestAtMissingLineListsLines(t *testing.T) {
	var sb strings.Builder
	code, _ := runAt(&sb, load(t), readCase(t, "usemiss"), Options{At: "src/Atlas.flix:99"})
	if code == 0 {
		t.Error("無いブロックで 0")
	}
	mustContain(t, sb.String(), "ブロックの行:")
}

type exactNames struct{ fakeNames }

func (f exactNames) HasAPIName(mod, ident string) bool {
	return mod == "App" && ident == "withPostStack"
}

func TestUndefinedFunctionInKnownModKeepsLocation(t *testing.T) {
	log := "-- Resolution Error [E2136] ---- src/Game.flix\n\n>> Undefined name 'App.withPostStackParams'.\n\n14 | App.withPostStackParams()\n"
	opts := Options{Status: 1, HasStatus: true, Names: exactNames{fakeNames{mods: map[string]bool{"App": true}}}}
	got := Summarize(load(t), log, opts)
	mustContain(t, got, "App.withPostStackParams", "src/Game.flix")
	if strings.Contains(got, "use 漏れ") {
		t.Errorf("廃止APIをuse漏れ扱い: %s", got)
	}
	got = Summarize(load(t), strings.ReplaceAll(log, "withPostStackParams", "withPostStack"), opts)
	mustContain(t, got, "use 漏れ", "App ×1")
}

func TestListDepthHintOnlyForExtraOuterList(t *testing.T) {
	for _, pair := range [][2]string{{"List[Int32]", "List[List[Int32]]"}, {"List[Int32] -> List[Vec3]", "List[Int32] -> List[List[Vec3]]"}} {
		msg := "Unexpected argument: expected '" + pair[0] + "', got '" + pair[1] + "'."
		if !strings.Contains(listDepthHint(msg), "List.flatten") {
			t.Errorf("missing hint for %q", msg)
		}
	}
	for _, msg := range []string{"Unexpected argument: expected 'List[Int32]', got 'List[String]'.", "Unexpected argument: expected 'Int32 -> List[Int32]', got 'String -> List[List[Int32]]'.", "Unexpected argument: expected 'List[List[Int32]]', got 'List[Int32]'."} {
		if h := listDepthHint(msg); h != "" {
			t.Errorf("unexpected hint for %q: %s", msg, h)
		}
	}
}
