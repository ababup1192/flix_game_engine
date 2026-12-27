package main

import (
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/fontbake"
	"github.com/ababup1192/flix_game_engine/go/internal/fontgate"
)

const exportWebUsage = `使い方: fge export-web <ゲームのフォルダ> [--out <dir>] [--check] [--id <名前>] [--font-atlas-dir <dir>]
                       [--work <dir>] [--engine <dir>] [--keep-work] [--no-browser-check] [--reuse] [--show-leaks]
                       [--apply-deferred] [--draft] [--telemetry] [--font-atlas-scale <倍率>] [--record-shaders]
  ゲームをブラウザ版（TeaVM の WASM GC）へ書き出す。出力の既定は <ゲーム>/build/web。
  --check           作業フォルダで flix check だけ流す（web/WebMain.flix の型検査）
  --record-shaders  3D ゲームのテストを先に流し、TestShaderVariants で web/shader-variants.json に不足分を追記する（--check と併用可）
  --id              bundle.json の id（既定はゲームのフォルダの名前）
  --font-atlas-dir  <dir>/<フォントの名前>.fontatlas を使う（無ければ font-bake で作る）
  --work            作業フォルダ（既定 <ゲーム>/build/web-export）。中の project/ にゲームを写して組む
  --engine          engine の根（既定は bin/fge-go の置き場から引く）
  --keep-work       終わった後も作業フォルダの project/ を残す
  --no-browser-check  最後の「ヘッドレスの Chrome で頁を開き、wasm を読んで数コマ回せるか」を飛ばす
  --reuse           書き出しの中身を決める物（写すゲームの全部・engine の束と jar・この bin/fge・変換の道具）の指紋が
                    前の書き出しと同じで、書き出し先がその時のままなら組まずに使い回す（指紋は作業フォルダの export.inputs）
  --apply-deferred  最後の確かめでタイトルの 120 コマ（2 秒）に使わなかった起動の素材（後回しの候補）を、project.json の
                    web.deferred・web.deferredFonts の後ろへ足す（無ければ候補を出すだけ。--reuse でも組み直す）
  --draft           門（遊べるまでの予算・4G のタイトル）が赤でも書き出し、bundle.json に draft のマーカーを付ける（web-check が拒むので公開できない。
                    緑なら旗無しと同じ物）。旗無しで赤なら、次に打つ手を出して書き出し先を消す
  --font-atlas-scale <倍率>  project.json の web.compress.fontAtlasScale を、この書き出しだけ差し替える（1 で縮めない。PC の絵と字の画素を比べる門用）
  --telemetry       実機で測る版: 作業フォルダに写した WebMain の WebLayer.devTools() か App.DevTools.none() を WebLayer.devToolsTelemetry() に書き換えて組み
                    （ゲームのフォルダのファイルは触らない）、頁に fge-telemetry.js を入れる。Service Worker は切り、--draft を含み、draft のマーカーを付ける
                    （出す版ではない・web-check が拒む）。出力の既定は <ゲーム>/build/web-telemetry。受け手は bin/fge web-serve（docs/live-device.md）
  --show-leaks      作業フォルダかホームのパスが jar か wasm に残って止まった時、残った字を手元の画面に出す（既定は件数と場所だけ）
  環境変数: FLIX_GE_TEAVM_DIR（TeaVM の jar のフォルダ。無ければ Maven から取る）・JAVA・FLIX_JAR・
            FGE_CHROME（確かめに使う Chrome）・FLIX_GE_WEB_CHECK_WAIT（確かめで待つ秒・既定 90）
  終わりの番号: 0 書き出せた / 1 組み立てか TeaVM か素材かブラウザでの読み込みで失敗 / 2 呼び方の誤りか下ごしらえが無い`

func init() {
	register("export-web", "ゲームをブラウザ版（TeaVM の WASM GC）へ書き出す。export-web --help", cmdExportWeb)
}

type exportWebOptions struct {
	Game, Out, Work, Engine, ID, FontAtlasDir, GameURL string
	Check, KeepWork, NoBrowserCheck, Reuse             bool
	ShowLeaks, ApplyDeferred, Draft                    bool
	Telemetry, LiveDemo, RecordShaders                 bool
	FontAtlasScale                                     float64 // 0 = project.json の値
}

