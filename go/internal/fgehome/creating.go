package fgehome

import (
	"encoding/json"
	"os"
	"path/filepath"
	"time"
)

// Creation is transient. A failed or interrupted scaffold must never be registered as a game.
type Creation struct {
	Name string `json:"name"`
	Dir  string `json:"dir"`
	Step string `json:"step"`
}

func TrackCreation(dir string) (func(string), func()) {
	f, err := os.CreateTemp(Home(), ".creating-*")
	if err != nil {
		return func(string) {}, func() {}
	}
	f.Close()
	update := func(step string) {
		data, _ := json.Marshal(Creation{filepath.Base(dir), dir, step})
		_ = writeFileAtomic(f.Name(), data)
	}
	update("prepare")
	return update, func() { _ = os.Remove(f.Name()) }
}

func PendingCreations(ws Workspace) []Creation {
	var result []Creation
	entries, _ := os.ReadDir(Home())
	registered := map[string]bool{}
	for _, g := range ws.Games {
		registered[g.Dir] = true
	}
	for _, e := range entries {
		if ok, _ := filepath.Match(".creating-*", e.Name()); !ok {
			continue
		}
		info, err := e.Info()
		if err != nil || !info.Mode().IsRegular() || info.Size() > 8192 || time.Since(info.ModTime()) > 15*time.Minute {
			continue
		}
		b, err := os.ReadFile(filepath.Join(Home(), e.Name()))
		var c Creation
		if err == nil && json.Unmarshal(b, &c) == nil && c.Dir != "" && !registered[c.Dir] {
			result = append(result, c)
		}
	}
	return result
}
