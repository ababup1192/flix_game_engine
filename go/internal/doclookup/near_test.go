package doclookup

// 何を守るか: Undefined name の直しが、完全一致（use 漏れ・根・pub でない）を先に分け、
// 近い名前は名前の長さで閾値を変えて出すこと。非 pub を表に持っても今の使い手には pub だけが見えること。

import (
	"strings"
	"testing"
)

func def(kind Kind, mod, ident string, pub bool, file string) Name {
	sig := "pub def " + ident + "(): Int32"
	if !pub {
		sig = "pub def " + ident + "(): Int32" // flixdecl は非 pub にも pub を補う
	}
	return Name{Kind: kind, Mod: mod, Ident: ident, Signature: sig, Pub: pub, File: file, Line: 3}
}

func fixTable() *NameTable {
	t := newNameTable()
	t.Add(
		def(KindAPI, "Num", "clamp", true, ""),
		def(KindAPI, "Num", "sqrt", true, ""),
		def(KindAPI, "Texture3d", "fromArgb", true, ""),
		def(KindStdlib, "String", "indexOf", true, ""),
		def(KindStdlib, "Float64", "clamp", false, ""),
		def(KindStdlib, "Int32", "min", true, ""),
		def(KindStdlib, "Int32", "max", true, ""),
		def(KindSrc, "Battle", "damage", true, "src/Battle.flix"),
		def(KindSrc, "Battle", "beatOf", true, "src/Battle.flix"),
		Name{Kind: KindSrc, Mod: "Battle", Ident: "healAmount", Signature: "pub def healAmount(): Int32", Pub: true, File: "src/Battle.flix", Line: 9},
		Name{Kind: KindSrc, Mod: "Battle", Ident: "Side", Signature: "pub enum Side", Pub: true, File: "src/Battle.flix", Line: 1},
	)
	return t
}

func TestFixHintUseMissingWhenApiHasExact(t *testing.T) {
	got := fixTable().FixHint(FixQuery{Kind: "name", Mod: "Texture3d", Ident: "fromArgb"})
	if !strings.Contains(got, "use fge::{Texture3d}") {
		t.Errorf("got %q", got)
	}
}

func TestFixHintRootFileDeclarationIsUnreadable(t *testing.T) {
	got := fixTable().FixHint(FixQuery{Kind: "name", Mod: "Battle", Ident: "damage", RootFiles: map[string]bool{"src/Battle.flix": true}})
	if !strings.Contains(got, "構文エラーで読めていない") {
		t.Errorf("got %q", got)
	}
}

// 非 pub の完全一致は「pub でない」と言い、同名の pub を案内する（Float64.clamp → Num.clamp）。
func TestFixHintNotAccessiblePointsToPubSameName(t *testing.T) {
	got := fixTable().FixHint(FixQuery{Kind: "access", Mod: "Float64", Ident: "clamp"})
	if !strings.Contains(got, "pub でない") || !strings.Contains(got, "Num.clamp（engine）") {
		t.Errorf("got %q", got)
	}
}

func TestFixHintNearInSameMod(t *testing.T) {
	got := fixTable().FixHint(FixQuery{Kind: "name", Mod: "String", Ident: "indexof2"})
	if !strings.Contains(got, "String.indexOf（標準）") {
		t.Errorf("got %q", got)
	}
}

func TestFixHintSameNameInOtherMod(t *testing.T) {
	got := fixTable().FixHint(FixQuery{Kind: "name", Mod: "Float64", Ident: "sqrt"})
	if !strings.Contains(got, "同名: Num.sqrt（engine）") {
		t.Errorf("got %q", got)
	}
}

func TestFixHintNearMod(t *testing.T) {
	got := fixTable().FixHint(FixQuery{Kind: "name", Mod: "Nun", Ident: "zzzz"})
	if got != "" && !strings.Contains(got, "近い Mod") {
		t.Errorf("got %q", got)
	}
	got = fixTable().FixHint(FixQuery{Kind: "name", Mod: "Texture3", Ident: "fromArgb"})
	if !strings.Contains(got, "Texture3d.fromArgb（engine）") {
		t.Errorf("got %q", got)
	}
}

// 短い名前は暴れさせない: min と max は近い名前にしない。
func TestFixHintShortNamesAreNotClose(t *testing.T) {
	if closeName("min", "max") || closeName("get", "set") || closeName("add", "and") {
		t.Error("長さ 3 以下は大小の違いしか近いと言わない")
	}
	if !closeName("Min", "min") {
		t.Error("大小の違いは近い")
	}
	if !closeName("clamp", "clam") || closeName("clamp", "crab") {
		t.Error("5 字は距離 2 まで、離れた名前は近くない")
	}
	if closeName("load", "lead2") {
		t.Error("4 字は距離 1 まで")
	}
	if !closeName("indexOf", "indexof2") && closeName("ab", "abcdef") {
		t.Error("部分一致は 4 字以上")
	}
}

// Mod なしの名前は、ゲームの src だけを見る。
func TestFixHintModlessSearchesGameOnly(t *testing.T) {
	got := fixTable().FixHint(FixQuery{Kind: "name", Ident: "beatOff"})
	if !strings.Contains(got, "Battle.beatOf（このゲーム）") {
		t.Errorf("got %q", got)
	}
	if strings.Contains(got, "Num.") || strings.Contains(got, "Int32") {
		t.Errorf("別 Mod の同名で誤誘導: %q", got)
	}
}

func TestFixHintTypeSeesOnlyTypes(t *testing.T) {
	got := fixTable().FixHint(FixQuery{Kind: "type", Ident: "Sidd"})
	if !strings.Contains(got, "Battle.Side") {
		t.Errorf("got %q", got)
	}
	got = fixTable().FixHint(FixQuery{Kind: "type", Ident: "Zzzzz"})
	if !strings.Contains(got, "use の漏れ") {
		t.Errorf("got %q", got)
	}
}

// 非 pub は表に入っても、今の使い手（Exact・Mod・Len）には出ない。
func TestPrivateNamesHiddenFromPubReaders(t *testing.T) {
	tb := fixTable()
	if len(tb.Exact("Float64", "clamp")) != 0 {
		t.Error("Exact に非 pub が出ている")
	}
	if len(tb.ExactAny("Float64", "clamp")) != 1 {
		t.Error("ExactAny に非 pub が出ない")
	}
	if tb.HasMod("Float64") {
		t.Error("非 pub だけの Mod が HasMod に出ている")
	}
}

func TestIsAPIMod(t *testing.T) {
	tb := fixTable()
	if !tb.IsAPIMod("Num") || tb.IsAPIMod("String") || tb.IsAPIMod("Battle") {
		t.Error("IsAPIMod が api の Mod だけを言わない")
	}
}
