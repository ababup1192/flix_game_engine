package plugins

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

// Related is an optional pairing. It must not affect dependency resolution.
type Related struct {
	Name string `json:"name"`
	When string `json:"when"`
}

func Suggestions(engine string, decls []Decl) (map[string][]Related, error) {
	path := filepath.Join(engine, "plugins", "related.json")
	data, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var all map[string][]Related
	if err := json.Unmarshal(data, &all); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	for source, links := range all {
		d, ok := Find(decls, source)
		if !ok || len(links) > 3 {
			return nil, fmt.Errorf("%s: %s の定義を確認してください（関連は3件まで）", path, source)
		}
		seen := map[string]bool{source: true}
		for _, link := range links {
			_, exists := Find(decls, link.Name)
			if !exists || seen[link.Name] || slices.Contains(d.Requires, link.Name) || strings.TrimSpace(link.When) == "" || strings.ContainsAny(link.When, "\n\r") {
				return nil, fmt.Errorf("%s: %s → %s の関連先または利用条件が不正です", path, source, link.Name)
			}
			seen[link.Name] = true
		}
	}
	return all, nil
}
