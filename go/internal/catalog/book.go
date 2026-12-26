package catalog

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
)

// File は一覧の JSON の置き場。CatalogOut.path と同じ字。
const File = "build/catalog.json"

const rebuild = "bin/fge catalog build で作り直す"

type rawFact struct {
	From  string `json:"from"`
	Path  string `json:"path"`
	Key   string `json:"key"`
	Name  string `json:"name"`
	Label string `json:"label"`
	Value string `json:"value"`
}

const bookVersion = 3

// ModelShotsDir は素材の見本の絵の置き場（CatalogOut.modelShotsDir と同じ字）。
const ModelShotsDir = "build/catalog-models"

type rawItem struct {
	ID    string    `json:"id"`
	Name  string    `json:"name"`
	Group string    `json:"group"`
	Text  string    `json:"text"`
	Facts []rawFact `json:"facts"`
	Links []string  `json:"links"`

	caseName string // enum の case の名前
	enum     *enumDecl
}

type rawSection struct {
	Title string    `json:"title"`
	Items []rawItem `json:"items"`
}

type rawScreen struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	HowToOpen string `json:"howToOpen"`
	Shot      string `json:"shot"`
	Unnamed   []struct {
		What  string `json:"what"`
		Count int    `json:"count"`
	} `json:"unnamed"`
	Misplaced []string `json:"misplaced"`
	Outside   int      `json:"outside"`
	Parts     []struct {
		ID    string       `json:"id"`
		Rects [][4]float64 `json:"rects"`
	} `json:"parts"`
}

type rawBook struct {
	Version    int          `json:"version"`
	Title      string       `json:"title"`
	Pitch      string       `json:"pitch"`
	Overview   []rawItem    `json:"overview"`
	Sections   []rawSection `json:"sections"`
	Screens    []rawScreen  `json:"screens"`
	Shots      []string     `json:"shots"`
	ModelNodes [][2]string  `json:"modelNodes"`
}

// Fact は値 1 つ。Where は直す所（ファイル:行。計算で出た値は空）。
type Fact struct {
	Label string `json:"label"`
	Value string `json:"value"`
	Where string `json:"where,omitempty"`
	Note  string `json:"note,omitempty"`
	Image string `json:"image,omitempty"` // ページから見た絵の道
}

// Ref はほかの項目か画面 1 つ。
type Ref struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

// Item は項目 1 つ。Where は名前を書いた所。
type Item struct {
	ID    string `json:"id"`
	Name  string `json:"name"`
	Group string `json:"group"`
	Text  string `json:"text"`
	Where string `json:"where,omitempty"`
	Facts []Fact `json:"facts"`
	Links []Ref  `json:"links,omitempty"` // つながり（どちら側に書いた物も両方に出る）
	In    []Ref  `json:"in,omitempty"`    // 出る画面
	Uses  []Use  `json:"uses,omitempty"`
	Near  []Use  `json:"near,omitempty"` // 名指しで使う所が無い時の、その enum を受ける関数

	Mentions []Mention `json:"mentions,omitempty"`
}

// Mention は、項目の名前と値の数が同じ行に出てくる文 1 つ。
type Mention struct {
	Where string `json:"where"`
	Text  string `json:"text"`
}

// Section はセクション 1 つ。
type Section struct {
	Title string `json:"title"`
	Items []Item `json:"items"`
}

// Screen は画面 1 つ。Image はページから見た絵の道（無ければ空）。
type Screen struct {
	ID        string   `json:"id"`
	Name      string   `json:"name"`
	HowToOpen string   `json:"howToOpen"`
	Shot      string   `json:"shot"`
	Image     string   `json:"image,omitempty"`
	Places    []string `json:"places,omitempty"` // 場面の名前を書いた所
	Parts     []Part   `json:"parts,omitempty"`
	Links     []Ref    `json:"links,omitempty"`
	Unnamed   []string `json:"unnamed,omitempty"` // 名前で呼ばない描画物の、何かと数
	Old       bool     `json:"old,omitempty"`     // 絵が src か素材より古い
}

// Part は画面に出ている項目 1 つ。Rects は絵の幅と高さを 1 とした [左, 上, 幅, 高さ]。
type Part struct {
	ID    string       `json:"id"`
	Name  string       `json:"name"`
	Rects [][4]float64 `json:"rects"`
}

