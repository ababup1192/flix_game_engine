package syncagents

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestPluginSuggestionsByTopic(t *testing.T) {
	root := splitFixture(t)
	write(t, root, "plugins/lathe/plugin.json", `{"name":"lathe","code":"copy","uses":["3d"],"summary":"輪郭を回す。詳細は別に載せる"}`, 0644)
	write(t, root, "plugins/lathe/example.flix", "mod LatheExample {}", 0644)
	write(t, root, "plugins/grid/plugin.json", `{"name":"grid","code":"copy","summary":"升目"}`, 0644)
	write(t, root, "plugins/save/plugin.json", `{"name":"save","code":"copy","summary":"記録"}`, 0644)
	write(t, root, "agents-pack/plugin-topics.json", `{"grid":["2d-pixel"],"save":["all"]}`, 0644)
	for _, tc := range []struct {
		project     string
		want, avoid []string
	}{
		{topics3d, []string{"輪郭を回す", "plugin add lathe --example", "plugin add save"}, []string{"plugin add grid", "詳細は別"}},
		{`{"agentDocs":{"topics":["2d-pixel"]}}`, []string{"plugin add grid"}, []string{"plugin add lathe"}},
		{`{"agentDocs":{"topics":["all"]}}`, []string{"plugin add save"}, []string{"plugin add lathe", "plugin add grid"}},
		{`{"plugins":["lathe"]}`, []string{"lathe（導入済み）"}, []string{"plugin add lathe"}},
	} {
		body := syncedAgentsMd(t, root, tc.project)
		for _, s := range tc.want {
			if !strings.Contains(body, s) {
				t.Errorf("%s: missing %s", tc.project, s)
			}
		}
		for _, s := range tc.avoid {
			if strings.Contains(body, s) {
				t.Errorf("%s: unexpected %s", tc.project, s)
			}
		}
	}
}

func TestPluginSuggestionsBoundedAndStable(t *testing.T) {
	root := splitFixture(t)
	for i := 0; i < 10; i++ {
		name := fmt.Sprintf("shape%d", i)
		write(t, root, "plugins/"+name+"/plugin.json", fmt.Sprintf(`{"name":%q,"code":"copy","uses":["3d"],"summary":%q}`, name, strings.Repeat("丸", 60)), 0644)
	}
	write(t, root, "plugins/shape9/example.flix", "mod Shape9Example {}", 0644)
	game := t.TempDir()
	write(t, game, "project.json", `{"agentDocs":{"topics":["all"]},"plugins":["shape8"]}`, 0644)
	write(t, game, "assets/object.glb", "", 0644)
	syncDoc := func() string {
		if _, msg, rc := run(t, root, "--game", game, "--version", "1.2.3"); rc != 0 {
			t.Fatal(msg)
		}
		b, err := os.ReadFile(filepath.Join(game, "AGENTS.md"))
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	s := syncDoc()
	if s != syncDoc() || strings.Count(s, "plugin add shape") != 5 || !strings.Contains(s, "shape8（導入済み）") || !strings.Contains(s, "shape9 --example") || strings.Contains(s, strings.Repeat("丸", 44)) {
		t.Fatalf("unexpected suggestions: %s", s)
	}
}

func TestInvalidPluginTopics(t *testing.T) {
	root := splitFixture(t)
	write(t, root, "plugins/grid/plugin.json", `{"name":"grid","code":"copy","summary":"升目"}`, 0644)
	for _, bad := range []string{`{"grid":["bad-topic"]}`, `{"no-such-plugin":["3d"]}`} {
		write(t, root, "agents-pack/plugin-topics.json", bad, 0644)
		var out, errs strings.Builder
		_, err := Run(&out, &errs, root, []string{"--game", t.TempDir(), "--version", "1.2.3"})
		if err == nil || !strings.Contains(err.Error(), "plugin-topics.json") {
			t.Fatalf("%s: %v", bad, err)
		}
	}
}
