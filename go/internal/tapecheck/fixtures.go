package tapecheck

import (
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/ffmpegcmd"
	"github.com/ababup1192/flix_game_engine/go/internal/tape"
)

// Fixture の名前。tape の go のテスト（internal/tape の _test.go）の置き場の helper と 1 対 1:
//
//	sample                 buildSite（tape・other・mock の 3 origin）
//	built:<sample|other>:<秒>:<幅>x<高さ>   builtSite
//	fork                   forkSite（light・dark を --group で束ね、その root を 1 origin に置く）
//	forkSolo               evalOnSolo（1 本を --dir で組む）
//	twoTapes               twoTapesOneOrigin（同じ origin の /a/ と /b/）
//	views                  viewsSite（縦と横の 2 本と書き出し）
//	viewsNoRange           viewsSiteNoRange（Range を読まずいつも丸ごと返す置き場）
//	forkViews              fork に縦横 2 本の動画と縦のテープを足した物（TestGraphJumpToTheOtherPageKeepsPcView の置き場）
//	fingers                ブラウザ版の fge-web.js の canvas の指の配線だけを読んだ頁（tape の頁ではない）
const (
	fixSample       = "sample"
	fixFork         = "fork"
	fixForkSolo     = "forkSolo"
	fixTwoTapes     = "twoTapes"
	fixViews        = "views"
	fixViewsNoRange = "viewsNoRange"
	fixForkViews    = "forkViews"
	fixFingers      = "fingers"
	builtPrefix     = "built:"
)

// Page は fixture の中の origin の名前。sample だけが 3 つ持ち、ほかは空の 1 つ。
const (
	pageTape  = "tape"
	pageOther = "other"
	pageMock  = "mock"
)

// fixturePages は fixture が持つ origin（Page）の名前。
func fixturePages(fixture string) []string {
	if fixture == fixSample {
		return []string{pageTape, pageOther, pageMock}
	}
	return []string{""}
}

// knownFixtures は --dry が全部組んで確かめる fixture（built は代表の 1 つ）。
func knownFixtures() []string {
	return []string{fixSample, fixFork, fixForkSolo, fixTwoTapes, fixViews, fixViewsNoRange, fixForkViews, fixFingers, builtPrefix + "other:6.2:960x540"}
}

type builtSpec struct {
	tape string // sample | other
	secs float64
	size string
}

func parseBuilt(name string) (builtSpec, bool) {
	f := strings.Split(strings.TrimPrefix(name, builtPrefix), ":")
	if !strings.HasPrefix(name, builtPrefix) || len(f) != 3 || (f[0] != "sample" && f[0] != "other") {
		return builtSpec{}, false
	}
	secs, err := strconv.ParseFloat(f[1], 64)
	if err != nil || secs <= 0 || !strings.Contains(f[2], "x") {
		return builtSpec{}, false
	}
	return builtSpec{f[0], secs, f[2]}, true
}

func validFixture(name string) bool {
	switch name {
	case fixSample, fixFork, fixForkSolo, fixTwoTapes, fixViews, fixViewsNoRange, fixForkViews, fixFingers:
		return true
	}
	_, ok := parseBuilt(name)
	return ok
}

// fixtures は材料を engine の root から実行時に読んで fixture を作り、origin ごとに httptest のサーバを立てる。
// WhyNot: 材料を embed しない・tape パッケージの pub な FS にしない。門は engine の中でしか流れず、テストの材料を本番の API に載せない。
type fixtures struct {
	root    string // engine の root
	work    string
	origins map[string]string // key(fixture, page) → http://127.0.0.1:port
	servers []*httptest.Server
	videos  map[string]string
}

func newFixtures(root, work string) *fixtures {
	return &fixtures{root: root, work: work, origins: map[string]string{}, videos: map[string]string{}}
}

func originKey(fixture, page string) string { return fixture + "/" + page }

func (f *fixtures) close() {
	for _, s := range f.servers {
		s.Close()
	}
}

// origin は fixture の Page の origin。組んでいなければ空。
func (f *fixtures) origin(fixture, page string) string { return f.origins[originKey(fixture, page)] }

// serve は dir を 1 つの origin として配る。
// WhyNot: 1 つのサーバの下に fixture を並べない。リンクで移った先の location.pathname が /fork/dark/… になり、頁が自分の root を / と見る式が必ず偽になる。
func (f *fixtures) serve(fixture, page string, h http.Handler) {
	srv := httptest.NewServer(h)
	f.servers = append(f.servers, srv)
	f.origins[originKey(fixture, page)] = srv.URL
}

