// Package shotsdir は比べる全場面の描き出し（make render-all）の置き場を選ぶ。
package shotsdir

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// Dir は書き先。Legacy は外のゲームの SceneRender がまだ書く古い置き場。
const (
	Dir    = "build/shots"
	Legacy = "gallery"
)

// LegacyNote は古い置き場を読んだ時・両方あった時の 1 行。
const LegacyNote = "note: gallery/ は古い置き場です — SceneRender の allShots を HeadlessRender.shotsDir()（build/shots）へ。gallery/ は消してかまいません"

// Pick は root の下で読む置き場（root からの相対）と、知らせの 1 行（無ければ ""）を返す。
// どちらにも PNG が無ければ Dir を返す（「無い」と言うのは呼び手）。
//
// WhyNot: 両方ある時に Dir を固定で選ばないのは、枝を行き来すると古い方が残り、
// その回に書いた方ではない絵を比べてしまうから。
func Pick(root string) (dir string, note string) {
	newT, newOK := latestPNG(filepath.Join(root, Dir))
	oldT, oldOK := latestPNG(filepath.Join(root, Legacy))
	switch {
	case newOK && oldOK:
		if oldT.After(newT) {
			return Legacy, LegacyNote
		}
		return Dir, LegacyNote
	case oldOK:
		return Legacy, LegacyNote
	default:
		return Dir, ""
	}
}

// notedEnv は知らせを出し終えた印。子の fge（reference check が起こす check-render-budget など）へ環境変数で渡る。
const notedEnv = "FGE_SHOTS_NOTED"

// PickAndNote は Pick して、知らせがあれば w へ 1 回だけ出す。
//
// WhyNot: プロセスの中の変数で 1 回にしないのは、reference check が子の fge を起こし、
// 同じ make の 1 回で同じ行が 2 度出るから。
func PickAndNote(root string, w io.Writer) string {
	dir, note := Pick(root)
	if note != "" && os.Getenv(notedEnv) == "" {
		fmt.Fprintln(w, note)
		_ = os.Setenv(notedEnv, "1")
	}
	return dir
}

// latestPNG は dir 直下の *.png の一番新しい更新時刻。1 枚も無ければ false。
func latestPNG(dir string) (time.Time, bool) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return time.Time{}, false
	}
	var latest time.Time
	found := false
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".png") {
			continue
		}
		info, err := e.Info()
		if err != nil {
			continue
		}
		if !found || info.ModTime().After(latest) {
			latest = info.ModTime()
		}
		found = true
	}
	return latest, found
}
