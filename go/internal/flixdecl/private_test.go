package flixdecl

import (
	"strings"
	"testing"
)

// Private を付けた時だけ、pub の付かない宣言も Private つきで拾う（既定は pub だけ）。
func TestScanPrivateDecls(t *testing.T) {
	text := "mod M {\n    pub def a(): Int32 = 1\n    def b(): Int32 = 2\n    enum E { case X }\n}\n"
	if got := ScanText(text); len(got) != 1 || len(got[0].Decls) != 1 {
		t.Fatalf("既定は pub だけ: %+v", got)
	}
	got := ScanTextWith(text, ScanOptions{Private: true})
	if len(got) != 1 || len(got[0].Decls) != 3 {
		t.Fatalf("got %+v", got)
	}
	for i, wantPriv := range []bool{false, true, true} {
		if got[0].Decls[i].Private != wantPriv {
			t.Errorf("decl %d の Private: %v", i, got[0].Decls[i].Private)
		}
	}
	if !strings.HasPrefix(got[0].Decls[1].Text, "pub def b") {
		t.Errorf("Text に pub を補う: %q", got[0].Decls[1].Text)
	}
}
