package catalog

// 何を守るか: 名前の書き忘れ（all の抜け・その他の腕・空の字・match で分けない label）と、無い欄・無い関数・範囲の外の値・
// 同じ ID で違う名前・古い一覧が、直す行つきで止まること。止めない物は知らせに出ること。通る書き方を止めないこと。

import (
	"encoding/binary"
	"fmt"
	"image"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

const moveSrc = `mod Move {
    pub enum Kind with Eq, ToString { case Run, case Dash, case Floor(Int32) }

    instance GameCatalog.Entry[Kind] {
        pub def all(): List[Kind] = List#{Kind.Run, Kind.Dash, Kind.Floor(0), Kind.Floor(1)}
        pub def label(k: Kind): GameCatalog.Label = match k {
            case Kind.Run => { name = "走る", group = "動き" }
            case Kind.Dash => { name = "ダッシュ", group = "動き" }
            case Kind.Floor(n) => { name = match n { case 0 => "床", case _ => "床 ${n}" }, group = "動き" }
        }
        pub def section(_: Kind): String = "動き"
    }

    // GameCatalog.docFact("assets/a.game.json", "speeed") のような間違いを止める。
    pub def detail(k: Kind): GameCatalog.Detail = match k {
        case Kind.Run => { text = "走る。", facts = GameCatalog.docFact("assets/a.game.json", "speed") :: Nil }
        case Kind.Dash => { text = "進む。", facts = GameCatalog.codeFact("Court.dashTicks", "長さ", "${Court.dashTicks()} コマ") :: Nil }
        case Kind.Floor(_) => { text = "立つ。", facts = Nil }
    }
}
`

const courtSrc = `mod Court {
    pub def dashTicks(): Int32 =
        def twice(n) = n * 2;
        // 99 はコメント
        twice(5) + 10 - 10 + v#x32
    pub def through(): Int32 = dashTicks()
}
`

const projectJSON = `{ "designWidth": 1000, "designHeight": 500, "editor": { "resources": [
  { "id": "game", "pattern": "assets/*.game.json", "schema": "assets/game.schema.json" } ] } }`

const schemaJSON = `{ "version": 1, "sections": {
  "speed": { "kind": "field", "type": "float", "label": "速さ", "min": 0, "max": 600, "default": 120 },
  "hint": { "kind": "field", "type": "text", "label": "案内", "default": "押す" },
  "bare": { "kind": "field", "type": "text", "label": "既定なし" },
  "tint": { "kind": "record", "fields": { "low": { "type": "color", "label": "暗い色" } } },
  "foes": { "kind": "catalog", "fields": { "hp": { "type": "int", "label": "体力" }, "half": { "type": "int", "label": "半分" } } } } }`

const docJSON = `{
  "speed": 195.0,
  "tint": { "low": [0.1, 0.20] },
  "foes": { "slime": { "hp": 8, "half": 1.5 } }
}`

const bookJSON = `{ "version": 4, "title": "見本", "pitch": "跳ぶゲーム", "shots": ["main"],
  "overview": [ { "id": "全体/pacing", "name": "時間の進み方", "group": "ゲーム全体", "text": "リアルタイム。", "pictures": [ { "from": "shot", "key": "main", "file": "0.png", "caption": "" } ], "facts": [], "links": ["動き/Run"] } ],
  "sections": [ { "title": "動き", "items": [
    { "id": "動き/Run", "name": "走る", "group": "動き", "text": "走る。", "pictures": [ { "from": "clip", "key": "run", "file": "1", "caption": "" } ], "facts": [ { "from": "doc", "path": "assets/a.game.json", "key": "speed" } ], "links": ["動き/Dash", "画面/main"] },
    { "id": "動き/Dash", "name": "ダッシュ", "group": "動き", "text": "進む。", "pictures": [ { "from": "onScreen", "file": "", "caption": "" }, { "from": "glbNode", "path": "assets/a.glb", "key": "shoe", "file": "3.png", "caption": "靴" } ], "facts": [ { "from": "code", "name": "Court.dashTicks", "label": "長さ", "value": "10 コマ" },
      { "from": "fileText", "label": "作る所", "path": "tools/a.py", "key": "shoe" } ] },
    { "id": "動き/Floor(0)", "name": "床", "group": "動き", "text": "立つ。", "pictures": [ { "from": "drawing", "file": "4.png", "caption": "" } ], "facts": [ { "from": "computed", "label": "幅", "value": "3" } ] } ] } ],
  "screens": [ { "id": "画面/main", "name": "戦闘画面", "howToOpen": "始めると出る", "shot": "main", "unnamed": [ { "what": "幕", "count": 2 } ], "misplaced": [],
    "parts": [ { "id": "動き/Dash", "rects": [[100, 50, 200, 100]] } ] } ] }`

const viewSrc = `mod View {
    use Move.Kind
    // Move.Kind.Dash はコメント
    pub def draw(k: Kind): String =
        let text = "名前だけの Move.Kind.Dash と ${Move.says(Move.Kind.Dash)}";
        if (k == Kind.Run) text else ""
}
`

// glb は node 4 つの .glb。shoe と sole には形がある。root には形が無い。lace は shoe の子で、形がある。
func glb() string {
	j := `{"nodes":[{"name":"shoe","mesh":0,"children":[3]},{"name":"sole","mesh":1},{"name":"root"},{"name":"lace","mesh":2}]}`
	head := make([]byte, 20)
	copy(head, "glTF")
	binary.LittleEndian.PutUint32(head[12:], uint32(len(j)))
	copy(head[16:], "JSON")
	return string(head) + j
}

// stripes は縞の画面。どこを切り出しても 1 色にならない。
func stripes() *image.NRGBA {
	img := image.NewNRGBA(image.Rect(0, 0, 160, 100))
	for i := range img.Pix {
		img.Pix[i] = 255
		if i/4%8 < 4 && i%4 < 3 {
			img.Pix[i] = 0
		}
	}
	return img
}

// pictures は bookJSON の項目の絵。
func pictures(t *testing.T) map[string]string {
	files := map[string]string{PicturesDir + "/1.gif": gifOf(t, frame(10), frame(90))}
	for name, x := range map[string]int{"0": 10, "3": 30, "4": 40, "動き_Dash-0": 50, "1": 60} {
		files[PicturesDir+"/"+name+".png"] = pngOf(t, frame(x))
	}
	return files
}

// game は正しいゲームを作り、edit（道 → 元の字・新しい字）で 1 か所ずつ崩す。
func game(t *testing.T, edits ...[3]string) string {
	t.Helper()
	files := map[string]string{
		"src/Move.flix": moveSrc, "src/Court.flix": courtSrc, "project.json": projectJSON,
		"assets/game.schema.json": schemaJSON, "assets/a.game.json": docJSON, File: bookJSON,
		"src/View.flix": viewSrc, "assets/a.glb": glb(), "tools/a.py": "import x\nname = 'shoe'\n",
	}
	for rel, text := range pictures(t) {
		files[rel] = text
	}
	for _, e := range edits {
		if !strings.Contains(files[e[0]], e[1]) {
			t.Fatalf("%s に %q が無い", e[0], e[1])
		}
		files[e[0]] = strings.Replace(files[e[0]], e[1], e[2], 1)
	}
	root := t.TempDir()
	past := time.Now().Add(-time.Hour)
	for rel, text := range files {
		p := filepath.Join(root, filepath.FromSlash(rel))
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
		if rel != File {
			if err := os.Chtimes(p, past, past); err != nil {
				t.Fatal(err)
			}
		}
	}
	return root
}

func check(t *testing.T, root string) (code int, out, errOut string) {
	t.Helper()
	var o, e strings.Builder
	code, err := Check(&o, &e, root)
	if err != nil {
		t.Fatal(err)
	}
	return code, o.String(), e.String()
}

func TestGoodGamePasses(t *testing.T) {
	code, out, errOut := check(t, game(t))
	if code != 0 || !strings.Contains(out, "項目 4・画面 1") {
		t.Fatalf("code=%d\n%s%s", code, out, errOut)
	}
}

func TestMistakesStopAtTheLineToFix(t *testing.T) {
	move, book := "src/Move.flix", File
	for name, c := range map[string]struct {
		edit [3]string
		want string
	}{
		"all の抜け": {[3]string{move, "Kind.Run, Kind.Dash", "Kind.Run"}, "src/Move.flix:5 Kind の all に Dash が無い"},
		"コメントの中の名前は数えない":   {[3]string{move, "Kind.Dash, Kind.Floor(0)", "/* Kind.Dash */ Kind.Floor(0)"}, "src/Move.flix:5 Kind の all に Dash が無い"},
		"コンマで並べた case の抜け": {[3]string{move, "case Run, case Dash, case Floor(Int32)", "case Run, Dash,\n Floor(Int32), Slide"}, "Kind の all に Slide が無い"},
		"use した名前の抜け":      {[3]string{move, "List#{Kind.Run, Kind.Dash, Kind.Floor(0), Kind.Floor(1)}", "{ use Move.Kind.{Run, Dash, Floor}; Run :: Floor(0) :: Nil }"}, "src/Move.flix:5 Kind の all に Dash が無い"},
		"無い行の名前":           {[3]string{book, `"key": "speed"`, `"key": "foes.slmie.hp"`}, "foes.slmie.hp に行 slmie が無い（近い名前: slime）"},
		"整数の欄の小数":          {[3]string{book, `"key": "speed"`, `"key": "foes.slime.half"`}, "assets/a.game.json:4 動き/Run: foes.slime.half の値 1.5 が整数でない"},
		"その他の腕":            {[3]string{move, `case Kind.Dash => { name`, `case _ => { name`}, "src/Move.flix:8 Kind の label に「その他」の腕"},
		"変数で受ける腕":          {[3]string{move, `case Kind.Dash => { name`, `case other => { name`}, "src/Move.flix:8 Kind の label に「その他」の腕"},
		"空の名前":             {[3]string{move, `name = "ダッシュ"`, `name = " "`}, "src/Move.flix:8 Kind の label の name が空"},
		"空の分類":             {[3]string{move, `name = "走る", group = "動き"`, `name = "走る", group = ""`}, "src/Move.flix:7 Kind の label の group が空"},
		"match で分けない":      {[3]string{move, "match k {\n            case Kind.Run =>", "match 0 {\n            case Kind.Run =>"}, "src/Move.flix:6 Kind の label が引数を match で"},
		"schema に無い欄":      {[3]string{book, `"key": "speed"`, `"key": "speeed"`}, "に欄 speeed が無い"},
		"登録に無い Doc":        {[3]string{book, `"path": "assets/a.game.json"`, `"path": "assets/b.json"`}, "assets/b.json は project.json の editor.resources に無い"},
		"既定も無い欄":           {[3]string{book, `"key": "speed"`, `"key": "bare"`}, "default が無い"},
		"範囲の外の値":           {[3]string{"assets/a.game.json", "195.0", "900"}, "assets/a.game.json:2 動き/Run: speed の値 900 が schema の max 600 より大きい"},
		"数でない値":            {[3]string{"assets/a.game.json", "195.0", `"速い"`}, "speed の値 速い が数でない"},
		"無い関数":             {[3]string{book, "Court.dashTicks", "Court.dashTick"}, "関数 Court.dashTick が src に無い（近い名前: Court.dashTicks）"},
		"同じ ID で違う名前":      {[3]string{book, `"id": "動き/Dash"`, `"id": "動き/Run"`}, "src/Move.flix:7 動き/Run の名前か分類が 2 通りある"},
		"つながりの相手が無い":       {[3]string{book, `["動き/Dash", "画面/main"]`, `["動き/Dahs"]`}, "src/Move.flix:7 動き/Run のつながりの相手 動き/Dahs が一覧に無い（近い名前: 動き/Dash"},
		"画面に出ている物が一覧に無い":   {[3]string{book, `"id": "動き/Dash", "rects"`, `"id": "動き/Dush", "rects"`}, "画面/main に出ている 動き/Dush が一覧に無い"},
		"無い node":          {[3]string{book, `"path": "assets/a.glb", "key": "shoe"`, `"path": "assets/a.glb", "key": "shoo"`}, "assets/a.glb に node shoo が無い（近い名前: shoe"},
		"無い glb":           {[3]string{book, `"path": "assets/a.glb"`, `"path": "assets/b.glb"`}, "assets/b.glb を読めない"},
		"何か書いていない名前なし":     {[3]string{book, `"what": "幕"`, `"what": " "`}, "画面/main の NamedItems.unnamed に、何かの字"},
		"ファイルに無い字":         {[3]string{book, `"path": "tools/a.py", "key": "shoe"`, `"path": "tools/a.py", "key": "boot"`}, "tools/a.py に「boot」の字が無い"},
		"セクションの題を字で書かない":   {[3]string{move, `String = "動き"`, `String = titleOf()`}, "Kind の section が、セクションの題を"},
		"空の全体の説明":          {[3]string{book, `"text": "リアルタイム。"`, `"text": ""`}, "ゲーム全体の説明「時間の進み方」（全体/pacing）が空"},
		"一覧が無い版":           {[3]string{book, `"version": 4`, `"version": 9`}, "version が 9"},
	} {
		t.Run(name, func(t *testing.T) {
			code, _, errOut := check(t, game(t, c.edit))
			if code != 1 || !strings.Contains(errOut, c.want) {
				t.Fatalf("code=%d want=%q\n%s", code, c.want, errOut)
			}
		})
	}
}

func TestWrongPlaceIsReportedAtItsCall(t *testing.T) {
	root := game(t, [3]string{File, `"key": "speed"`, `"key": "hintt"`},
		[3]string{"src/Move.flix", `.json", "speed")`, `.json", "hintt")`})
	if _, _, errOut := check(t, root); !strings.Contains(errOut, "!! src/Move.flix:16 動き/Run") {
		t.Fatal(errOut)
	}
}

func TestStaleBookStops(t *testing.T) {
	for _, rel := range []string{"src/Court.flix", "assets/a.game.json", "assets/game.schema.json", "project.json"} {
		root := game(t)
		later := time.Now().Add(time.Hour)
		if err := os.Chtimes(filepath.Join(root, rel), later, later); err != nil {
			t.Fatal(err)
		}
		if code, _, errOut := check(t, root); code != 1 || !strings.Contains(errOut, rel+" より古い") {
			t.Errorf("%s: code=%d %s", rel, code, errOut)
		}
	}
}

func TestOtherFilesInSrcDoNotMakeTheBookStale(t *testing.T) {
	root := game(t)
	p := filepath.Join(root, "src", ".DS_Store")
	if err := os.WriteFile(p, nil, 0o644); err != nil {
		t.Fatal(err)
	}
	later := time.Now().Add(time.Hour)
	if err := os.Chtimes(p, later, later); err != nil {
		t.Fatal(err)
	}
	if code, _, errOut := check(t, root); code != 0 {
		t.Fatal(errOut)
	}
}

func TestMissingBookStops(t *testing.T) {
	root := game(t)
	if err := os.Remove(filepath.Join(root, File)); err != nil {
		t.Fatal(err)
	}
	if code, _, errOut := check(t, root); code != 1 || !strings.Contains(errOut, "fge catalog build") {
		t.Fatalf("code=%d %s", code, errOut)
	}
}

func TestNotesDoNotStop(t *testing.T) {
	for name, c := range map[string]struct {
		edit [3]string
		want string
	}{
		"計算で作る all":   {[3]string{"src/Move.flix", "List#{Kind.Run, Kind.Dash, Kind.Floor(0), Kind.Floor(1)}", "Kinds.every()"}, "抜けを数えられない"},
		"名前の無い描画物":    {[3]string{File, "x", "x"}, "unnamed にした描画物の数: 戦闘画面（幕 2）"},
		"描いた場所と違う部品":  {[3]string{File, `"misplaced": []`, `"misplaced": ["動き/Dash"]`}, "画面/main の 動き/Dash は、測った場所に描かれていない"},
		"どこにも出ない部品":   {[3]string{File, "x", "x"}, "どの画面の絵にも出ていない「動き」 2 個: 走る・床"},
		"載せていない node": {[3]string{File, "x", "x"}, "どの項目にも出てこない node 1 個（assets/a.glb）: sole"},
		"使われない場面":     {[3]string{File, `["main"]`, `["main", "quit"]`}, "使われていない場面: quit"},
		"名前の中の数は数えない": {[3]string{File, "10 コマ", "32 コマ"}, "値の数が Court.dashTicks の本文に無い"},
		"使われない欄":      {[3]string{File, `"from": "computed"`, `"from": "computed"`}, "どの項目にも出てこない欄 4 個（assets/*.game.json）: hint bare tint.low foes"},
		"1 つだけの分類":    {[3]string{File, `"name": "床", "group": "動き"`, `"name": "床", "group": "うごき"`}, "分類「うごき」は 床 だけ"},
		"数の無い関数を指す値":  {[3]string{File, "Court.dashTicks", "Court.through"}, "値の数が Court.through の本文に無い"},
	} {
		t.Run(name, func(t *testing.T) {
			code, out, errOut := check(t, game(t, c.edit))
			if code != 0 || !strings.Contains(out, c.want) {
				t.Fatalf("code=%d want=%q\n%s%s", code, c.want, out, errOut)
			}
		})
	}
}

func TestPartOutsideTheScreenIsNoted(t *testing.T) {
	root := game(t, [3]string{File, "[100, 50,", "[1000, 50,"},
		[3]string{File, `{ "from": "onScreen", "file": ""`, `{ "from": "drawing", "file": "動き_Dash-0.png"`})
	if code, out, errOut := check(t, root); code != 0 || !strings.Contains(out, "動き/Dash（ダッシュ）は画面の外にある") {
		t.Fatalf("code=%d\n%s%s", code, out, errOut)
	}
}

func TestDocValueKeepsTheLettersOfTheFile(t *testing.T) {
	docs, err := LoadDocs(game(t))
	if err != nil {
		t.Fatal(err)
	}
	for key, want := range map[string]field{
		"speed":         {label: "速さ", value: "195.0", line: 2},
		"tint.low":      {label: "暗い色", value: "0.1, 0.20", line: 3},
		"foes.slime.hp": {label: "体力", value: "8", line: 4},
		"hint":          {label: "案内", value: "押す", isDefault: true},
	} {
		if got, err := docs.lookup("assets/a.game.json", key); err != nil || got != want {
			t.Errorf("%s: got=%+v err=%v", key, got, err)
		}
	}
}

func TestFindShowsValueAndPlace(t *testing.T) {
	for query, want := range map[string]string{
		"走る":   "速さ: 195.0  ← assets/a.game.json:2",
		"dash": "長さ: 10 コマ  ← src/Court.flix:5（Court.dashTicks）",
		"床":    "動き/Floor(0)  床（動き）  src/Move.flix:9",
		"戦闘":   "画面/main  戦闘画面",
		// 画面の名前から部品へ、つながりはどちらの側からも。
		"戦闘画面":  "動き/Dash  ダッシュ",
		"ダッシュ":  "つながり: 走る（動き/Run）",
		"時間の進み": "つながり: 走る（動き/Run）",
		"main":  "出ている部品: ダッシュ（動き/Dash）",
	} {
		var out, errOut strings.Builder
		if code, err := Find(&out, &errOut, game(t), query); err != nil || code != 0 || !strings.Contains(out.String(), want) {
			t.Errorf("%s: code=%d err=%v\n%s%s", query, code, err, &out, &errOut)
		}
	}
}

func TestFindAnswersFromAStaleBookAndSaysSo(t *testing.T) {
	root := game(t)
	later := time.Now().Add(time.Hour)
	if err := os.Chtimes(filepath.Join(root, "src/Move.flix"), later, later); err != nil {
		t.Fatal(err)
	}
	var out, errOut strings.Builder
	code, err := Find(&out, &errOut, root, "走る")
	if err != nil || code != 0 || out.Len() == 0 || !strings.Contains(errOut.String(), "より古い") {
		t.Fatalf("code=%d err=%v\n%s%s", code, err, &out, &errOut)
	}
}

func TestCommitLintLooksOnlyAtTheTouchedGame(t *testing.T) {
	root := t.TempDir()
	bad := game(t, [3]string{"src/Move.flix", "Kind.Run, Kind.Dash", "Kind.Run"})
	for from, to := range map[string]string{bad: "a", game(t): "b"} {
		if err := os.Rename(from, filepath.Join(root, to)); err != nil {
			t.Fatal(err)
		}
	}
	for file, want := range map[string]int{"a/src/Court.flix": 1, "b/src/Move.flix": 0, "docs/x.flix": 0} {
		var out, errOut strings.Builder
		if code, err := Lint(&out, &errOut, root, []string{file}); err != nil || code != want {
			t.Errorf("%s: code=%d err=%v %s", file, code, err, &errOut)
		}
		if want == 1 && !strings.Contains(errOut.String(), "a/src/Move.flix:5") {
			t.Error(errOut.String())
		}
	}
}

func TestBuildRendersOnlyMissingShotsAndWritesThePage(t *testing.T) {
	root := game(t)
	var asked [][]string
	run := Runner{
		Prebuild: func() int { return 0 },
		Write: func() int {
			for rel, text := range pictures(t) {
				put(t, root, rel, text)
			}
			later := time.Now().Add(time.Second)
			if err := os.Chtimes(filepath.Join(root, File), later, later); err != nil {
				t.Error(err)
			}
			return 0
		},
		Render: func(shots []string) int {
			asked = append(asked, shots)
			_ = os.MkdirAll(filepath.Join(root, "debug"), 0o755)
			_ = os.WriteFile(filepath.Join(root, "debug", "main.png"), []byte(pngOf(t, stripes())), 0o644)
			return 0
		},
	}
	for range 2 {
		var out, errOut strings.Builder
		if code, err := Build(&out, &errOut, root, run, ""); err != nil || code != 0 {
			t.Fatalf("code=%d err=%v\n%s%s", code, err, &out, &errOut)
		}
	}
	if len(asked) != 1 || asked[0][0] != "main" {
		t.Errorf("描いた場面 %v", asked)
	}
	page, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(PageFile)))
	if err != nil || !strings.Contains(string(page), `"image":"shots/main.png"`) {
		t.Errorf("ページに絵が無い: %v", err)
	}
}

