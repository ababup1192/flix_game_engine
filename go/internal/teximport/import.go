package teximport

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"image"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// File は取り込む元の 1 ファイル。中身は選ばれた時だけ Read で読む（取りに行く側が選ばれない絵を落とさずに済む）。
type File struct {
	Name string
	Read func() ([]byte, error)
}

// Remote は取り先で落とした元の URL と md5（source.json に残す）。
type Remote struct {
	URL string
	MD5 string
}

// Meta は出典。手で書いた source.json と同じ欄で、取り先の差し込み口が埋める。
type Meta struct {
	Provider   string
	ID         string
	Name       string
	Authors    map[string]string
	Page       string
	License    string
	LicenseURL string
	Res        string
	FetchedAt  string
	// Remote は File.Name → 元の URL と md5。ArchiveURL は zip 1 つから来た時に全部へ付ける。
	Remote     map[string]Remote
	ArchiveURL string
}

// SourceFile は source.json に残す元の 1 ファイル。
type SourceFile struct {
	Role   Role   `json:"role"`
	Name   string `json:"name"`
	URL    string `json:"url,omitempty"`
	MD5    string `json:"md5,omitempty"`
	SHA256 string `json:"sha256"`
}

// Source は出典の記録。手で書く時は provider・id・name・authors・page・license・licenseUrl だけ書けばよい
// （files・packing・normalConvention・outputs は取り込みが書く）。
type Source struct {
	Provider         string            `json:"provider"`
	ID               string            `json:"id"`
	Name             string            `json:"name,omitempty"`
	Authors          map[string]string `json:"authors,omitempty"`
	Page             string            `json:"page,omitempty"`
	License          string            `json:"license"`
	LicenseURL       string            `json:"licenseUrl,omitempty"`
	FetchedAt        string            `json:"fetchedAt,omitempty"`
	Res              string            `json:"res,omitempty"`
	Files            []SourceFile      `json:"files,omitempty"`
	Packing          string            `json:"packing,omitempty"`
	NormalConvention string            `json:"normalConvention,omitempty"`
	Outputs          map[string]string `json:"outputs,omitempty"`
}

// 出力のファイル名（engine の材質の約束）。
var OutputNames = []string{"albedo.png", "normal.png", "orm.png"}

func Sha256Hex(b []byte) string {
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:])
}

// LoadFolder は dir の下の絵（png・jpg）を、置いてある道のまま File にする。
func LoadFolder(dir string) ([]File, error) {
	var files []File
	err := filepath.Walk(dir, func(p string, info os.FileInfo, err error) error {
		if err != nil {
			return err
		}
		if info.IsDir() {
			return nil
		}
		if e := extOf(p); e != ".png" && e != ".jpg" {
			return nil
		}
		path := p
		rel, _ := filepath.Rel(dir, p)
		files = append(files, File{Name: filepath.ToSlash(rel), Read: func() ([]byte, error) { return os.ReadFile(path) }})
		return nil
	})
	if err != nil {
		return nil, err
	}
	if len(files) == 0 {
		return nil, fmt.Errorf("%s に絵（png・jpg）が無い", dir)
	}
	return files, nil
}

// LoadZip は zip の中の絵を File にする。
func LoadZip(path string) ([]File, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return LoadZipBytes(b)
}

func LoadZipBytes(b []byte) ([]File, error) {
	zr, err := zip.NewReader(bytes.NewReader(b), int64(len(b)))
	if err != nil {
		return nil, fmt.Errorf("zip を開けない: %w", err)
	}
	var files []File
	for _, f := range zr.File {
		if f.FileInfo().IsDir() {
			continue
		}
		if e := extOf(f.Name); e != ".png" && e != ".jpg" {
			continue
		}
		zf := f
		files = append(files, File{Name: zf.Name, Read: func() ([]byte, error) {
			rc, err := zf.Open()
			if err != nil {
				return nil, err
			}
			defer rc.Close()
			return io.ReadAll(rc)
		}})
	}
	if len(files) == 0 {
		return nil, fmt.Errorf("zip の中に絵（png・jpg）が無い")
	}
	return files, nil
}

// Result は取り込んだ結果。
type Result struct {
	Source   Source
	Warnings []string
	// Choices は同じ役の候補が複数あって決まった順で選んだ時の説明（1 行ずつ）。
	Choices []string
}

// MaxSide は取り込める絵の辺の上限（4k）。超える物は AllowLarge で明示する。
const MaxSide = 4096

