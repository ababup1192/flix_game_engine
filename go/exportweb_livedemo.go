package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

const liveDemoProtocolVersion = 1

type liveDemoManifest struct {
	ProtocolVersion int                 `json:"protocolVersion"`
	LiveDemoBridge  bool                `json:"liveDemoBridge"`
	GameURL         string              `json:"gameUrl"`
	Meta            liveDemoMeta        `json:"meta"`
	Docs            []liveDemoDocEntry  `json:"docs"`
}

type liveDemoMeta struct {
	Title string `json:"title"`
}

type liveDemoDocEntry struct {
	ID         string `json:"id"`
	Path       string `json:"path"`
	SchemaPath string `json:"schemaPath,omitempty"`
	Role       string `json:"role,omitempty"`
	URL        string `json:"url"`
	SchemaURL  string `json:"schemaUrl,omitempty"`
}

// writeLiveDemoAssets は --with-live-editor 時に docs/ の写しと demo-manifest.json を出力先へ書き出す。
func writeLiveDemoAssets(o exportWebOptions, c exportConfig) error {
	docsOut := filepath.Join(c.Paths.Out, "docs")
	if err := os.MkdirAll(docsOut, 0o755); err != nil {
		return err
	}
	editable := listEditableDocs(c.Paths.Game)
	entries := make([]liveDemoDocEntry, 0, len(editable))
	for _, d := range editable {
		base := filepath.Base(d.Path)
		srcDoc := filepath.Join(c.Paths.Game, d.Path)
		if err := copyFile(srcDoc, filepath.Join(docsOut, base)); err != nil {
			return fmt.Errorf("live-demo: Doc %s を写せない: %v", d.Path, err)
		}
		ent := liveDemoDocEntry{
			ID: d.ID, Path: d.Path, Role: d.Role, URL: "./docs/" + base,
		}
		if d.Schema != "" {
			sBase := filepath.Base(d.Schema)
			srcSch := filepath.Join(c.Paths.Game, d.Schema)
			if fileExists(srcSch) {
				if err := copyFile(srcSch, filepath.Join(docsOut, sBase)); err != nil {
					return fmt.Errorf("live-demo: Schema %s を写せない: %v", d.Schema, err)
				}
				ent.SchemaPath = d.Schema
				ent.SchemaURL = "./docs/" + sBase
			}
		}
		entries = append(entries, ent)
	}
	gameURL := strings.TrimSpace(o.GameURL)
	if gameURL == "" {
		gameURL = "./index.html"
	}
	title := c.Project.Title
	if title == "" {
		title = c.ID
	}
	manifest := liveDemoManifest{
		ProtocolVersion: liveDemoProtocolVersion,
		LiveDemoBridge:  true,
		GameURL:         gameURL,
		Meta:            liveDemoMeta{Title: title},
		Docs:            entries,
	}
	raw, err := json.MarshalIndent(manifest, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(c.Paths.Out, "demo-manifest.json"), append(raw, '\n'), 0o644)
}