func TestBuildStopsWhenTheEntryDoesNotWrite(t *testing.T) {
	root := game(t)
	zero := func() int { return 0 }
	past := time.Now().Add(-time.Minute)
	if err := os.Chtimes(filepath.Join(root, File), past, past); err != nil {
		t.Fatal(err)
	}
	var out, errOut strings.Builder
	if _, err := Build(&out, &errOut, root, Runner{Prebuild: zero, Write: zero}, ""); err == nil {
		t.Fatal("前の一覧のままページを作った")
	}
}

func load(t *testing.T, root string) (*Source, *Book) {
	t.Helper()
	src, err := LoadSource(root)
	if err != nil {
		t.Fatal(err)
	}
	book, err := Load(root, src)
	if err != nil {
		t.Fatal(err)
	}
	return src, book
}

func TestUsesSkipCommentsAndPlainStringsAndTheCatalogItself(t *testing.T) {
	_, book := load(t, game(t))
	got := map[string][]Use{}
	for _, it := range book.Sections[0].Items {
		got[it.ID] = it.Uses
	}
	for id, want := range map[string][]Use{
		"動き/Dash":     {{Where: "src/View.flix:5", In: "View.draw"}},
		"動き/Run":      {{Where: "src/View.flix:6", In: "View.draw"}},
		"動き/Floor(0)": nil,
	} {
		if !slices.Equal(got[id], want) {
			t.Errorf("%s: got=%v want=%v", id, got[id], want)
		}
	}
}