// Problem は直す所 1 つ。
type Problem struct {
	File string
	Line int
	What string
}

func (p Problem) String() string {
	if p.Line > 0 {
		return fmt.Sprintf("%s:%d %s", p.File, p.Line, p.What)
	}
	return p.File + " " + p.What
}

// Book は場所と値を引き終えた一覧。
type Book struct {
	Title    string    `json:"title"`
	Pitch    string    `json:"pitch"`
	Overview []Item    `json:"overview"`
	Sections []Section `json:"sections"`
	Screens  []Screen  `json:"screens"`

	root     string
	nodes    map[string]modelNodes // glb の道ごと
	images   map[string]string     // "glb の道\nnode" → 見本の絵（build/catalog-models の下の名前）
	problems []Problem             // 引けなかった場所
	notes    []string              // 止めない知らせ
	stale    string                // JSON が古ければその理由

	noPicture []string // 見本の絵が無い node
}

// Load は root の一覧を読み、値の場所を引く。JSON が無ければ err。
func Load(root string, src *Source) (*Book, error) {
	b, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(File)))
	if os.IsNotExist(err) {
		return nil, fmt.Errorf("%s が無い（%s）", File, rebuild)
	}
	if err != nil {
		return nil, err
	}
	var raw rawBook
	if err := json.Unmarshal(b, &raw); err != nil {
		return nil, fmt.Errorf("%s を読めない（%s）: %w", File, rebuild, err)
	}
	if raw.Version != bookVersion {
		return nil, fmt.Errorf("%s の version が %d（この fge が読むのは %d。%s）", File, raw.Version, bookVersion, rebuild)
	}
	docs, err := LoadDocs(root)
	if err != nil {
		return nil, err
	}
	book := &Book{Title: raw.Title, Pitch: raw.Pitch, Overview: []Item{}, Sections: []Section{}, Screens: []Screen{},
		root: root, nodes: map[string]modelNodes{}, images: map[string]string{}}
	var models []string
	for i, n := range raw.ModelNodes {
		models = append(models, n[0])
		book.images[n[0]+"\n"+n[1]] = fmt.Sprintf("%d.png", i)
	}
	if book.stale, err = staleReason(root, docs, models); err != nil {
		return nil, err
	}
	used := map[string]bool{} // schema の道 + "\n" + 欄
	book.Overview = book.items("全体", raw.Overview, nil, src, docs, used)
	for i, it := range book.Overview {
		book.Overview[i].Where = src.overviewPlace(it.ID)
		if strings.TrimSpace(it.Text) == "" {
			book.problem(File, 0, "ゲーム全体の説明「%s」（%s）が空", it.Name, it.ID)
		}
	}
	if strings.TrimSpace(raw.Pitch) == "" {
		book.problem(File, 0, "ゲーム全体の説明 pitch が空")
	}
	for _, rs := range raw.Sections {
		book.addSection(rs, src, docs, used)
	}
	book.addScreens(raw, src)
	book.connect(raw, designOf(docs), src)
	if err := book.addMentions(root); err != nil {
		return nil, err
	}
	book.noteUnusedFields(docs, used)
	book.noteUnlistedNodes()
	book.noteOnlyNamed(src)
	if len(book.noPicture) > 0 {
		book.note("見本の絵が無い素材 %d 個（形の無い node か、GPU で描けなかった）: %s", len(book.noPicture), headOf(book.noPicture))
	}
	return book, nil
}

func (b *Book) problem(file string, line int, format string, args ...any) {
	p := Problem{file, line, fmt.Sprintf(format, args...)}
	if !slices.Contains(b.problems, p) {
		b.problems = append(b.problems, p)
	}
}

func (b *Book) note(format string, args ...any) {
	n := fmt.Sprintf(format, args...)
	if !slices.Contains(b.notes, n) {
		b.notes = append(b.notes, n)
	}
}

