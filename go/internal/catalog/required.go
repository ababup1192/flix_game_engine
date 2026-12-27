package catalog

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/gamestart"
	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
)

// StarterText は、スターターのカタログの説明に入れてある字。このゲームの説明に書き直すと消える。
const StarterText = "スターターの見本"

// NextStep は止めた時に出す直し方。
const NextStep = "bin/fge guide カタログ の手順で書く"

// Required は、カタログを必ず作るゲームか（この決まりのある版で作り、その後に手を入れた物）。
//
// WhyNot: 前の版で作ったゲームには求めない。エンジンを上げただけで、出来ているゲームのコミットが止まる。
func Required(root string) (bool, error) {
	initial, err := plugins.CatalogInitial(root)
	if err != nil {
		return false, err
	}
	return gamestart.Changed(root, initial)
}

// Gate は、カタログを必ず作るゲームのコミットを止める理由。JVM も GPU も使わず、build/ も読まない。
//
// WhyNot: 絵の古さをここで見ない。描き直しに数十秒かかり、build/ の無い写し（clone）でもコミットが止まる。
func Gate(root string) error {
	required, err := Required(root)
	if err != nil || !required {
		return err
	}
	src, err := LoadSource(root)
	if err != nil {
		return err
	}
	bad, err := src.missing(root, true)
	if err != nil || len(bad) == 0 {
		return err
	}
	lines := make([]string, len(bad))
	for i, p := range bad {
		lines[i] = "  " + p.String()
	}
	return fmt.Errorf("ゲームのカタログが足りません\n%s\n  次: %s", strings.Join(lines, "\n"), NextStep)
}

// missing は、カタログを必ず作るゲームに無い物: 入口・名前の enum・（starter なら）このゲームの説明。
func (s *Source) missing(root string, starter bool) ([]Problem, error) {
	b, err := os.ReadFile(filepath.Join(root, "project.json"))
	if err != nil {
		return nil, err
	}
	var p struct {
		Tasks map[string]struct {
			Entry string `json:"entry"`
		} `json:"tasks"`
	}
	if err := json.Unmarshal(b, &p); err != nil {
		return nil, fmt.Errorf("project.json を読めない: %w", err)
	}
	var bad []Problem
	switch entry := p.Tasks["catalog"].Entry; {
	case entry == "":
		bad = append(bad, Problem{File: "project.json", What: `tasks に catalog の入口が無い（"catalog": { "entry": "CatalogBook.write", … }）`})
	case s.defs[entry].file == nil:
		bad = append(bad, Problem{File: "project.json", What: fmt.Sprintf("tasks の catalog の入口 %s が src に無い%s", entry, s.nearDefs(entry))})
	}
	if len(s.entries) == 0 {
		bad = append(bad, Problem{File: "src", What: "名前の enum（instance GameCatalog.Entry）が 1 つも無い"})
	}
	if starter {
		bad = append(bad, s.starterTexts()...)
	}
	return bad, nil
}

// starterTexts は、文字列の中に StarterText が残っているファイルと行。
func (s *Source) starterTexts() (bad []Problem) {
	for _, f := range s.files {
		if !strings.Contains(f.text, StarterText) {
			continue
		}
		code := strings.Split(f.code, "\n")
		first, lines := 0, []string{}
		for i, line := range strings.Split(f.text, "\n") {
			at := strings.Index(line, StarterText)
			// code はコメントの中身も引用符も空白なので、前の引用符が奇数なら文字列の中。
			if at >= 0 && i < len(code) && at <= len(code[i]) && strings.Count(code[i][:at], `"`)%2 == 1 {
				if lines = append(lines, strconv.Itoa(i+1)); first == 0 {
					first = i + 1
				}
			}
		}
		if first > 0 {
			bad = append(bad, Problem{f.rel, first, "説明が「" + StarterText + "」のまま（" + strings.Join(lines, "・") + " 行目）。このゲームの説明に書き直すか、使わない項目なら消す"})
		}
	}
	return bad
}

// demands は、カタログを必ず作るゲームで止める載せ忘れ。ほかのゲームでは知らせに出る物も含む。
func (b *Book) demands(docs *Docs) (bad []Problem) {
	if len(b.outside) > 0 {
		bad = append(bad, Problem{File: "画面:", What: "view が描くのに、名前つきの列に入っていない描画物がある: " + headOf(b.outside) + "（NamedItems.named に入れる。名前で呼ばない物は unnamed(\"何か\", …) に）"})
	}
	if len(b.misplaced) > 0 {
		bad = append(bad, Problem{File: "画面:", What: "測った場所に描かれていない部品: " + headOf(b.misplaced) + "（View の名前つきの列が、今描いている物と違う。カメラで動く層の物なら unnamed にする）"})
	}
	var rest []string
	for _, shot := range b.unusedShots {
		if !b.isPictured(shot) {
			rest = append(rest, shot)
		}
	}
	if len(rest) > 0 {
		bad = append(bad, Problem{File: "画面:", What: "どの画面にも、どの項目の絵にも使われていない場面: " + strings.Join(rest, " ") + "（screens に足す）"})
	}
	for _, r := range docs.resources {
		if !r.isTuning() {
			continue
		}
		if keys := docs.unlisted(r, b.used); len(keys) > 0 {
			bad = append(bad, Problem{File: r.Pattern, What: fmt.Sprintf("どの項目にも出てこない値 %d 個: %s（その値を使う項目の facts に docFact で足す）", len(keys), headOf(keys))})
		}
	}
	return bad
}

