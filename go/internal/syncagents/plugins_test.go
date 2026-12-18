package syncagents

import (
	"strings"
	"testing"
)

func TestOnlyInstalledPluginsInContext(t *testing.T) {
	root := splitFixture(t)
	write(t, root, "plugins/lathe/plugin.json", `{"name":"lathe","code":"copy","uses":["3d"],"summary":"回転体"}`, 0644)
	for _, project := range []string{`{"agentDocs":{"topics":["3d"]}}`, `{"agentDocs":{"topics":["3d"]},"plugins":["lathe","save"]}`} {
		body := syncedAgentsMd(t, root, project)
		if strings.Contains(body, "plugin add lathe") || strings.Contains(body, "回転体") || strings.Contains(body, "lathe、save") != strings.Contains(project, "plugins") {
			t.Fatalf("unexpected plugin hints: %s", body)
		}
	}
}
