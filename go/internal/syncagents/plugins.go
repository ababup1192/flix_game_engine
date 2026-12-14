package syncagents

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
	"github.com/ababup1192/flix_game_engine/go/internal/plugins"
)

// 旧版の CLI が未知の plugin.json の欄を拒むため、候補の分野はガイド側で持つ。
func pluginTopics(root string, decls []plugins.Decl) (map[string][]string, error) {
	path := filepath.Join(root, "agents-pack", "plugin-topics.json")
	b, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var topics map[string][]string
	if err := json.Unmarshal(b, &topics); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	for name, ids := range topics {
		if _, ok := plugins.Find(decls, name); !ok {
			return nil, fmt.Errorf("%s: 未知の Plugin %q", path, name)
		}
		for _, id := range ids {
			if id != agentdocs.All && !slices.Contains(agentdocs.Names, id) {
				return nil, fmt.Errorf("%s: %s に未知の分野 %q", path, name, id)
			}
		}
	}
	return topics, nil
}

// 「all」は早見表の範囲。制作開始時の候補は実際に使う分野へ絞る。
func relevantPlugin(d plugins.Decl, topics []string, choice agentdocs.Choice) bool {
	matches := func(topic string) bool {
		if choice.All {
			return choice.Detected.Count(topic) > 0
		}
		return choice.Has(topic)
	}
	if len(topics) != 0 {
		return slices.ContainsFunc(topics, matches)
	}
	return slices.Contains(d.Uses, "3d") && matches("3d")
}

func pluginHints(root, game string, choice agentdocs.Choice) (string, error) {
	decls, err := plugins.Load(root)
	if err != nil {
		return "", err
	}
	byName, err := pluginTopics(root, decls)
	if err != nil {
		return "", err
	}
	var project struct {
		Plugins []string `json:"plugins"`
	}
	if b, err := os.ReadFile(filepath.Join(game, "project.json")); err == nil {
		// project.json の診断は check に任せる。
		_ = json.Unmarshal(b, &project)
	}
	var installed, examples, others, common []string
	for _, d := range decls {
		topics := byName[d.Name]
		summary, _, _ := strings.Cut(strings.Join(strings.Fields(d.Summary), " "), "。")
		if r := []rune(summary); len(r) > 44 {
			summary = string(r[:43]) + "…"
		}
		switch {
		case slices.Contains(project.Plugins, d.Name):
			installed = append(installed, fmt.Sprintf("- %s（導入済み） %s", d.Name, summary))
		case slices.Contains(topics, agentdocs.All):
			common = append(common, fmt.Sprintf("- %s → `bin/fge plugin add %s`", summary, d.Name))
		case !relevantPlugin(d, topics, choice):
			continue
		case plugins.ExampleName(d) != "":
			examples = append(examples, fmt.Sprintf("- %s → `bin/fge plugin add %s --example`", summary, d.Name))
		default:
			others = append(others, fmt.Sprintf("- %s → `bin/fge plugin add %s`", summary, d.Name))
		}
	}
	rows := slices.Concat(installed, examples, others, common)
	if len(rows) == 0 {
		return "", nil
	}
	// 毎回読む量が登録数に比例して増えないようにする。
	return "## このゲームの Plugin 候補（同期時点）\n\n" + strings.Join(rows[:min(6, len(rows))], "\n"), nil
}
