package fontcatalog

import (
	"crypto/sha1"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strings"
)

type Env struct {
	Catalog   Catalog
	Engine    string
	Home      string
	Game      string
	Transport http.RoundTripper
	// Rename は project.json と Theme.flix を差し替える口（nil なら os.Rename）。
	Rename func(from, to string) error
}

var roleOrder = []string{"Body", "Strong", "Display", "Numeric"}

var roleRows = map[string]string{"Body": "default", "Strong": "strong", "Display": "display", "Numeric": "numeric"}

const (
	maxFiles = 4
	maxBytes = 12_000_000
)

type Choice struct {
	Font   string `json:"font"`
	Weight string `json:"weight"`
}

type Plan struct {
	ID       string            `json:"id"`
	Roles    map[string]Choice `json:"roles"`
	Explicit []string          `json:"explicit"`
	// Writes は実際に書く役割。表と取得はこの分だけ。
	Writes []string `json:"writes"`
}

type AddOptions struct {
	Reason      string
	Download    bool
	Provisional bool
}

type Report struct {
	Rows      []string
	ThemeLine string
	// DisplayLine は題名の行を替えた時の新しい 1 行、ThemePath は書き替えたファイル。
	DisplayLine string
	ThemePath   string
	Warnings    []string
}

func roleName(s string) (string, bool) {
	for _, r := range roleOrder {
		if strings.EqualFold(r, s) {
			return r, true
		}
	}
	return "", false
}

func (env Env) choice(spec string) (Choice, error) {
	id, weight, _ := strings.Cut(spec, ":")
	e, ok := env.Catalog.Find(id)
	if !ok {
		return Choice{}, fmt.Errorf("%s はカタログにありません。次: bin/fge font search で id を調べる", id)
	}
	if weight == "" {
		weight = e.Files[0].Weight
	}
	f, ok := e.Weight(weight)
	if !ok {
		return Choice{}, fmt.Errorf("%s に太さ %s はありません。次: %s:%s のように %s から選ぶ", e.ID, weight, e.ID, e.Weights()[0], strings.Join(e.Weights(), "・"))
	}
	return Choice{e.ID, f.Weight}, nil
}

// MakePlan は "役割=id[:太さ]" の列から取る物を決める。Body があれば省いた役割も埋める。
func (env Env) MakePlan(specs []string) (Plan, error) {
	p := Plan{Roles: map[string]Choice{}}
	for _, s := range specs {
		name, spec, _ := strings.Cut(s, "=")
		role, ok := roleName(name)
		if !ok {
			return p, unknownRole(name)
		}
		c, err := env.choice(spec)
		if err != nil {
			return p, err
		}
		p.Roles[role] = c
		p.Explicit = append(p.Explicit, role)
	}
	if len(p.Explicit) == 0 {
		return p, fmt.Errorf("役割がありません。次: --role Body=<id> を付ける")
	}
	if body, ok := p.Roles["Body"]; ok {
		fill := func(role string, c Choice) {
			if _, given := p.Roles[role]; !given {
				p.Roles[role] = c
			}
		}
		e, _ := env.Catalog.Find(body.Font)
		strong := body
		for _, w := range []string{"Bold", "SemiBold"} {
			if f, ok := e.Weight(w); ok {
				strong = Choice{e.ID, f.Weight}
				break
			}
		}
		fill("Strong", strong)
		fill("Display", p.Roles["Strong"])
		fill("Numeric", body)
	}
	proj, theme, err := env.open()
	if err != nil {
		return p, err
	}
	p.Writes = targets(proj, p)
	if slices.Contains(p.Writes, "Body") {
		e, _ := env.Catalog.Find(p.Roles["Body"].Font)
		if _, _, err := env.themeFor(proj, theme, e.PixelSize); err != nil {
			return p, err
		}
	}
	p.ID = env.planID(p)
	return p, nil
}

func unknownRole(name string) error {
	return fmt.Errorf("役割 %q はありません。次: %s のどれかを指定する", name, strings.Join(roleOrder, "・"))
}

func (env Env) planID(p Plan) string {
	key := env.Catalog.Commit
	for _, r := range roleOrder {
		key += "\n" + r + "=" + p.Roles[r].Font + ":" + p.Roles[r].Weight
	}
	sum := sha1.Sum([]byte(key + "\n" + strings.Join(p.Explicit, ",") + "\n" + strings.Join(p.Writes, ",")))
	return hex.EncodeToString(sum[:])[:10]
}

