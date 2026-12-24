// Package bgm は、ゲームの BGM がそのゲームのために作った曲かを確かめる。
//
// 曲ごとに「使う場面とイメージ」を bgm-plan.json に残させ、スターターの曲がそのまま残っていれば止める。
package bgm

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"unicode/utf8"

	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
	"github.com/ababup1192/flix_game_engine/go/internal/snd"
	"github.com/ababup1192/flix_game_engine/go/internal/visualfloor"
)

// PlanFile は曲の計画の置き場（ゲームの直下。コミットに含める）。
const PlanFile = "bgm-plan.json"

const (
	windows      = 64
	minBrief     = 12 // イメージの文の下限（文字数）。曲名だけの記入を通さない
	levelSlack   = 0.03
	crossSlack   = 0.04
	matchedShare = 0.9
)

// NextStep は止めた時に出す直し方。
const NextStep = "bin/fge guide BGM の手順で曲を作り、bin/fge bgm plan 曲名=\"使う場面とイメージ\" を打つ（BGM を使わない作品は bin/fge bgm plan none=\"理由\"）"

// Song は project.json の sounds にある BGM。
type Song struct {
	Name    string `json:"name"`
	Path    string `json:"path"`
	Looping bool   `json:"looping"`
}

type plan struct {
	Version int               `json:"version"`
	Songs   map[string]string `json:"songs,omitempty"`
	None    string            `json:"none,omitempty"`
}

// Profile は曲の指紋。長さを等分した窓ごとの音量（最大を 1 とする）と、波が 0 をまたぐ割合。
//
// WhyNot: ファイルのハッシュで比べない。音量を変えて書き出し直した同じ曲や、CPU による ±1 の丸めの差で別の曲に見える。
type Profile struct {
	Name    string    `json:"name"`
	Seconds float64   `json:"seconds"`
	Level   []float64 `json:"level"`
	Cross   []float64 `json:"cross"`
}

//go:embed starter_songs.json
var starterJSON []byte

func starterSongs() ([]Profile, error) {
	var ps []Profile
	err := json.Unmarshal(starterJSON, &ps)
	return ps, err
}

// ProfileOf は WAV の中身から指紋を作る。
func ProfileOf(name string, data []byte) (Profile, error) {
	c, err := snd.DecodeWAV(data)
	if err != nil {
		return Profile{}, err
	}
	n := c.Frames()
	if n < windows || c.Rate <= 0 {
		return Profile{}, fmt.Errorf("短すぎて曲として読めない")
	}
	mono := make([]float64, n)
	for _, ch := range c.Chans {
		for i, v := range ch {
			mono[i] += v / float64(len(c.Chans))
		}
	}
	p := Profile{Name: name, Seconds: round(float64(n)/float64(c.Rate), 3), Level: make([]float64, windows), Cross: make([]float64, windows)}
	peak := 0.0
	for w := range windows {
		part := mono[n*w/windows : n*(w+1)/windows]
		sum, cross := 0.0, 0
		for i, v := range part {
			sum += v * v
			if i > 0 && (v < 0) != (part[i-1] < 0) {
				cross++
			}
		}
		p.Level[w] = math.Sqrt(sum / float64(len(part)))
		p.Cross[w] = round(float64(cross)/float64(len(part)), 5)
		peak = max(peak, p.Level[w])
	}
	if peak < 1e-4 {
		return Profile{}, fmt.Errorf("無音")
	}
	for w := range p.Level {
		p.Level[w] = round(p.Level[w]/peak, 4)
	}
	return p, nil
}

func round(v float64, digits int) float64 {
	k := math.Pow(10, float64(digits))
	return math.Round(v*k) / k
}

// sameSong は a と b が同じ録りか（音量の違いは同じとみなす）。
func sameSong(a, b Profile) bool {
	if math.Abs(a.Seconds-b.Seconds) > 0.05 || len(a.Level) != len(b.Level) || len(a.Cross) != len(b.Cross) {
		return false
	}
	hit := 0
	for i := range a.Level {
		if math.Abs(a.Level[i]-b.Level[i]) <= levelSlack && math.Abs(a.Cross[i]-b.Cross[i]) <= crossSlack*max(a.Cross[i], b.Cross[i])+0.0005 {
			hit++
		}
	}
	return float64(hit) >= matchedShare*float64(len(a.Level))
}

// Songs は root のゲームが載せている BGM（ループする音のうち、名前が bgm で始まるか bgm・music のフォルダにある物）。
func Songs(root string) ([]Song, error) {
	b, err := os.ReadFile(filepath.Join(root, "project.json"))
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var doc struct {
		Sounds []Song `json:"sounds"`
	}
	if err := json.Unmarshal(b, &doc); err != nil {
		return nil, fmt.Errorf("project.json: %w", err)
	}
	var out []Song
	for _, s := range doc.Sounds {
		dir := filepath.Base(filepath.Dir(filepath.FromSlash(s.Path)))
		if strings.HasPrefix(strings.ToLower(s.Name), "bgm") || s.Looping && (dir == "bgm" || dir == "music") {
			out = append(out, s)
		}
	}
	return out, nil
}

func readPlan(root string) (plan, bool, error) {
	p := plan{Version: 1}
	b, err := os.ReadFile(filepath.Join(root, PlanFile))
	if os.IsNotExist(err) {
		return p, false, nil
	}
	if err != nil {
		return p, false, err
	}
	if err := json.Unmarshal(b, &p); err != nil {
		return p, false, fmt.Errorf("%s: %w", PlanFile, err)
	}
	return p, true, nil
}

