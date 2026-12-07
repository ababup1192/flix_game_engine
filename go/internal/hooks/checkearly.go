package hooks

// hook-check-nudge の先出し — check が緑の時に、この担当が触った .flix へ commit の門の速い検査（bin/fge precommit --early）を流して
// 畳んだ結果を足す。commit で初めて出る検査を、書いた時の [check] と同じ画面で見せ、commit の往復を減らす。
//
// WhyNot: 出す文は文脈に残り続けるので、行数・字数に上限を置く。同じ集合は 1 行、0 件は何も足さない（緑の [check] を伸ばさない）。
// WhyNot: 範囲を「作業ツリーの全部」にしない。並行の担当・人が汚した物まで自分の件になるため、触った .flix だけを渡す。
// WhyNot: engine の根では出さない。engine は検査が全 .flix の差に走って重く、直す担当には make verify の道がある。設定で切らないのは、
// ゲームの雛形の hooks.json が engine の物への symlink で、設定で切ると雛形も切れるため。

import (
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/checkfp"
)

// CheckNudgeEarly は先出しの設定（bin/lint-rules/hooks.json の checkNudge.early）。
type CheckNudgeEarly struct {
	Enabled bool `json:"enabled"`
	// MaxSec は early の検査を待つ上限（check とは別の時計）。
	MaxSec int `json:"maxSec"`
	// MaxLines・MaxLineRunes・MaxRunes は出す文の上限（行数・1 行の字数・全体の字数）。超えたら畳む。
	MaxLines     int `json:"maxLines"`
	MaxLineRunes int `json:"maxLineRunes"`
	MaxRunes     int `json:"maxRunes"`
	// MaxSites は 1 行に出す場所の数。
	MaxSites int                `json:"maxSites"`
	Messages CheckNudgeEarlyMsg `json:"messages"`
}

// CheckNudgeEarlyMsg は出す文。{count} 件数・{sec} 秒・{files} 触った数・{n} 畳んだ数・{id} 規則・{sites} 場所・{hint} 直し方。
type CheckNudgeEarlyMsg struct {
	Head    string `json:"head"`
	Line    string `json:"line"`
	Same    string `json:"same"`
	More    string `json:"more"`
	Others  string `json:"others"`
	Timeout string `json:"timeout"`
}

// テストが差し替える口。
var (
	// nudgeEarlyCmd は early の検査を起こす命令。files は触った .flix（根からの相対）。
	nudgeEarlyCmd = func(self, root string, files []string) *exec.Cmd {
		c := exec.Command(self, append([]string{"precommit", "--early", "--json", "--files"}, files...)...)
		c.Dir = root
		return c
	}
)

type earlyStop struct {
	ID    string   `json:"id"`
	Count int      `json:"count"`
	Sites []string `json:"sites"`
	Hint  string   `json:"hint"`
}

type earlyReport struct {
	Stops   []earlyStop `json:"stops"`
	Seconds float64     `json:"seconds"`
	Notes   []string    `json:"notes"`
}

// maxTouched は Touched の上限（超えたら古い方から捨てる）。state を毎 hook 書くので膨らませない。
const maxTouched = 200

func (e *CheckNudgeEarly) usable(root string) bool {
	return e != nil && e.Enabled && e.Messages.Head != "" && !isEngineRoot(root)
}

// isEngineRoot は根が engine か。engine/src/ と go/ の両方がある根の作りで見分ける（ゲーム・テンプレートには無い）。
func isEngineRoot(root string) bool {
	return isDir(filepath.Join(root, "engine", "src")) && isDir(filepath.Join(root, "go"))
}

// trackTouched は担当が触った .flix（根からの相対）を ag.Touched へ足す。変わったら true。
// Write・Edit・MultiEdit は書いたパスから、Bash は前の hook からの作業ツリーの差から足す（heredoc・python の書き込みは書いたパスに出ないため）。
func (ag *nudgeAgent) trackTouched(root string, p Payload, fp checkfp.FP) bool {
	have := map[string]bool{}
	for _, t := range ag.Touched {
		have[t] = true
	}
	add := func(rel string) {
		if strings.HasSuffix(rel, ".flix") && !have[rel] {
			have[rel] = true
			ag.Touched = append(ag.Touched, rel)
		}
	}
	before := len(ag.Touched)
	switch p.str("tool_name") {
	case "Write", "Edit", "MultiEdit":
		for _, path := range p.EditedPaths(&Rules{}) {
			if rel, err := filepath.Rel(root, absolutize(p, root, path)); err == nil {
				add(filepath.ToSlash(rel))
			}
		}
	case "Bash":
		// WhyNot: Last が無い最初の Bash は足さず Last だけ入れる。Base との差は、並行の担当・人が書いた物まで自分の物にしてしまう。
		// Bash の実行中に他人が書いた分は、原理的に混ざる。
		if ag.Last == nil {
			break
		}
		for _, rel := range fp.Diff(checkfp.FromHashes(ag.Last)) {
			if _, ok := fp[rel]; ok {
				add(rel)
			}
		}
	}
	if len(ag.Touched) > maxTouched {
		ag.Touched = append([]string{}, ag.Touched[len(ag.Touched)-maxTouched:]...)
	}
	changed := len(ag.Touched) != before
	if len(fp.Diff(checkfp.FromHashes(ag.Last))) > 0 || ag.Last == nil {
		ag.Last = fp.Hashes()
		changed = true
	}
	return changed
}

// touchedFiles は触った .flix のうち今もある物。
func (ag *nudgeAgent) touchedFiles(root string) []string {
	var out []string
	for _, rel := range ag.Touched {
		if isFile(filepath.Join(root, filepath.FromSlash(rel))) {
			out = append(out, rel)
		}
	}
	sort.Strings(out)
	return out
}