// open は書く前の project.json を読む。2 つ目は Theme.flix を書き替える形を作る時の失敗を持たない（themeFor が出す）。
func (env Env) open() (Project, string, error) {
	proj, err := ReadProject(env.Game)
	if err != nil {
		return proj, "", fmt.Errorf("project.json を読めません: %w。次: ゲームのフォルダで打つ・JSON の誤りを直す", err)
	}
	if proj.start < 0 {
		return proj, "", fmt.Errorf("project.json に fonts の欄がありません。次: \"fonts\": [{\"name\": \"default\", \"path\": \"assets/…ttf\"}] を足す")
	}
	return proj, "", nil
}

// themeFor は本文の書体（pixel は元の大きさ）に合わせて書き替えた Theme.flix の全文と、その 1 行。
func (env Env) themeFor(proj Project, _ string, pixel int) ([]byte, string, error) {
	if pixel == 0 && proj.DesignHeight <= 0 {
		return nil, "", fmt.Errorf("project.json に designHeight がありません。次: 画面の高さを \"designHeight\": 720 のように足す")
	}
	line := ThemeLine(pixel, proj.DesignHeight)
	theme, err := rewriteTheme(env.Game, line)
	return theme, line, err
}

// targets は p のうち実際に書く役割。名指しの役割と、まだ選んでいない（reason が無いか仮の）行がある役割。
func targets(proj Project, p Plan) []string {
	var out []string
	for _, role := range roleOrder {
		if _, ok := p.Roles[role]; !ok {
			continue
		}
		if slices.Contains(p.Explicit, role) || undecided(proj, roleRows[role]) {
			out = append(out, role)
		}
	}
	return out
}

func undecided(proj Project, name string) bool {
	for _, r := range proj.Fonts {
		if r.Text("name") == name {
			return r.Text("reason") == "" || r.Bool("provisional")
		}
	}
	return false
}

func (env Env) planPath(id string) string {
	return filepath.Join(env.Game, "build", "font-plan", filepath.Base(id)+".json")
}

func (env Env) SavePlan(p Plan) error {
	b, _ := json.Marshal(p)
	if err := os.MkdirAll(filepath.Dir(env.planPath(p.ID)), 0o755); err != nil {
		return err
	}
	return os.WriteFile(env.planPath(p.ID), b, 0o644)
}

func (env Env) LoadPlan(id string) (Plan, error) {
	var p Plan
	b, err := os.ReadFile(env.planPath(id))
	if err != nil || json.Unmarshal(b, &p) != nil || p.ID != id || env.planID(p) != id {
		return p, fmt.Errorf("plan %s がありません（無いか、中身が変わっています）。次: bin/fge font plan で作り直す", id)
	}
	return p, nil
}

// Item は plan が使うファイル 1 本。
type Item struct {
	Entry Entry
	File  File
}

// lookup は役割の選びをカタログの書体とファイルにする。
func (env Env) lookup(c Choice) (Item, error) {
	e, ok := env.Catalog.Find(c.Font)
	if !ok {
		return Item{}, fmt.Errorf("%s はカタログにありません。次: bin/fge font plan で作り直す", c.Font)
	}
	f, ok := e.Weight(c.Weight)
	if !ok {
		return Item{}, fmt.Errorf("%s に太さ %s はありません。次: bin/fge font plan で作り直す", e.ID, c.Weight)
	}
	return Item{e, f}, nil
}

// Items は plan が書く書体ファイルを、重ねずに役割の順で返す。
func (env Env) Items(p Plan) ([]Item, error) {
	var out []Item
	seen := map[string]bool{}
	for _, role := range p.Writes {
		it, err := env.lookup(p.Roles[role])
		if err != nil {
			return nil, err
		}
		if !seen[it.File.Path] {
			seen[it.File.Path] = true
			out = append(out, it)
		}
	}
	return out, nil
}

// pending はゲームへ書く書体 1 つ分。照合が全部済むまでゲームには何も書かない。
type pending struct {
	// licenseFile が空なら、公式のライセンス文がまだ無い書体（仮扱いで入れる）。
	dir, file, licenseFile string
	body, license          []byte
	source                 string
	pixel                  int
	name, licenseName      string
}

