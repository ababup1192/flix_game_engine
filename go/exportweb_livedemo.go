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
	ProtocolVersion int                `json:"protocolVersion"`
	LiveDemoBridge  bool               `json:"liveDemoBridge"`
	GameURL         string             `json:"gameUrl"`
	Meta            liveDemoMeta       `json:"meta"`
	Docs            []liveDemoDocEntry `json:"docs"`
}

// 公開する項目だけを列挙する。ローカルのエディタ設定全体は配布しない。
type liveDemoConfig struct {
	Events map[string]struct {
		Label string `json:"label"`
		Icon  string `json:"icon"`
		Tone  string `json:"tone,omitempty"`
	} `json:"events,omitempty"`
	Objects map[string]struct {
		Label string `json:"label"`
		Doc   string `json:"doc,omitempty"`
		Tab   string `json:"tab,omitempty"`
	} `json:"objects,omitempty"`
	GameKeys []string `json:"gameKeys,omitempty"`
}

type liveDemoMeta struct {
	Live         liveDemoConfig `json:"live"`
	Title        string         `json:"title"`
	DesignWidth  int            `json:"designWidth,omitempty"`
	DesignHeight int            `json:"designHeight,omitempty"`
}

type liveDemoDocEntry struct {
	ID         string `json:"id"`
	Path       string `json:"path"`
	Name       string `json:"name"`
	SchemaPath string `json:"schemaPath,omitempty"`
	Role       string `json:"role,omitempty"`
	DocURL     string `json:"docUrl"`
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
		relDoc := filepath.ToSlash(filepath.Clean(filepath.FromSlash(d.Path)))
		srcDoc := filepath.Join(c.Paths.Game, filepath.FromSlash(relDoc))
		dstDoc := filepath.Join(docsOut, filepath.FromSlash(relDoc))
		if err := os.MkdirAll(filepath.Dir(dstDoc), 0o755); err != nil {
			return fmt.Errorf("live-demo: Doc 出力先を作れない %s: %v", relDoc, err)
		}
		if err := copyFile(srcDoc, dstDoc); err != nil {
			return fmt.Errorf("live-demo: Doc %s を写せない: %v", d.Path, err)
		}
		docURL := "./docs/" + relDoc
		ent := liveDemoDocEntry{
			ID: d.ID, Path: d.Path, Name: d.Name, Role: d.Role, DocURL: docURL, URL: docURL,
		}
		if d.Schema != "" {
			relSch := filepath.ToSlash(filepath.Clean(filepath.FromSlash(d.Schema)))
			srcSch := filepath.Join(c.Paths.Game, filepath.FromSlash(relSch))
			if fileExists(srcSch) {
				dstSch := filepath.Join(docsOut, filepath.FromSlash(relSch))
				if err := os.MkdirAll(filepath.Dir(dstSch), 0o755); err != nil {
					return fmt.Errorf("live-demo: Schema 出力先を作れない %s: %v", relSch, err)
				}
				if err := copyFile(srcSch, dstSch); err != nil {
					return fmt.Errorf("live-demo: Schema %s を写せない: %v", d.Schema, err)
				}
				ent.SchemaPath = d.Schema
				ent.SchemaURL = "./docs/" + relSch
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
	var project struct {
		Editor struct {
			Live liveDemoConfig `json:"live"`
		} `json:"editor"`
	}
	data, err := os.ReadFile(filepath.Join(c.Paths.Game, "project.json"))
	if err != nil {
		return err
	}
	if err := json.Unmarshal(data, &project); err != nil {
		return fmt.Errorf("live-demo: project.json: %w", err)
	}
	manifest := liveDemoManifest{
		ProtocolVersion: liveDemoProtocolVersion,
		LiveDemoBridge:  true,
		GameURL:         gameURL,
		Meta: liveDemoMeta{
			Live:         project.Editor.Live,
			Title:        title,
			DesignWidth:  c.Project.DesignWidth,
			DesignHeight: c.Project.DesignHeight,
		},
		Docs: entries,
	}
	raw, err := json.MarshalIndent(manifest, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(c.Paths.Out, "demo-manifest.json"), append(raw, '\n'), 0o644)
}
