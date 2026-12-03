package hooks

// このセッションで hook が効いているかのマーカー。
//
// hook が走るたびに、ゲームの根ごとに <StateDir>/hooks-seen-<session のハッシュ> を置く（touched- のマーカーと同じ置き場）。
// bin/fge の道具は Claude から呼ばれているのにこのマーカーが無ければ、hook が効いていないセッションと決めて 1 回だけ知らせる。
//
// WhyNot: マーカーの有無で見るのは、hook が効くかは Claude Code が settings を読んだ場所で決まり、bin/fge の側から
// 設定を覗いても同じ答えにならない（trust の確認待ち・古い settings・別のフォルダで始めた）ため。

import (
	"os"
	"path/filepath"
	"strings"
	"time"
)

const (
	seenPrefix   = "hooks-seen-"
	warnedPrefix = "warned-"
)

// canonicalRoot はマーカーの置き場のハッシュに使う根の書き方をそろえる。
// WhyNot: 根のパスをそのままハッシュしないのは、hook が受ける CLAUDE_PROJECT_DIR と道具が cwd から辿る
// パスが、macOS の /tmp と /private/tmp のように同じ場所を別の字で書くことがあるため。
func canonicalRoot(root string) string {
	abs := mustAbs(root)
	if real, err := filepath.EvalSymlinks(abs); err == nil {
		return real
	}
	return abs
}

// MarkSeen は hook が走ったマーカーを置く。何も判定せず、置けなくても黙る。
func MarkSeen(root, session string) {
	if session == "" {
		return
	}
	r, err := LoadRules(root)
	if err != nil {
		return
	}
	sd := StateDir(r, canonicalRoot(root))
	if os.MkdirAll(sd, 0o755) != nil {
		return
	}
	marker := filepath.Join(sd, seenPrefix+SessionHash(r, session))
	if f, err := os.OpenFile(marker, os.O_CREATE|os.O_WRONLY, 0o644); err == nil {
		f.Close()
	}
	now := time.Now()
	_ = os.Chtimes(marker, now, now)
	sweepSessionMarkers(r, sd)
}

// ClaimHookNotice は「このセッションでは root の hook が効いていない」と知らせる番か。
// hook のマーカーが無く、まだ知らせていなければ、知らせたマーカーを置いて true（各セッション 1 回だけ）。
func ClaimHookNotice(root, session string) bool {
	if session == "" {
		return false
	}
	r, err := LoadRules(root)
	if err != nil {
		return false
	}
	sd := StateDir(r, canonicalRoot(root))
	hash := SessionHash(r, session)
	if isFile(filepath.Join(sd, seenPrefix+hash)) {
		return false
	}
	if os.MkdirAll(sd, 0o755) != nil {
		return false
	}
	// O_EXCL で、同時に打たれた 2 本の道具のうち 1 本だけが知らせる。
	f, err := os.OpenFile(filepath.Join(sd, warnedPrefix+hash), os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o644)
	if err != nil {
		return false
	}
	f.Close()
	sweepSessionMarkers(r, sd)
	return true
}

// sweepSessionMarkers は古いマーカーを掃除する（touched- と同じ寿命）。
func sweepSessionMarkers(r *Rules, sd string) {
	entries, err := os.ReadDir(sd)
	if err != nil {
		return
	}
	for _, e := range entries {
		name := e.Name()
		if !strings.HasPrefix(name, seenPrefix) && !strings.HasPrefix(name, warnedPrefix) {
			continue
		}
		info, err := e.Info()
		if err != nil {
			continue
		}
		if time.Since(info.ModTime()).Seconds() > *r.FlixWork.MarkerTTLSec {
			_ = os.Remove(filepath.Join(sd, name))
		}
	}
}