func cmdExportWeb(out, errOut *strings.Builder, rest []string, _ bool) int {
	opts, err := parseExportWebArgs(rest)
	if err != nil {
		if errors.Is(err, errCommandHelp) {
			fmt.Fprintln(out, exportWebUsage)
			return 0
		}
		fmt.Fprintf(errOut, "fge export-web: %v\n%s\n", err, exportWebUsage)
		return 2
	}
	return runExportWeb(out, errOut, opts)
}

// errCommandHelp は --help を読んだ時の値（呼び手は使い方を出して 0 で終える）。
var errCommandHelp = errors.New("help")

func parseExportWebArgs(args []string) (exportWebOptions, error) {
	var o exportWebOptions
	value := map[string]*string{
		"--out": &o.Out, "--work": &o.Work, "--engine": &o.Engine, "--id": &o.ID, "--font-atlas-dir": &o.FontAtlasDir, "--game-url": &o.GameURL,
	}
	for i := 0; i < len(args); i++ {
		a := args[i]
		if a == "--help" || a == "-h" {
			return o, errCommandHelp
		}
		if a == "--check" {
			o.Check = true
			continue
		}
		if a == "--record-shaders" {
			o.RecordShaders = true
			continue
		}
		if a == "--keep-work" {
			o.KeepWork = true
			continue
		}
		if a == "--no-browser-check" {
			o.NoBrowserCheck = true
			continue
		}
		if a == "--reuse" {
			o.Reuse = true
			continue
		}
		if a == "--show-leaks" {
			o.ShowLeaks = true
			continue
		}
		if a == "--apply-deferred" {
			o.ApplyDeferred = true
			continue
		}
		if a == "--draft" {
			o.Draft = true
			continue
		}
		if a == "--telemetry" {
			o.Telemetry = true
			// WhyNot: --draft と別に頼ませない — telemetry の wasm は +11% で起動の予算が赤になり得る。測る版は赤でも書き出し先を消さない。
			o.Draft = true
			continue
		}
		if a == "--with-live-editor" {
			o.LiveDemo = true
			continue
		}
		if name, val, hasEq := strings.Cut(a, "="); name == "--font-atlas-scale" {
			if !hasEq {
				if i+1 >= len(args) {
					return o, fmt.Errorf("%s には値が要る", name)
				}
				i++
				val = args[i]
			}
			f, err := strconv.ParseFloat(val, 64)
			if err != nil || f < fontbake.MinDownscale || f > 1 {
				return o, fmt.Errorf("%s は %g〜1 の数: %q", name, fontbake.MinDownscale, val)
			}
			o.FontAtlasScale = f
			continue
		}
		if a == "--json" {
			continue
		}
		name, val, hasEq := strings.Cut(a, "=")
		if dst, ok := value[name]; ok {
			if !hasEq {
				if i+1 >= len(args) {
					return o, fmt.Errorf("%s には値が要る", name)
				}
				i++
				val = args[i]
			}
			*dst = val
			continue
		}
		if strings.HasPrefix(a, "--") {
			return o, fmt.Errorf("知らない引数: %s", a)
		}
		if o.Game != "" {
			return o, fmt.Errorf("ゲームのフォルダは 1 つだけ: %s と %s", o.Game, a)
		}
		o.Game = a
	}
	if o.Game == "" {
		return o, errors.New("ゲームのフォルダを渡してください")
	}
	if o.ApplyDeferred && (o.NoBrowserCheck || o.Check) {
		return o, errors.New("--apply-deferred は最後のブラウザの確かめで候補を出すので、--no-browser-check・--check とは一緒に使えない")
	}
	return o, nil
}

// exportWebLog は長い手順の途中の様子。out（最後にまとめて出る）ではなく、その場で stderr へ出す。
var exportWebLog io.Writer = os.Stderr

func ewLogf(format string, a ...any) { fmt.Fprintf(exportWebLog, "[export-web] "+format+"\n", a...) }

func runExportWeb(out, errOut *strings.Builder, o exportWebOptions) int {
	code, fail := exportWeb(out, errOut, o)
	if fail != nil {
		return reportExportFailure(errOut, fail)
	}
	return code
}

