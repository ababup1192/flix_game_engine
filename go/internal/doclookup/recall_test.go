package doclookup

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// engineRoot は本物の engine の根（go/internal/doclookup から 3 つ上）。
const engineRoot = "../../.."

// recallItem は 1 回の引きの 1 件（答え合わせは File と Text だけを見る）。
type recallItem struct {
	File string
	Text string
}

type devAnswer struct {
	File string `json:"file"`
	Re   string `json:"re"`
}

type devQuery struct {
	ID      string      `json:"id"`
	Q       string      `json:"q"`
	Answers []devAnswer `json:"answers"`
	Missing bool        `json:"missing"`
}

type devMatcher struct {
	file string
	re   *regexp.Regexp
}

func loadDev(t testing.TB) []devQuery {
	t.Helper()
	var f struct {
		Queries []devQuery `json:"queries"`
	}
	readTestJSON(t, filepath.Join("testdata", "recall", "dev.json"), &f)
	return f.Queries
}

func readTestJSON(t testing.TB, path string, v any) {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(b, v); err != nil {
		t.Fatalf("%s: %v", path, err)
	}
}

func devMatchers(t testing.TB, q devQuery) []devMatcher {
	t.Helper()
	var ms []devMatcher
	for _, a := range q.Answers {
		m := devMatcher{file: a.File}
		if a.Re != "" {
			re, err := regexp.Compile("(?i)" + a.Re)
			if err != nil {
				t.Fatalf("dev.json の %s の re が読めない: %v", q.ID, err)
			}
			m.re = re
		}
		ms = append(ms, m)
	}
	return ms
}

func (m devMatcher) hit(it recallItem) bool {
	return strings.Contains(it.File, m.file) && (m.re == nil || m.re.MatchString(it.Text))
}

// rankOf は答えに当たる最初の件の順位（1 から）。上位 n 件に無ければ 0。
func rankOf(items []recallItem, n int, hit func(recallItem) bool) int {
	for i, it := range items {
		if i >= n {
			break
		}
		if hit(it) {
			return i + 1
		}
	}
	return 0
}

// recallScore は上位 1 件・上位 5 件に答えが出た問いの数と、数えた問いの数。
type recallScore struct {
	Top1, Top5, N int
	Missed        []string
}

func (s recallScore) pct(k int) float64 {
	if s.N == 0 {
		return 0
	}
	return 100 * float64(k) / float64(s.N)
}

func (s recallScore) String() string {
	return fmt.Sprintf("上位1 %.1f%% 上位5 %.1f%%（%d 問）", s.pct(s.Top1), s.pct(s.Top5), s.N)
}

// isQualifiedQuery は問いが `Mod.名前` の形か（語の問いと分けて数える）。
func isQualifiedQuery(q string) bool { return qualifiedRe.MatchString(strings.TrimSpace(q)) }

// scoreDev は dev を語の問いと `Mod.名前` の問いに分けて数える。
func scoreDev(t testing.TB, qs []devQuery, search func(string) []recallItem) (words, qualified recallScore) {
	t.Helper()
	for _, q := range qs {
		if q.Missing {
			continue
		}
		ms := devMatchers(t, q)
		items := search(q.Q)
		r := rankOf(items, 5, func(it recallItem) bool {
			for _, m := range ms {
				if m.hit(it) {
					return true
				}
			}
			return false
		})
		s := &words
		if isQualifiedQuery(q.Q) {
			s = &qualified
		}
		s.N++
		switch {
		case r == 1:
			s.Top1++
			s.Top5++
		case r > 1:
			s.Top5++
		}
		if r == 0 {
			s.Missed = append(s.Missed, missedLine(q.ID, q.Q, items))
		}
	}
	return words, qualified
}

func missedLine(id, q string, items []recallItem) string {
	var top []string
	for i, it := range items {
		if i >= 3 {
			break
		}
		text := []rune(it.Text)
		if len(text) > 60 {
			text = text[:60]
		}
		top = append(top, it.File+" "+string(text))
	}
	return fmt.Sprintf("%s %q → %s", id, q, strings.Join(top, " / "))
}

type tuneTask struct {
	ID     string `json:"id"`
	Prompt string `json:"prompt"`
	Expect []struct {
		Re string `json:"re"`
	} `json:"expect"`
}

type tuneJudge struct {
	Lax  []string `json:"lax"`
	TopN int      `json:"topN"`
}

// tuneSet は判じ方で re を絞った tune272。Dropped は外した re の数・Skipped は数えなかったお題の id。
type tuneSet struct {
	Tasks   []tuneTask
	Res     [][]*regexp.Regexp
	TopN    int
	Dropped int
	Skipped []string
}

func loadTune(t testing.TB) tuneSet {
	t.Helper()
	var f struct {
		Tasks []tuneTask `json:"tasks"`
	}
	readTestJSON(t, filepath.Join(engineRoot, "agents-pack", "agent-eval", "engine.json"), &f)
	var j tuneJudge
	readTestJSON(t, filepath.Join("testdata", "recall", "judge.json"), &j)
	var lax []*regexp.Regexp
	for _, p := range j.Lax {
		lax = append(lax, regexp.MustCompile(p))
	}
	set := tuneSet{TopN: j.TopN}
	for _, task := range f.Tasks {
		var res []*regexp.Regexp
		for _, e := range task.Expect {
			re, err := regexp.Compile(e.Re)
			if err != nil || anyMatch(lax, e.Re) {
				set.Dropped++
				continue
			}
			res = append(res, re)
		}
		if len(res) == 0 {
			set.Skipped = append(set.Skipped, task.ID)
			continue
		}
		set.Tasks = append(set.Tasks, task)
		set.Res = append(set.Res, res)
	}
	return set
}

