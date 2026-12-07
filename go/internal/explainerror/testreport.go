package explainerror

// flix test の失敗出力（.test-logs/test.log）を、落ちた test の名前・場所・期待と実際まで絞る。
//
// WhyNot: 詳しいブロック（FAIL 名前 + file:行 + スタック）だけを数えない。Tester は失敗の数だけブロックを出すとは限らず
// （Failed: 5 でブロック 1 件）、名前と文は進行の行（TEST の後ろへ \r で上書きされる FAIL 名前 (文)）に全件出ているため。
// WhyNot: check の Analyze を使わない。test の見出しは `-- … Error` でなく `FAIL  Mod.test名` で、読む形が別。

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

const (
	// VerbCheck・VerbTest は頭の行・最後の行・--at の例に出す語。
	VerbCheck = "check"
	VerbTest  = "test"

	maxValueRunes = 240
	valueHead     = 120
	valueTail     = 110
)

var (
	testRunRe      = regexp.MustCompile(`(?m)^Running \d+ tests?\.\.\.`)
	testTotalRe    = regexp.MustCompile(`Passed: (\d+), Failed: (\d+)`)
	progressFailRe = regexp.MustCompile(`^\s*FAIL\s+(\S+) \((.*)\)\s*$`)
	blockHeadRe    = regexp.MustCompile(`^\s*FAIL\s+(\S+)\s*$`)
	blockWhereRe   = regexp.MustCompile(`^\s+(\S.*):(\d+)\s*$`)
	expectActualRe = regexp.MustCompile(`^Assertion failed: expected (.*?), but got (.*)$`)
)

// testFailure は落ちた test 1 件。
type testFailure struct {
	name   string
	file   string // 場所が読めた件だけ（根からの相対。根の外は絶対のまま）
	line   int
	msg    string // 詳しいブロックがあればその文。無ければ進行の行の文（並行の出力で崩れていることがある）
	detail bool   // 詳しいブロックがあったか
}

// SummarizeTest は flix test の出力を要約する。test の形でなければ空（呼び手が末尾 N 行へ戻る）。
func SummarizeTest(r *Rules, text string, o Options) string {
	clean := strings.ReplaceAll(r.Ansi.ReplaceAllString(text, ""), "\r\n", "\n")
	clean = strings.ReplaceAll(clean, "\r", "\n")
	if !isTestRun(clean) {
		return ""
	}
	lines := strings.Split(clean, "\n")
	if loc := testRunRe.FindStringIndex(clean); loc != nil {
		lines = strings.Split(clean[loc[0]:], "\n")
	}
	fails := readFailures(lines, o.Cwd)
	passed, failed, hasTotal := readTotals(clean)
	if len(fails) == 0 {
		return ""
	}
	count := len(fails)
	if hasTotal && failed > count {
		count = failed
	}
	return renderTest(fails, count, passed, failed, hasTotal, o.LogPath)
}

// isTestRun は test の実行の形か（Running N tests か Passed/Failed の行がある）。
func isTestRun(clean string) bool {
	return testRunRe.MatchString(clean) || testTotalRe.MatchString(clean)
}

func readTotals(clean string) (passed, failed int, ok bool) {
	ms := testTotalRe.FindAllStringSubmatch(clean, -1)
	if len(ms) == 0 {
		return 0, 0, false
	}
	m := ms[len(ms)-1]
	passed, _ = strconv.Atoi(m[1])
	failed, _ = strconv.Atoi(m[2])
	return passed, failed, true
}

// readFailures は進行の行から全件の名前と文を取り、詳しいブロックがある件に場所と崩れていない文を重ねる。
func readFailures(lines []string, cwd string) []testFailure {
	var out []testFailure
	index := map[string]int{}
	add := func(name string) int {
		if i, ok := index[name]; ok {
			return i
		}
		index[name] = len(out)
		out = append(out, testFailure{name: name})
		return len(out) - 1
	}
	for _, l := range lines {
		if m := progressFailRe.FindStringSubmatch(l); m != nil {
			i := add(m[1])
			if !out[i].detail {
				out[i].msg = strings.TrimSpace(m[2])
			}
		}
	}
	for i := 0; i+1 < len(lines); i++ {
		h := blockHeadRe.FindStringSubmatch(lines[i])
		if h == nil {
			continue
		}
		w := blockWhereRe.FindStringSubmatch(lines[i+1])
		if w == nil {
			continue
		}
		n := add(h[1])
		out[n].detail = true
		out[n].file = relativeTo(cwd, strings.TrimSpace(w[1]))
		out[n].line, _ = strconv.Atoi(w[2])
		if msg := blockMessage(lines[i+2:]); msg != "" {
			out[n].msg = msg
		}
	}
	return out
}

// blockMessage は場所の行の次から、空行かスタック（at …）までの文。同じ文を繰り返す java.lang.AssertionError の行は落とす。
func blockMessage(lines []string) string {
	var parts []string
	for _, l := range lines {
		t := strings.TrimSpace(l)
		if t == "" || strings.HasPrefix(t, "at ") {
			break
		}
		if strings.HasPrefix(t, "java.lang.AssertionError:") {
			break
		}
		parts = append(parts, t)
		if !strings.HasPrefix(parts[0], "Assertion failed:") {
			break // 例外・panic は最初の 1 行だけ
		}
	}
	return strings.Join(parts, " ")
}

