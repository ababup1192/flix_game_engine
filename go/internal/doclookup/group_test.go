package doclookup

// 何を守るか: guide の api の当たりが Mod ごとに 1 行にまとまり、古い口（scopes.json の legacy）は
// 同じ点なら新しい口の後ろへ沈む（隠さない）こと。まとめは当たりの並びを変えず、recall の床は search の順位で数えるので動かない。

import (
	"path/filepath"
	"strings"
	"testing"
)

const groupDigest = "# API\n\n" +
	"## Sprite — `engine/src/render2d/drawable/Sprite.flix`\n- 旧い絵の描き方。\n  `pub def make(texture: String): Sprite`\n- 旧い絵の描き方を回す。\n  `pub def turn(s: Sprite): Sprite`\n" +
	"## PxSprite — `engine_world/src/PxSprite.flix`\n- 新しい絵の描き方。\n  `pub def draw(texture: String): Item`\n" +
	"## Timeline — `engine_world/src/Timeline.flix`\n- 旧い音の鳴らし方。\n  `pub def soundsBetween(a: Int32): Int32`\n- 新しい音の鳴らし方。\n  `pub def soundsOnClock(a: Int32): Int32`\n"

func groupEngine(t *testing.T, legacy string) string {
	t.Helper()
	engine := guideEngine(t)
	write(t, filepath.Join(engine, "docs", "api-digest", "engine_world.md"), groupDigest)
	if legacy != "" {
		write(t, filepath.Join(engine, "bin", "lint-rules", "scopes.json"), `{"legacy": `+legacy+`}`)
	}
	return engine
}

func TestGuideGroupLineCountsDeclarationsPerMod(t *testing.T) {
	got, _ := guide(t, groupEngine(t, ""), "旧い絵の描き方", GuideOptions{Kinds: []Kind{KindAPI}})
	if !strings.Contains(got, "[api] Sprite（2 件）: turn・make  → bin/fge api Sprite") {
		t.Errorf("同じ Mod の 2 件は 1 行:\n%s", got)
	}
	if strings.Count(got, "[api] Sprite") != 1 {
		t.Errorf("Mod の行は 1 つだけ:\n%s", got)
	}
}

func TestGuideLegacyModIsMarkedAndNotHidden(t *testing.T) {
	engine := groupEngine(t, `{"Sprite": "PxSprite"}`)
	got, _ := guide(t, engine, "絵の描き方", GuideOptions{Kinds: []Kind{KindAPI}})
	px, sp := strings.Index(got, "[api] PxSprite"), strings.Index(got, "[api] Sprite")
	if px < 0 || sp < 0 {
		t.Fatalf("古い口も出す（隠さない）:\n%s", got)
	}
	if px > sp {
		t.Errorf("新しい口が先:\n%s", got)
	}
	if !strings.Contains(got, "（2 件・古い口 → PxSprite）") {
		t.Errorf("古い口の印:\n%s", got)
	}
}

func TestGuideLegacyDeclarationIsSunkAndMarked(t *testing.T) {
	engine := groupEngine(t, `{"Timeline.soundsBetween": "Timeline.soundsOnClock"}`)
	got, _ := guide(t, engine, "音の鳴らし方", GuideOptions{Kinds: []Kind{KindAPI}})
	if !strings.Contains(got, "soundsOnClock・soundsBetween（古い口 → Timeline.soundsOnClock）") {
		t.Errorf("宣言単位の古い口は後ろへ沈んで印が付く:\n%s", got)
	}
}

func TestGuideWithoutLegacyFileHasNoMark(t *testing.T) {
	got, _ := guide(t, groupEngine(t, ""), "絵の描き方", GuideOptions{Kinds: []Kind{KindAPI}})
	if strings.Contains(got, "古い口") {
		t.Errorf("scopes.json が無ければ印は付かない:\n%s", got)
	}
}

// recall の床は search の上位で数える。まとめは出し方だけを変えるので、当たりは増減せず点の順も保つ。
func TestGroupAPIKeepsHitsAndOrder(t *testing.T) {
	s := repoSearcher(t)
	for _, q := range []string{"light", "camera", "sprite", "効果音 時刻表"} {
		hits := s.search(q, []Kind{KindAPI})
		units := s.groupAPI(hits)
		total := 0
		for i, u := range units {
			total += len(u.hits)
			if i > 0 && units[i-1].hits[0].Score < u.hits[0].Score {
				t.Errorf("%q: 単位の並びが点の順でない", q)
			}
		}
		if total != len(hits) {
			t.Errorf("%q: まとめで当たりが増減した %d → %d", q, len(hits), total)
		}
	}
}