func (f *fixtures) serveDir(fixture, page, dir string) {
	f.serve(fixture, page, http.FileServer(http.Dir(dir)))
}

// build は names の fixture を 1 回ずつ組む。
func (f *fixtures) build(names []string) error {
	seen := map[string]bool{}
	for _, n := range names {
		if seen[n] {
			continue
		}
		seen[n] = true
		if err := f.buildOne(n); err != nil {
			return fmt.Errorf("fixture %s: %w", n, err)
		}
	}
	return nil
}

func (f *fixtures) buildOne(name string) error {
	switch name {
	case fixSample:
		return f.buildSample()
	case fixFork:
		return f.buildFork([]int{0, 1}, []string{"light", "dark"}, fixFork, false)
	case fixForkSolo:
		return f.buildFork([]int{0}, []string{"solo"}, fixForkSolo, false)
	case fixForkViews:
		return f.buildFork([]int{0, 1}, []string{"light", "dark"}, fixForkViews, true)
	case fixTwoTapes:
		return f.buildTwoTapes()
	case fixFingers:
		return f.buildFingers()
	case fixViews, fixViewsNoRange:
		return f.buildViews(name)
	}
	b, ok := parseBuilt(name)
	if !ok {
		return fmt.Errorf("知らない fixture")
	}
	return f.buildBuilt(name, b)
}

// path は engine の root からの相対 path。
func (f *fixtures) path(rel string) string { return filepath.Join(f.root, filepath.FromSlash(rel)) }

const (
	tapeTestdata  = "go/internal/tape/testdata"
	samplePlan    = "plans/tape/tape.sample.json"
	mockPlan      = "plans/tape/mock.html"
	otherTape     = tapeTestdata + "/other.tape.json"
	forkTapeJSON  = tapeTestdata + "/fork.tape.json"
	nightYarn     = tapeTestdata + "/lighthouse/night.yarn"
	sampleCommit  = "e32b519"
	buildCommit   = "abc1234"
	sampleSeconds = 43.6
)

func (f *fixtures) read(rel string) ([]byte, error) { return os.ReadFile(f.path(rel)) }

func (f *fixtures) copyFrom(rel, dst string) error {
	b, err := f.read(rel)
	if err != nil {
		return err
	}
	return os.WriteFile(dst, b, 0o644)
}

func copyFile(src, dst string) error {
	b, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	return os.WriteFile(dst, b, 0o644)
}

// video は ffmpeg の試験用の絵（testsrc2）の mp4。同じ (秒, 大きさ) は 1 回だけ作って複製する。
// ffmpeg が無ければ落とす（Skip しない: 門が黙って通らない）。FFMPEG があればそれを使う（go のテストは偽の ffmpeg を差す）。
func (f *fixtures) video(secs float64, size string) (string, error) {
	key := fmt.Sprintf("%g-%s", secs, size)
	if p, ok := f.videos[key]; ok {
		return p, nil
	}
	ff, err := findFFmpeg()
	if err != nil {
		return "", err
	}
	dir := filepath.Join(f.work, "videos")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	p := filepath.Join(dir, key+".mp4")
	if out, err := exec.Command(ff, "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi",
		"-i", fmt.Sprintf("testsrc2=size=%s:rate=30:duration=%g", size, secs), "-pix_fmt", "yuv420p", p).CombinedOutput(); err != nil {
		return "", fmt.Errorf("試験の動画を作れない: %v\n%s", err, out)
	}
	f.videos[key] = p
	return p, nil
}

// findFFmpeg は ffmpegcmd の探し順（tapecheck は engine の中で流れるので cwd が engine の根）。
func findFFmpeg() (string, error) {
	root, _ := os.Getwd()
	p, _, err := ffmpegcmd.Resolve(root, root)
	return p, err
}

func (f *fixtures) videoTo(dst string, secs float64, size string) error {
	src, err := f.video(secs, size)
	if err != nil {
		return err
	}
	return copyFile(src, dst)
}

func (f *fixtures) mkdir(parts ...string) (string, error) {
	d := filepath.Join(append([]string{f.work}, parts...)...)
	return d, os.MkdirAll(d, 0o755)
}

