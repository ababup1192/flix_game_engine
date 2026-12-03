// Package teximport は、どこで落とした PBR の絵の組（色・法線・粗さ・AO・金属）でも、
// engine の材質の約束どおりの 3 枚（albedo.png・normal.png・orm.png）に揃える。
//
// 取り先（Poly Haven・ambientCG・手で落とした zip）の違いは、ファイル名の揺れとしてここの表 1 つに吸い、
// 取りに行く所（texfetch）は取り先ごとの API の違いだけを持つ。
package teximport

import (
	"fmt"
	"path/filepath"
	"sort"
	"strings"
)

// Role は材質の絵の役。
type Role string

const (
	RoleAlbedo Role = "albedo"
	RoleNormal Role = "normal"
	RoleARM    Role = "arm"
	// RoleMR は glTF 流の詰めた metallicRoughness（G = 粗さ・B = 金属。R は使わない）。
	RoleMR    Role = "metallicRoughness"
	RoleRough Role = "roughness"
	RoleAO    Role = "ao"
	RoleMetal Role = "metallic"
	// RoleHeight は当たったが使わない（engine の材質に高さの絵の口が無い）。
	RoleHeight Role = "height"
)

// Flavor は法線の向きの印。
type Flavor int

const (
	// FlavorPlain は向きの印が名前に無い（GL 向きとみなして、その旨を source.json に残す）。
	FlavorPlain Flavor = iota
	FlavorGL
	FlavorDX
)

// 名前の当て方の表。engine の約束（albedo は sRGB・法線は緑が +Y の GL 向き・ORM は R = AO・G = 粗さ・B = 金属）にそろえる所は
// ここだけ。名前は小文字にして、記号で区切った語（と隣り合う 2 語をつないだ字）で引く。
var tokenRoles = map[string]struct {
	role   Role
	flavor Flavor
}{
	"diffuse": {RoleAlbedo, 0}, "diff": {RoleAlbedo, 0}, "albedo": {RoleAlbedo, 0}, "basecolor": {RoleAlbedo, 0},
	"base_color": {RoleAlbedo, 0}, "color": {RoleAlbedo, 0}, "colour": {RoleAlbedo, 0}, "col": {RoleAlbedo, 0},

	"nor_gl": {RoleNormal, FlavorGL}, "normal_gl": {RoleNormal, FlavorGL}, "normalgl": {RoleNormal, FlavorGL}, "nrm_gl": {RoleNormal, FlavorGL},
	"nor_ogl": {RoleNormal, FlavorGL}, "normal_ogl": {RoleNormal, FlavorGL}, "normalogl": {RoleNormal, FlavorGL}, "nrm_ogl": {RoleNormal, FlavorGL},
	"nor_opengl": {RoleNormal, FlavorGL}, "normal_opengl": {RoleNormal, FlavorGL}, "normalopengl": {RoleNormal, FlavorGL}, "nrm_opengl": {RoleNormal, FlavorGL},
	"nor_dx": {RoleNormal, FlavorDX}, "normal_dx": {RoleNormal, FlavorDX}, "normaldx": {RoleNormal, FlavorDX}, "nrm_dx": {RoleNormal, FlavorDX},
	"nor_directx": {RoleNormal, FlavorDX}, "normal_directx": {RoleNormal, FlavorDX}, "normaldirectx": {RoleNormal, FlavorDX}, "nrm_directx": {RoleNormal, FlavorDX},
	"normal": {RoleNormal, FlavorPlain}, "nor": {RoleNormal, FlavorPlain}, "nrm": {RoleNormal, FlavorPlain},

	"arm": {RoleARM, 0}, "orm": {RoleARM, 0},
	"metallicroughness": {RoleMR, 0}, "metallic_roughness": {RoleMR, 0}, "metalrough": {RoleMR, 0},
	"metal_rough": {RoleMR, 0}, "mr": {RoleMR, 0},
	"rough": {RoleRough, 0}, "roughness": {RoleRough, 0},
	"ao": {RoleAO, 0}, "occlusion": {RoleAO, 0}, "ambientocclusion": {RoleAO, 0}, "ambient_occlusion": {RoleAO, 0},
	"metal": {RoleMetal, 0}, "metallic": {RoleMetal, 0}, "metalness": {RoleMetal, 0},

	"height": {RoleHeight, 0}, "disp": {RoleHeight, 0}, "displacement": {RoleHeight, 0}, "bump": {RoleHeight, 0},
}