func TestItemWithoutUsesPointsAtFunctionsThatTakeIt(t *testing.T) {
	_, book := load(t, game(t))
	near := book.Sections[0].Items[2].Near
	if !slices.Contains(near, Use{Where: "src/View.flix:4", In: "View.draw"}) {
		t.Error(near)
	}
}

func TestSameNameInAnotherEnumIsNotAUse(t *testing.T) {
	root := game(t)
	other := "mod Foe {\n    pub enum Kind with Eq { case Dash }\n    pub def go(): Kind = Kind.Dash\n    pub def far(): Kind = Foe.Kind.Dash\n}\n"
	if err := os.WriteFile(filepath.Join(root, "src", "Foe.flix"), []byte(other), 0o644); err != nil {
		t.Fatal(err)
	}
	_, book := load(t, root)
	for _, u := range book.Sections[0].Items[1].Uses {
		if strings.HasPrefix(u.Where, "src/Foe.flix") {
			t.Error(u)
		}
	}
}

// numberLines は body を本文に持つ Rule.amount で、case ごとに value の行と確かさを引く。
func numberLines(t *testing.T, body, value string, names ...string) string {
	t.Helper()
	root := t.TempDir()
	if err := os.MkdirAll(filepath.Join(root, "src"), 0o755); err != nil {
		t.Fatal(err)
	}
	writeSrc(t, root, "Rule.flix", "mod Rule {\n    pub enum Kind with Eq { case High, case Mid, case Low }\n    pub def amount(k: Kind, h: Bool): Int32 =\n"+body+"\n}\n")
	src, err := LoadSource(root)
	if err != nil {
		t.Fatal(err)
	}
	var out []string
	for _, n := range names {
		line, sure := src.numberLine(src.defs["Rule.amount"], value, src.enums[0], n)
		out = append(out, fmt.Sprintf("%s:%d%s", n, line, map[numberFound]string{found: "", missing: "無い", undecided: "?"}[sure]))
	}
	return strings.Join(out, " ")
}