// Add は plan の書体をゲームへ入れる。
func (env Env) Add(p Plan, opt AddOptions) (Report, error) {
	items := map[string]pending{}
	picked := map[string]Item{}
	for _, role := range p.Writes {
		found, err := env.lookup(p.Roles[role])
		if err != nil {
			return Report{}, err
		}
		e, f := found.Entry, found.File
		source, licenseFile := env.Catalog.URL(f), "OFL.txt"
		if e.Bundled {
			source, licenseFile = "bundled:"+f.Path, ""
			if e.LicenseFile.Path != "" {
				licenseFile = path.Base(e.LicenseFile.Path)
			}
		}
		picked[role] = found
		items[role] = pending{dir: "assets/fonts/" + e.ID, file: path.Base(f.Path), licenseFile: licenseFile,
			source: source, pixel: e.PixelSize, name: e.Name, licenseName: e.License}
	}
	return env.write(items, p.Explicit, opt, func() error {
		for role, it := range items {
			e := picked[role].Entry
			var err error
			if it.body, err = env.load(e, picked[role].File, opt.Download); err != nil {
				return err
			}
			if it.licenseFile != "" {
				if it.license, err = env.load(e, e.LicenseFile, opt.Download); err != nil {
					return err
				}
			}
			items[role] = it
		}
		return nil
	})
}

var systemFontDirs = []string{"/System/Library/Fonts", "/Library/Fonts", "/Network/Library/Fonts", "/usr/share/fonts", "/usr/local/share/fonts", "C:/Windows/Fonts"}

var userFontDirs = []string{"Library/Fonts", ".fonts", ".local/share/fonts", "AppData/Local/Microsoft/Windows/Fonts"}

// WhyNot: 大小文字を分けて比べない — macOS と Windows は大小の違う道が同じ所を指す。
func inSystemFonts(abs string) bool {
	dirs := slices.Clone(systemFontDirs)
	if home, err := os.UserHomeDir(); err == nil {
		for _, d := range userFontDirs {
			dirs = append(dirs, filepath.ToSlash(filepath.Join(home, d)))
		}
	}
	at := strings.ToLower(filepath.ToSlash(abs))
	return slices.ContainsFunc(dirs, func(d string) bool { return strings.HasPrefix(at, strings.ToLower(d)+"/") })
}

// AddFile は手持ちの書体を 1 役割に入れる。
func (env Env) AddFile(file, license, roleArg string, pixel int, opt AddOptions) (Report, error) {
	role, ok := roleName(roleArg)
	if !ok {
		return Report{}, unknownRole(roleArg)
	}
	abs, err := filepath.Abs(file)
	if err != nil {
		return Report{}, err
	}
	if inSystemFonts(abs) {
		return Report{}, fmt.Errorf("OS の書体は写せません（ライセンスが同梱を許さないことがある）: %s。次: カタログから選ぶ（bin/fge font search）", file)
	}
	base := filepath.Base(file)
	stem := strings.TrimSuffix(base, filepath.Ext(base))
	items := map[string]pending{role: {dir: "assets/fonts/" + strings.ToLower(stem), file: base,
		licenseFile: filepath.Base(license), source: "file", pixel: pixel, name: stem, licenseName: "添付のライセンス文"}}
	return env.write(items, []string{role}, opt, func() error {
		it := items[role]
		var err error
		if it.body, err = os.ReadFile(file); err != nil {
			return fmt.Errorf("書体が読めません: %w。次: TTF の道を確かめる", err)
		}
		if _, err := coverage(it.body); err != nil {
			return fmt.Errorf("%s: %w。次: TrueType（.ttf）の書体を指定する", file, err)
		}
		if it.license, err = os.ReadFile(license); err != nil {
			return fmt.Errorf("ライセンス文が読めません: %w。次: --license に配布元のライセンス文のファイルを指定する", err)
		}
		if len(strings.TrimSpace(string(it.license))) == 0 {
			return fmt.Errorf("ライセンス文が空です: %s。次: 配布元のライセンス文を入れる", license)
		}
		items[role] = it
		return nil
	})
}

type themeEdit struct {
	data                   []byte
	body, display, warning string
}

