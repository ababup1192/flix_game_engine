package hooks

import (
	"fmt"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/fontgate"
)

const fontMarker = "font-touched-"

// isFontInput は書体の判定が読む物（project.json とゲームに入れた書体）。
func isFontInput(path string) bool {
	return filepath.Base(path) == "project.json" || strings.Contains(filepath.ToSlash(path), "assets/fonts/")
}

// fontFailures はこのセッションが触ったゲームのうち、書体が未選択の物への差し戻し。
// 見るのは根と、差分のある .flix・project.json・書体を持つパッケージ。
func fontFailures(r *Rules, root, session string, flixFiles []string) []string {
	files := append([]string{filepath.Join(root, "project.json")}, flixFiles...)
	for _, args := range [][]string{
		{"diff", "--name-only", "HEAD", "--", "*project.json", "*assets/fonts/*"},
		{"ls-files", "--others", "--exclude-standard", "--", "*project.json", "*assets/fonts/*"},
	} {
		if out, ok := git(r, root, args...); ok {
			for _, rel := range strings.Split(out, "\n") {
				if rel != "" {
					files = append(files, filepath.Join(root, rel))
				}
			}
		}
	}
	var out []string
	for _, pkg := range sortedKeys(groupByPkg(r, files)) {
		if !touchedBySession(r, pkg, session) && !(session != "" && isFile(filepath.Join(StateDir(r, pkg), fontMarker+SessionHash(r, session)))) {
			continue
		}
		if res := fontgate.Check(pkg); res.Blocks(false) {
			out = append(out, fmt.Sprintf("# hook-flix-work: %s\n%s", filepath.Base(pkg), res.Message(false)))
		}
	}
	return out
}
