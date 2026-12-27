package plugins

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

const baselineFile = ".plugin-baseline.json"
const planFile = "plugin-plan.json"
const nextStep = "bin/fge plugin list brief → bin/fge plugin plan <ID> 名前=役割 ... （使わない場合 none=理由）"

type baseline struct {
	VisualInitial  string `json:",omitempty"`
	BgmInitial     string `json:",omitempty"`
	CatalogInitial string `json:",omitempty"`
	Initial        []string
	Source         string
}
type decision struct {
	Catalog string
	Roles   map[string]string
}

func CatalogID(ds []Decl) string {
	h := sha256.New()
	for _, d := range ds {
		fmt.Fprintf(h, "%s\x00%s\x00%s\x00%q\x00%q\n", d.Name, d.Summary, d.Brief, d.Requires, d.Shared)
	}
	return fmt.Sprintf("%x", h.Sum(nil)[:6])
}
func readJSON(path string, v any) error {
	b, e := os.ReadFile(path)
	if e != nil {
		return e
	}
	if e = json.Unmarshal(b, v); e != nil {
		return fmt.Errorf("%s: %w", path, e)
	}
	return nil
}
func writeJSON(path string, v any) error {
	b, e := json.MarshalIndent(v, "", "  ")
	if e != nil {
		return e
	}
	tmp, e := os.CreateTemp(filepath.Dir(path), ".selection-*")
	if e != nil {
		return e
	}
	defer os.Remove(tmp.Name())
	_, e = tmp.Write(append(b, '\n'))
	closeErr := tmp.Close()
	if e != nil {
		return e
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(tmp.Name(), path)
}
func installed(game string) ([]string, error) {
	var p struct{ Plugins []string }
	e := readJSON(filepath.Join(game, "project.json"), &p)
	return p.Plugins, e
}
func sourceID(game string) (string, error) {
	h := sha256.New()
	e := filepath.WalkDir(filepath.Join(game, "src"), func(path string, d fs.DirEntry, e error) error {
		if e != nil {
			return e
		}
		if d.IsDir() || !strings.HasSuffix(path, ".flix") {
			return nil
		}
		data, e := os.ReadFile(path)
		if e != nil {
			return e
		}
		rel, e := filepath.Rel(game, path)
		if e != nil {
			return e
		}
		fmt.Fprintf(h, "%s\x00%x\n", filepath.ToSlash(rel), sha256.Sum256(lf(data)))
		return nil
	})
	return fmt.Sprintf("%x", h.Sum(nil)), e
}

// StartSelection records only the template or an existing game's initial state.
func StartSelection(game string) error { return StartTemplate(game, Initials{}) }

// Initials は作った時のゲームの指紋。空の欄は、その決まりを求めない。
type Initials struct{ Visual, Bgm, Catalog string }

func StartTemplate(game string, at Initials) error {
	path := filepath.Join(game, baselineFile)
	if _, e := os.Lstat(path); e == nil {
		return nil
	} else if !os.IsNotExist(e) {
		return e
	}
	initial, e := installed(game)
	if e != nil {
		return e
	}
	src, e := sourceID(game)
	if e != nil {
		return e
	}
	return writeJSON(path, baseline{Initial: initial, Source: src, VisualInitial: at.Visual, BgmInitial: at.Bgm, CatalogInitial: at.Catalog})
}
func (p decision) allowed(ds []Decl) (map[string]bool, error) {
	allow := map[string]bool{}
	if len(p.Roles) == 0 {
		return nil, fmt.Errorf("選定が空です。%s", nextStep)
	}
	for name, why := range p.Roles {
		if strings.TrimSpace(why) == "" || strings.TrimSpace(why) == name {
			return nil, fmt.Errorf("%s の役割を記入してください", name)
		}
		if name == "none" {
			if len(p.Roles) != 1 {
				return nil, fmt.Errorf("none は単独で指定してください")
			}
			continue
		}
		chain, e := chainOf(ds, name)
		if e != nil {
			return nil, e
		}
		for _, d := range chain {
			allow[d.Name] = true
		}
	}
	return allow, nil
}
func Plan(game string, ds []Decl, args []string) (string, error) {
	if len(args) < 2 || args[0] != CatalogID(ds) {
		return "", fmt.Errorf("一覧IDを確認してください。%s", nextStep)
	}
	if e := checkGameRoot(game); e != nil {
		return "", e
	}
	p := decision{args[0], map[string]string{}}
	for _, arg := range args[1:] {
		name, why, ok := strings.Cut(arg, "=")
		if _, dup := p.Roles[name]; dup || !ok {
			return "", fmt.Errorf("選定が重複または不正です。%s", nextStep)
		}
		p.Roles[name] = why
	}
	allow, e := p.allowed(ds)
	if e != nil {
		return "", e
	}
	if e = StartSelection(game); e != nil {
		return "", e
	}
	var b baseline
	if e = readJSON(filepath.Join(game, baselineFile), &b); e != nil {
		return "", e
	}
	current, e := installed(game)
	if e != nil {
		return "", e
	}
	for _, n := range current {
		if !allow[n] && !slices.Contains(b.Initial, n) {
			return "", fmt.Errorf("導入済みの %s も含めてください", n)
		}
	}
	var notes []string
	for n := range allow {
		if _, explicit := p.Roles[n]; !explicit {
			notes = append(notes, "依存 "+n)
		}
	}
	owners := map[string][]string{}
	for _, d := range ds {
		if allow[d.Name] || slices.Contains(b.Initial, d.Name) {
			for _, role := range d.Shared {
				owners[role] = append(owners[role], d.Name)
			}
		}
	}
	for role, names := range owners {
		if len(names) > 1 {
			notes = append(notes, fmt.Sprintf("%s が重複します（%s）。管理する側を決めてください", role, strings.Join(names, ", ")))
		}
	}
	slices.Sort(notes)
	return strings.Join(append([]string{planFile + " に記録"}, notes...), "\n"), writeJSON(filepath.Join(game, planFile), p)
}

// VerifySelection is shared by installation, check (before cache) and precommit.
func VerifySelection(game, engine, add string) error {
	var b baseline
	e := readJSON(filepath.Join(game, baselineFile), &b)
	if os.IsNotExist(e) {
		if _, err := os.Stat(filepath.Join(game, planFile)); !os.IsNotExist(err) {
			return fmt.Errorf("%s がありません。選定を再確認してください", baselineFile)
		}
		return nil
	}
	if e != nil {
		return e
	}
	current, e := installed(game)
	if e != nil {
		return e
	}
	var p decision
	e = readJSON(filepath.Join(game, planFile), &p)
	if os.IsNotExist(e) {
		if add == "" && slices.Equal(current, b.Initial) {
			src, err := sourceID(game)
			if err != nil {
				return err
			}
			if src == b.Source {
				return nil
			}
		}
		return fmt.Errorf("プラグイン選定が未記録です。%s", nextStep)
	}
	if e != nil {
		return e
	}
	ds, e := Load(engine)
	if e != nil {
		return e
	}
	if p.Catalog != CatalogID(ds) {
		return fmt.Errorf("プラグイン一覧が変わりました。%s", nextStep)
	}
	allow, e := p.allowed(ds)
	if e != nil {
		return e
	}
	if add != "" {
		current = append(current, add)
	}
	for _, n := range current {
		if !allow[n] && !slices.Contains(b.Initial, n) {
			return fmt.Errorf("%s は計画外です。%s", n, nextStep)
		}
	}
	return nil
}

func VisualInitial(game string) (string, error) {
	b, err := readBaseline(game)
	return b.VisualInitial, err
}

// BgmInitial は作った時のゲームの指紋。空なら、BGM の計画を求める前の版で作ったゲーム。
func BgmInitial(game string) (string, error) {
	b, err := readBaseline(game)
	return b.BgmInitial, err
}

// CatalogInitial は作った時のゲームの指紋。空なら、カタログを求める前の版で作ったゲーム。
func CatalogInitial(game string) (string, error) {
	b, err := readBaseline(game)
	return b.CatalogInitial, err
}

func readBaseline(game string) (baseline, error) {
	var b baseline
	err := readJSON(filepath.Join(game, baselineFile), &b)
	if os.IsNotExist(err) {
		return baseline{}, nil
	}
	return b, err
}