// prepare は今の project.json と テーマのファイルを読み、書けない形ならここで止める。
func (env Env) prepare(items map[string]pending, explicit []string) (Project, themeEdit, error) {
	var edit themeEdit
	proj, _, err := env.open()
	if err != nil {
		return proj, edit, err
	}
	written := func(role string) (pending, bool) {
		it, ok := items[role]
		return it, ok && (slices.Contains(explicit, role) || undecided(proj, roleRows[role]))
	}
	body, hasBody := written("Body")
	display, hasDisplay := written("Display")
	if hasBody {
		if edit.data, edit.body, err = env.themeFor(proj, "", body.pixel); err != nil {
			return proj, edit, err
		}
	}
	if !hasBody && !hasDisplay {
		return proj, edit, nil
	}
	before := edit.data
	if before == nil {
		before, _ = os.ReadFile(filepath.Join(env.Game, ThemeFile(env.Game)))
	}
	font, pixel := "", body.pixel
	if hasDisplay {
		font, pixel = roleRows["Display"], display.pixel
	}
	if proj.DesignHeight > 0 && before != nil {
		after, line, ok := rewriteDisplay(before, font, DisplaySize(pixel, proj.DesignHeight))
		if ok {
			if line != "" {
				edit.data, edit.display = after, line
			}
			return proj, edit, nil
		}
	}
	if hasDisplay {
		edit.warning = "題名の目印（" + DisplayMarker + "）の行を替えられないので、画面の題名はそのままです。次: テーマの withText(Ui.Role.Display, …) の font を \"display\" にする"
	}
	return proj, edit, nil
}

func (env Env) write(items map[string]pending, explicit []string, opt AddOptions, load func() error) (Report, error) {
	var rep Report
	if strings.TrimSpace(opt.Reason) == "" {
		return rep, fmt.Errorf("理由がありません。次: --reason \"選んだ理由 1 行\" を付ける")
	}
	if _, _, err := env.prepare(items, explicit); err != nil {
		return rep, err
	}
	if err := load(); err != nil {
		return rep, err
	}
	// WhyNot: 取得の前に読んだ物を書かない — 取得の間に人が直した所が消える。
	proj, edit, err := env.prepare(items, explicit)
	if err != nil {
		return rep, err
	}
	rep.ThemeLine, rep.DisplayLine, rep.ThemePath = edit.body, edit.display, ThemeFile(env.Game)
	credits := map[string]string{}
	var glyphs []string
	checked := map[string]bool{}
	for _, role := range roleOrder {
		it, ok := items[role]
		if !ok || (!slices.Contains(explicit, role) && !undecided(proj, roleRows[role])) {
			continue
		}
		at := slices.IndexFunc(proj.Fonts, func(r Row) bool { return r.Text("name") == roleRows[role] })
		if at < 0 {
			var r Row
			r.set("name", roleRows[role])
			proj.Fonts = append(proj.Fonts, r)
			at = len(proj.Fonts) - 1
		}
		dir := filepath.Join(env.Game, filepath.FromSlash(it.dir))
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return rep, err
		}
		if err := os.WriteFile(filepath.Join(dir, it.file), it.body, 0o644); err != nil {
			return rep, err
		}
		// WhyNot: 60 にしない — klee-one は 60px だと字が 4096 のアトラスに収まらず、GPU で描けない。
		size := 48.0
		if it.pixel > 0 {
			size = float64(it.pixel)
		}
		r := proj.Fonts[at]
		r.set("path", it.dir+"/"+it.file)
		r.set("fontSize", json.RawMessage(number(size)))
		r.set("antialias", it.pixel == 0)
		provisional := opt.Provisional
		if it.licenseFile == "" {
			r.remove("license")
			r.remove("licenseSha256")
			provisional = true
		} else {
			if err := os.WriteFile(filepath.Join(dir, it.licenseFile), it.license, 0o644); err != nil {
				return rep, err
			}
			r.set("license", it.dir+"/"+it.licenseFile)
			r.set("licenseSha256", hexSHA256(it.license))
		}
		r.set("source", it.source)
		r.set("sha256", hexSHA256(it.body))
		r.set("reason", opt.Reason)
		if provisional {
			r.set("provisional", true)
		} else {
			r.remove("provisional")
		}
		proj.Fonts[at] = r
		if !checked[it.dir+"/"+it.file] {
			checked[it.dir+"/"+it.file] = true
			glyphs = append(glyphs, glyphReport(env.Engine, env.Game, it.file, it.body)...)
			if it.licenseFile == "" {
				glyphs = append(glyphs, it.name+": 公式のライセンス文がまだ無いので仮扱いです（作業は通る・配布は止まる）")
			}
		}
		rep.Rows = append(rep.Rows, roleRows[role]+" = "+it.dir+"/"+it.file)
		if it.licenseFile == "" {
			credits[it.dir] = fmt.Sprintf("- 書体 %s — %s（%s/・公式の全文は未同梱）\n", it.name, it.licenseName, it.dir)
		} else {
			credits[it.dir] = fmt.Sprintf("- 書体 %s — %s（%s/%s）\n", it.name, it.licenseName, it.dir, it.licenseFile)
		}
	}
	files := []replacement{{path: proj.Path, data: proj.bytes()}}
	if edit.data != nil {
		files = append(files, replacement{path: filepath.Join(env.Game, ThemeFile(env.Game)), data: edit.data})
	}
	if err := env.replace(files); err != nil {
		return rep, fmt.Errorf("project.json と %s を書けません（どちらも元のまま）: %w。次: 書き込みの権限と空きを確かめて打ち直す", ThemeFile(env.Game), err)
	}
	if err := addCredits(env.Game, credits); err != nil {
		return rep, err
	}
	rep.Warnings = append(sizeWarnings(env.Game, proj.Fonts), glyphs...)
	if edit.warning != "" {
		rep.Warnings = append(rep.Warnings, edit.warning)
	}
	rep.Warnings = append(rep.Warnings, leftovers(env.Game, proj.Fonts)...)
	return rep, nil
}