func (b *Book) addSection(rs rawSection, src *Source, docs *Docs, used map[string]bool) {
	from := src.entryOf(rs.Title)
	sec := Section{Title: rs.Title, Items: b.items(rs.Title, rs.Items, from, src, docs, used)}
	groups := map[string][]Item{}
	for _, it := range sec.Items {
		groups[it.Group] = append(groups[it.Group], it)
	}
	for _, it := range sec.Items {
		if len(groups[it.Group]) == 1 && len(groups) > 1 {
			b.note("分類「%s」は %s だけ（字のゆれでないか）: %s", it.Group, it.Name, it.Where)
		}
	}
	for _, s := range b.Sections {
		if s.Title == sec.Title {
			b.problem(File, 0, "セクションの題「%s」が 2 つある（ID が区別できない）", sec.Title)
		}
	}
	b.Sections = append(b.Sections, sec)
}

func (b *Book) items(title string, raws []rawItem, from *entry, src *Source, docs *Docs, used map[string]bool) []Item {
	out := []Item{}
	seen := map[string]rawItem{}
	uses := src.usesOf(from)
	var near []Use
	for _, ri := range raws {
		name := caseOf(title, ri.ID)
		ri.caseName = name
		if from != nil {
			ri.enum = from.enum
		}
		file, line := from.place(name)
		if old, dup := seen[ri.ID]; dup {
			if old.Name != ri.Name || old.Group != ri.Group {
				b.problem(file, line, "%s の名前か分類が 2 通りある: %s（%s）と %s（%s）", ri.ID, old.Name, old.Group, ri.Name, ri.Group)
			}
			continue
		}
		seen[ri.ID] = ri
		it := Item{ID: ri.ID, Name: ri.Name, Group: ri.Group, Text: ri.Text, Facts: []Fact{}, Uses: uses[name]}
		if from != nil {
			it.Where = at(file, line)
			if len(it.Uses) == 0 {
				if near == nil {
					near = append([]Use{}, src.signatureUses(from)...)
				}
				it.Near = near
			}
		}
		if strings.TrimSpace(ri.Name) == "" || strings.TrimSpace(ri.Group) == "" {
			b.problem(file, line, "%s の name か group が空", ri.ID)
		}
		if from != nil && strings.TrimSpace(ri.Text) == "" {
			b.problem(file, line, "%s（%s）の説明が空", ri.ID, ri.Name)
		}
		for _, rf := range ri.Facts {
			it.Facts = append(it.Facts, b.fact(ri, rf, src, docs, used))
		}
		out = append(out, it)
	}
	return out
}

// fact は値 1 つの見出し・値・直す所を引く。
func (b *Book) fact(ri rawItem, rf rawFact, src *Source, docs *Docs, used map[string]bool) Fact {
	switch rf.From {
	case "doc":
		used[docs.schemaOf(rf.Path)+"\n"+rf.Key] = true
		f, err := docs.lookup(rf.Path, rf.Key)
		if err != nil {
			file, line := src.callSite("docFact", rf.Path, rf.Key)
			switch {
			case f.line > 0: // 欄はあるのに値が使えない。直すのは Doc
				file, line = rf.Path, f.line
			case file == "":
				file = File
			}
			b.problem(file, line, "%s: %v", ri.ID, err)
			if f.label == "" {
				return Fact{Label: rf.Key, Value: "（引けない）", Where: rf.Path}
			}
		}
		if f.isDefault {
			return Fact{Label: f.label, Value: f.value, Where: rf.Path, Note: "Doc に書いていないので既定値。欄 " + rf.Key + " を足すと変わる"}
		}
		return Fact{Label: f.label, Value: f.value, Where: at(rf.Path, f.line)}
	case "code":
		d, ok := src.defs[rf.Name]
		if !ok {
			file, line := src.callSite("codeFact", rf.Name)
			if file == "" {
				file = File
			}
			b.problem(file, line, "%s: 関数 %s が src に無い%s", ri.ID, rf.Name, src.nearDefs(rf.Name))
			return Fact{Label: rf.Label, Value: rf.Value, Where: rf.Name}
		}
		line, sure := src.numberLine(d, rf.Value, ri.enum, ri.caseName)
		if sure == undecided {
			return Fact{Label: rf.Label, Value: rf.Value, Where: at(d.file.rel, line), Note: rf.Name + "。case で分けているが、この項目の行は決められない"}
		}
		if sure == missing {
			b.note("%s の「%s」%s: 値の数が %s の本文に無い（数を書いてある関数を指しているか）: %s", ri.ID, rf.Label, rf.Value, rf.Name, at(d.file.rel, line))
		}
		return Fact{Label: rf.Label, Value: rf.Value, Where: at(d.file.rel, line), Note: rf.Name}
	case "modelNode":
		return b.modelNodeFact(ri, rf, src)
	case "image":
		f := Fact{Label: "絵", Value: path.Base(rf.Path), Where: rf.Path, Image: rf.Path}
		if info, err := os.Stat(filepath.Join(b.root, filepath.FromSlash(rf.Path))); err != nil || info.IsDir() {
			file, line := b.callSite(src, "imageFact", rf.Path)
			b.problem(file, line, "%s: 絵 %s が無い", ri.ID, rf.Path)
			f.Image = ""
		}
		return f
	case "fileText":
		return b.fileTextFact(ri, rf, src)
	default:
		return Fact{Label: rf.Label, Value: rf.Value}
	}
}