// Options は置き場。
type Options struct {
	OutDir      string
	CreditsPath string
	// AllowLarge は辺が MaxSide を超える絵も取り込む。
	AllowLarge bool
}

// Import は files から使う組を選び、3 枚の PNG と source.json を outDir に書き、CREDITS.md に 1 行足す。
func Import(files []File, o Options, meta Meta) (Result, error) {
	var res Result
	names := make([]string, len(files))
	byName := map[string]File{}
	for i, f := range files {
		names[i] = f.Name
		byName[f.Name] = f
	}
	sel, err := Select(names)
	if err != nil {
		return res, err
	}

	raw := map[Role][]byte{}
	var srcFiles []SourceFile
	for _, p := range sel.Picks {
		b, err := byName[p.Name].Read()
		if err != nil {
			return res, fmt.Errorf("%s を読めない: %w", p.Name, err)
		}
		if !o.AllowLarge {
			if err := checkSide(b, p.Name); err != nil {
				return res, err
			}
		}
		raw[p.Role] = b
		sf := SourceFile{Role: p.Role, Name: p.Name, SHA256: Sha256Hex(b)}
		if r, ok := meta.Remote[p.Name]; ok {
			sf.URL, sf.MD5 = r.URL, r.MD5
		} else if meta.ArchiveURL != "" {
			sf.URL = meta.ArchiveURL
		}
		srcFiles = append(srcFiles, sf)
	}

	outs, size, err := build(sel, raw)
	if err != nil {
		return res, err
	}
	if err := os.MkdirAll(o.OutDir, 0o755); err != nil {
		return res, err
	}
	outputs := map[string]string{}
	for _, n := range OutputNames {
		if err := os.WriteFile(filepath.Join(o.OutDir, n), outs[n], 0o644); err != nil {
			return res, err
		}
		outputs[n] = Sha256Hex(outs[n])
	}

	src := completeMeta(meta, o.OutDir)
	src.Files = srcFiles
	src.Packing = sel.PackingNote
	src.NormalConvention = sel.NormalNote
	src.Outputs = outputs
	sj, err := json.MarshalIndent(src, "", "  ")
	if err != nil {
		return res, err
	}
	if err := os.WriteFile(filepath.Join(o.OutDir, "source.json"), append(sj, '\n'), 0o644); err != nil {
		return res, err
	}
	if o.CreditsPath != "" {
		if err := UpsertCredits(o.CreditsPath, o.OutDir, src); err != nil {
			return res, err
		}
	}
	res.Source = src
	res.Choices = sel.Choices
	if size >= 2048 {
		mb := float64(size) * float64(size) * 4 * 4 / 3 * 3 / (1024 * 1024)
		res.Warnings = append(res.Warnings, fmt.Sprintf("3 枚で GPU に約 %.0f MB（mip 込み）。project.json の scene3dTextureBudgetMB（既定 256）と並べて足りるか見る", mb))
	}
	if len(sel.Unmatched) > 0 {
		res.Warnings = append(res.Warnings, "名前が当たらず使わなかった絵: "+strings.Join(sel.Unmatched, ", "))
	}
	return res, nil
}

// checkSide は絵を全部解く前に辺を見て、上限を超える物を止める（巨大な絵でメモリを使い切らない）。
func checkSide(b []byte, name string) error {
	cfg, _, err := image.DecodeConfig(bytes.NewReader(b))
	if err != nil {
		return fmt.Errorf("%s の絵を読めない: %w", name, err)
	}
	if cfg.Width > MaxSide || cfg.Height > MaxSide {
		return fmt.Errorf("%s は %dx%d で上限 %d を超える（取り込むなら --force）", name, cfg.Width, cfg.Height, MaxSide)
	}
	return nil
}

// completeMeta は meta から Source の出典の欄を作る。欠けた欄は outDir の手書きの source.json から引き継ぐ。
func completeMeta(m Meta, outDir string) Source {
	s := Source{
		Provider: m.Provider, ID: m.ID, Name: m.Name, Authors: m.Authors, Page: m.Page,
		License: m.License, LicenseURL: m.LicenseURL, FetchedAt: m.FetchedAt, Res: m.Res,
	}
	if prev, ok := ReadSource(filepath.Join(outDir, "source.json")); ok {
		fill := func(dst *string, v string) {
			if *dst == "" {
				*dst = v
			}
		}
		fill(&s.Provider, prev.Provider)
		fill(&s.ID, prev.ID)
		fill(&s.Name, prev.Name)
		fill(&s.Page, prev.Page)
		fill(&s.License, prev.License)
		fill(&s.LicenseURL, prev.LicenseURL)
		if len(s.Authors) == 0 {
			s.Authors = prev.Authors
		}
	}
	if s.Provider == "" {
		s.Provider = "import"
	}
	if s.ID == "" {
		abs, _ := filepath.Abs(outDir)
		s.ID = filepath.Base(abs)
	}
	if s.License == "" {
		s.License = "未記入（source.json の license に書く）"
	}
	return s
}