func writePoster(path string) error {
	img := image.NewNRGBA(image.Rect(0, 0, 540, 960))
	for y := 0; y < 960; y++ {
		for x := 0; x < 540; x++ {
			img.SetNRGBA(x, y, color.NRGBA{uint8(x * 255 / 540), uint8(y * 255 / 960), uint8((x + y) % 256), 255})
		}
	}
	out, err := os.Create(path)
	if err != nil {
		return err
	}
	defer out.Close()
	return png.Encode(out, img)
}

func (f *fixtures) render(tapeRel string) (string, error) {
	raw, err := f.read(tapeRel)
	if err != nil {
		return "", err
	}
	tp, err := tape.Parse(raw)
	if err != nil {
		return "", err
	}
	page, err := tape.Render(tp, sampleCommit, tape.Strip{File: tape.StripFile, Count: 88, W: tape.StripW, H: tape.StripH}, tape.Splash{})
	return string(page), err
}

// buildSample は tape・other・mock の 3 つの頁を別の origin に置く。
// WhyNot: 1 つの origin に並べない。モックと雛形が同じ localStorage の鍵（tape4:<game>:<commit>）を読み合い、前の頁の注釈が混ざる。
func (f *fixtures) buildSample() error {
	root, err := f.mkdir("sample")
	if err != nil {
		return err
	}
	mp4 := filepath.Join(root, "src.mp4")
	src, err := f.video(sampleSeconds, "540x960")
	if err != nil {
		return err
	}
	if err := copyFile(src, mp4); err != nil {
		return err
	}
	if err := writePoster(filepath.Join(root, "poster.png")); err != nil {
		return err
	}
	ff, err := findFFmpeg()
	if err != nil {
		return err
	}
	if _, err := tape.MakeStrip(ff, mp4, filepath.Join(root, tape.StripFile), sampleSeconds); err != nil {
		return err
	}
	for _, d := range []string{pageMock, pageTape, pageOther} {
		dir := filepath.Join(root, d)
		if err := os.Mkdir(dir, 0o755); err != nil {
			return err
		}
		for _, n := range []string{tape.StripFile, "poster.png"} {
			if err := copyFile(filepath.Join(root, n), filepath.Join(dir, n)); err != nil {
				return err
			}
		}
	}
	if err := f.copyFrom(mockPlan, filepath.Join(root, pageMock, "index.html")); err != nil {
		return err
	}
	for _, n := range []string{filepath.Join(pageMock, "kesshou.mp4"), filepath.Join(pageTape, tape.VideoFile), filepath.Join(pageOther, tape.VideoFile)} {
		if err := copyFile(mp4, filepath.Join(root, n)); err != nil {
			return err
		}
	}
	for dir, rel := range map[string]string{pageTape: samplePlan, pageOther: otherTape} {
		page, err := f.render(rel)
		if err != nil {
			return err
		}
		if err := os.WriteFile(filepath.Join(root, dir, "index.html"), []byte(page), 0o644); err != nil {
			return err
		}
	}
	for _, d := range []string{pageMock, pageTape, pageOther} {
		f.serveDir(fixSample, d, filepath.Join(root, d))
	}
	return nil
}

// buildBuilt は tape.json を size の動画と一緒に tape.Build で組み、その置き場を 1 origin に置く。
func (f *fixtures) buildBuilt(name string, b builtSpec) error {
	dir, err := f.mkdir("built", strings.NewReplacer(":", "_").Replace(name))
	if err != nil {
		return err
	}
	if err := f.videoTo(filepath.Join(dir, tape.VideoFile), b.secs, b.size); err != nil {
		return err
	}
	rel := otherTape
	if b.tape == "sample" {
		rel = samplePlan
	}
	if err := f.copyFrom(rel, filepath.Join(dir, tape.TapeFile)); err != nil {
		return err
	}
	if _, err := tape.Build(tape.Options{Dir: dir, Commit: buildCommit}); err != nil {
		return err
	}
	f.serveDir(name, "", dir)
	return nil
}

// writeGame は dir をゲームのルートにする（project.json と、fork.tape.json の yarn が指すシナリオ）。
func (f *fixtures) writeGame(dir string) error {
	talk := filepath.Join(dir, "assets", "talk")
	if err := os.MkdirAll(talk, 0o755); err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(dir, "project.json"), []byte(`{"title": "灯台守の夜"}`), 0o644); err != nil {
		return err
	}
	return f.copyFrom(nightYarn, filepath.Join(talk, "night.yarn"))
}