func tokensOf(name string) []string {
	base := strings.ToLower(strings.TrimSuffix(filepath.Base(name), filepath.Ext(name)))
	return strings.FieldsFunc(base, func(r rune) bool {
		return !(r >= 'a' && r <= 'z' || r >= '0' && r <= '9')
	})
}

func isNumber(s string) bool {
	if s == "" {
		return false
	}
	for _, r := range s {
		if r < '0' || r > '9' {
			return false
		}
	}
	return true
}

// 名前の末尾に付く大きさ（1k・2k）と形式（jpg・png）の語。役の語ではないので読み飛ばす。
func isSuffixNoise(t string) bool {
	switch t {
	case "jpg", "jpeg", "png":
		return true
	}
	return len(t) >= 2 && t[len(t)-1] == 'k' && isNumber(t[:len(t)-1])
}

// RoleOfName はファイル名（拡張子はあってもなくてもよい）から役を当てる。
// 役の語は名前の末尾（大きさ・形式の語を除いた最後の区切りの後ろ）だけから探す。
// 素材の名前そのものに rough や metal が入っていても（rough_stone_diff・metal_plate）、役と取り違えない。
func RoleOfName(name string) (Role, Flavor, bool) {
	t := tokensOf(name)
	for len(t) > 0 && isSuffixNoise(t[len(t)-1]) {
		t = t[:len(t)-1]
	}
	n := len(t)
	if n == 0 {
		return "", 0, false
	}
	if n >= 2 && t[n-2] == "col" && isNumber(t[n-1]) { // col_01
		return RoleAlbedo, 0, true
	}
	if n >= 2 {
		if r, ok := tokenRoles[t[n-2]+"_"+t[n-1]]; ok {
			return r.role, r.flavor, true
		}
	}
	if r, ok := tokenRoles[t[n-1]]; ok {
		return r.role, r.flavor, true
	}
	return "", 0, false
}

// Pick は選んだ 1 ファイル。
type Pick struct {
	Role Role
	Name string
}

// Selection は材質 1 つを作るのに使うファイルの組。
type Selection struct {
	// Picks は albedo・normal・arm（か roughness・ao・metallic）の順。
	Picks     []Pick
	FlipGreen bool
	// NormalNote は法線の向きをどう決めたか（source.json に残す）。
	NormalNote string
	// PackingNote は orm.png の詰め方（source.json に残す）。
	PackingNote string
	// Choices は同じ役の候補が複数あって決まった順で選んだ時の 1 行ずつ（何を選んだか）。
	Choices []string
	// Unmatched は使えそうでなかった（名前が当たらない）絵のファイル。
	Unmatched []string
}

func (s Selection) PickOf(r Role) (Pick, bool) {
	for _, p := range s.Picks {
		if p.Role == r {
			return p, true
		}
	}
	return Pick{}, false
}

func extOf(name string) string {
	e := strings.ToLower(filepath.Ext(name))
	if e == ".jpeg" {
		return ".jpg"
	}
	return e
}

func formatRank(role Role, ext string) int {
	// 出力は必ず PNG に作り直すので、元も無劣化の png を先に選ぶ（色も同じ）。
	order := []string{".png", ".jpg"}
	for i, e := range order {
		if e == ext {
			return i
		}
	}
	return len(order)
}

