// Package taperun は flow を録画してテープの頁を作る `bin/fge tape <flow>…` と、頁だけ作り直す `bin/fge tape-publish <flow>…`
// の本体（plans/fge-unify-make.md の 2 節）。頁そのものは go/internal/tape が作る。
package taperun

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
)

// 映像と音の旗の既定。mk/tape.mk の TAPE_X264・TAPE_AAC と同じ値（テストが見張る）。
const (
	defaultX264 = "-c:v libx264 -preset slow -crf 32 -tune animation -pix_fmt yuv420p"
	defaultAAC  = "-c:a aac -b:a 96k"
)

const Usage = `使い方: bin/fge tape <flow> [<flow>…] [TAPE_FRESH=1] [TAPE_PLAY=0] [TAPE_VIEWS="phone pc"] [TAPE_JOBS=2] [TAPE_KEEP_FRAMES=1] [K=V…]
        flow を動画にしてテープの頁 debug/tape/<名前>/index.html を作る（2 本以上は分岐としてつなぐ・commit が要る）
      bin/fge tape-publish <flow> [<flow>…]   録画に触らず、ブラウザ版の書き出しと頁だけ作り直す
      TAPE_* は環境変数か project.json の "tape" にも書ける（引数 → 環境変数 → project.json の順に効く）`

// Settings は 1 回の録画の決め事。
type Settings struct {
	Flows     []string
	Views     []string
	Play      bool
	Jobs      int
	Keep      bool
	Fresh     bool
	Reuse     bool
	X264, AAC []string
	Web       string
	// AfterShell は書き出しの後に流すシェルの 1 文、AfterTask は同じ所で流す project.json の tasks の名前。
	AfterShell, AfterTask string
	// Env は知らない K=V（FlowVideo へ環境変数として渡す）。
	Env map[string]string
}

// IsShoot は引数が録画（全部 .flow か K=V）を指すか。
func IsShoot(args []string) bool {
	flows := false
	for _, a := range args {
		name, _, isVar := strings.Cut(a, "=")
		switch {
		case strings.HasPrefix(a, "-"):
			return false
		case isVar && !strings.HasSuffix(a, ".flow"), isVar && isName(name):
			flows = flows || name == "FLOW" || name == "FLOWS"
		case strings.HasSuffix(a, ".flow"):
			flows = true
		default:
			return false
		}
	}
	return flows
}

func isName(s string) bool {
	for i, r := range s {
		if !(r == '_' || r >= 'A' && r <= 'Z' || r >= 'a' && r <= 'z' || i > 0 && r >= '0' && r <= '9') {
			return false
		}
	}
	return s != ""
}

// fromMake は mk/tape.mk がいつも既定を渡す名前。
var fromMake = map[string]bool{"TAPE_X264": true, "TAPE_AAC": true, "TAPE_WEB": true}

var settingNames = map[string]bool{"TAPE_VIEWS": true, "TAPE_PLAY": true, "TAPE_JOBS": true, "TAPE_KEEP_FRAMES": true, "TAPE_FRESH": true,
	"TAPE_WEB_REUSE": true, "TAPE_X264": true, "TAPE_AAC": true, "TAPE_WEB": true, "TAPE_AFTER_EXPORT": true}