// forkTape は分岐の見本を picked で選んだ物にする。2 つ目（眠る）を選んだテープは、4 秒から Sleep のノードの行が映る。
func (f *fixtures) forkTape(picked int) ([]byte, error) {
	raw, err := f.read(forkTapeJSON)
	if err != nil {
		return nil, err
	}
	var m map[string]any
	if err := json.Unmarshal(raw, &m); err != nil {
		return nil, err
	}
	m["choices"].([]any)[0].(map[string]any)["picked"] = picked
	if picked == 1 {
		m["lines"].(map[string]any)["22"] = map[string]any{"who": "地の文", "text": "灯台守は眠った", "node": "Sleep"}
		m["timeline"] = []any{[]any{0, nil}, []any{1.5, 3}, []any{2, 4}, []any{3.2, 10}, []any{4, 22}, []any{5.5, nil}}
	}
	return json.Marshal(m)
}

// buildFork は picks の並びのテープを names のフォルダに置いて束ね（2 本以上は --group・1 本は --dir）、ゲームの root を 1 origin に置く。
func (f *fixtures) buildFork(picks []int, names []string, fixture string, withViews bool) error {
	root, err := f.mkdir(fixture)
	if err != nil {
		return err
	}
	if err := f.writeGame(root); err != nil {
		return err
	}
	var dirs []string
	for i, n := range names {
		d := filepath.Join(root, n)
		if err := os.MkdirAll(d, 0o755); err != nil {
			return err
		}
		size := "540x960"
		if withViews {
			size = "960x540"
		}
		if err := f.videoTo(filepath.Join(d, tape.VideoFile), 6.2, size); err != nil {
			return err
		}
		raw, err := f.forkTape(picks[i])
		if err != nil {
			return err
		}
		if withViews {
			if err := f.videoTo(filepath.Join(d, tape.PhoneVideoFile), 6.2, "540x960"); err != nil {
				return err
			}
			ph, err := phoneTape(raw)
			if err != nil {
				return err
			}
			if err := os.WriteFile(filepath.Join(d, tape.PhoneTapeFile), ph, 0o644); err != nil {
				return err
			}
		}
		if err := os.WriteFile(filepath.Join(d, tape.TapeFile), raw, 0o644); err != nil {
			return err
		}
		dirs = append(dirs, d)
	}
	if len(dirs) > 1 {
		_, err = tape.BuildGroup(tape.Options{Group: dirs, Commit: buildCommit}, nil)
	} else {
		_, err = tape.Build(tape.Options{Dir: dirs[0], Commit: buildCommit})
	}
	if err != nil {
		return err
	}
	f.serveDir(fixture, "", root)
	return nil
}

// buildTwoTapes は同じ tape.json の頁を 1 つの origin の /a/ と /b/ に置く（Pages に何本も並ぶ形）。
func (f *fixtures) buildTwoTapes() error {
	root, err := f.mkdir(fixTwoTapes)
	if err != nil {
		return err
	}
	a, b := filepath.Join(root, "a"), filepath.Join(root, "b")
	for _, d := range []string{a, b} {
		if err := os.Mkdir(d, 0o755); err != nil {
			return err
		}
	}
	if err := f.videoTo(filepath.Join(a, tape.VideoFile), 6.2, "540x960"); err != nil {
		return err
	}
	if err := f.copyFrom(otherTape, filepath.Join(a, tape.TapeFile)); err != nil {
		return err
	}
	if _, err := tape.Build(tape.Options{Dir: a, Commit: buildCommit}); err != nil {
		return err
	}
	for _, n := range []string{tape.VideoFile, tape.TapeFile, tape.StripFile, tape.IndexFile} {
		if err := copyFile(filepath.Join(a, n), filepath.Join(b, n)); err != nil {
			return err
		}
	}
	f.serveDir(fixTwoTapes, "", root)
	return nil
}