func anyMatch(res []*regexp.Regexp, s string) bool {
	for _, re := range res {
		if re.MatchString(s) {
			return true
		}
	}
	return false
}

func scoreTune(set tuneSet, search func(string) []recallItem) recallScore {
	var s recallScore
	for i, task := range set.Tasks {
		items := search(task.Prompt)
		r := rankOf(items, set.TopN, func(it recallItem) bool { return anyMatch(set.Res[i], it.Text) })
		s.N++
		switch {
		case r == 1:
			s.Top1++
			s.Top5++
		case r > 1:
			s.Top5++
		}
		if r == 0 {
			s.Missed = append(s.Missed, missedLine(task.ID, task.Prompt, items))
		}
	}
	return s
}

// guideResults は bin/fge guide が出す順の件（節の問いは節 1 件・ほかは BM25 の上位）。
func guideResults(s *searcher) func(string) []recallItem {
	return func(q string) []recallItem {
		if sec, ok := s.section(strings.TrimSpace(q)); ok {
			return []recallItem{{File: "agents-pack/" + sec.File, Text: sec.Body}}
		}
		var out []recallItem
		// 出力は api の当たりを Mod ごとに 1 行へまとめる（groupAPI）ので、上位 5 は件ではなくその単位で数える。
		for i, u := range s.groupAPI(s.search(q, nil)) {
			if i >= 5 {
				break
			}
			var text []string
			for _, h := range u.hits {
				text = append(text, h.Item.Text)
			}
			out = append(out, recallItem{File: u.hits[0].Item.File, Text: strings.Join(text, "\n")})
		}
		return out
	}
}

func repoSearcher(t testing.TB) *searcher {
	t.Helper()
	s, err := newSearcher(engineRoot, "", "")
	if err != nil {
		t.Fatal(err)
	}
	return s
}

type recallFloor struct {
	MeasuredTop1 float64 `json:"measuredTop1"`
	MeasuredTop5 float64 `json:"measuredTop5"`
	FloorTop1    float64 `json:"floorTop1"`
	FloorTop5    float64 `json:"floorTop5"`
}

func loadFloor(t testing.TB) (dev, tune recallFloor) {
	t.Helper()
	var f struct {
		Dev  recallFloor `json:"dev"`
		Tune recallFloor `json:"tune272"`
	}
	readTestJSON(t, filepath.Join("testdata", "recall", "floor.json"), &f)
	return f.Dev, f.Tune
}

// checkFloor は s が床を割れば外れた問いと分かれ道を出して落とし、測った値より上なら床を上げてよいと言う。
func checkFloor(t *testing.T, name string, s recallScore, f recallFloor) {
	t.Helper()
	top1, top5 := s.pct(s.Top1), s.pct(s.Top5)
	t.Logf("%s: %v", name, s)
	if top1 < f.FloorTop1 || top5 < f.FloorTop5 {
		for _, m := range s.Missed {
			t.Log("  外れ: " + m)
		}
		msg := fmt.Sprintf("%s が床（上位1 %.1f・上位5 %.1f）を割った: %v。\n答えの行が動いた・名前が替わったなら testdata/recall/dev.json を直す。そうでなければ検索の後退（bin/lint-rules/docsearch.json か go/internal/doclookup を直した所を見る）", name, f.FloorTop1, f.FloorTop5, s)
		// WhyNot: リリースの門（go-test-full）で止めない — 床は 2 回とも測り直して合わせただけで、後退を止めた記録が無い。知らせて人が決める。
		if w := os.Getenv("FGE_RECALL_WARN_FILE"); w != "" {
			if fh, err := os.OpenFile(w, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644); err == nil {
				fmt.Fprintln(fh, "[recall] "+strings.ReplaceAll(msg, "\n", " "))
				fh.Close()
			}
			t.Log(msg)
			return
		}
		t.Error(msg)
		return
	}
	if top1 > f.MeasuredTop1+0.05 || top5 > f.MeasuredTop5+0.05 {
		t.Logf("%s が測った値（上位1 %.1f・上位5 %.1f）より上がった。testdata/recall/floor.json の測った値と床を上げてよい", name, f.MeasuredTop1, f.MeasuredTop5)
	}
}

func TestRecallDev(t *testing.T) {
	w, q := scoreDev(t, loadDev(t), guideResults(repoSearcher(t)))
	t.Logf("語 %v・Mod.名前 %v", w, q)
	all := recallScore{Top1: w.Top1 + q.Top1, Top5: w.Top5 + q.Top5, N: w.N + q.N, Missed: append(w.Missed, q.Missed...)}
	f, _ := loadFloor(t)
	checkFloor(t, "dev", all, f)
}

func TestRecallTune272(t *testing.T) {
	set := loadTune(t)
	t.Logf("外した re %d・数えないお題 %v", set.Dropped, set.Skipped)
	_, f := loadFloor(t)
	checkFloor(t, "tune272", scoreTune(set, guideResults(repoSearcher(t))), f)
}

// BenchmarkGuide は 1 回の引き（規約と文書を読む・索引を組む・引く・出す）。
func BenchmarkGuide(b *testing.B) {
	for i := 0; i < b.N; i++ {
		var out strings.Builder
		Guide(&out, engineRoot, "敵が多くて重い", GuideOptions{})
	}
}