func ReadSource(path string) (Source, bool) {
	b, err := os.ReadFile(path)
	if err != nil {
		return Source{}, false
	}
	var s Source
	if json.Unmarshal(b, &s) != nil {
		return Source{}, false
	}
	return s, true
}

// OutputsIntact は置いた 3 枚が記録の sha256 のままかを見る（消された・書き換えられた時は取り直す）。
func OutputsIntact(dir string, s Source) bool {
	for _, n := range OutputNames {
		b, err := os.ReadFile(filepath.Join(dir, n))
		if err != nil || Sha256Hex(b) != s.Outputs[n] {
			return false
		}
	}
	return true
}

// build は選んだ元の絵から 3 枚の PNG と、色の絵の辺（大きい方）を作る。
func build(sel Selection, raw map[Role][]byte) (map[string][]byte, int, error) {
	outs := map[string][]byte{}
	ai, err := decodeImage(raw[RoleAlbedo], "色")
	if err != nil {
		return nil, 0, err
	}
	a := toNRGBA(ai)
	if outs["albedo.png"], err = encodePNG(a); err != nil {
		return nil, 0, err
	}

	ni, err := decodeImage(raw[RoleNormal], "法線")
	if err != nil {
		return nil, 0, err
	}
	n := toNRGBA(ni)
	if sel.FlipGreen {
		flipGreen(n)
	}
	if outs["normal.png"], err = encodePNG(n); err != nil {
		return nil, 0, err
	}

	var packed *image.NRGBA
	if b, ok := raw[RoleARM]; ok {
		ri, err := decodeImage(b, "arm")
		if err != nil {
			return nil, 0, err
		}
		packed = toNRGBA(ri)
	} else if b, ok := raw[RoleMR]; ok {
		mi, err := decodeImage(b, "metallicRoughness")
		if err != nil {
			return nil, 0, err
		}
		var ao image.Image
		if ab, ok := raw[RoleAO]; ok {
			if ao, err = decodeImage(ab, "AO"); err != nil {
				return nil, 0, err
			}
		}
		if packed, err = fromMetallicRoughness(toNRGBA(mi), ao); err != nil {
			return nil, 0, err
		}
	} else {
		var in ChannelInputs
		if in.Rough, err = decodeImage(raw[RoleRough], "粗さ"); err != nil {
			return nil, 0, err
		}
		if b, ok := raw[RoleAO]; ok {
			if in.AO, err = decodeImage(b, "AO"); err != nil {
				return nil, 0, err
			}
		}
		if b, ok := raw[RoleMetal]; ok {
			if in.Metal, err = decodeImage(b, "金属"); err != nil {
				return nil, 0, err
			}
		}
		if packed, err = PackORM(in); err != nil {
			return nil, 0, err
		}
	}
	if n.Bounds() != a.Bounds() || packed.Bounds() != a.Bounds() {
		return nil, 0, fmt.Errorf("絵の大きさがそろっていない: 色 %dx%d・法線 %dx%d・ORM %dx%d",
			a.Bounds().Dx(), a.Bounds().Dy(), n.Bounds().Dx(), n.Bounds().Dy(), packed.Bounds().Dx(), packed.Bounds().Dy())
	}
	if outs["orm.png"], err = encodePNG(packed); err != nil {
		return nil, 0, err
	}
	size := a.Bounds().Dx()
	if h := a.Bounds().Dy(); h > size {
		size = h
	}
	return outs, size, nil
}

// Snippet は材質に貼れる Flix の数行（材質の Doc は 3 本のゲームで同じ写しが出るまで作らない）。
func Snippet(dir string) string {
	return fmt.Sprintf("貼れる Flix（%s の albedo.png・normal.png・orm.png を Texture3d.decodeUsing で読み、場面の textures に載せた後）:\n", filepath.ToSlash(dir)) +
		`  let m = Scene3d.texturedMaterial(Texture3d.name(albedo), ShaderDoc.FilterMode.Linear)
      |> Scene3d.withNormalMap({ texture = Texture3d.name(normal), strength = 1.0 })
      |> Scene3d.withMetallicRoughnessTexture(Texture3d.name(orm))
      |> Scene3d.withOcclusionTexture(Texture3d.name(orm), 1.0)
`
}