// buildViews は横の tape と縦の tape-phone、書き出し（play/）を持つテープを置く。viewsNoRange は Range を読まずいつも丸ごと返す。
func (f *fixtures) buildViews(name string) error {
	dir, err := f.mkdir(name)
	if err != nil {
		return err
	}
	web, err := f.mkdir(name + "-web")
	if err != nil {
		return err
	}
	raw, err := f.read(otherTape)
	if err != nil {
		return err
	}
	if err := f.videoTo(filepath.Join(dir, tape.VideoFile), 6.2, "960x540"); err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(dir, tape.TapeFile), raw, 0o644); err != nil {
		return err
	}
	if err := f.videoTo(filepath.Join(dir, tape.PhoneVideoFile), 6.2, "540x960"); err != nil {
		return err
	}
	phone, err := phoneTape(raw)
	if err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(dir, tape.PhoneTapeFile), phone, 0o644); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Join(web, "assets"), 0o755); err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(web, "index.html"), []byte("<!doctype html><title>ゲーム</title><p id=game>game</p>"), 0o644); err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(web, "assets", "classes.wasm"), []byte("wasm"), 0o644); err != nil {
		return err
	}
	if _, err := tape.Build(tape.Options{Dir: dir, Commit: buildCommit, Play: web}); err != nil {
		return err
	}
	fs := http.FileServer(http.Dir(dir))
	if name == fixViews {
		f.serve(name, "", fs)
		return nil
	}
	f.serve(name, "", http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		r.Header.Del("Range")
		fs.ServeHTTP(w, r)
	}))
	return nil
}

// phoneTape は tape の msg と objects の枠を縦の画面の物に替えた tape.json（時刻の欄はそのまま）。
func phoneTape(raw []byte) ([]byte, error) {
	var m map[string]any
	if err := json.Unmarshal(raw, &m); err != nil {
		return nil, err
	}
	m["msg"].(map[string]any)["cy"] = 0.31
	for _, o := range m["objects"].([]any) {
		o.(map[string]any)["rect"].(map[string]any)["h"] = 0.05
	}
	return json.Marshal(m)
}

// fingersPage は本物の fge-web.js を読んだ頁。起動（fgeBoot）は load の捕捉で止め、canvas の指の配線（fgeWireInput）だけを掛ける。
// canvas は CSS px と画素を 1:1 にする。
// WhyNot: 起動まで走らせない。wasm と GPU が要り、指の扱いの確かめが遅く不安定になる。
const fingersPage = `<!DOCTYPE html><html><head><style>body{margin:0}#fge-canvas{position:fixed;left:0;top:0;width:400px;height:300px}
#pad{position:fixed;left:0;top:300px;width:400px;height:100px}</style>
<script>addEventListener("load", function (e) {
  e.stopImmediatePropagation();
  fgeCanvas = document.getElementById("fge-canvas");
  fgeWireInput();
  window.fgeFingersReady = true;
}, true);</script>
<script src="fge-switches.js"></script><script src="fge-web.js"></script></head>
<body><canvas id="fge-canvas" width="400" height="300"></canvas><div id="pad"></div>
<script>
// pointer の event を作って送る（down は canvas か pad、move と up は canvas から window へ浮かぶ）。
function finger(type, id, x, y, primary, on) {
  var el = on === "pad" ? document.getElementById("pad") : fgeCanvas;
  el.dispatchEvent(new PointerEvent(type, { pointerId: id, pointerType: "touch", isPrimary: !!primary, clientX: x, clientY: y, bubbles: true, cancelable: true }));
}
// scenario は前の行の指・コマ・ラッチを捨ててから fn を流し、返した物を行の期待が読める 1 本の文字列にする。
async function scenario(fn) {
  fgeTouchForget();
  fgeBeginFrame(); fgeBeginFrame();
  fgePointer.buttons = [false, false, false];
  fgePointer.wheel = 0;
  fgeWeb.touchGestures = null;
  fgeLatch = Object.create(null);
  return JSON.stringify(await fn());
}
// frame はコマを 1 つ進めてゲームが読む値を返す。
function frame() {
  fgeBeginFrame();
  return { click: fgePointer.frameLatch[0], down: fgePointerDown(0), x: fgePointer.x, y: fgePointer.y };
}
// pick は frame() の並びから keys の欄だけを残す（行が見たい欄だけを期待に書ける）。
function pick(frames) {
  var keys = Array.prototype.slice.call(arguments, 1);
  return frames.map(function (f) { var o = {}; keys.forEach(function (k) { o[k] = f[k]; }); return o; });
}
</script></body></html>`

// buildFingers は fingersPage と、本物の fge-web.js・fge-switches.js を 1 つの origin に置く。
func (f *fixtures) buildFingers() error {
	dir, err := f.mkdir(fixFingers)
	if err != nil {
		return err
	}
	for _, name := range []string{"fge-web.js", "fge-switches.js"} {
		if err := copyFile(f.path("engine_web/js/"+name), filepath.Join(dir, name)); err != nil {
			return err
		}
	}
	if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte(fingersPage), 0o644); err != nil {
		return err
	}
	f.serveDir(fixFingers, "", dir)
	return nil
}