// reportExportFailure は止まった段の字を errOut へ書き、消すと決めた書き出し先を消して終わりの番号を返す。
func reportExportFailure(errOut *strings.Builder, f *exportFailure) int {
	if f.discard != "" {
		os.RemoveAll(f.discard)
	}
	errOut.WriteString(f.text)
	return f.code
}

// exportWeb は書き出しの段を順に流す。
func exportWeb(out, errOut *strings.Builder, o exportWebOptions) (int, *exportFailure) {
	if msg := exportFontStop(o); msg != "" {
		return 0, exportFail(1, fmt.Errorf("%s", msg))
	}
	c, fail := loadExportConfig(o)
	if fail != nil {
		return 0, fail
	}
	p := c.Paths
	fingerprint := ""
	// WhyNot: --apply-deferred で使い回さない — 候補は書き出しの最後のブラウザの確かめで出すので、使い回すと出せない。
	if o.Reuse && !hasLicensedAudio(c.Project.Sounds) && !o.Check && !o.ApplyDeferred {
		var reused bool
		if fingerprint, reused, fail = reuseExport(out, o, c); fail != nil || reused {
			return 0, fail
		}
	}
	if p.FullWebEntry != "" {
		ewLogf("① ゲームを %s へ写す（engine_full_web %s・置き場 %s）", p.Project, p.Version, filepath.Base(p.FullWebEntry))
	} else {
		ewLogf("① ゲームを %s へ写す（engine_full_web %s・置き場が無いので build/engine_full_web を直に読む。make sync-engine-full-web で置き場に入る）", p.Project, p.Version)
	}
	if err := prepareExportProject(p, c.WebGL2Only); err != nil {
		return 0, exportFail(2, err)
	}
	if o.Telemetry {
		if err := useTelemetryEntry(p); err != nil {
			return 0, exportFail(2, err)
		}
	} else if o.LiveDemo {
		if err := useLiveDemoEntry(p); err != nil {
			return 0, exportFail(2, err)
		}
	}
	if o.Check {
		return runExportCheck(out, o, c)
	}
	ewLogf("①' 式で書いた shader.json を木の JSON に開く")
	if c.ShaderTrees, fail = openShaderTrees(c); fail != nil {
		return 0, fail
	}
	if len(c.ShaderTrees) > 0 {
		c.Compress.DataImages = loadWebShaderTexturesWith(p.Game, c.ShaderTrees, c.Project)
	}
	wasm, fail := buildWasm(o, c)
	if fail != nil {
		return 0, fail
	}
	a, fail := assembleWebBundle(o, c)
	if fail != nil {
		return 0, fail
	}
	if err := copyFontLicenses(p.Game, p.Out); err != nil {
		return 0, exportFail(1, err)
	}
	hash, fail := writeExportPage(c, &a, wasm)
	if fail != nil {
		return 0, fail
	}
	bc, fail := runExportBrowserChecks(o, c, &a.Bundle)
	if fail != nil {
		return 0, fail
	}
	if o.LiveDemo {
		if err := writeLiveDemoAssets(o, c); err != nil {
			return 0, exportFail(1, err)
		}
	}
	return finishExport(out, errOut, o, c, &a, wasm, bc, hash, fingerprint)
}