// callSite は Source.callSite と同じで、見つからなければ一覧の JSON を指す。
func (b *Book) callSite(src *Source, call string, args ...string) (string, int) {
	if file, line := src.callSite(call, args...); file != "" {
		return file, line
	}
	return File, 0
}

type modelNodes struct {
	nodes  []glbNode
	err    error
	listed map[string]bool // 項目に出ている node
}

func (b *Book) modelNodeFact(ri rawItem, rf rawFact, src *Source) Fact {
	m, ok := b.nodes[rf.Path]
	if !ok {
		m.listed = map[string]bool{}
		m.nodes, m.err = glbNodes(b.root, rf.Path)
		b.nodes[rf.Path] = m
	}
	f := Fact{Label: "3D の素材", Value: rf.Key, Where: rf.Path, Note: "glb の node"}
	switch {
	case m.err != nil:
		file, line := b.callSite(src, "modelNodeFact", rf.Path)
		b.problem(file, line, "%s: %v", ri.ID, m.err)
	case !slices.Contains(namesOf(m.nodes), rf.Key):
		file, line := b.callSite(src, "modelNodeFact", rf.Path)
		b.problem(file, line, "%s: %s に node %s が無い%s", ri.ID, rf.Path, rf.Key, nearHint(rf.Key, namesOf(m.nodes)))
	default:
		m.listed[rf.Key] = true
		if name := b.images[rf.Path+"\n"+rf.Key]; name != "" {
			if _, err := os.Stat(filepath.Join(b.root, filepath.FromSlash(ModelShotsDir), name)); err == nil {
				f.Image = ModelShotsDir + "/" + name
			}
		}
		if f.Image == "" {
			b.noPicture = append(b.noPicture, rf.Key)
		}
	}
	return f
}

func (b *Book) fileTextFact(ri rawItem, rf rawFact, src *Source) Fact {
	f := Fact{Label: rf.Label, Value: rf.Key, Where: rf.Path}
	text, err := os.ReadFile(filepath.Join(b.root, filepath.FromSlash(rf.Path)))
	if err != nil {
		file, line := b.callSite(src, "fileTextFact", rf.Label, rf.Path)
		b.problem(file, line, "%s: %s を読めない", ri.ID, rf.Path)
		return f
	}
	if rf.Key == "" {
		f.Value = path.Base(rf.Path)
		return f
	}
	var lines []string
	for i, l := range strings.Split(string(text), "\n") {
		if strings.Contains(l, rf.Key) {
			lines = append(lines, strconv.Itoa(i+1))
		}
	}
	if len(lines) == 0 {
		file, line := b.callSite(src, "fileTextFact", rf.Label, rf.Path)
		b.problem(file, line, "%s: %s に「%s」の字が無い", ri.ID, rf.Path, rf.Key)
		return f
	}
	f.Where = rf.Path + ":" + lines[0]
	if len(lines) > 1 {
		f.Note = "同じ字がほかに " + strings.Join(lines[1:min(len(lines), 6)], "・") + " 行目"
	}
	return f
}

// designOf は project.json の設計の大きさ（枠の座標の元）。
func designOf(d *Docs) [2]float64 {
	size := [2]float64{1, 1}
	if p, err := d.load("project.json"); err == nil {
		for i, k := range []string{"designWidth", "designHeight"} {
			if n, ok := p.number(k); ok && n > 0 {
				size[i] = n
			}
		}
	}
	return size
}

