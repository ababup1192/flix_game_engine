package scaffold

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"strconv"
	"strings"
)

// WhyNot: 読めない Doc や独自のサイズ計算で型検査の結果を変えない。
func CheckHints(root string) []string {
	files := os.DirFS(root)
	data, err := fs.ReadFile(files, "project.json")
	var p struct {
		Title                     string
		DesignWidth, DesignHeight int
	}
	if err != nil || json.Unmarshal(data, &p) != nil {
		return nil
	}
	var hints []string
	path := ""
	if p.Title == TemplateTitle {
		path = "project.json"
	}
	docs, _ := fs.Glob(files, "assets/*.game.json")
	for _, name := range docs {
		var doc struct{ Title string }
		if b, err := fs.ReadFile(files, name); err == nil && json.Unmarshal(b, &doc) == nil && doc.Title == TemplateTitle {
			if path != "" {
				path += " と "
			}
			path += name
			break
		}
	}
	if path != "" {
		hints = append(hints, fmt.Sprintf("%s の title が仮タイトル %q のままです", path, TemplateTitle))
	}

	// WhyNot: 窓のサイズは倍率や縦横比が異なってもよい。スターターと同じ定数だけを設計サイズと照合する。
	if p.DesignWidth > 0 && p.DesignHeight > 0 {
		b, _ := fs.ReadFile(files, "src/World.flix")
		var w, h int
		for line := range strings.SplitSeq(string(b), "\n") {
			line = strings.TrimSpace(line)
			if value, ok := strings.CutPrefix(line, "def designWidth(): Int32 = "); ok {
				w, _ = strconv.Atoi(value)
			}
			if value, ok := strings.CutPrefix(line, "def designHeight(): Int32 = "); ok {
				h, _ = strconv.Atoi(value)
			}
		}
		if w > 0 && h > 0 && (w != p.DesignWidth || h != p.DesignHeight) {
			hints = append(hints, fmt.Sprintf("設計サイズが異なります。project.json %d×%d / src/World.flix %d×%d", p.DesignWidth, p.DesignHeight, w, h))
		}
	}
	return hints
}
