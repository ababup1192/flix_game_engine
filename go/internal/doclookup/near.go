package doclookup

// check の「Undefined name 'A.b'」「Definition 'A.b' is not accessible」に添える直しの 1 行。
// 先に完全一致で分け（use 漏れ・根の構文エラー・pub でない）、当たらなければ近い名前を出す。

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/suggest"
)

// FixQuery は直しを引く問い。Kind は name・type・access。Mod が空なら Mod なしの名前。
type FixQuery struct {
	Kind      string
	Mod       string
	Ident     string
	RootFiles map[string]bool // 構文エラーの根があるファイル（宣言はあっても読めていない所）
}

// LoadFixNames は直しを引く名前の表（engine の api・ゲームの src・Flix の標準ライブラリ）を読む。
// 規約が読めなければ nil。標準ライブラリの jar が無ければ api と src だけ。
func LoadFixNames(engine, game string) *NameTable {
	r, err := LoadRules(engine)
	if err != nil {
		return nil
	}
	t := loadNames(engine, game, r)
	for i := range r.Sources {
		s := r.Sources[i]
		if s.Kind != KindStdlib || s.Jar == "" {
			continue
		}
		jar := filepath.Join(engine, filepath.FromSlash(s.Jar))
		if _, err := os.Stat(jar); err != nil {
			break
		}
		if ns, err := loadStdlibNames(jar, s); err == nil {
			t.Add(ns...)
		}
		break
	}
	return t
}

// IsAPIMod は engine の api に mod があるか（use fge::{mod} で入れる物か）。
func (t *NameTable) IsAPIMod(mod string) bool {
	for _, n := range t.Mod(mod) {
		if n.Kind == KindAPI {
			return true
		}
	}
	return false
}

// ExactAny は mod の名前 ident の宣言（完全一致）を pub でない物も含めて返す。
func (t *NameTable) ExactAny(mod, ident string) []Name {
	out := t.Exact(mod, ident)
	for _, i := range t.privByKey[mod+"\x00"+ident] {
		out = append(out, t.priv[i])
	}
	return out
}

// maxDistanceFor は名前の長さごとの編集距離の上限。短い名前（min↔max・get↔set）の的外れを止める。
// 長さ 3 以下は 0（大小の違いだけ）、4 は 1、5〜8 は 2、9 以上は 3。
func maxDistanceFor(n int) int {
	switch {
	case n <= 3:
		return 0
	case n == 4:
		return 1
	case n <= 8:
		return 2
	default:
		return 3
	}
}

// closeName は 2 つの名前が近いか（同じ字は近いと言わない）。部分一致は短い方が 4 字以上の時だけ。
func closeName(a, b string) bool {
	if a == b {
		return false
	}
	la, lb := strings.ToLower(a), strings.ToLower(b)
	if la == lb {
		return true
	}
	short, long := la, lb
	if len([]rune(short)) > len([]rune(long)) {
		short, long = long, short
	}
	if n := len([]rune(short)); n >= 4 && strings.Contains(long, short) {
		return true
	}
	n := len([]rune(la))
	if m := len([]rune(lb)); m < n {
		n = m
	}
	d := suggest.Distance(la, lb)
	// 2 字以上の違いは、頭の 1 字が同じ時だけ近いと言う（beatOf と quatOf のように語尾だけが同じ別の名前を除く）。
	if d >= 2 && la[0] != lb[0] {
		return false
	}
	return d <= maxDistanceFor(n)
}

func kindRank(k Kind) int {
	switch k {
	case KindAPI:
		return 0
	case KindSrc:
		return 1
	default:
		return 2
	}
}

func kindLabel(k Kind) string {
	switch k {
	case KindAPI:
		return "engine"
	case KindSrc:
		return "このゲーム"
	default:
		return "標準"
	}
}

func isTypeDecl(n Name) bool {
	for _, p := range []string{"pub enum ", "pub type alias ", "pub struct ", "pub trait "} {
		if strings.HasPrefix(n.Signature, p) {
			return true
		}
	}
	return false
}

func isDefDecl(n Name) bool { return strings.HasPrefix(n.Signature, "pub def ") }