func checkBrief(name, text string) error {
	if utf8.RuneCountInString(strings.TrimSpace(text)) < minBrief {
		return fmt.Errorf("%s の説明が短すぎます。%d 文字以上で、使う場面と曲のイメージ（速さ・楽器・気分）を書いてください", name, minBrief)
	}
	return nil
}

// Plan は「曲名=使う場面とイメージ」の並びを計画へ書く。書いた曲だけを差し替え、ほかの曲は残す。
func Plan(root string, args []string) error {
	if len(args) == 0 {
		return fmt.Errorf("%s", NextStep)
	}
	p, _, err := readPlan(root)
	if err != nil {
		return err
	}
	for _, a := range args {
		name, text, ok := strings.Cut(a, "=")
		if !ok || name == "" {
			return fmt.Errorf("%q は 曲名=\"使う場面とイメージ\" の形で書いてください", a)
		}
		if err := checkBrief(name, text); err != nil {
			return err
		}
		if name == "none" {
			if len(args) != 1 {
				return fmt.Errorf("none は単独で指定してください")
			}
			p = plan{None: strings.TrimSpace(text)}
			break
		}
		if p.Songs == nil {
			p.Songs = map[string]string{}
		}
		p.None = ""
		p.Songs[name] = strings.TrimSpace(text)
	}
	p.Version = 1
	b, err := json.MarshalIndent(p, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(root, PlanFile), append(b, '\n'), 0o644)
}

// Problems は root のゲームの BGM の直す所。required は、この検査を持つ版で作ったゲームか。
//
// WhyNot: 前の版で作ったゲームには計画を求めない。エンジンを上げただけで、曲の出来ているゲームまで止まる。
func Problems(root string) (problems []string, required bool, err error) {
	if insideEngine(root) {
		return nil, false, nil
	}
	initial, err := plugins.BgmInitial(root)
	if err != nil {
		return nil, false, err
	}
	if initial != "" {
		stamp, err := visualfloor.Stamp(root)
		if err != nil {
			return nil, true, err
		}
		if stamp == initial {
			return nil, true, nil
		}
	}
	required = initial != ""
	songs, err := Songs(root)
	if err != nil {
		return nil, required, err
	}
	starters, err := starterSongs()
	if err != nil {
		return nil, required, err
	}
	for _, s := range songs {
		data, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(s.Path)))
		if err != nil {
			problems = append(problems, fmt.Sprintf("%s: %s が読めません", s.Name, s.Path))
			continue
		}
		// WhyNot: OGG などは中身を比べない。スターターの曲は WAV だけで、ほかの形は計画の有無で見る。
		if !strings.EqualFold(filepath.Ext(s.Path), ".wav") {
			continue
		}
		prof, err := ProfileOf(s.Name, data)
		if err != nil {
			problems = append(problems, fmt.Sprintf("%s: %s（%v）", s.Name, s.Path, err))
			continue
		}
		for _, t := range starters {
			if sameSong(prof, t) {
				problems = append(problems, fmt.Sprintf("%s: スターターの曲（%s）のままです。このゲームのための曲に差し替えてください", s.Name, t.Name))
				break
			}
		}
	}
	if !required {
		return problems, false, nil
	}
	p, found, err := readPlan(root)
	if err != nil {
		return nil, true, err
	}
	switch {
	case !found:
		problems = append(problems, "BGM の計画（"+PlanFile+"）がありません")
	case p.None != "":
		if err := checkBrief("none", p.None); err != nil {
			problems = append(problems, err.Error())
		}
		if len(songs) > 0 {
			problems = append(problems, "計画は BGM なし（none）ですが、sounds に BGM があります: "+names(songs))
		}
	default:
		if len(songs) == 0 {
			problems = append(problems, "project.json の sounds に BGM がありません")
		}
		have := map[string]bool{}
		for _, s := range songs {
			have[s.Name] = true
			if err := checkBrief(s.Name, p.Songs[s.Name]); err != nil {
				problems = append(problems, err.Error())
			}
		}
		var missing []string
		for n := range p.Songs {
			if !have[n] {
				missing = append(missing, n)
			}
		}
		sort.Strings(missing)
		if len(missing) > 0 {
			problems = append(problems, "計画にあって sounds に無い曲: "+strings.Join(missing, "・"))
		}
	}
	return problems, true, nil
}

func names(songs []Song) string {
	var ns []string
	for _, s := range songs {
		ns = append(ns, s.Name)
	}
	return strings.Join(ns, "・")
}

// insideEngine は root が engine のリポの中（templates・bench）か。
func insideEngine(root string) bool {
	abs, err := filepath.Abs(root)
	if err != nil {
		return false
	}
	for dir := filepath.Dir(abs); ; dir = filepath.Dir(dir) {
		if _, err := os.Stat(filepath.Join(dir, "agents-pack", "AGENTS.core.md")); err == nil {
			_, err := os.Stat(filepath.Join(dir, "go", "go.mod"))
			return err == nil
		}
		if dir == filepath.Dir(dir) {
			return false
		}
	}
}

// Gate は直す所を 1 つのエラーにまとめる。直す所が無ければ nil。
func Gate(problems []string) error {
	if len(problems) == 0 {
		return nil
	}
	return fmt.Errorf("[bgm] このゲームのための BGM がそろっていません\n  - %s\n  直し方: %s", strings.Join(problems, "\n  - "), NextStep)
}
