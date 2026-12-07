package docscaffold

import (
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/flixreserved"
)

// 予約語の写しが engine の規約データから漏れていないか。
func TestReservedCoversRulesJSON(t *testing.T) {
	rules, err := flixreserved.LoadRules("../../..")
	if err != nil {
		t.Skipf("engine の木の外: %v", err)
	}
	for w := range rules.Words {
		if !reserved[w] {
			t.Errorf("flix-reserved.json の %q が reserved に無い", w)
		}
	}
}