// relativeTo は絶対パス p を根 cwd からの相対にする。根の外・根が無い時は p のまま。
func relativeTo(cwd, p string) string {
	if cwd == "" || !filepath.IsAbs(p) {
		return p
	}
	rp := resolveLoose(p)
	rel, err := filepath.Rel(cwd, rp)
	if err != nil || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
		return p
	}
	return filepath.ToSlash(rel)
}

// resolveLoose は symlink を解く。ファイルが無くても、在る所まで遡って解く（/tmp と /private/tmp のずれ）。
func resolveLoose(p string) string {
	rest := ""
	cur := filepath.Clean(p)
	for {
		if real, err := filepath.EvalSymlinks(cur); err == nil {
			return filepath.Join(real, rest)
		}
		parent := filepath.Dir(cur)
		if parent == cur {
			return p
		}
		rest = filepath.Join(filepath.Base(cur), rest)
		cur = parent
	}
}

// realCwd は今の場所（symlink を解いた物）。読めなければ空。
func realCwd() string {
	wd, err := os.Getwd()
	if err != nil {
		return ""
	}
	if real, err := filepath.EvalSymlinks(wd); err == nil {
		return real
	}
	return wd
}

// clipValue は 1 つの値を 240 字に切る。前 120 字 + … + 後ろ 110 字（名前に近い前と、処方がある後ろの両方を残す）。
func clipValue(s string) string {
	r := []rune(s)
	if len(r) <= maxValueRunes {
		return s
	}
	return string(r[:valueHead]) + "…" + string(r[len(r)-valueTail:])
}

// bodyOf は 1 件の「期待と実際」の行。期待と実際の形でない失敗は文の最初の 1 行。
func (f testFailure) bodyOf() string {
	if m := expectActualRe.FindStringSubmatch(f.msg); m != nil {
		return "期待 " + clipValue(m[1]) + " / 実際 " + clipValue(m[2])
	}
	return clipValue(f.msg)
}

func (f testFailure) headOf(n int) string {
	where := "場所は全文"
	if f.detail && f.file != "" {
		where = f.file + ":" + strconv.Itoa(f.line)
	}
	return fmt.Sprintf("%2d. %s  %s", n, f.name, where)
}

// renderTest は 2,500 字に収める。先に全件の名前を残したまま本文を後ろから減らし、本文 0 でも超えたら後ろの件を「ほか N 件」に畳む。
// 最後の行は切らずに残す（tail で末尾だけ見られても「全部直す」が残る）。
func renderTest(fails []testFailure, count, passed, failed int, hasTotal bool, logPath string) string {
	fit := func(shown, bodies int) (string, bool) {
		s := renderTestWith(fails, count, passed, failed, hasTotal, logPath, shown, bodies)
		return s, len([]rune(s)) <= MaxRunes
	}
	// WhyNot: 件を落とす loop の内側で本文を減らさない。それだと「本文つきで名前を少なく」が先に選ばれ、名前が読める件が減る。
	for bodies := len(fails); bodies >= 0; bodies-- {
		if s, ok := fit(len(fails), bodies); ok {
			return s
		}
	}
	for shown := len(fails) - 1; shown >= 0; shown-- {
		if s, ok := fit(shown, 0); ok {
			return s
		}
	}
	last := "\n" + fixAllLine(VerbTest, count, logPath)
	s, _ := fit(0, 0)
	return clipRunes(strings.TrimSuffix(s, last), MaxRunes-len([]rune(last))) + last
}

func renderTestWith(fails []testFailure, count, passed, failed int, hasTotal bool, logPath string, shown, bodies int) string {
	head := fmt.Sprintf("[%s] NG %d 件", VerbTest, count)
	if hasTotal {
		head += fmt.Sprintf("（Passed %d・Failed %d）", passed, failed)
	}
	out := []string{head}
	for i := 0; i < shown; i++ {
		out = append(out, fails[i].headOf(i+1))
		if i < bodies && fails[i].msg != "" {
			out = append(out, "    "+fails[i].bodyOf())
		}
	}
	if rest := len(fails) - shown; rest > 0 {
		out = append(out, fmt.Sprintf("ほか %d 件（名前は全文）", rest))
	}
	if hasTotal && len(fails) < count {
		out = append(out, fmt.Sprintf("進行の行から読めたのは %d 件。残りは全文を読む", len(fails)))
	}
	if logPath != "" {
		out = append(out, "全文 "+logPath)
	}
	out = append(out, fixAllLine(VerbTest, count, logPath))
	return strings.Join(out, "\n")
}

// summarizeTestRun は test の出力の要約。test の形ならその要約、コンパイルエラー（`-- … Error`）なら check の要約を test の言い方で、
// どちらでもなければ空（呼び手が末尾 40 行へ戻る）。
func summarizeTestRun(r *Rules, text string, o Options) string {
	if s := SummarizeTest(r, text, o); s != "" {
		return s + "\n"
	}
	clean := strings.ReplaceAll(r.Ansi.ReplaceAllString(text, ""), "\r", "\n")
	if isTestRun(clean) {
		return ""
	}
	o.Verb = VerbTest
	rep := Analyze(r, text, o)
	if len(rep.Entries) == 0 {
		return ""
	}
	return rep.Render() + "\n"
}
