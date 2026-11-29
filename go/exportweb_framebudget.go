package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"strings"
	"time"
)

// project.json の web.frameBudget と、web-check --browser が流す 1 コマの CPU の門。
// 予算は ms でなく「engine の基準の頁の何倍か」で書く: 同じ回の中で基準の頁とゲームを同じ絞りで交互に測り、p95 の比で比べる。
// WhyNot: ms で比べない — 同じ書き出しの同じ場面が、Mac の混み具合だけで 62〜136 ms と倍に揺れた。基準も同じに遅くなるので比は残る。

// webFrameBudget は web.frameBudget。Ratio はゲームの rAF の中の CPU の p95 ÷ 基準の頁の p95 の上限・CPU は測る時の絞りの倍率・
// Scenes は開く場面（頁の ? の問い合わせの字。空なら最初の場面 1 つ）・Inputs は測る間に流すキーの列（parseWebInputs の形）。
type webFrameBudget struct {
	Ratio  float64  `json:"ratio"`
	CPU    float64  `json:"cpu,omitempty"`
	Scenes []string `json:"scenes,omitempty"`
	Inputs string   `json:"inputs,omitempty"`
	Size   string   `json:"size,omitempty"`
	Settle float64  `json:"settle,omitempty"`
	Sample float64  `json:"sample,omitempty"`
	Why    string   `json:"why"`
}

// webFrameRatioDefault を超える比を書くには why が要る。CPU を 4 倍に絞ったヘッドレスの Chrome で 4 倍は、
// slapjam3_sky の段 1（Android の実機・WebGL2 で立って 30 ms）が 3.8 倍だった所から決めた（実機で 33 ms ほど）。
const webFrameRatioDefault = 4.0

const webFrameBudgetShape = `{ "ratio": 4, "cpu": 4, "scenes": ["<?の問い合わせ>"], "inputs": "<キーの列>", "why": "" }`

// resolveWebFrameBudget は project.json の web.frameBudget を読む（無ければ nil = 門に掛けない）。
func resolveWebFrameBudget(raw json.RawMessage) (*webFrameBudget, error) {
	if len(raw) == 0 || string(raw) == "null" {
		return nil, nil
	}
	var web struct {
		FrameBudget json.RawMessage `json:"frameBudget"`
	}
	if err := json.Unmarshal(raw, &web); err != nil {
		return nil, fmt.Errorf("project.json の web を読めない: %v", err)
	}
	if len(web.FrameBudget) == 0 || string(web.FrameBudget) == "null" {
		return nil, nil
	}
	var fb webFrameBudget
	dec := json.NewDecoder(bytes.NewReader(web.FrameBudget))
	// WhyNot: 書き違いを通さない — 予算が反映されないまま既定で測り、理由が分からない。
	dec.DisallowUnknownFields()
	if err := dec.Decode(&fb); err != nil {
		return nil, fmt.Errorf("project.json の web.frameBudget を読めない: %v\n  次: %s の形にする", err, webFrameBudgetShape)
	}
	fb.Why = strings.TrimSpace(fb.Why)
	if err := fb.validate("project.json の web.frameBudget"); err != nil {
		return nil, err
	}
	return &fb, nil
}

// validate は予算の決まり（比の範囲・既定を超えるなら why・絞り・入力の列・大きさ）を当てる。web-check も bundle.json の写しに同じ物を当てる。
func (fb webFrameBudget) validate(where string) error {
	if fb.Ratio <= 0 || fb.Ratio > 50 {
		return fmt.Errorf("%s の ratio %.2f が範囲の外。\n  次: 0 より大きく 50 以下にする（基準の頁の何倍まで許すか）", where, fb.Ratio)
	}
	if fb.Ratio > webFrameRatioDefault && fb.Why == "" {
		return fmt.Errorf("%s の ratio %.2f が既定の %.1f 倍より上なのに why が空。\n  次: 先に bin/fge web-perf --profile で重い関数を詰める。それでも要るなら why に理由を書く（bundle.json に写るので公開される）",
			where, fb.Ratio, webFrameRatioDefault)
	}
	if fb.CPU != 0 && (fb.CPU < 1 || fb.CPU > 20) {
		return fmt.Errorf("%s の cpu %.1f が範囲の外。\n  次: 1〜20 の倍率にする（既定 4）", where, fb.CPU)
	}
	if _, err := parseWebInputs(fb.Inputs); err != nil {
		return fmt.Errorf("%s の inputs: %v", where, err)
	}
	if fb.Size != "" {
		if _, _, ok := parseSize(fb.Size); !ok {
			return fmt.Errorf("%s の size は WxH (例 720x1280): %q", where, fb.Size)
		}
	}
	if fb.Settle < 0 || fb.Settle > 120 || fb.Sample < 0 || fb.Sample > 120 {
		return fmt.Errorf("%s の settle と sample は 0〜120 秒", where)
	}
	return nil
}