// connect は画面の枠・項目と画面のつながりを、両側に付ける。
func (b *Book) connect(raw rawBook, design [2]float64, src *Source) {
	items := map[string]*Item{}
	var ids []string
	for i := range b.Overview {
		items[b.Overview[i].ID] = &b.Overview[i]
	}
	for s := range b.Sections {
		for i := range b.Sections[s].Items {
			it := &b.Sections[s].Items[i]
			items[it.ID] = it
			ids = append(ids, it.ID)
		}
	}
	screens := map[string]*Screen{}
	for i := range b.Screens {
		screens[b.Screens[i].ID] = &b.Screens[i]
		ids = append(ids, b.Screens[i].ID)
	}
	var unnamed, outside []string
	shown := map[string]bool{} // 枠を出しているセクションの題
	for _, rs := range raw.Screens {
		sc := screens[rs.ID]
		if sc == nil || len(sc.Parts) > 0 {
			continue
		}
		for _, u := range rs.Unnamed {
			if strings.TrimSpace(u.What) == "" {
				b.problem(File, 0, "%s の NamedItems.unnamed に、何かの字（1 つ目の引数）が無い", sc.ID)
			}
			sc.Unnamed = append(sc.Unnamed, fmt.Sprintf("%s %d", u.What, u.Count))
			unnamed = append(unnamed, fmt.Sprintf("%s（%s %d）", sc.Name, u.What, u.Count))
		}
		for _, id := range rs.Misplaced {
			b.note("%s の %s は、測った場所に描かれていない（withView のカメラで動く層に置いたか、描く列に入っていない。枠がずれる）", sc.ID, id)
		}
		if rs.Outside > 0 {
			outside = append(outside, fmt.Sprintf("%s %d", sc.Name, rs.Outside))
		}
		for _, p := range rs.Parts {
			it := items[p.ID]
			if it == nil {
				b.problem(File, 0, "%s に出ている %s が一覧に無い%s（そのセクションを sections に入れているか・all に書いているか）", sc.ID, p.ID, nearHint(p.ID, ids))
				continue
			}
			part := Part{ID: p.ID, Name: it.Name, Rects: [][4]float64{}}
			outside := true
			for _, r := range p.Rects {
				n := [4]float64{r[0] / design[0], r[1] / design[1], r[2] / design[0], r[3] / design[1]}
				part.Rects = append(part.Rects, n)
				outside = outside && (n[0] >= 1 || n[1] >= 1 || n[0]+n[2] <= 0 || n[1]+n[3] <= 0)
			}
			title, _, _ := strings.Cut(p.ID, "/")
			shown[title] = true
			if outside {
				b.note("%s の %s（%s）は画面の外にある", sc.ID, p.ID, it.Name)
				continue
			}
			sc.Parts = append(sc.Parts, part)
			it.In = append(it.In, Ref{sc.ID, sc.Name})
		}
	}
	if len(unnamed) > 0 {
		b.note("unnamed にした描画物の数: %s", headOf(unnamed))
	}
	if len(outside) > 0 {
		b.note("view が描くのに、名前つきの列に入っていない描画物の数: %s", headOf(outside))
	}
	add := func(list *[]Ref, r Ref) {
		if !slices.Contains(*list, r) {
			*list = append(*list, r)
		}
	}
	link := func(title string, ri rawItem, from *entry) {
		it := items[ri.ID]
		for _, target := range ri.Links {
			to, sc := items[target], screens[target]
			switch {
			case to != nil:
				add(&it.Links, Ref{to.ID, to.Name})
				add(&to.Links, Ref{it.ID, it.Name})
			case sc != nil:
				add(&it.Links, Ref{sc.ID, sc.Name})
				add(&sc.Links, Ref{it.ID, it.Name})
			default:
				file, line := from.place(caseOf(title, ri.ID))
				b.problem(file, line, "%s のつながりの相手 %s が一覧に無い%s", ri.ID, target, nearHint(target, ids))
			}
		}
	}
	for _, ri := range raw.Overview {
		link("全体", ri, nil)
	}
	for _, rs := range raw.Sections {
		from := src.entryOf(rs.Title)
		for _, ri := range rs.Items {
			link(rs.Title, ri, from)
		}
	}
	for _, s := range b.Sections {
		var hidden []string
		for _, it := range s.Items {
			if len(it.In) == 0 {
				hidden = append(hidden, it.Name)
			}
		}
		if shown[s.Title] && len(hidden) > 0 {
			b.note("どの画面の絵にも出ていない「%s」 %d 個: %s", s.Title, len(hidden), strings.Join(hidden, "・"))
		}
	}
}

