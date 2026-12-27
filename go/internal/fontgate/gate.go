// Package fontgate は、ゲームの書体が選ばれたかを project.json と書体ファイルから判定する。
//
// WhyNot: 型検査の記録（checkfp）に結果を入れない — 指紋は .flix・flix.toml・lib・flix 本体だけなので、
// 書体を直しても古い結果が返る。
package fontgate

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/fontcatalog"
)

type State string

const (
	NotRequired State = "not-required"
	Unselected  State = "unselected"
	Provisional State = "provisional"
	Selected    State = "selected"
)

// ProvisionalLabel は status とダッシュボードに出す字。
const ProvisionalLabel = "書体が仮"

type Result struct {
	State   State
	Reasons []string
	Notices []string
	// NoLicense はライセンス文が無いか中身が違う行。配布物だけを止める。
	NoLicense []string
}

// Blocks は止めるかどうか。ship は配布物を作る時（export-web・dist）。
func (r Result) Blocks(ship bool) bool {
	return r.State == Unselected || (ship && (r.State == Provisional || len(r.NoLicense) > 0))
}

// Message は止める時の字。止めない時は空。
func (r Result) Message(ship bool) string {
	if !r.Blocks(ship) {
		return ""
	}
	if r.State != Unselected && len(r.NoLicense) > 0 {
		return "書体のライセンス文が無いので配布物は作れません。\n  " + strings.Join(r.NoLicense, "\n  ") + "\n次: bin/fge font add で入れ直す"
	}
	if r.State == Provisional {
		return "書体が仮（--provisional）なので配布物は作れません。人に聞いてから bin/fge font add --plan <ID> --reason \"理由\" で選び直してください。"
	}
	return "書体がまだ選ばれていません（project.json の \"fontSelection\": \"required\"）。\n  " +
		strings.Join(r.Reasons, "\n  ") +
		"\n次: bin/fge font search <雰囲気> → bin/fge font plan --role Body=<id> → 表を人に見せて許可を聞く（聞くために手を止めてよい）→ bin/fge font add --plan <ID> --reason \"理由\""
}

// Check は game の今の状態。project.json が無い・読めないゲームは止めない（それは型検査や起動が知らせる）。
func Check(game string) Result {
	r := Result{State: NotRequired}
	p, err := fontcatalog.ReadProject(game)
	if err != nil {
		return r
	}
	for _, row := range p.Fonts {
		// WhyNot: license の字だけで見ない — fge font が書かなかった行（名前を書いただけの今のゲーム）は止めない。
		if row.Text("licenseSha256") == "" {
			continue
		}
		rel := filepath.FromSlash(row.Text("license"))
		if !filepath.IsLocal(rel) ||
			sha(filepath.Join(game, rel)) != row.Text("licenseSha256") {
			r.NoLicense = append(r.NoLicense, fmt.Sprintf("fonts の %q: %s", row.Text("name"), row.Text("license")))
		}
	}
	required := p.FontSelection == "required"
	provisional, opted := false, p.FontSelection != ""
	for _, row := range p.Fonts {
		provisional = provisional || row.Bool("provisional")
		opted = opted || row.Text("reason") != ""
	}
	if required {
		for _, row := range p.Fonts {
			if why := unmet(game, row); why != "" {
				r.Reasons = append(r.Reasons, fmt.Sprintf("fonts の %q: %s", row.Text("name"), why))
			}
		}
		if len(p.Fonts) == 0 {
			r.Reasons = []string{"fonts の行がありません"}
		}
	}
	switch {
	case len(r.Reasons) > 0:
		r.State = Unselected
	case provisional:
		r.State = Provisional
	case required:
		r.State = Selected
	}
	if opted {
		r.Notices = themeNotices(game, p)
	} else if usesBundledDefault(game, p) {
		r.Notices = []string{"書体は同梱の PixelMplus10 のままです。選ぶ時は bin/fge font search"}
	}
	return r
}

// Licenses は fonts の行が挙げるライセンス文（ゲームの根からの相対・重複なし）。
func Licenses(game string) []string {
	p, err := fontcatalog.ReadProject(game)
	if err != nil {
		return nil
	}
	var out []string
	for _, row := range p.Fonts {
		if l := row.Text("license"); l != "" && row.Text("licenseSha256") != "" && filepath.IsLocal(filepath.FromSlash(l)) && !slices.Contains(out, l) {
			out = append(out, l)
		}
	}
	return out
}

func unmet(game string, row fontcatalog.Row) string {
	var missing []string
	keys, files := []string{"path", "source", "sha256", "reason"}, [][2]string{{"path", "sha256"}}
	// WhyNot: 仮の行にライセンス文を求めない — 公式の全文がまだ無い書体は仮で入れ、配布だけを止める。
	if !row.Bool("provisional") || row.Text("license") != "" {
		keys, files = append(keys, "license", "licenseSha256"), append(files, [2]string{"license", "licenseSha256"})
	}
	for _, key := range keys {
		if row.Text(key) == "" {
			missing = append(missing, key)
		}
	}
	if len(missing) > 0 {
		return strings.Join(missing, "・") + " がありません"
	}
	for _, f := range files {
		rel := filepath.FromSlash(row.Text(f[0]))
		// WhyNot: ゲームの外の道を認めない — 配布物に入らないファイルで「選択済み」になる。
		if !filepath.IsLocal(rel) {
			return f[0] + " がゲームのフォルダの外です"
		}
		if sha(filepath.Join(game, rel)) != row.Text(f[1]) {
			return row.Text(f[0]) + " が無いか、" + f[1] + " と中身が違います"
		}
	}
	return ""
}

func sha(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	s := sha256.Sum256(b)
	return hex.EncodeToString(s[:])
}

func usesBundledDefault(game string, p fontcatalog.Project) bool {
	c := fontcatalog.Load()
	bundled, ok := c.Find("pixelmplus10")
	if !ok {
		return false
	}
	for _, row := range p.Fonts {
		if row.Text("name") == "default" {
			return sha(filepath.Join(game, filepath.FromSlash(row.Text("path")))) == bundled.Files[0].SHA256
		}
	}
	return false
}

func themeNotices(game string, p fontcatalog.Project) []string {
	var out []string
	pixel := false
	for _, row := range p.Fonts {
		// WhyNot: antialias の欄だけで見ない — スターターの PixelMplus10 の行には欄が無い。
		if string(row.Get("antialias")) == "false" || strings.Contains(row.Text("path"), "PixelMplus") {
			pixel = true
		}
	}
	custom := usesCustomPixel(game)
	switch {
	case pixel && !custom:
		out = append(out, "ドット絵の書体の行がありますが、src/ に UiTheme.customPixel がありません（ぼやけます）")
	case !pixel && custom:
		out = append(out, "なめらかな書体だけですが、src/ に UiTheme.customPixel があります")
	}
	if h, ok := fontcatalog.ScaledTo(game); ok && p.DesignHeight > 0 && h != p.DesignHeight {
		out = append(out, fmt.Sprintf("%s の scaledTo(%s) が project.json の designHeight %s と違います", fontcatalog.ThemeFile(game), number(h), number(p.DesignHeight)))
	}
	return out
}

func number(v float64) string { return strconv.FormatFloat(v, 'f', -1, 64) }

func usesCustomPixel(game string) bool {
	found := false
	filepath.WalkDir(filepath.Join(game, "src"), func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".flix") {
			return nil
		}
		if b, err := os.ReadFile(path); err == nil && strings.Contains(string(b), "customPixel") {
			found = true
			return fs.SkipAll
		}
		return nil
	})
	return found
}