// 本文は 4 行目から。? は「case で分けているが、この項目の行は決められない」。
func TestNumberLineIsNeverTheLineOfAnotherCase(t *testing.T) {
	for _, c := range []struct{ name, body, value, want string }{
		{"自分の腕", "        match k {\n            case Kind.High => 2\n            case Kind.Low => 2\n        }", "2 点", "High:5 Mid:3? Low:6"},
		{"数の無い値", "        match k {\n            case Kind.High => 2\n            case Kind.Low => 2\n        }", "字", "High:5 Mid:3? Low:6"},
		{"腕に数が無い", "        match k {\n            case Kind.High => bonus() + 1\n            case Kind.Mid => match job() { case Job.High => 3 }\n            case Kind.Low => 3\n        }", "3", "High:5無い Mid:6 Low:7"},
		{"組のパターン", "        match (k, h) {\n            case (Kind.High, _) => 3\n            case (Kind.Low, true) => bonus() + 1\n            case (Kind.Low, false) => 3\n        }", "3", "High:5 Mid:3? Low:7"},
		{"2 つ目の match", "        let b = match h { case true => 5 case false => 0 };\n        match k {\n            case Kind.High => 5\n            case Kind.Low => b + 4\n        }", "5", "High:6 Mid:3? Low:7無い"},
		{"if", "        if (k == Kind.High) 7\n        else if (Kind.Low == k) base() + 2 else 0", "7", "High:3? Mid:3? Low:3?"},
		{"Map", "        Map.getWithDefault(k, 0, Map#{\n            Kind.High => 7,\n            Kind.Low => base() })", "7", "High:3? Mid:3? Low:3?"},
		{"その他の腕", "        match k {\n            case Kind.High => 7\n            case _ => base()\n        }", "7", "High:5 Mid:3? Low:3?"},
		{"分けていない", "        other(Kind.High) +\n            7", "7", "High:5 Mid:5 Low:5"},
	} {
		if got := numberLines(t, c.body, c.value, "High", "Mid", "Low"); got != c.want {
			t.Errorf("%s: %s want=%s", c.name, got, c.want)
		}
	}
}