func (b *Book) isPictured(shot string) bool {
	found := false
	_ = b.eachItem(func(it *Item) error {
		found = found || slices.ContainsFunc(it.Pictures, func(p Picture) bool { return p.From == "場面 "+shot })
		return nil
	})
	return found
}

// isTuning は遊びの値の Doc か。role を書いていない登録も数える（書かないだけで外せないように）。
func (r resource) isTuning() bool {
	return r.Role != "material" && r.Schema != "" && r.Pattern != "project.json" && !strings.HasSuffix(r.Pattern, ".scenes.json") && !strings.HasSuffix(r.Pattern, ".places.json")
}

// unlisted は、どの項目にも出てこない値。
// 1 つずつ見るのは数・真偽・選択肢。敵や武器の表（catalog と、行に名前のある list）は行ごと、ほかの list と map は 1 つで済ませる。
//
// WhyNot: 字・色・キーの並びは数えない。文言や割り当ては画面を見れば分かり、全部を載せさせると一覧が埋まる。
func (d *Docs) unlisted(r resource, used map[string]bool) []string {
	schema, err := d.load(r.Schema)
	if err != nil {
		return nil // 読めない schema は lookup が止める
	}
	var out []string
	miss := func(key string) {
		if !isUsed(used, r.Schema, key) {
			out = appendNew(out, key)
		}
	}
	bodies := d.bodies(r)
	if len(bodies) == 0 {
		return nil // Doc がまだ無い登録。docFact で指しようがない
	}
	var walk func(prefix string, fields *node)
	walk = func(prefix string, fields *node) {
		if fields == nil {
			return
		}
		for _, k := range fields.keys {
			f, key := fields.kids[k], prefix+k
			kind := f.text("kind")
			if kind == "" {
				kind = f.text("type")
			}
			switch {
			case kind == "record":
				walk(key+".", f.kid("fields"))
			case kind == "catalog" || kind == "list" && nameField(f) != "":
				for _, body := range bodies {
					for _, row := range rowsAt(body, key) {
						if !isRowUsed(used, r.Schema, key+"."+row.key) {
							out = appendNew(out, key+"."+row.key+row.named(nameField(f)))
						}
					}
				}
			case kind == "list" || kind == "map":
				miss(key)
			default:
				if f.isAdjustable() {
					miss(key)
				}
			}
		}
	}
	walk("", schema.kid("sections"))
	return out
}

// nameField は、表の行を見分ける欄（id・name・key）。無ければ空。
func nameField(f *node) string {
	for _, k := range []string{"name", "id", "key"} {
		if f.kid("fields").kid(k) != nil {
			return k
		}
	}
	return ""
}

type row struct {
	key  string
	body *node
}

// named は人が見分けるための、行の名前の 1 句（catalog は鍵が名前なので空）。
func (r row) named(field string) string {
	if name := r.body.text(field); name != "" && name != r.key {
		return "（" + name + "）"
	}
	return ""
}

func rowsAt(body *node, key string) (out []row) {
	at := body
	for _, seg := range strings.Split(key, ".") {
		at = at.kid(seg)
	}
	if at != nil {
		for _, k := range at.keys {
			out = append(out, row{k, at.kids[k]})
		}
	}
	return out
}

// isRowUsed は表の行 key か、その中の欄が値に出ているか。
//
// WhyNot: isUsed を使わない。表を丸ごと 1 つ指しただけで、後から足した行も載っている事になる。
func isRowUsed(used map[string]bool, schema, key string) bool {
	for u := range used {
		if file, k, _ := strings.Cut(u, "\n"); file == schema && (k == key || strings.HasPrefix(k, key+".")) {
			return true
		}
	}
	return false
}

func appendNew(list []string, s string) []string {
	if slices.Contains(list, s) {
		return list
	}
	return append(list, s)
}

func (n *node) isAdjustable() bool {
	switch n.text("type") {
	case "float", "number", "int", "integer", "bool", "boolean":
		return true
	}
	return n.kid("type").kid("enum") != nil
}

// bodies は登録 r に当たる Doc の中身。
func (d *Docs) bodies(r resource) (out []*node) {
	hits, err := filepath.Glob(filepath.Join(d.root, filepath.FromSlash(r.Pattern)))
	if err != nil {
		return nil
	}
	for _, p := range hits {
		if rel, err := filepath.Rel(d.root, p); err == nil {
			if n, err := d.load(filepath.ToSlash(rel)); err == nil {
				out = append(out, n)
			}
		}
	}
	return out
}