type cand struct {
	name   string
	flavor Flavor
}

func stemOf(name string) string { return strings.TrimSuffix(name, filepath.Ext(name)) }

// resolutionOf は名前の中の大きさの語（1k・2k・4k）を数にする。無ければ 0。
func resolutionOf(name string) int {
	best := 0
	for _, t := range tokensOf(name) {
		if len(t) >= 2 && t[len(t)-1] == 'k' && isNumber(t[:len(t)-1]) {
			n := 0
			fmt.Sscanf(t[:len(t)-1], "%d", &n)
			if n > best {
				best = n
			}
		}
	}
	return best
}

// nameWords は大きさ・形式の語を除いた語の数。rough_ao より ao、col_01 より diffuse のように、
// 語が少ない（飾りの無い）名前を同じ役の本命とみなす。
func nameWords(name string) int {
	t := tokensOf(name)
	for len(t) > 0 && isSuffixNoise(t[len(t)-1]) {
		t = t[:len(t)-1]
	}
	return len(t)
}

// bestOf は同じ役の候補から 1 枚を決まった順で選ぶ: 名前の語が少ない順 → 大きさが大きい順 → png 先 → 名前順。
// 茎（拡張子を除いた名前）が複数あって選んだ時は、何を選んで何を捨てたかの 1 行を返す。
func bestOf(role Role, cs []cand) (cand, string) {
	sorted := append([]cand(nil), cs...)
	sort.SliceStable(sorted, func(i, j int) bool {
		a, b := sorted[i].name, sorted[j].name
		if wa, wb := nameWords(a), nameWords(b); wa != wb {
			return wa < wb
		}
		if ra, rb := resolutionOf(a), resolutionOf(b); ra != rb {
			return ra > rb
		}
		if fa, fb := formatRank(role, extOf(a)), formatRank(role, extOf(b)); fa != fb {
			return fa < fb
		}
		return a < b
	})
	chosen := sorted[0]
	stems := map[string]bool{stemOf(chosen.name): true}
	var others []string
	for _, c := range sorted[1:] {
		if !stems[stemOf(c.name)] {
			stems[stemOf(c.name)] = true
			others = append(others, c.name)
		}
	}
	if len(others) == 0 {
		return chosen, ""
	}
	return chosen, fmt.Sprintf("%s: %s を選んだ（ほかの候補: %s。名前の語が少ない順・大きさが大きい順・png 先で決めた）",
		role, chosen.name, strings.Join(others, ", "))
}

var roleLabels = map[Role]string{
	RoleAlbedo: "色（diffuse・diff・albedo・basecolor・col・color のどれか）",
	RoleNormal: "法線（nor_gl・nor_dx・normal のどれか）",
	RoleRough:  "粗さ（rough・roughness か、詰めた arm・orm・metallicRoughness）",
}