// reuseExport は --reuse の時、前の書き出しと入力の指紋が同じなら門だけ掛け直して使い回す（reused）。
// 組み直す時は、最後に残す指紋を返す。
func reuseExport(out *strings.Builder, o exportWebOptions, c exportConfig) (string, bool, *exportFailure) {
	p := c.Paths
	fingerprint, err := exportInputsFingerprint(p, o, c.ID, findWebEncoders(p.Engine, c.Compress))
	if err != nil {
		return "", false, exportFailf(2, "fge export-web: 指紋を作れない: %v\n", err)
	}
	if !canReuseExport(p, fingerprint) {
		// WhyNot: 前の指紋を残したまま組まない — 途中で止まると、半端な書き出し先を前の指紋が「同じ」と言う。
		os.Remove(exportReuseStamp(p))
		return fingerprint, false, nil
	}
	version, _ := os.ReadFile(filepath.Join(p.Out, "version.txt"))
	fmt.Fprintf(out, "export-web: %s（版 %s・前と同じ入力なので使い回した）\n", p.Out, strings.TrimSpace(string(version)))
	// WhyNot: 使い回す時に門を飛ばさない — 赤のまま書き出した物を緑の終わりの番号で返すと、写す手順がそのまま配る。
	r, err := runWebCheck(p.Out, false, webMeasureConditions{})
	if err != nil {
		return "", true, exportFailf(1, "fge export-web: 使い回す書き出しを読めない: %v\n", err)
	}
	var w strings.Builder
	writeWebCheck(&w, r)
	out.WriteString(w.String())
	switch exportVerdictOf(!r.Gate.green(), o.Draft, c.Budget) {
	case exportStop:
		return "", true, exportFailf(1, "fge export-web: 門が赤なので書き出し先 %s を消した（作業中に開くだけなら --draft）\n", p.Out).discarding(p.Out)
	case exportMigrating:
		fmt.Fprintln(out, "  ★ 上の「止める」は公開の道（web-check）での扱い。web.startupBudget を書いていないので、移行の間は手元の書き出しを止めない（手で写す前に bin/fge web-check）")
	}
	return "", true, nil
}

// finishExport は確かめの結果を束に書き足して門に掛け、表と後回しの候補を書く。門が赤で止める時は書き出し先を消して 1。
func finishExport(out, errOut *strings.Builder, o exportWebOptions, c exportConfig, a *exportAssembly, w wasmBuild,
	bc exportBrowserChecks, hash, fingerprint string) (int, *exportFailure) {
	p, b := c.Paths, &a.Bundle
	checks := bc.Checks
	b.Checks = &checks
	g := exportGateOf(newWebSizeTable(p.Out), b, c.Budget)
	v := exportVerdictOf(!g.green(), o.Draft, c.Budget)
	// WhyNot: telemetry の書き出しは門が緑でも draft の印を付ける — 出す版ではなく、web-check が拒んで公開の道へ載せない。
	if c.Shaders.Missing || o.Telemetry {
		b.Draft, b.DraftReasons = true, draftReasonsWith(nil, c.Shaders, o.Telemetry)
	}
	if v == exportDraft {
		b.Draft, b.DraftReasons = true, draftReasonsWith(g.Red, c.Shaders, o.Telemetry)
	}
	fonts := fontDraftReasons(p.Game)
	if len(fonts) > 0 {
		b.Draft, b.DraftReasons = true, append(b.DraftReasons, fonts...)
	}
	var err error
	// WhyNot: 確かめの結果を書き出し先の外（report）に置かない — gh-pages の根や play/ に写したフォルダを web-check が Chrome 無しで読めなくなる。
	if v != exportStop {
		if hash, err = writeWebPageMeta(p, *b, w.TeavmCore); err != nil {
			return 0, exportFail(1, err)
		}
		// WhyNot: 書き直す前の判定のまま終えない — bundle.json が checks の分だけ大きくなり、境目の束は web-check で赤になる。
		after := exportGateOf(newWebSizeTable(p.Out), b, c.Budget)
		if g.green() && !after.green() {
			after.Advice = g.Advice
			g = after
			v = exportVerdictOf(true, o.Draft, c.Budget)
			if v == exportDraft {
				b.Draft, b.DraftReasons = true, append(draftReasonsWith(g.Red, c.Shaders, o.Telemetry), fonts...)
				if hash, err = writeWebPageMeta(p, *b, w.TeavmCore); err != nil {
					return 0, exportFail(1, err)
				}
			}
		}
	}
	sizes := newWebSizeTable(p.Out)
	suggestion := suggestTitleDeferred(sizes, b, c, bc.Used)
	if advice := webCandidateAdvice(suggestion); advice != "" {
		g.Advice = append([]string{advice}, g.Advice...)
	}
	cleanupExportWork(p, o.KeepWork)
	if fingerprint != "" && v != exportStop {
		if err := os.WriteFile(exportReuseStamp(p), []byte(exportReuseLine(fingerprint, p.Out, hash)), 0o644); err != nil {
			ewLogf("知らせ: 指紋を残せない（次の --reuse も組み直す）: %v", err)
		}
	}

	if v == exportStop {
		fmt.Fprintf(out, "export-web: %s（版 %s・門が赤なので最後に消す）\n", p.Out, hash)
	} else {
		fmt.Fprintf(out, "export-web: %s（版 %s）\n", p.Out, hash)
	}
	writeExportSizes(out, sizes, *b, a.Atlases, a.Report, c.Strip)
	writeWebMissingTitleTo(out, bc.Missing)
	var tw strings.Builder
	tapSkipped := ""
	if bc.Tap == nil {
		tapSkipped = checks.TapSkippedWhy
	}
	writeWebTapMeasure(&tw, bc.Tap, tapSkipped)
	writeWebGateSummary(&tw, g, v)
	out.WriteString(tw.String())
	titleCode := writeTitleAssets(out, errOut, o, p, suggestion, bc.Used)
	if v == exportStop {
		// WhyNot: 赤の書き出し先を残さない — 手で gh-pages の根へ写す道は web-check を通らず、そのまま配られる。
		return 0, exportFailf(1, "%s", exportStopText(p.Out, g)).discarding(p.Out)
	}
	return titleCode, nil
}