// noteOnlyNamed は、どの項目も名前を書いたファイルの外で使っていないセクション。名前からゲームの動きへたどれない。
// WhyNot: 項目 1 つずつは言わない — 番号から作る項目（床 0 番など）は、作る関数の中にしか名前が出ないのが普通。
func (b *Book) noteOnlyNamed(src *Source) {
	for _, s := range b.Sections {
		e := src.entryOf(s.Title)
		if e == nil {
			continue
		}
		used := slices.ContainsFunc(s.Items, func(it Item) bool {
			return slices.ContainsFunc(it.Uses, func(u Use) bool { return !strings.HasPrefix(u.Where, e.file.rel+":") })
		})
		if !used {
			b.note("「%s」の名前を、%s の外で 1 つも使っていない（名前からゲームの動きへたどれない）", s.Title, e.file.rel)
		}
	}
}

// noteUnlistedNodes は、項目に出ている glb の、どの項目にも出ない node（形のある物だけ）。親が出ていれば、見本の絵に一緒に写るので出さない。
func (b *Book) noteUnlistedNodes() {
	var files []string
	for f := range b.nodes {
		files = append(files, f)
	}
	slices.Sort(files)
	for _, f := range files {
		m := b.nodes[f]
		var rest []string
		for _, n := range m.nodes {
			if n.mesh && !m.listed[n.name] && !slices.ContainsFunc(n.under, func(up string) bool { return m.listed[up] }) {
				rest = append(rest, n.name)
			}
		}
		if len(rest) > 0 {
			b.note("どの項目にも出てこない node %d 個（%s）: %s", len(rest), f, headOf(rest))
		}
	}
}

// headOf は長い列の頭の 8 個。
func headOf(xs []string) string {
	more := ""
	if len(xs) > 8 {
		more = " …"
	}
	return strings.Join(xs[:min(8, len(xs))], " ") + more
}

// 頭の \b は、x1 や f32 のような名前の中の数を拾わないため。
var (
	numberRe = regexp.MustCompile(`\b\d[\d_]*(?:\.\d+)?`)
	matchRe  = regexp.MustCompile(`\bmatch\b[^{}]*\{`)
)

// numberFound は numberLine の答えの確かさ。
type numberFound int

const (
	found     numberFound = iota
	missing               // 数が本文に無い
	undecided             // case ごとに分けているのに、項目の分が見つからない
)

// numberLine は value の先頭の数が書いてある行。enum の case name の腕があれば、その腕の中だけを見る。
// 1 行だけあればその行、無いか何行もあれば最初の腕の頭（腕が無ければ def）の行。
// WhyNot: 腕に無い数を本文のほかの所で探さない — 同じ数を持つ別の項目の行を指して、そちらを直させる。
func (s *Source) numberLine(d def, value string, enum *enumDecl, name string) (int, numberFound) {
	own := s.armsOf(d, enum, name)
	if len(own) == 0 {
		if s.dividesBy(d, enum) {
			return d.file.line(d.from), undecided
		}
		own = []span{{d.file, d.from, d.to}}
	}
	head := d.file.line(own[0].from)
	n := numberRe.FindString(value)
	want, err := strconv.ParseFloat(strings.ReplaceAll(n, "_", ""), 64)
	if n == "" || err != nil {
		return head, found
	}
	lines := map[int]bool{}
	hit := head
	for _, a := range own {
		for _, m := range numberRe.FindAllStringIndex(d.file.code[a.from:a.to], -1) {
			got, err := strconv.ParseFloat(strings.ReplaceAll(d.file.code[a.from+m[0]:a.from+m[1]], "_", ""), 64)
			if err == nil && got == want {
				hit = d.file.line(a.from + m[0])
				lines[hit] = true
			}
		}
	}
	if len(lines) == 1 {
		return hit, found
	}
	// 字の途中の数（「防御＋2」）は、${ } で入った物かもしれないので、無いとは言わない。
	if len(lines) == 0 && strings.HasPrefix(strings.TrimLeft(value, "-+−－＋ "), n) {
		return head, missing
	}
	return head, found
}

