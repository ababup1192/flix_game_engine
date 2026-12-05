package tape

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// 縦（スマホ）と横（PC）の 2 本の動画と、頁の隣に置くブラウザ版（はじめから遊ぶ）。

// writeViews は dir に横の tape.json と 960×540 の動画、phone が非 nil なら縦の tape-phone.json と 540×960 の動画を書く。
func writeViews(t *testing.T, dir string, tape []byte, phone []byte) {
	t.Helper()
	makeVideoSized(t, filepath.Join(dir, VideoFile), 6.2, "960x540")
	writeFile(t, filepath.Join(dir, TapeFile), string(tape))
	if phone != nil {
		makeVideoSized(t, filepath.Join(dir, PhoneVideoFile), 6.2, "540x960")
		writeFile(t, filepath.Join(dir, PhoneTapeFile), string(phone))
	}
}

// phoneTape は tape の msg と objects の枠を縦の画面の物に替えた tape.json（時刻の欄はそのまま）。
func phoneTape(t *testing.T, tape []byte, edit func(m map[string]any)) []byte {
	t.Helper()
	var m map[string]any
	if err := json.Unmarshal(tape, &m); err != nil {
		t.Fatal(err)
	}
	m["msg"].(map[string]any)["cy"] = 0.31
	for _, o := range m["objects"].([]any) {
		o.(map[string]any)["rect"].(map[string]any)["h"] = 0.05
	}
	if edit != nil {
		edit(m)
	}
	out, err := json.Marshal(m)
	if err != nil {
		t.Fatal(err)
	}
	return out
}

func pageTAPE(t *testing.T, dir string) map[string]json.RawMessage {
	t.Helper()
	page := string(readFile(t, filepath.Join(dir, IndexFile)))
	i, j := tapeLiteral(t, page, "const TAPE = ", ";\n")
	var m map[string]json.RawMessage
	if err := json.Unmarshal([]byte(strings.TrimSuffix(strings.TrimPrefix(page[i:j], "const TAPE = "), ";\n")), &m); err != nil {
		t.Fatal(err)
	}
	return m
}

func TestBuildPutsPhoneViewIntoViews(t *testing.T) {
	dir := t.TempDir()
	tape := readFile(t, otherPath)
	writeViews(t, dir, tape, phoneTape(t, tape, nil))
	if _, err := Build(Options{Dir: dir, Commit: "abc1234"}); err != nil {
		t.Fatal(err)
	}
	var views map[string]struct {
		Video string `json:"video"`
		Strip Strip  `json:"strip"`
		Msg   struct {
			Cy float64 `json:"cy"`
		} `json:"msg"`
	}
	if err := json.Unmarshal(pageTAPE(t, dir)["views"], &views); err != nil {
		t.Fatal(err)
	}
	got := views["phone"]
	if got.Video != PhoneVideoFile || got.Strip.File != PhoneStripFile || got.Strip.Count != 13 || got.Msg.Cy != 0.31 {
		t.Fatalf("views.phone: %+v", got)
	}
}

func TestBuildWritesPhoneStrip(t *testing.T) {
	dir := t.TempDir()
	tape := readFile(t, otherPath)
	writeViews(t, dir, tape, phoneTape(t, tape, nil))
	if _, err := Build(Options{Dir: dir, Commit: "abc1234"}); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(dir, PhoneStripFile)); err != nil {
		t.Fatal(err)
	}
}

func TestBuildWithoutPhoneTapeHasNoViews(t *testing.T) {
	dir := t.TempDir()
	writeViews(t, dir, readFile(t, otherPath), nil)
	if _, err := Build(Options{Dir: dir, Commit: "abc1234"}); err != nil {
		t.Fatal(err)
	}
	if _, ok := pageTAPE(t, dir)["views"]; ok {
		t.Fatal("縦の分が無いのに views がある")
	}
}

func TestBuildStopsWhenPhoneTimelineDiffers(t *testing.T) {
	dir := t.TempDir()
	tape := readFile(t, otherPath)
	writeViews(t, dir, tape, phoneTape(t, tape, func(m map[string]any) {
		tl := m["timeline"].([]any)
		tl[len(tl)-1].([]any)[0] = 5.9
	}))
	if _, err := Build(Options{Dir: dir, Commit: "abc1234"}); err == nil || !strings.Contains(err.Error(), `"timeline"`) {
		t.Fatalf("時刻の違う縦の分を通した: %v", err)
	}
}

func TestBuildStopsWhenPhoneVideoIsMissing(t *testing.T) {
	dir := t.TempDir()
	tape := readFile(t, otherPath)
	writeViews(t, dir, tape, nil)
	writeFile(t, filepath.Join(dir, PhoneTapeFile), string(phoneTape(t, tape, nil)))
	if _, err := Build(Options{Dir: dir, Commit: "abc1234"}); err == nil || !strings.Contains(err.Error(), PhoneVideoFile) {
		t.Fatalf("縦の動画が無いのに通した: %v", err)
	}
}

// writeExport は dir にブラウザ版の書き出しに見立てた index.html と wasm を書く。
func writeExport(t *testing.T, dir, wasm string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Join(dir, "assets"), 0o755); err != nil {
		t.Fatal(err)
	}
	writeFile(t, filepath.Join(dir, "index.html"), "<!doctype html><title>ゲーム</title><p id=game>game</p>")
	writeFile(t, filepath.Join(dir, "assets", "classes.wasm"), wasm)
}