// exportGateOf は書き出しの門（webGateOf に、書き出しの確かめの結果の赤を足した物）。
func exportGateOf(sizes *webSizeTable, b *webBundle, budget webStartupBudget) webGate {
	g := webGateOf(sizes, b, budget)
	g.Red = append(g.Red, webChecksRed(b)...)
	return g
}

// exportStopText は門が赤で止めた時に errOut へ書く字（赤の行・次に打つ手・--draft の案内）。
func exportStopText(out string, g webGate) string {
	var w strings.Builder
	fmt.Fprintf(&w, "fge export-web: 門が赤なので書き出し先 %s を消した。\n", out)
	for _, red := range g.Red {
		fmt.Fprintf(&w, "  止めた: %s\n", red)
	}
	writeWebGateAdvice(&w, g.Advice, "")
	w.WriteString("  作業中に開くだけなら --draft（web-check が拒む draft のマーカーが付く）\n")
	return w.String()
}

// draftReasonsOf は draft の理由（門の赤 red と、記録の無い 3D のシェーダー）。
func draftReasonsOf(red []string, shaders shaderBakePlan) []string {
	return draftReasonsWith(red, shaders, false)
}

// draftReasonsWith は draftReasonsOf に、telemetry の書き出し（bin/fge export-web --telemetry）の理由を足せる形。
func draftReasonsWith(red []string, shaders shaderBakePlan, telemetry bool) []string {
	reasons := append([]string{}, red...)
	if shaders.Missing {
		reasons = append(reasons, shaderVariantsMissingReason)
	}
	if telemetry {
		reasons = append(reasons, telemetryDraftReason)
	}
	return reasons
}

// copyFontLicenses は書体のライセンス文を書き出し先の licenses/ へ置く（書体は字の絵にして配るので、文は別に付ける）。
func copyFontLicenses(game, out string) error {
	for _, rel := range fontgate.Licenses(game) {
		b, err := os.ReadFile(filepath.Join(game, filepath.FromSlash(rel)))
		if err != nil {
			return fmt.Errorf("書体のライセンス文を読めない: %w", err)
		}
		dir := filepath.Join(out, "licenses")
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return err
		}
		name := filepath.Base(filepath.Dir(filepath.FromSlash(rel))) + "-" + filepath.Base(filepath.FromSlash(rel))
		if err := os.WriteFile(filepath.Join(dir, name), b, 0o644); err != nil {
			return err
		}
	}
	return nil
}

// exportFontStop は書体のせいで書き出しを始めない時の字。仮の書体は、公開できない束（--draft・--telemetry・実演）なら通す。
func exportFontStop(o exportWebOptions) string {
	if o.Check {
		return ""
	}
	r := fontgate.Check(o.Game)
	unpublishable := o.Draft || o.Telemetry || o.LiveDemo
	if r.State == fontgate.Provisional && len(r.NoLicense) == 0 && unpublishable {
		return ""
	}
	return r.Message(true)
}

// fontDraftReasons は書体のせいで束に draft のマーカーを付ける理由。
func fontDraftReasons(game string) []string {
	if fontgate.Check(game).State == fontgate.Provisional {
		return []string{fontgate.ProvisionalLabel + "（選び直すまで公開できない）"}
	}
	return nil
}