// countOthers は変わった物のうち、この担当が触っていない .flix の数（他の担当・人の変更。commit の時に見える）。
func countOthers(diff []string, ag *nudgeAgent) int {
	mine := map[string]bool{}
	for _, t := range ag.Touched {
		mine[t] = true
	}
	n := 0
	for _, rel := range diff {
		if strings.HasSuffix(rel, ".flix") && !mine[rel] {
			n++
		}
	}
	return n
}

// composeEarly は early の検査を流して、出す文（出さないなら空）を返す。ag.EarlySetSig を更新する。
// kind は測り用の log の種類（gate・gate-same・gate-timeout）。
func composeEarly(root, self string, cfg *CheckNudgeEarly, ag *nudgeAgent, others, lead int) (msg, kind string, sec float64) {
	files := ag.touchedFiles(root)
	if len(files) == 0 {
		return "", "", 0
	}
	t0 := time.Now()
	stdout, code, timedOut := runSyncStdout(nudgeEarlyCmd(self, root, files), time.Duration(cfg.MaxSec)*time.Second)
	sec = time.Since(t0).Seconds()
	if timedOut {
		return cfg.Messages.Timeout, "gate-timeout", sec
	}
	if code != 0 && code != 1 {
		return "", "gate-error", sec
	}
	var rep earlyReport
	if i := strings.Index(stdout, "{"); i < 0 || json.Unmarshal([]byte(stdout[i:]), &rep) != nil {
		return "", "gate-error", sec
	}
	if len(rep.Stops) == 0 {
		ag.EarlySetSig = ""
		return "", "gate-clean", sec
	}
	total := 0
	for _, s := range rep.Stops {
		total += s.Count
	}
	sig := earlySetSig(rep.Stops)
	if sig == ag.EarlySetSig {
		return strings.NewReplacer("{count}", fmt.Sprint(total)).Replace(cfg.Messages.Same), "gate-same", sec
	}
	ag.EarlySetSig = sig
	return foldEarly(cfg, rep.Stops, total, sec, len(files), others, rep.Notes, lead), "gate", sec
}

func earlySetSig(stops []earlyStop) string {
	var parts []string
	for _, s := range stops {
		parts = append(parts, s.ID+"|"+strings.Join(s.Sites, ","))
	}
	sort.Strings(parts)
	sum := sha1.Sum([]byte(strings.Join(parts, "\n")))
	return hex.EncodeToString(sum[:8])
}

// earlyRank は並び: 機械的な直し（forbid・value-discard）→ 規則の型（quadratic・view-perf）→ doc-refs。
func earlyRank(id string) int {
	switch id {
	case "quadratic", "view-perf":
		return 1
	case "doc-refs":
		return 2
	}
	return 0
}

// foldEarly は止めた検査を、行数・1 行の字数・全体の字数の上限に収まる文へ畳む。
func foldEarly(cfg *CheckNudgeEarly, stops []earlyStop, total int, sec float64, files, others int, notes []string, lead int) string {
	sorted := append([]earlyStop{}, stops...)
	sort.SliceStable(sorted, func(i, j int) bool { return earlyRank(sorted[i].ID) < earlyRank(sorted[j].ID) })
	head := clipRunes(strings.NewReplacer("{count}", fmt.Sprint(total), "{sec}", fmt.Sprintf("%.1f", sec), "{files}", fmt.Sprint(files)).Replace(cfg.Messages.Head), cfg.MaxLineRunes)
	var lines []string
	for _, s := range sorted {
		sites := s.Sites
		more := ""
		if len(sites) > cfg.MaxSites {
			more = fmt.Sprintf(" ほか %d", len(sites)-cfg.MaxSites)
			sites = sites[:cfg.MaxSites]
		}
		var names []string
		for _, site := range sites {
			names = append(names, filepath.Base(filepath.FromSlash(site)))
		}
		line := strings.NewReplacer("{id}", s.ID, "{count}", fmt.Sprint(s.Count), "{sites}", strings.Join(names, "・")+more, "{hint}", clipRunes(s.Hint, 100)).Replace(cfg.Messages.Line)
		lines = append(lines, clipRunes(line, cfg.MaxLineRunes))
	}
	othersLine := ""
	if others > 0 {
		othersLine = clipRunes(strings.NewReplacer("{n}", fmt.Sprint(others)).Replace(cfg.Messages.Others), cfg.MaxLineRunes)
	}
	if len(notes) > 0 {
		note := clipRunes("  "+notes[0], cfg.MaxLineRunes)
		if othersLine == "" {
			othersLine = note
		} else {
			othersLine += "\n" + note
		}
	}
	size := func(ls []string) int {
		n := 0
		for _, l := range ls {
			n += len([]rune(l)) + 1
		}
		return n
	}
	fits := func(body []string) bool {
		all := append([]string{head}, body...)
		if othersLine != "" {
			all = append(all, strings.Split(othersLine, "\n")...)
		}
		return len(all)+lead <= cfg.MaxLines && size(all) <= cfg.MaxRunes
	}
	if !fits(lines) {
		kept := len(lines)
		moreLine := func(k int) string {
			left := 0
			for _, s := range sorted[k:] {
				left += s.Count
			}
			return clipRunes(strings.NewReplacer("{n}", fmt.Sprint(left)).Replace(cfg.Messages.More), cfg.MaxLineRunes)
		}
		for kept > 0 && !fits(append(append([]string{}, lines[:kept]...), moreLine(kept))) {
			kept--
		}
		lines = append(append([]string{}, lines[:kept]...), moreLine(kept))
	}
	out := append([]string{head}, lines...)
	if othersLine != "" {
		out = append(out, othersLine)
	}
	return strings.Join(out, "\n")
}