func TestBuildCopiesPlayAndSetsStart(t *testing.T) {
	dir, web := t.TempDir(), t.TempDir()
	writeViews(t, dir, readFile(t, otherPath), nil)
	writeExport(t, web, "wasm")
	if _, err := Build(Options{Dir: dir, Commit: "abc1234", Play: web}); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(dir, PlayDir, "assets", "classes.wasm")); err != nil {
		t.Fatal(err)
	}
	if got := string(pageTAPE(t, dir)["start"]); got != `"play/index.html"` {
		t.Fatalf("start: %s", got)
	}
}

func redPlayCheck(string) (bool, string) { return false, "予算を超えた" }

func TestBuildSkipsPlayWhenCheckIsRed(t *testing.T) {
	dir, web := t.TempDir(), t.TempDir()
	writeViews(t, dir, readFile(t, otherPath), nil)
	writeExport(t, web, "wasm")
	writeFile(t, filepath.Join(web, "bundle.json"), "{}")
	if _, err := Build(Options{Dir: dir, Commit: "abc1234", Play: web, PlayCheck: redPlayCheck}); err != nil {
		t.Fatal(err)
	}
	if _, ok := pageTAPE(t, dir)["start"]; ok {
		t.Fatal("門が赤の書き出しを play/ に置いた")
	}
}

func TestBuildRemovesStalePlayWhenCheckIsRed(t *testing.T) {
	dir := t.TempDir()
	writeViews(t, dir, readFile(t, otherPath), nil)
	writeExport(t, filepath.Join(dir, PlayDir), "wasm")
	writeFile(t, filepath.Join(dir, PlayDir, "bundle.json"), "{}")
	if _, err := Build(Options{Dir: dir, Commit: "abc1234", PlayCheck: redPlayCheck}); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(dir, PlayDir)); !os.IsNotExist(err) {
		t.Fatalf("門が赤の前の play/ が残った: %v", err)
	}
}

func TestBuildRefusesPlayWithoutBundleWhenChecked(t *testing.T) {
	dir, web := t.TempDir(), t.TempDir()
	writeViews(t, dir, readFile(t, otherPath), nil)
	writeExport(t, web, "wasm")
	if _, err := Build(Options{Dir: dir, Commit: "abc1234", Play: web, PlayCheck: redPlayCheck}); err == nil || !strings.Contains(err.Error(), "bundle.json") {
		t.Fatalf("bundle.json の無い --play は書き出しでないと止めるはず: %v", err)
	}
}

func TestBuildKeepsHandPlacedPlayWithoutBundle(t *testing.T) {
	dir := t.TempDir()
	writeViews(t, dir, readFile(t, otherPath), nil)
	writeExport(t, filepath.Join(dir, PlayDir), "wasm")
	if _, err := Build(Options{Dir: dir, Commit: "abc1234", PlayCheck: redPlayCheck}); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(dir, PlayDir, "index.html")); err != nil {
		t.Fatalf("bundle.json の無い play/（人が置いた物）は消さないはず: %v", err)
	}
	if _, ok := pageTAPE(t, dir)["start"]; ok {
		t.Fatal("書き出しでない play/ に start を付けた")
	}
}

func TestBuildWithoutPlayHasNoStart(t *testing.T) {
	dir := t.TempDir()
	writeViews(t, dir, readFile(t, otherPath), nil)
	if _, err := Build(Options{Dir: dir, Commit: "abc1234"}); err != nil {
		t.Fatal(err)
	}
	if _, ok := pageTAPE(t, dir)["start"]; ok {
		t.Fatal("書き出しが無いのに start がある")
	}
}

func TestBuildRefusesPlayWithHomePath(t *testing.T) {
	home, err := os.UserHomeDir()
	if err != nil {
		t.Skip(err)
	}
	dir, web := t.TempDir(), t.TempDir()
	writeViews(t, dir, readFile(t, otherPath), nil)
	writeExport(t, web, "src="+home+"/game/src/Main.flix")
	if _, err := Build(Options{Dir: dir, Commit: "abc1234", Play: web}); err == nil || !strings.Contains(err.Error(), "ホームのパス") {
		t.Fatalf("ホームのパス入りの書き出しを通した: %v", err)
	}
}

func TestParseArgsTakesPlay(t *testing.T) {
	opt, err := parseArgs([]string{"--dir", "d", "--play", "w"})
	if err != nil || opt.Play != "w" {
		t.Fatalf("%+v %v", opt, err)
	}
}

func TestCopyTapeCopiesPhoneAndPlay(t *testing.T) {
	src, web, dst := t.TempDir(), t.TempDir(), filepath.Join(t.TempDir(), "out")
	tape := readFile(t, otherPath)
	writeViews(t, src, tape, phoneTape(t, tape, nil))
	writeExport(t, web, "wasm")
	if _, err := Build(Options{Dir: src, Commit: "abc1234", Play: web}); err != nil {
		t.Fatal(err)
	}
	if err := copyTape(src, dst, nil); err != nil {
		t.Fatal(err)
	}
	for _, f := range []string{PhoneVideoFile, PhoneStripFile, filepath.Join(PlayDir, "index.html"), filepath.Join(PlayDir, "assets", "classes.wasm")} {
		if _, err := os.Stat(filepath.Join(dst, f)); err != nil {
			t.Errorf("置き場に %s が無い", f)
		}
	}
}