// armsOf は、d の中の match の、パターンに enum の case name が出る腕（組のパターンの中も）。
func (s *Source) armsOf(d def, enum *enumDecl, name string) []span {
	if name == "" {
		return nil
	}
	var out []span
	for _, m := range matchRe.FindAllStringIndex(d.file.code[d.from:d.to], -1) {
		for _, a := range armsAt(d.file.code, d.from+m[1]-1) {
			if inAny(out, d.file, a.from) {
				continue
			}
			pattern := a.from + patternLen(d.file.code[a.from:a.to])
			for _, c := range s.casesIn(d.file, a.from, pattern, enum) {
				if c.name == name {
					out = append(out, span{d.file, a.from, a.to})
					break
				}
			}
		}
	}
	return out
}

// patternLen は「case パターン => 本文」のパターンまでの長さ。
func patternLen(arm string) int {
	if i := strings.Index(arm, "=>"); i >= 0 {
		return i
	}
	return len(arm)
}

type caseMention struct {
	name     string
	from, to int
}

// casesIn は f の from..to に書いてある enum の case。enum が分からない時は、どの名前も case とみなす。
func (s *Source) casesIn(f *srcFile, from, to int, enum *enumDecl) []caseMention {
	var out []caseMention
	for _, m := range qualifiedRe.FindAllStringIndex(f.code[from:to], -1) {
		parts := f.resolve(f.code[from+m[0] : from+m[1]])
		name := parts[len(parts)-1]
		// パターンの素の名前は、use を書いていなくても、その enum の case と読む。
		if enum == nil || slices.Contains(enum.cases, name) && (len(parts) == 1 || s.refersTo(enum, f, from+m[0], parts)) {
			out = append(out, caseMention{name, from + m[0], from + m[1]})
		}
	}
	return out
}

var (
	afterCaseRe  = regexp.MustCompile(`^\s*(?:\([^()]*\)\s*)?(?:=>|==|!=|,[^{}]*=>|\)[^{}\n]*=>)`)
	beforeCaseRe = regexp.MustCompile(`(?:==|!=)\s*$`)
)

// dividesBy は d が enum の case で値を分けているか: 腕のパターン・== の比べ・Map の鍵のどれかに case が出る。
// WhyNot: case が出るだけでは分けていると見ない — 「高台の値を読んで足す」関数は、数の行を 1 つに決められる。
func (s *Source) dividesBy(d def, enum *enumDecl) bool {
	if enum == nil {
		return false
	}
	code := d.file.code
	return slices.ContainsFunc(s.casesIn(d.file, d.from, d.to, enum), func(c caseMention) bool {
		return afterCaseRe.MatchString(code[c.to:d.to]) || beforeCaseRe.MatchString(code[d.from:c.from])
	})
}

func (b *Book) addScreens(raw rawBook, src *Source) {
	seen := map[string]string{}
	for _, s := range raw.Screens {
		if old, dup := seen[s.ID]; dup {
			if old != s.Name {
				b.problem(File, 0, "%s の名前が 2 通りある: %s と %s", s.ID, old, s.Name)
			}
			continue
		}
		seen[s.ID] = s.Name
		if strings.TrimSpace(s.Name) == "" {
			b.problem(File, 0, "%s の name が空", s.ID)
		}
		if strings.TrimSpace(s.HowToOpen) == "" {
			b.problem(File, 0, "%s（%s）の howToOpen が空", s.ID, s.Name)
		}
		b.Screens = append(b.Screens, Screen{ID: s.ID, Name: s.Name, HowToOpen: s.HowToOpen, Shot: s.Shot, Places: src.shotPlaces(s.Shot)})
	}
	var rest []string
	for _, n := range raw.Shots {
		if _, ok := seen["画面/"+n]; !ok {
			rest = append(rest, n)
		}
	}
	if len(rest) > 0 {
		b.note("どの画面にも使われていない場面: %s", strings.Join(rest, " "))
	}
}