// Select は名前の一覧から、使うファイルの組を決める。名前は拡張子付き（パスがあってもよい）。
// 足りない役があれば、何が足りないかと見つけた名前の一覧を付けて Err にする（黙って色だけにしない）。
func Select(names []string) (Selection, error) {
	byRole := map[Role][]cand{}
	var sel Selection
	var seen []string
	sorted := append([]string(nil), names...)
	sort.Strings(sorted)
	for _, n := range sorted {
		ext := extOf(n)
		if ext != ".png" && ext != ".jpg" {
			continue
		}
		seen = append(seen, n)
		role, fl, ok := RoleOfName(n)
		if !ok {
			sel.Unmatched = append(sel.Unmatched, n)
			continue
		}
		if role == RoleHeight {
			continue
		}
		byRole[role] = append(byRole[role], cand{n, fl})
	}

	pick := func(role Role) (*Pick, error) {
		cs := byRole[role]
		if len(cs) == 0 {
			return nil, nil
		}
		c, note := bestOf(role, cs)
		if note != "" {
			sel.Choices = append(sel.Choices, note)
		}
		return &Pick{role, c.name}, nil
	}

	albedo, err := pick(RoleAlbedo)
	if err != nil {
		return sel, err
	}
	normal, flip, note, choice, err := pickNormal(byRole[RoleNormal])
	if err != nil {
		return sel, err
	}
	if choice != "" {
		sel.Choices = append(sel.Choices, choice)
	}
	arm, err := pick(RoleARM)
	if err != nil {
		return sel, err
	}
	mr, err := pick(RoleMR)
	if err != nil {
		return sel, err
	}
	rough, err := pick(RoleRough)
	if err != nil {
		return sel, err
	}
	ao, err := pick(RoleAO)
	if err != nil {
		return sel, err
	}
	metal, err := pick(RoleMetal)
	if err != nil {
		return sel, err
	}

	var missing []string
	if albedo == nil {
		missing = append(missing, roleLabels[RoleAlbedo])
	}
	if normal == nil {
		missing = append(missing, roleLabels[RoleNormal])
	}
	if arm == nil && mr == nil && rough == nil {
		missing = append(missing, roleLabels[RoleRough])
	}
	if len(missing) > 0 {
		return sel, fmt.Errorf("足りない絵: %s。見つけた絵のファイル: [%s]。名前が当たらなかった物: [%s]",
			strings.Join(missing, "、"), strings.Join(seen, ", "), strings.Join(sel.Unmatched, ", "))
	}

	sel.Picks = []Pick{*albedo, *normal}
	sel.FlipGreen = flip
	sel.NormalNote = note
	if arm != nil {
		sel.Picks = append(sel.Picks, *arm)
		sel.PackingNote = "orm.png: arm（orm）をそのまま使った（R = AO・G = 粗さ・B = 金属）"
		return sel, nil
	}
	if mr != nil {
		sel.Picks = append(sel.Picks, *mr)
		sel.PackingNote = "orm.png: 詰めた metallicRoughness の G = 粗さ・B = 金属を使い、R = AO に"
		if ao != nil {
			sel.Picks = append(sel.Picks, *ao)
			sel.PackingNote += "別の AO の絵を入れた"
		} else {
			sel.PackingNote += "白（AO の絵が無い）を入れた"
		}
		return sel, nil
	}
	sel.Picks = append(sel.Picks, *rough)
	sel.PackingNote = "orm.png: R = AO・G = 粗さ・B = 金属に詰めた"
	if ao != nil {
		sel.Picks = append(sel.Picks, *ao)
	} else {
		sel.PackingNote += "（AO の絵が無いので白）"
	}
	if metal != nil {
		sel.Picks = append(sel.Picks, *metal)
	} else {
		sel.PackingNote += "（金属の絵が無いので 0）"
	}
	return sel, nil
}

// pickNormal は GL 向き → 向きの印なし → DX 向き（緑を反転）の順に選ぶ。
func pickNormal(cs []cand) (*Pick, bool, string, string, error) {
	for _, want := range []Flavor{FlavorGL, FlavorPlain, FlavorDX} {
		var group []cand
		for _, c := range cs {
			if c.flavor == want {
				group = append(group, c)
			}
		}
		if len(group) == 0 {
			continue
		}
		c, choice := bestOf(RoleNormal, group)
		p := &Pick{RoleNormal, c.name}
		switch want {
		case FlavorGL:
			return p, false, "normal.png: GL 向き（OpenGL・glTF。緑が +Y）の絵をそのまま使った", choice, nil
		case FlavorPlain:
			return p, false, "normal.png: 向きの印が名前に無いので GL 向きとみなして使った（DX 向きなら nor_dx の名前にして取り直す）", choice, nil
		default:
			return p, true, "normal.png: DX 向きの絵だけだったので緑を反転して GL 向き（OpenGL・glTF）にした", choice, nil
		}
	}
	return nil, false, "", "", nil
}