func TestUndecidedLineSaysSo(t *testing.T) {
	_, book := load(t, game(t, [3]string{"src/Court.flix", "    pub def through()", "    pub def by(k: Move.Kind): Int32 = if (k == Move.Kind.Run) 10 else 4\n    pub def through()"},
		[3]string{File, "Court.dashTicks", "Court.by"}))
	if f := book.Sections[0].Items[1].Facts[0]; !strings.Contains(f.Note, "決められない") {
		t.Error(f)
	}
}

func TestPartRectsAreFractionsOfTheDesign(t *testing.T) {
	_, book := load(t, game(t))
	if got := book.Screens[0].Parts[0].Rects[0]; got != [4]float64{0.1, 0.1, 0.2, 0.2} {
		t.Error(got)
	}
}

func TestValueInATablePointsAtTheRowOfTheItem(t *testing.T) {
	table := "    pub def power(k: Move.Kind): Int32 = match k {\n        case Move.Kind.Run => 7\n        case Move.Kind.Dash => 7\n    }\n"
	_, book := load(t, game(t, [3]string{"src/Court.flix", "    pub def through", table + "    pub def through"},
		[3]string{File, `"name": "Court.dashTicks", "label": "長さ", "value": "10 コマ"`, `"name": "Court.power", "label": "強さ", "value": "7"`}))
	if f := book.Sections[0].Items[1].Facts[0]; f.Where != "src/Court.flix:8" {
		t.Error(f)
	}
}

