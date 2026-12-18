package syncagents

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
)

// 分野から候補を推定すると未導入の部品にも毎回トークンを使う。
func installedPlugins(game string) string {
	var project struct {
		Plugins []string `json:"plugins"`
	}
	b, err := os.ReadFile(filepath.Join(game, "project.json"))
	if err != nil || json.Unmarshal(b, &project) != nil || len(project.Plugins) == 0 {
		return ""
	}
	return "導入済み（同期時点）　" + strings.Join(project.Plugins, "、")
}