const creditsHeader = "# Credits\n\n| 置き場 | 名前 | 元の頁 | 作者 | 規約 |\n|---|---|---|---|---|\n"

// CreditsToken は CREDITS.md の名前の欄に入れる、取り込み元の印。
func CreditsToken(s Source) string { return "(" + s.Provider + ":" + s.ID + ")" }

func escapeCell(s string) string { return strings.ReplaceAll(s, "|", "/") }

func authorsText(a map[string]string) string {
	names := make([]string, 0, len(a))
	for n := range a {
		names = append(names, n)
	}
	sort.Strings(names)
	parts := make([]string, 0, len(names))
	for _, n := range names {
		if a[n] != "" {
			parts = append(parts, fmt.Sprintf("%s (%s)", n, a[n]))
		} else {
			parts = append(parts, n)
		}
	}
	return strings.Join(parts, ", ")
}

// creditsCell は置き場の欄の字。CREDITS.md のあるフォルダから見た道にする（同じ id でも置き場が違えば別の行）。
func creditsCell(creditsPath, dir string) string {
	ca, err1 := filepath.Abs(creditsPath)
	da, err2 := filepath.Abs(dir)
	if err1 == nil && err2 == nil {
		if rel, err := filepath.Rel(filepath.Dir(ca), da); err == nil {
			return filepath.ToSlash(rel) + "/"
		}
	}
	return filepath.ToSlash(filepath.Clean(dir)) + "/"
}

func rowStart(cell string) string { return "| " + escapeCell(cell) + " |" }

// UpsertCredits は CREDITS.md の表に、この材質の行を足す。置き場の欄が同じ行があれば置き換える
// （手の取り込みは id が置き場の名前なので、id では別の置き場の同名と取り違える）。
func UpsertCredits(path, dir string, s Source) error {
	name := s.Name
	if name == "" {
		name = s.ID
	}
	cell := creditsCell(path, dir)
	row := fmt.Sprintf("| %s | %s %s | %s | %s | %s |",
		escapeCell(cell), escapeCell(name), CreditsToken(s), s.Page, escapeCell(authorsText(s.Authors)), escapeCell(s.License))
	b, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	text := string(b)
	if os.IsNotExist(err) {
		text = creditsHeader
	}
	lines := strings.Split(strings.TrimRight(text, "\n"), "\n")
	replaced := false
	for i, l := range lines {
		if strings.HasPrefix(l, rowStart(cell)) {
			lines[i] = row
			replaced = true
			break
		}
	}
	if !replaced {
		lines = append(lines, row)
	}
	if d := filepath.Dir(path); d != "." {
		if err := os.MkdirAll(d, 0o755); err != nil {
			return err
		}
	}
	return os.WriteFile(path, []byte(strings.Join(lines, "\n")+"\n"), 0o644)
}

// Check は root の下の source.json の置き場が CREDITS.md の表にあるかを見る（出典の書き忘れ）。
func Check(root, creditsPath string) (checked int, missing []string) {
	credits, _ := os.ReadFile(creditsPath)
	_ = filepath.Walk(root, func(p string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() || info.Name() != "source.json" {
			return nil
		}
		if _, ok := ReadSource(p); !ok {
			missing = append(missing, p+"（読めない）")
			return nil
		}
		checked++
		cell := creditsCell(creditsPath, filepath.Dir(p))
		found := false
		for _, l := range strings.Split(string(credits), "\n") {
			if strings.HasPrefix(l, rowStart(cell)) {
				found = true
				break
			}
		}
		if !found {
			missing = append(missing, fmt.Sprintf("%s（%s の表に置き場 %s が無い）", p, creditsPath, cell))
		}
		return nil
	})
	sort.Strings(missing)
	return
}

// FindGameRoot は start から上へ flix.toml を探し、あるフォルダ（ゲームの根）を返す。
func FindGameRoot(start string) (string, bool) {
	dir, err := filepath.Abs(start)
	if err != nil {
		return "", false
	}
	for {
		if _, err := os.Stat(filepath.Join(dir, "flix.toml")); err == nil {
			return dir, true
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return "", false
		}
		dir = parent
	}
}