// FixHint は問いへの直しの 1 行（無ければ空）。上から当たった最初で止める。
func (t *NameTable) FixHint(q FixQuery) string {
	if t == nil || q.Ident == "" {
		return ""
	}
	if q.Mod == "" {
		return t.nearInGame(q)
	}
	// 1. 完全一致が engine の api にある → use 漏れ。
	for _, n := range t.Exact(q.Mod, q.Ident) {
		if n.Kind == KindAPI {
			return fmt.Sprintf("engine の %s がある。use fge::{%s} を mod の頭に", n.Qualified(), q.Mod)
		}
	}
	// 2. 完全一致がゲームの src にあり、そのファイルが根 → 宣言はあるが構文エラーで読めていない。
	for _, n := range t.ExactAny(q.Mod, q.Ident) {
		if n.Kind == KindSrc && q.RootFiles[n.File] {
			return fmt.Sprintf("%s:%d に宣言はあるが、構文エラーで読めていない。根を直す", n.File, n.Line)
		}
	}
	// 3. 完全一致が pub でない宣言 → pub が要る。同名の pub が別の Mod にあれば案内する。
	if q.Kind == "access" || len(t.privateExact(q.Mod, q.Ident)) > 0 {
		hint := fmt.Sprintf("%s.%s は pub でない", q.Mod, q.Ident)
		if alts := t.sameIdentElsewhere(q.Mod, q.Ident, 2); len(alts) > 0 {
			hint += "。同名の pub: " + joinNames(alts)
		}
		return hint
	}
	// 4. 近い名前: 同名が別の Mod → 同じ Mod の近い名前 → Mod が表に無ければ近い Mod。
	var parts []string
	if alts := t.sameIdentElsewhere(q.Mod, q.Ident, 3); len(alts) > 0 {
		parts = append(parts, "同名: "+joinNames(alts))
	}
	if near := t.nearInMod(q); len(near) > 0 {
		parts = append(parts, "近い: "+joinNames(near))
	}
	if !t.HasMod(q.Mod) {
		if mods := t.nearMods(q.Mod, 2); len(mods) > 0 {
			parts = append(parts, "近い Mod: "+strings.Join(mods, "・"))
		}
	}
	return strings.Join(parts, " / ")
}

func (t *NameTable) privateExact(mod, ident string) []Name {
	var out []Name
	for _, i := range t.privByKey[mod+"\x00"+ident] {
		out = append(out, t.priv[i])
	}
	return out
}

// sameIdentElsewhere は mod 以外の Mod にある、同じ名前（大小を問わない）の pub の宣言（engine → ゲーム → 標準の順）。
func (t *NameTable) sameIdentElsewhere(mod, ident string, max int) []Name {
	var out []Name
	for _, n := range t.sameIdent(ident) {
		if n.Mod != mod {
			out = append(out, n)
		}
	}
	return pickTop(out, max)
}

// nearInMod は同じ Mod の中の近い名前（pub）。距離の小さい順。
func (t *NameTable) nearInMod(q FixQuery) []Name {
	var out []Name
	for _, n := range t.Mod(q.Mod) {
		if !wantKind(q.Kind, n) {
			continue
		}
		if closeName(q.Ident, n.Ident) {
			out = append(out, n)
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		return suggest.Distance(q.Ident, out[i].Ident) < suggest.Distance(q.Ident, out[j].Ident)
	})
	return dedupeTop(out, 3)
}

// nearInGame は Mod なしの名前の近い名前。ゲームの src だけを見る（別 Mod の同名で誤誘導しない）。
func (t *NameTable) nearInGame(q FixQuery) string {
	var out []Name
	consider := func(n Name) {
		if n.Kind == KindSrc && wantKind(q.Kind, n) && closeName(q.Ident, n.Ident) {
			out = append(out, n)
		}
	}
	for _, n := range t.names {
		consider(n)
	}
	for _, n := range t.priv {
		consider(n)
	}
	sort.SliceStable(out, func(i, j int) bool {
		return suggest.Distance(q.Ident, out[i].Ident) < suggest.Distance(q.Ident, out[j].Ident)
	})
	if out = dedupeTop(out, 3); len(out) > 0 {
		return "近い: " + joinNames(out)
	}
	if q.Kind == "type" {
		return "まだ書いていない型か use の漏れ"
	}
	return ""
}

func wantKind(kind string, n Name) bool {
	switch kind {
	case "type":
		return isTypeDecl(n)
	case "name", "access":
		return isDefDecl(n) || n.Eff != ""
	}
	return true
}

// nearMods は表に無い Mod 名に近い Mod（`Maths` → `Num`）。
func (t *NameTable) nearMods(mod string, max int) []string {
	var out []string
	for _, m := range t.Mods() {
		if closeName(mod, m) {
			out = append(out, m)
		}
	}
	sort.SliceStable(out, func(i, j int) bool { return suggest.Distance(mod, out[i]) < suggest.Distance(mod, out[j]) })
	if len(out) > max {
		out = out[:max]
	}
	return out
}

// pickTop は同点を engine → ゲーム → 標準の順に並べて上位 max 件（重複は除く）。
func pickTop(ns []Name, max int) []Name {
	sort.SliceStable(ns, func(i, j int) bool { return kindRank(ns[i].Kind) < kindRank(ns[j].Kind) })
	return dedupeTop(ns, max)
}

// dedupeTop は並びを保ったまま、同じ Mod.名前 を 1 つにして上位 max 件。
func dedupeTop(ns []Name, max int) []Name {
	var out []Name
	seen := map[string]bool{}
	for _, n := range ns {
		if q := n.Qualified(); !seen[q] {
			seen[q] = true
			out = append(out, n)
		}
	}
	if len(out) > max {
		out = out[:max]
	}
	return out
}

func joinNames(ns []Name) string {
	parts := make([]string, len(ns))
	for i, n := range ns {
		parts[i] = fmt.Sprintf("%s（%s）", n.Qualified(), kindLabel(n.Kind))
	}
	return strings.Join(parts, "・")
}