// Load は引数・環境変数・project.json の tape から決め事を組む。空の値は書いていない物とみなす（make の export は未定義の変数を空で渡す）。
func Load(root string, args []string, getenv func(string) string) (Settings, error) {
	given := map[string]string{}
	s := Settings{Env: map[string]string{}}
	var positional []string
	for _, a := range args {
		k, v, ok := strings.Cut(a, "=")
		if !ok || !isName(k) {
			positional = append(positional, a)
			continue
		}
		if v == "" {
			continue
		}
		if settingNames[k] || k == "FLOW" || k == "FLOWS" {
			given[k] = v
		} else {
			s.Env[k] = v
		}
	}
	project, err := projectTape(root)
	if err != nil {
		return s, err
	}
	base := map[string]string{"TAPE_VIEWS": "phone", "TAPE_PLAY": "1", "TAPE_JOBS": "2", "TAPE_WEB_REUSE": "1",
		"TAPE_X264": defaultX264, "TAPE_AAC": defaultAAC, "TAPE_WEB": defaultWeb(root)}
	get := func(k string) string {
		if v := given[k]; v != "" {
			return v
		}
		// WhyNot: 既定と同じ環境変数を勝たせない — mk/tape.mk は TAPE_X264 などの既定をいつも渡すので、project.json に書いた値が効かなくなる。
		if v := strings.TrimSpace(getenv(k)); v != "" && !(fromMake[k] && v == base[k]) {
			return v
		}
		if v := project[k]; v != "" {
			return v
		}
		return base[k]
	}
	flow, flows := given["FLOW"], strings.Fields(given["FLOWS"])
	switch {
	case flow != "" && len(flows) > 0:
		return s, errors.New("FLOW と FLOWS はどちらか 1 つ（分岐は FLOWS だけに並べる）")
	case flow != "":
		flows = []string{flow}
	}
	s.Flows = append(flows, positional...)
	if len(s.Flows) == 0 {
		return s, errors.New("flow を渡す（例 bin/fge tape e2e/tape.flow。分岐は e2e/a.flow e2e/b.flow と並べる）")
	}
	seen := map[string]bool{}
	for _, f := range s.Flows {
		if n := nameOf(f); seen[n] {
			return s, fmt.Errorf("同じ名前の flow がある: %s（debug/tape/<名前> が重なるので名前を分ける）", n)
		} else {
			seen[n] = true
		}
	}
	s.Views = strings.Fields(get("TAPE_VIEWS"))
	for _, v := range s.Views {
		if v != "phone" && v != "pc" {
			return s, fmt.Errorf("TAPE_VIEWS に並べるのは phone と pc（%s は知らない）", v)
		}
	}
	if s.Jobs, err = strconv.Atoi(get("TAPE_JOBS")); err != nil || s.Jobs < 1 {
		return s, fmt.Errorf("TAPE_JOBS は 1 以上の数（%s）", get("TAPE_JOBS"))
	}
	s.Play, s.Keep, s.Fresh, s.Reuse = get("TAPE_PLAY") == "1", get("TAPE_KEEP_FRAMES") == "1", get("TAPE_FRESH") == "1", get("TAPE_WEB_REUSE") == "1"
	if s.X264, err = splitWords(get("TAPE_X264")); err != nil {
		return s, fmt.Errorf("TAPE_X264: %w", err)
	}
	if s.AAC, err = splitWords(get("TAPE_AAC")); err != nil {
		return s, fmt.Errorf("TAPE_AAC: %w", err)
	}
	s.Web = get("TAPE_WEB")
	if s.AfterShell = get("TAPE_AFTER_EXPORT"); s.AfterShell == "" {
		s.AfterTask = project["afterExport"]
	}
	return s, nil
}

func projectTape(root string) (map[string]string, error) {
	b, err := os.ReadFile(filepath.Join(root, "project.json"))
	if errors.Is(err, os.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var p struct {
		Tape map[string]string `json:"tape"`
	}
	if err := json.Unmarshal(b, &p); err != nil {
		return nil, fmt.Errorf("project.json の tape を読めない（値は全部文字で書く）: %w", err)
	}
	for k := range p.Tape {
		if !settingNames[k] && k != "afterExport" {
			return nil, fmt.Errorf("project.json の tape.%s は知らない名前", k)
		}
	}
	return p.Tape, nil
}

// defaultWeb はブラウザ版の書き出しの作業場。
// WhyNot: macOS で TMPDIR を使わない — 今までの置き場（mk/tape.mk の TAPE_WEB）と違うと、書き出しの使い回しが全部やり直しになる。
func defaultWeb(root string) string {
	tmp := "/tmp"
	if runtime.GOOS == "windows" {
		tmp = os.TempDir()
	}
	return filepath.Join(tmp, "fge-tape-web", filepath.Base(root))
}

func nameOf(flow string) string {
	return strings.TrimSuffix(filepath.Base(filepath.FromSlash(flow)), ".flow")
}

// splitWords は旗の列を空白で割る。' と " の中の空白では割らない。
func splitWords(s string) ([]string, error) {
	var out []string
	var word strings.Builder
	quote, open := rune(0), false
	for _, r := range s {
		switch {
		case quote != 0 && r == quote:
			quote = 0
		case quote != 0:
			word.WriteRune(r)
		case r == '\'' || r == '"':
			quote, open = r, true
		case r == ' ' || r == '\t' || r == '\n':
			if open || word.Len() > 0 {
				out = append(out, word.String())
			}
			word.Reset()
			open = false
		default:
			word.WriteRune(r)
		}
	}
	if quote != 0 {
		return nil, fmt.Errorf("引用符が閉じていない: %s", s)
	}
	if open || word.Len() > 0 {
		out = append(out, word.String())
	}
	return out, nil
}