type replacement struct {
	path      string
	data, old []byte
	tmp       string
}

// replace は全部を一時ファイルに書いてから続けて差し替え、途中で落ちたら差し替えた分を元に戻す。
func (env Env) replace(files []replacement) error {
	rename := env.Rename
	if rename == nil {
		rename = os.Rename
	}
	defer func() {
		for _, f := range files {
			os.Remove(f.tmp)
		}
	}()
	for i := range files {
		f := &files[i]
		var err error
		if f.old, err = os.ReadFile(f.path); err != nil {
			return err
		}
		tmp, err := os.CreateTemp(filepath.Dir(f.path), filepath.Base(f.path)+".tmp-*")
		if err != nil {
			return err
		}
		f.tmp = tmp.Name()
		_, err = tmp.Write(f.data)
		if err := errors.Join(err, tmp.Close(), os.Chmod(f.tmp, 0o644)); err != nil {
			return err
		}
	}
	for i, f := range files {
		if err := rename(f.tmp, f.path); err != nil {
			for _, done := range files[:i] {
				err = errors.Join(err, os.WriteFile(done.path, done.old, 0o644))
			}
			return err
		}
	}
	return nil
}

// leftovers は assets/fonts/ に残っていて、どの行も指していない書体のフォルダ。
func leftovers(game string, rows []Row) []string {
	entries, _ := os.ReadDir(filepath.Join(game, "assets", "fonts"))
	var out []string
	for _, e := range entries {
		dir := "assets/fonts/" + e.Name()
		if e.IsDir() && !slices.ContainsFunc(rows, func(r Row) bool { return strings.HasPrefix(r.Text("path"), dir+"/") }) {
			out = append(out, "使われなくなった書体が残っています: "+dir+"（配布物に入ります。要らなければ消し、CREDITS.md の行も消す）")
		}
	}
	return out
}

func hexSHA256(b []byte) string {
	s := sha256.Sum256(b)
	return hex.EncodeToString(s[:])
}

func addCredits(game string, lines map[string]string) error {
	p := filepath.Join(game, "CREDITS.md")
	old, _ := os.ReadFile(p)
	text := string(old)
	if text == "" {
		text = "# クレジット\n\n"
	} else if !strings.HasSuffix(text, "\n") {
		text += "\n"
	}
	for _, dir := range sortedKeys(lines) {
		if !strings.Contains(text, dir+"/") {
			text += lines[dir]
		}
	}
	return os.WriteFile(p, []byte(text), 0o644)
}

func sortedKeys(m map[string]string) []string {
	var out []string
	for k := range m {
		out = append(out, k)
	}
	slices.Sort(out)
	return out
}

func sizeWarnings(game string, rows []Row) []string {
	seen := map[string]bool{}
	var total int64
	for _, r := range rows {
		p := r.Text("path")
		if st, err := os.Stat(filepath.Join(game, filepath.FromSlash(p))); err == nil && !seen[p] {
			seen[p] = true
			total += st.Size()
		}
	}
	var out []string
	if len(seen) > maxFiles {
		out = append(out, fmt.Sprintf("書体ファイルが %d 本です（目安は %d 本まで）", len(seen), maxFiles))
	}
	if total > maxBytes {
		out = append(out, fmt.Sprintf("書体の合計が %.1fMB です（目安は %.0fMB まで。Web は project.json の web.deferredFonts で後から取れる）", MB(total), MB(maxBytes)))
	}
	return out
}