// perfOptions は 1 場面を測る web-perf の指定（既定: 1280x720・4 倍に絞る・settle 10 秒・sample 10 秒）。
func (fb webFrameBudget) perfOptions() webPerfOptions {
	o := webPerfOptions{Width: 1280, Height: 720, CPU: 4, Settle: 10 * time.Second, Sample: 10 * time.Second}
	if w, h, ok := parseSize(fb.Size); ok {
		o.Width, o.Height = w, h
	}
	if fb.CPU != 0 {
		o.CPU = fb.CPU
	}
	if fb.Settle > 0 {
		o.Settle = time.Duration(fb.Settle * float64(time.Second))
	}
	if fb.Sample > 0 {
		o.Sample = time.Duration(fb.Sample * float64(time.Second))
	}
	return o
}

func (fb webFrameBudget) scenes() []string {
	if len(fb.Scenes) == 0 {
		return []string{""}
	}
	return fb.Scenes
}

// webFrameRow は 1 場面の測り（GameP95 と、その前と後の基準の p95）。
type webFrameRow struct {
	Scene      string
	GameP95    float64
	RefP95Pair [2]float64
	Ratio      float64
}

// webFrameMeasurer は 1 つの頁を測る口（テストは Chrome を起こさない偽物を渡す）。scene が refScene なら基準の頁。
type webFrameMeasurer func(scene string, o webPerfOptions, inputs webInputSeq) (float64, error)

const refScene = "\x00ref"

// measureWebFrameBudget は 基準・場面 1・基準・場面 2・…・基準 の順に測り、場面ごとに前後の基準の平均との比を出す。
// WhyNot: 基準を最初に 1 回だけ測らない — 混み具合は数十秒で替わり、離れた基準と比べると比も ms と同じに揺れる。
func measureWebFrameBudget(fb webFrameBudget, measure webFrameMeasurer) ([]webFrameRow, error) {
	o := fb.perfOptions()
	inputs, err := parseWebInputs(fb.Inputs)
	if err != nil {
		return nil, err
	}
	before, err := measure(refScene, o, webInputSeq{Loop: -1})
	if err != nil {
		return nil, fmt.Errorf("基準の頁: %v", err)
	}
	var rows []webFrameRow
	for _, scene := range fb.scenes() {
		game, err := measure(scene, o, inputs)
		if err != nil {
			return rows, fmt.Errorf("場面 %q: %v", scene, err)
		}
		after, err := measure(refScene, o, webInputSeq{Loop: -1})
		if err != nil {
			return rows, fmt.Errorf("基準の頁: %v", err)
		}
		row := webFrameRow{Scene: scene, GameP95: game, RefP95Pair: [2]float64{before, after}}
		if base := (before + after) / 2; base > 0 {
			row.Ratio = game / base
		}
		rows = append(rows, row)
		before = after
	}
	return rows, nil
}

// chromeWebFrameMeasurer は書き出したフォルダ dir と基準の頁を Chrome で測る口。close で配る口を閉じる。
func chromeWebFrameMeasurer(dir string) (webFrameMeasurer, func(), error) {
	ref, err := openWebPerfRef()
	if err != nil {
		return nil, nil, err
	}
	measure := func(scene string, o webPerfOptions, inputs webInputSeq) (float64, error) {
		var run webPerfRun
		var err error
		if scene == refScene {
			run, err = ref.measure(o)
		} else {
			url, stop, serr := webPerfServe(dir, scene)
			if serr != nil {
				return 0, serr
			}
			defer stop()
			run, err = measureWebPerf(url, o, inputs, "")
		}
		if err != nil {
			return 0, err
		}
		if run.Stats.CPUP95 == nil {
			return 0, fmt.Errorf("rAF が 1 コマも回らなかった")
		}
		return *run.Stats.CPUP95, nil
	}
	return measure, ref.close, nil
}

// webFrameGateRed は測った行のうち予算を超えた物の赤の行（無ければ空）。
func webFrameGateRed(fb webFrameBudget, rows []webFrameRow) []string {
	var red []string
	for _, r := range rows {
		if r.Ratio > fb.Ratio {
			red = append(red, fmt.Sprintf("1 コマの CPU（%s・p95）が基準の頁の %.2f 倍で、web.frameBudget の %.2f 倍を超えた（場面 %s）— bin/fge web-perf --profile で重い関数を見る",
				fb.label(), r.Ratio, fb.Ratio, sceneLabel(r.Scene)))
		}
	}
	return red
}

func (fb webFrameBudget) label() string {
	o := fb.perfOptions()
	s := fmt.Sprintf("CPU を %.0f 倍に絞る", o.CPU)
	if fb.Inputs != "" {
		s += "・入力 " + fb.Inputs
	}
	return s
}

func sceneLabel(scene string) string {
	if scene == "" {
		return "最初の場面"
	}
	return "?" + scene
}

// writeWebFrameRows は場面ごとの測りの表を書く。
func writeWebFrameRows(w io.Writer, fb webFrameBudget, rows []webFrameRow, took time.Duration) {
	fmt.Fprintf(w, "web-check: 1 コマの CPU（%s・p95・基準の頁との比）予算 %.2f 倍・%.0f 秒\n", fb.label(), fb.Ratio, took.Seconds())
	for _, r := range rows {
		fmt.Fprintf(w, "  %-16s ゲーム %6.1f ms ÷ 基準 %5.1f / %5.1f ms = %.2f 倍\n", sceneLabel(r.Scene), r.GameP95, r.RefP95Pair[0], r.RefP95Pair[1], r.Ratio)
	}
}
