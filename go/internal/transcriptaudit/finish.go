package transcriptaudit

import (
	"sort"
	"strings"
	"time"
)

func minutesOf(d time.Duration) float64 { return round1(d.Minutes()) }

func round1(v float64) float64 {
	if v < 0 {
		return -float64(int(-v*10+0.5)) / 10
	}
	return float64(int(v*10+0.5)) / 10
}

func (a *auditor) finish(path string) Report {
	r := a.rep
	r.Session = strings.TrimSuffix(baseName(path), ".jsonl")
	r.File = path
	sort.Slice(a.parent, func(i, j int) bool { return a.parent[i].at.Before(a.parent[j].at) })
	sort.Slice(a.subTimes, func(i, j int) bool { return a.subTimes[i].Before(a.subTimes[j]) })
	if len(a.parent) > 0 {
		start, end := a.parent[0].at, a.parent[len(a.parent)-1].at
		r.Started = start.Format(time.RFC3339)
		r.Ended = end.Format(time.RFC3339)
		r.WallMinutes = minutesOf(end.Sub(start))
		spent, long := splitTime(a.parent, a.subTimes)
		r.Minutes = Minutes{
			Tool: minutesOf(spent.tool), Model: minutesOf(spent.model), Human: minutesOf(spent.human),
			Unknown: minutesOf(spent.unknown), SubagentWait: minutesOf(spent.subWait),
		}
		r.ActiveMinutes = minutesOf(spent.tool + spent.model + spent.subWait)
		r.LongTools = long
		for _, c := range a.cutoffs {
			r.Cutoffs = append(r.Cutoffs, Cutoff{Minute: round1(c.Minutes()), Input: a.parentInputBy(start.Add(c))})
		}
		for _, t := range a.refactorTimes {
			if t.Sub(start) <= 10*time.Minute {
				r.RefactorIn10Minutes++
			}
		}
		for _, l := range a.largeAt {
			lr := l.LargeResult
			lr.Minute = minutesOf(l.at.Sub(start))
			r.LargeResults = append(r.LargeResults, lr)
		}
	}
	for _, pr := range a.parentResponses {
		if pr.calls >= contextAfterCalls {
			r.ContextAfter5 = pr.u.context()
			break
		}
	}
	for _, w := range r.FlixReads {
		if w.Huge {
			r.FlixHugeReads++
		}
	}
	if den := r.RefactorCalls + r.GrepSearches + r.BashFlixReads; den > 0 {
		r.RefactorShare = float64(r.RefactorCalls) / float64(den)
	}
	if total := r.ParentTokens.All() + r.SubTokens.All(); total > 0 {
		r.ParentInputShare = float64(r.ParentTokens.All()) / float64(total)
	}
	return r
}

func baseName(p string) string {
	if i := strings.LastIndexAny(p, `/\`); i >= 0 {
		return p[i+1:]
	}
	return p
}

// parentInputBy は until までに返った親の応答の入力トークンの合計。
func (a *auditor) parentInputBy(until time.Time) int {
	n := 0
	for _, pr := range a.parentResponses {
		if !pr.at.After(until) {
			n += pr.u.context()
		}
	}
	return n
}

type spent struct{ tool, model, human, unknown, subWait time.Duration }

// splitTime は行と行の間ごとに時間を 5 つに分ける。
//
//	人の待ち:           人の発言までの間と、人に聞く道具の答えを待つ間
//	サブエージェント待ち: Agent・Task を呼んで結果が返るまでと、親が止まっていた 5 分超の間にサブエージェントの行がある間
//	道具:               道具を呼んでから結果が返るまで（ビルド・ゲームの起動など）
//	モデル:             応答が返るまでと、道具が走っていない 5 分以下の間
//	不明:               道具も応答も待っていない 5 分より長い間（席を外した・落ちた）
//
// WhyNot: 承認の待ちを別の欄にしないのは、記録に承認のマーカーが無く道具の時間に混ざるため。
// 5 分を超えた道具の名前と長さを並べるので、そこを目で確かめる。
func splitTime(events []event, subTimes []time.Time) (spent, []LongTool) {
	var s spent
	var long []LongTool
	pending := map[string]string{}
	started := map[string]time.Time{}
	for i := 0; i+1 < len(events); i++ {
		a, b := events[i], events[i+1]
		gap := b.at.Sub(a.at)
		switch kind := classify(b, pending, gap, subTimes, a.at); kind {
		case "human":
			s.human += gap
		case "subWait":
			s.subWait += gap
		case "tool":
			s.tool += gap
		case "model":
			s.model += gap
		default:
			s.unknown += gap
		}
		for _, bl := range b.row.blocks() {
			switch {
			case b.row.Type == "assistant" && bl.Type == "tool_use":
				pending[bl.ID] = bl.Name
				started[bl.ID] = b.at
			case b.row.Type == "user" && bl.Type == "tool_result":
				name, ok := pending[bl.ToolUseID]
				t0 := started[bl.ToolUseID]
				delete(pending, bl.ToolUseID)
				delete(started, bl.ToolUseID)
				// サブエージェント待ちは道具が止まっているのではないので並べない。
				if ok && name != "Agent" && name != "Task" && b.at.Sub(t0) > idleGap {
					long = append(long, LongTool{Tool: name, Minutes: minutesOf(b.at.Sub(t0))})
				}
			}
		}
	}
	return s, long
}

func classify(b event, pending map[string]string, gap time.Duration, subTimes []time.Time, from time.Time) string {
	if b.row.Type == "user" && b.row.isHumanText() {
		return "human"
	}
	if b.row.isTaskNotification() {
		return "subWait"
	}
	for _, name := range pending {
		if humanTools[name] {
			return "human"
		}
	}
	if len(pending) > 0 {
		for _, name := range pending {
			if name == "Agent" || name == "Task" {
				return "subWait"
			}
		}
		return "tool"
	}
	if b.row.Type == "assistant" {
		return "model"
	}
	if gap > idleGap {
		if anyBetween(subTimes, from, b.at) {
			return "subWait"
		}
		return "unknown"
	}
	return "model"
}

// anyBetween は from〜to の間にサブエージェントの行があるか（subTimes は昇順）。
func anyBetween(times []time.Time, from, to time.Time) bool {
	i := sort.Search(len(times), func(i int) bool { return !times[i].Before(from) })
	return i < len(times) && !times[i].After(to)
}