func (b *Book) noteUnusedFields(docs *Docs, used map[string]bool) {
	seen := map[string]bool{}
	for _, r := range docs.resources {
		if r.Schema == "" || seen[r.Schema] {
			continue
		}
		seen[r.Schema] = true
		var rest []string
		for _, k := range docs.fieldKeys(r.Schema) {
			if !isUsed(used, r.Schema, k) {
				rest = append(rest, k)
			}
		}
		if len(rest) == 0 {
			continue
		}
		b.note("どの項目にも出てこない欄 %d 個（%s）: %s", len(rest), r.Pattern, headOf(rest))
	}
}

// isUsed は欄 key か、それを含む record か、その中の欄（list の行など）が値に出ているか。
func isUsed(used map[string]bool, schema, key string) bool {
	for u := range used {
		file, k, _ := strings.Cut(u, "\n")
		if file == schema && (k == key || strings.HasPrefix(key, k+".") || strings.HasPrefix(k, key+".")) {
			return true
		}
	}
	return false
}

// caseOf は ID「セクションの題/case」の case の名前（引数つきの Floor(1, 2) は Floor）。
func caseOf(title, id string) string {
	name := strings.TrimPrefix(id, title+"/")
	name, _, _ = strings.Cut(name, "(")
	return name
}

func at(file string, line int) string {
	if line <= 0 {
		return file
	}
	return fmt.Sprintf("%s:%d", file, line)
}

// entryOf は題が title のセクションを出した instance（題を字で書いていなければ nil）。
func (s *Source) entryOf(title string) *entry {
	for _, e := range s.entries {
		if e.title != "" && e.title == title {
			return e
		}
	}
	return nil
}

// place は case の名前を書いた所: label の腕の行。腕が無ければ enum の宣言の行。
func (e *entry) place(name string) (string, int) {
	if e == nil {
		return File, 0
	}
	for _, a := range e.arms {
		if a.name == name {
			return e.file.rel, e.file.line(a.from)
		}
	}
	if e.enum != nil {
		return e.enum.file.rel, e.enum.file.line(e.enum.pos)
	}
	return e.file.rel, e.file.line(e.pos)
}

// staleReason は一覧の元（src・登録した Doc と schema・project.json・載せている glb）が JSON より新しければ、その 1 句。
func staleReason(root string, docs *Docs, models []string) (string, error) {
	info, err := os.Stat(filepath.Join(root, filepath.FromSlash(File)))
	if err != nil {
		return "", err
	}
	rel, when, err := newest(root, []string{"src"}, docs, models...)
	if err != nil {
		return "", err
	}
	if when.After(info.ModTime()) {
		return fmt.Sprintf("%s が %s より古い（%s）", File, rel, rebuild), nil
	}
	return "", nil
}

// newest は dirs の下と、登録した Doc・schema・project.json のうち一番新しい物。
func newest(root string, dirs []string, docs *Docs, files ...string) (rel string, when time.Time, err error) {
	see := func(p string, info fs.FileInfo) {
		if info.ModTime().After(when) {
			if r, err := filepath.Rel(root, p); err == nil {
				rel, when = filepath.ToSlash(r), info.ModTime()
			}
		}
	}
	stat := func(r string) {
		p := filepath.Join(root, filepath.FromSlash(r))
		if info, err := os.Stat(p); err == nil && !info.IsDir() {
			see(p, info)
		}
	}
	stat("project.json")
	for _, f := range files {
		stat(f)
	}
	for _, r := range docs.resources {
		stat(r.Schema)
		hits, err := filepath.Glob(filepath.Join(root, filepath.FromSlash(path.Clean(r.Pattern))))
		if err != nil {
			return "", when, fmt.Errorf("project.json の pattern %q を読めない: %w", r.Pattern, err)
		}
		for _, p := range hits {
			if info, err := os.Stat(p); err == nil && !info.IsDir() {
				see(p, info)
			}
		}
	}
	for _, d := range dirs {
		err := filepath.WalkDir(filepath.Join(root, d), func(p string, e fs.DirEntry, err error) error {
			if os.IsNotExist(err) {
				return nil
			}
			if err != nil || e.IsDir() || (d == "src" && !strings.HasSuffix(p, ".flix")) || e.Name() == ".DS_Store" {
				return err
			}
			info, err := e.Info()
			if err != nil {
				return err
			}
			see(p, info)
			return nil
		})
		if err != nil {
			return "", when, err
		}
	}
	return rel, when, nil
}
