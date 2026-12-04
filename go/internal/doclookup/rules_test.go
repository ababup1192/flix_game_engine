package doclookup

import (
	"encoding/json"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"
)

// repoRules は本物の規約データを map で読んだ物（鍵を消して試すため）。
func repoRules(t *testing.T) (rules map[string]any, synonyms []byte) {
	t.Helper()
	b, err := os.ReadFile(filepath.Join(engineRoot, RulesPath))
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(b, &rules); err != nil {
		t.Fatal(err)
	}
	synonyms, err = os.ReadFile(filepath.Join(engineRoot, SynonymsPath))
	if err != nil {
		t.Fatal(err)
	}
	return rules, synonyms
}

// rulesRoot は rules と synonyms を規約データの置き場に書いた一時の engine の根。
func rulesRoot(t *testing.T, rules any, synonyms []byte) string {
	t.Helper()
	root := t.TempDir()
	b, err := json.Marshal(rules)
	if err != nil {
		t.Fatal(err)
	}
	write(t, filepath.Join(root, RulesPath), string(b))
	write(t, filepath.Join(root, SynonymsPath), string(synonyms))
	return root
}

func TestLoadRulesFromRepo(t *testing.T) {
	r, err := LoadRules(engineRoot)
	if err != nil {
		t.Fatal(err)
	}
	if len(r.Sources) == 0 || len(r.synonyms) == 0 {
		t.Errorf("sources か synonym が空: %+v", r)
	}
}

// objectKeys は m の中の object の鍵の道を全部（sources の中と note は除く）。
func objectKeys(m map[string]any, prefix string) []string {
	var out []string
	for k, v := range m {
		if k == "note" || k == "sources" {
			continue
		}
		out = append(out, prefix+k)
		if sub, ok := v.(map[string]any); ok {
			out = append(out, objectKeys(sub, prefix+k+".")...)
		}
	}
	sort.Strings(out)
	return out
}

func deleteKey(m map[string]any, path string) {
	parts := strings.Split(path, ".")
	for _, p := range parts[:len(parts)-1] {
		m = m[p].(map[string]any)
	}
	delete(m, parts[len(parts)-1])
}

func TestLoadRulesNamesEveryMissingKey(t *testing.T) {
	rules, syn := repoRules(t)
	keys := objectKeys(rules, "")
	if len(keys) < 20 {
		t.Fatalf("鍵が少なすぎる（読み方の誤り）: %v", keys)
	}
	for _, key := range keys {
		m, _ := repoRules(t)
		deleteKey(m, key)
		_, err := LoadRules(rulesRoot(t, m, syn))
		if err == nil || !strings.Contains(err.Error(), "に "+key+" がありません") {
			t.Errorf("%s を消したのに名指しで止まらない: %v", key, err)
		}
	}
}

func TestLoadRulesRejectsBadSources(t *testing.T) {
	cases := map[string]map[string]any{
		"知らない種類":      {"kind": "wiki", "glob": "a/*.md", "boost": 1.0},
		"glob と walk": {"kind": "doc", "glob": "a/*.md", "walk": "src", "boost": 1.0},
		"場所なし":        {"kind": "doc", "boost": 1.0},
		"root が違う":    {"kind": "src", "walk": "src", "root": "home", "boost": 1.0},
		"boost が負":    {"kind": "doc", "glob": "a/*.md", "boost": -1.0},
	}
	for name, src := range cases {
		rules, syn := repoRules(t)
		rules["sources"] = []any{src}
		if _, err := LoadRules(rulesRoot(t, rules, syn)); err == nil || !strings.Contains(err.Error(), "sources[0]") {
			t.Errorf("%s: 止まらない: %v", name, err)
		}
	}
}

func TestLoadRulesRejectsUnknownSynonymCount(t *testing.T) {
	rules, syn := repoRules(t)
	rules["query"].(map[string]any)["synonymCountBy"] = "words"
	if _, err := LoadRules(rulesRoot(t, rules, syn)); err == nil || !strings.Contains(err.Error(), "synonymCountBy") {
		t.Errorf("止まらない: %v", err)
	}
}

func TestLoadRulesRejectsUnknownMessageVariable(t *testing.T) {
	rules, syn := repoRules(t)
	rules["messages"].(map[string]any)["none"] = "'{q}' に当たりなし {file}"
	if _, err := LoadRules(rulesRoot(t, rules, syn)); err == nil || !strings.Contains(err.Error(), "{file}") {
		t.Errorf("止まらない: %v", err)
	}
}

func TestLoadRulesRejectsWordInTwoSynonymGroups(t *testing.T) {
	rules, _ := repoRules(t)
	syn := []byte(`{"groups": [["光", "light"], ["照明", "Light"]]}`)
	if _, err := LoadRules(rulesRoot(t, rules, syn)); err == nil || !strings.Contains(err.Error(), `"light" が groups[0] と groups[1]`) {
		t.Errorf("止まらない: %v", err)
	}
}

func TestLoadRulesRejectsWordTwiceInOneSynonymGroup(t *testing.T) {
	rules, _ := repoRules(t)
	syn := []byte(`{"groups": [["光", "light", "光"]]}`)
	if _, err := LoadRules(rulesRoot(t, rules, syn)); err == nil || !strings.Contains(err.Error(), "2 回") {
		t.Errorf("止まらない: %v", err)
	}
}

func TestLoadRulesStopsWithoutSynonymFile(t *testing.T) {
	rules, _ := repoRules(t)
	root := rulesRoot(t, rules, nil)
	os.Remove(filepath.Join(root, SynonymsPath))
	if _, err := LoadRules(root); err == nil {
		t.Error("synonym の表が無いのに止まらない")
	}
}

func TestLoadRulesRejectsIdentifiersWithoutSource(t *testing.T) {
	rules, _ := repoRules(t)
	cases := map[string]string{
		"from が無い":        `{"groups": [["光", "light"]], "identifiers": [{"words": ["lerp", "mix"]}]}`,
		"words が 1 つ":     `{"groups": [["光", "light"]], "identifiers": [{"words": ["lerp"], "from": "Godot"}]}`,
		"2 組に同じ語":         `{"groups": [["光", "light"]], "identifiers": [{"words": ["lerp", "mix"], "from": "a"}, {"words": ["Mix", "blend"], "from": "b"}]}`,
		"identifiers が無い": `{"groups": [["光", "light"]]}`,
	}
	for name, syn := range cases {
		if _, err := LoadRules(rulesRoot(t, rules, []byte(syn))); err == nil || !strings.Contains(err.Error(), "identifiers") {
			t.Errorf("%s: 止まらない: %v", name, err)
		}
	}
}