func TestTextsWithTheNameAndTheValueAreListed(t *testing.T) {
	root := game(t)
	for rel, text := range map[string]string{
		"assets/talk.yarn":   "先生: ダッシュは１０コマだけ速い！\n先生: ダッシュは 100 コマ待つ。\n先生: 走るのは１０コマ。\n",
		"test/TestDash.flix": "/// ダッシュは 10 コマで終わる。\n",
	} {
		p := filepath.Join(root, filepath.FromSlash(rel))
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	_, book := load(t, root)
	var got []string
	for _, m := range book.Sections[0].Items[1].Mentions {
		got = append(got, m.Where)
	}
	if want := []string{"test/TestDash.flix:1", "assets/talk.yarn:1"}; !slices.Equal(got, want) {
		t.Errorf("got=%v want=%v", got, want)
	}
}

func TestDrawingFunctionIsShownOnlyWhenItIsTheWholeArgument(t *testing.T) {
	code := "mod View {\n    def row(x: Int32): List[Item] = Nil\n    def all(): List[Group] =\n        named(Part.Row, row(f(1))) :: named(Part.Two, row(1) ::: row(2)) :: Nil\n}\n"
	src := &Source{defs: map[string]def{}}
	f := &srcFile{rel: "a.flix", text: code, code: code}
	f.scopeAt = src.scan(f)
	for name, want := range map[string]string{"Part.Row": "View.row  a.flix:2", "Part.Two": ""} {
		from := strings.Index(code, name)
		if got := src.drawnBy(f, from, from+len(name)); got != want {
			t.Errorf("%s: %q want=%q", name, got, want)
		}
	}
}

func TestNameCanFollowItsGroup(t *testing.T) {
	if got := rank("戦闘予測の自分の予測", "自分の予測", "画面の部品/MyRow", "戦闘予測\n自分の側"); got != 1 {
		t.Error(got)
	}
	if got := rank("会話の自分の予測", "自分の予測", "画面の部品/MyRow", "戦闘予測\n自分の側"); got != nameOnly {
		t.Error(got)
	}
}

func TestRepeatedLinesOfNumberedItemsAreShownOnce(t *testing.T) {
	first := blocksOf("床 0\n    説明\n    使う所:\n      a:1\n    形: 0\n")
	next := blocksOf("床 1\n    説明\n    使う所:\n      a:1\n    形: 1\n")
	if got, want := withoutRepeats(next, first), "床 1\n    形: 1\n    （ほかはすぐ上の項目と同じ）\n"; got != want {
		t.Errorf("%q", got)
	}
}

// writeSrc は root/src/name に text を書く。
func writeSrc(t *testing.T, root, name, text string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(root, "src", name), []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestNamedEnumThatIsNotInTheListStops(t *testing.T) {
	root := game(t)
	writeSrc(t, root, "Foe.flix", "mod Foe {\n    pub enum Kind with Eq { case Slime }\n    instance GameCatalog.Entry[Kind] {\n        pub def section(_: Kind): String = \"敵\"\n    }\n}\n")
	src, book := load(t, root)
	bad := src.missingSections(book)
	if len(bad) != 1 || bad[0].File != "src/Foe.flix" || bad[0].Line != 3 {
		t.Error(bad)
	}
}

func TestUseOfTheSameCaseNameFromAnotherEnumIsNotAUse(t *testing.T) {
	root := game(t)
	writeSrc(t, root, "Foe.flix", "mod Foe {\n    pub enum Kind with Eq { case Dash }\n}\n")
	writeSrc(t, root, "Away.flix", "mod Away {\n    use Foe.Kind.Dash\n    pub def go(): Foe.Kind = Dash\n}\n")
	writeSrc(t, root, "Near.flix", "mod Near {\n    use Move.Kind.{Run, Dash}\n    pub def go(): Move.Kind = Dash\n}\n")
	_, book := load(t, root)
	var got []string
	for _, u := range book.Sections[0].Items[1].Uses {
		got = append(got, u.Where)
	}
	if slices.Contains(got, "src/Away.flix:3") || slices.Contains(got, "src/Near.flix:2") || !slices.Contains(got, "src/Near.flix:3") {
		t.Error(got)
	}
}

func TestUsesInQuotedInterpolationsAndOtherDetailsAreFound(t *testing.T) {
	root := game(t)
	writeSrc(t, root, "Shop.flix", "mod Shop {\n    pub def tag(d: Shop.Detail): String =\n        \"${tr(\"hp\", power(Move.Kind.Dash))}\"\n    def after(): Int32 = 1 // \"\n}\n")
	_, book := load(t, root)
	if !slices.Contains(book.Sections[0].Items[1].Uses, Use{Where: "src/Shop.flix:3", In: "Shop.tag"}) {
		t.Error(book.Sections[0].Items[1].Uses)
	}
}

func TestSpokenPhrasesFindTheItem(t *testing.T) {
	const about = "戦闘予測\n戦闘予測の、自分の側。"
	for _, c := range []struct {
		query, name, id, rest string
		want                  int
	}{
		{"自分の予測", "自分の予測", "画面の部品/MyRow", about, exact},
		{"戦闘予測の自分の予測", "自分の予測", "画面の部品/MyRow", about, inName},
		{"myr", "自分の予測", "画面の部品/MyRow", about, inID},
		{"戦闘予測 自分", "自分の予測", "画面の部品/MyRow", about, allWords},
		{"戦闘予測の自分の側", "自分の予測", "画面の部品/MyRow", about, allParts},
		{"HPバー", "HP バー", "画面の部品/HpBadge", "", exact},
		{"ＨＰバー", "HP バー", "画面の部品/HpBadge", "", exact},
		{"床０番", "床 0 番", "素材/Floor(1, 0)", "", exact},
		{"自分のHPバー", "HP バー", "画面の部品/HpBadge", "", nameOnly},
		{"自分のHPバー", "戦闘予測", "画面/fight", "自分の予測\nHP バー", textOnly},
		{"ダッシュを速く", "ダッシュ", "動き/Dash", "", nameOnly},
		{"薬草の回復量", "薬草", "ルール/Herb", "HP を 12 回復", nameOnly},
		{"薬草の回復量", "薬草の袋", "ルール/Bag", "", -1},
		{"走りの速さ", "慣性", "動き/Inertia", "走り出したり止まったりする速さ", textOnly},
		{"水晶の壁 2", "壁 2 番", "素材/Wall(2, 2)", "水晶\n地下 4 階", allParts},
		{"水晶の壁 2", "壁 0 番", "素材/Wall(3, 0)", "水晶\n地下 2・4 階", -1},
		{"水晶の壁 2", "壁 0 番", "素材/Wall(2, 0)", "水晶", -1},
		{"壁 2", "壁 12 番", "素材/Wall(0, 12)", "", -1},
		{"床の1番", "床 1 番", "素材/Floor(1)", "", allParts},
		{"床の1番", "床 11 番", "素材/Floor(11)", "", -1},
		{"床1", "床 12 番", "素材/Floor(12)", "", -1},
		{"レベル 1 の速さ", "ロイド", "キャラ/Lloyd", "レベル 1 の速さ\n5", textOnly},
		{"1 刻でたまる量", "行動ゲージ", "ルール/Gauge", "1000\n1 刻でたまる量", textOnly},
		{"、", "自分の予測", "画面の部品/MyRow", about, -1},
	} {
		if got := rank(c.query, c.name, c.id, c.rest); got != c.want {
			t.Errorf("「%s」と %s: %d want=%d", c.query, c.name, got, c.want)
		}
	}
	if got := similarNames("自分の予想", []string{"相手の予測", "自分の予測", "扉"}); !slices.Equal(got, []string{"自分の予測", "相手の予測"}) {
		t.Error(got)
	}
}

func find(t *testing.T, root, query string) (int, string) {
	t.Helper()
	var out, errOut strings.Builder
	code, err := Find(&out, &errOut, root, query)
	if err != nil {
		t.Fatal(err)
	}
	return code, out.String() + errOut.String()
}

func TestWeakAnswersSayTheyAreWeak(t *testing.T) {
	root := game(t)
	for query, want := range map[string]string{
		"立つ":       "「立つ」という名前の物は無い",
		"主人公のダッシュ": "「主人公のダッシュ」の全部に当たる物は無い。名前が当たった物:\n動き/Dash",
	} {
		if code, got := find(t, root, query); code != 0 || !strings.HasPrefix(got, want) {
			t.Errorf("「%s」: %d %s", query, code, got)
		}
	}
	if code, got := find(t, root, "、"); code != 1 || !strings.Contains(got, "探す語が無い") {
		t.Error(code, got)
	}
}

func TestOverviewLinksAreNotUses(t *testing.T) {
	root := game(t)
	writeSrc(t, root, "Book.flix", `mod Book {
    use GameCatalog.{Overview, Detail => D}
    def overview(): GameCatalog.Overview = { controls = GameCatalog.link(Move.Kind.Dash) }
    def short(): Overview = { controls = GameCatalog.link(Move.Kind.Dash) }
    pub def write(): Unit \ IO =
        CatalogOut.write({ sections = GameCatalog.link(Move.Kind.Dash) :: Nil })
    def links(): List[GameCatalog.Link] = GameCatalog.link(Move.Kind.Dash) :: Nil
    pub def mine(o: Map.Overview): Unit = Hero.dash(Move.Kind.Dash)
}
`)
	_, book := load(t, root)
	var got []string
	for _, u := range book.Sections[0].Items[1].Uses {
		if strings.HasPrefix(u.Where, "src/Book.flix") {
			got = append(got, u.Where)
		}
	}
	if !slices.Equal(got, []string{"src/Book.flix:8"}) {
		t.Error(got)
	}
}

func TestUsesThroughBracedAndRenamedUse(t *testing.T) {
	root := game(t)
	writeSrc(t, root, "Foe.flix", "mod Foe {\n    pub enum Kind with Eq { case Dash }\n}\n")
	writeSrc(t, root, "A.flix", "mod A {\n    use Move.{Kind, detail}\n    pub def go(): Kind = Kind.Dash\n}\n")
	writeSrc(t, root, "B.flix", "mod B {\n    use Move.{Kind => Moves}\n    pub def go(): Moves = Moves.Dash\n}\n")
	writeSrc(t, root, "C.flix", "mod C {\n    use Foe.{Kind => Moves}\n    pub def go(): Moves = Moves.Dash\n}\n")
	_, book := load(t, root)
	var got []string
	for _, u := range book.Sections[0].Items[1].Uses {
		got = append(got, u.Where)
	}
	if !slices.Contains(got, "src/A.flix:3") || !slices.Contains(got, "src/B.flix:3") || slices.Contains(got, "src/C.flix:3") {
		t.Error(got)
	}
}

func TestMissingCaseInAComputedListStops(t *testing.T) {
	const all = "List#{Kind.Run, Kind.Dash, Kind.Floor(0), Kind.Floor(1)}"
	for _, c := range []struct {
		all, helper string
		bad, notes  int
	}{
		{"Kind.Run :: List.map(n -> Kind.Floor(n), List.range(0, 2))", "", 1, 0},
		{"Kind.Run :: Kind.Dash :: List.map(n -> Kind.Floor(n), List.range(0, 2))", "", 0, 0},
		{"Kind.Run :: Kind.Dash :: floors()", "    def floors(): List[Kind] = List.map(n -> Kind.Floor(n), List.range(0, 2))\n", 0, 0},
		{"List.filterMap(Table.kindAt, List.range(0, 9))", "", 0, 1},
		{"Kind.Run :: List.map(n -> Kind.Floor(n), List.range(0, 2)) |> List.sortBy(order)", "    def order(k: Kind): Int32 = match k { case Kind.Run => 0 case Kind.Dash => 1 case Kind.Floor(n) => n }\n", 1, 0},
	} {
		src, err := LoadSource(game(t, [3]string{"src/Move.flix", all, c.all}, [3]string{"src/Move.flix", "    pub def detail(", c.helper + "    pub def detail("}))
		if err != nil {
			t.Fatal(err)
		}
		bad, notes := src.Problems()
		if len(bad) != c.bad || len(notes) != c.notes {
			t.Errorf("%s: %v %v", c.all, bad, notes)
		}
		if c.bad+c.notes > 0 && !strings.Contains(fmt.Sprint(bad, notes), "Dash") {
			t.Errorf("%s: 足りない case の名前が出ない: %v %v", c.all, bad, notes)
		}
	}
}

func TestEmptyDescriptionStops(t *testing.T) {
	_, book := load(t, game(t, [3]string{File, `"text": "`, `"text": "", "was": "`}))
	if len(book.problems) == 0 {
		t.Error("空の説明が通った")
	}
}
