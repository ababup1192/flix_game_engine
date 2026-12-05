package gates

import (
	"bytes"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"strings"
	"sync"
	"syscall"
	"time"
)

// Runner は suite の門を 1 つずつ流す。Exec は差し替えられる（テストで make を起こさない）。
type Runner struct {
	Out, Err io.Writer
	Root     string
	Env      []string
	// NotRun は選んだのに流さない門（test-select の gui・hold）。最後の 1 行で知らせる。
	NotRun []string
	// Exec は make の行を流し、終了コードと signal で止まったかを返す。
	Exec func(line []string) (code int, signaled bool)
	// ExecTo は出力の行き先を渡して流す（門を並べる時、1 本ずつの出力を貯めて混ぜずに出すため）。nil なら並べない。
	ExecTo func(line []string, out, errOut io.Writer) (code int, signaled bool)
	// Ledger は同じ木で緑の門を飛ばすledger（nil なら毎回流す）。Fresh はledgerを読まずに流し直す。
	Ledger *Ledger
	Fresh  bool
	// NoReuse はledgerを使わない門の id（理由は gates.json の noReuse）。
	NoReuse map[string]string
	// FailFast は赤の門が出たらそこで止める（release-verify。前は make の前提の並びで止まっていた）。
	FailFast bool
	// Jobs は同時に流す門の上限（1 以下で順番）。
	Jobs int
	// Covered は前の木（BaseTree）で緑で、その木からの差では選ばれない門 → その緑。同じ木の緑が無い時に「済み」にする（affected だけ）。
	Covered map[string]Entry
	// Narrow は前の木で緑で、その木からの差で選び直すと引数が狭くなる門 → 狭い方の門。ledger には元の引数で書く。
	Narrow map[string]Gate
	// BaseTree は Covered と Narrow を作った前の木。
	BaseTree string
	// CoveredFor は Covered と Narrow を作った時の今の木。流している途中で木が変わったら両方使わない（前の木からの差は別の木の分しか見ていない）。
	CoveredFor string
	// Load は機械のロードアベレージ（nil なら混みを知らせない）。
	Load func() (float64, bool)
	// Mem は物理メモリのバイト数（nil なら TeaVM の上限を絞らない）。並べた組の RAM の上限を決めるのに使う。
	Mem func() (uint64, bool)
	// batchEnv は今流している組の子へ足す環境（並べた時だけ。組を起こす前に置き、全部終わってから消す）。
	batchEnv []string
	// Results は流した順の結果（ledgerから使った物も入る）。
	Results []Result
}

// Result は門 1 つの結果。Used は流さずledgerから使った印。
type Result struct {
	ID    string
	Line  string
	Used  bool
	Entry Entry
	// Prev は同じ門・引数の前の緑（木は問わない）。秒の延びを知らせる比べ用。
	Prev    Entry
	HasPrev bool
	Took    time.Duration
	Code    int
	// With は同じ組で同時に流した本数（1 は単独）。秒が直列の目安の何倍かを混雑の目安にするため。
	With int
}

// SetNoReuse は all の中の noReuse を持つ門を Runner へ覚えさせる。
func (r *Runner) SetNoReuse(all []Gate) {
	r.NoReuse = map[string]string{}
	for _, g := range all {
		if g.NoReuse != "" {
			r.NoReuse[g.ID] = g.NoReuse
		}
	}
}

// UsedIDs と RanIDs はledgerから使った門・流した門の id。
func (r *Runner) UsedIDs() []string { return r.ids(true) }
func (r *Runner) RanIDs() []string  { return r.ids(false) }

func (r *Runner) ids(used bool) []string {
	var out []string
	for _, x := range r.Results {
		if x.Used == used {
			out = append(out, x.ID)
		}
	}
	return out
}

// NewRunner は本物の make を起こす Runner。
func NewRunner(out, errOut io.Writer, root string) *Runner {
	r := &Runner{Out: out, Err: errOut, Root: root, Env: os.Environ()}
	r.Mem = SystemMem
	r.Exec = func(line []string) (int, bool) { return r.execMake(line, r.Out, r.Err) }
	r.ExecTo = r.execMake
	return r
}

func (r *Runner) execMake(line []string, out, errOut io.Writer) (int, bool) {
	cmd := exec.Command(line[0], line[1:]...)
	cmd.Dir = r.Root
	cmd.Env = makeEnv(append(append([]string{}, r.Env...), r.batchEnv...))
	cmd.Stdout = out
	cmd.Stderr = errOut
	cmd.Stdin = os.Stdin
	err := cmd.Run()
	if cmd.ProcessState == nil {
		fmt.Fprintf(errOut, "[verify] %s を起こせません: %v\n", line[0], err)
		return 127, false
	}
	if ws, ok := cmd.ProcessState.Sys().(syscall.WaitStatus); ok && ws.Signaled() {
		return 128 + int(ws.Signal()), true
	}
	return cmd.ProcessState.ExitCode(), false
}

// Resolve は suite の名前から流す門の並びを決める（fallback をたどる）。note は fallback した時の 1 行。
func Resolve(f *File, all []Gate, name string) (gates []Gate, note string, err error) {
	s, ok := f.FindSuite(name)
	if !ok {
		return nil, "", fmt.Errorf("suite %s はありません（%s）", name, suiteNames(f))
	}
	seen := map[string]bool{}
	for s.Fallback != "" {
		if seen[s.Name] {
			return nil, "", fmt.Errorf("suite %s の fallback が輪になっています", name)
		}
		seen[s.Name] = true
		note = fmt.Sprintf("[verify] %s はまだ作っていないので、代わりに %s を流します", s.Name, s.Fallback)
		if s, ok = f.FindSuite(s.Fallback); !ok {
			return nil, "", fmt.Errorf("suite %s の fallback がありません", name)
		}
	}
	for _, id := range s.Gates {
		g, ok := FindGate(all, id)
		if !ok || g.Make == "" {
			return nil, "", fmt.Errorf("suite %s の門 %s がないか、make の口を持ちません（bin/fge gates --check）", s.Name, id)
		}
		gates = append(gates, g)
	}
	return gates, note, nil
}

func suiteNames(f *File) string {
	var names []string
	for _, s := range f.Suites {
		names = append(names, s.Name)
	}
	return strings.Join(names, "・")
}

// Run は suite を流す。赤でも次の門へ進み、最後に赤を並べて 1 を返す。prereq の門が赤ならそこで止める。
// 子が signal で止まった時・この道具が SIGINT / SIGTERM を受けた時は残りを流さず 130 を返す。
// ledger（Ledger）があり作業ツリーがきれいなら、同じ木・同じ門・同じ引数で緑の門は流さず「済み」にする。
// Jobs が 2 以上なら、書く場所（Writes）を宣言して重ならない門が続く所だけを同時に流す。
func (r *Runner) Run(gates []Gate, note string, extra []string, dryRun bool) int {
	if note != "" {
		fmt.Fprintln(r.Out, note)
	}
	busyAtStart := ""
	if !dryRun {
		busyAtStart = r.busyNote()
		if busyAtStart != "" {
			fmt.Fprintln(r.Out, busyAtStart)
		}
	}
	if dryRun {
		for _, g := range gates {
			fmt.Fprintln(r.Out, ShellLine(g.MakeLine(extra)))
		}
		return 0
	}
	stop := make(chan os.Signal, 1)
	signal.Notify(stop, os.Interrupt, syscall.SIGTERM)
	defer signal.Stop(stop)
	interrupted := func() bool {
		select {
		case <-stop:
			return true
		default:
			return false
		}
	}
	var failed []string
	var lines []string
	for i := 0; i < len(gates); {
		batch := r.nextBatch(gates, i)
		res, signaled := r.runBatch(batch, i, len(gates), extra)
		i += len(batch)
		if signaled || interrupted() {
			fmt.Fprintf(r.Err, "[verify] 止められたので残りを流しません（%s の途中）\n", batch[0].ID)
			return 130
		}
		stopHere := false
		for k, x := range res {
			status := "OK"
			switch {
			case x.Used:
				status = fmt.Sprintf("済み（%s・%d 秒）", x.Entry.At.Local().Format("01-02 15:04"), x.Entry.Secs)
			case x.Code != 0:
				status = fmt.Sprintf("赤 (exit %d)", x.Code)
				failed = append(failed, x.ID)
			}
			took := x.Took.Round(time.Second)
			if x.Used {
				took = 0
			}
			lines = append(lines, fmt.Sprintf("  %-22s %-12s %s", x.ID, status, took))
			r.Results = append(r.Results, x)
			if x.Code != 0 && batch[k].Prereq {
				fmt.Fprintf(r.Err, "[verify] 前提の門 %s が赤なので、後ろの門は流しません\n", x.ID)
				stopHere = true
			}
		}
		if stopHere || (r.FailFast && len(failed) > 0) {
			break
		}
	}
	fmt.Fprintln(r.Out, "\n[verify] まとめ")
	for _, l := range lines {
		fmt.Fprintln(r.Out, l)
	}
	for _, g := range gates {
		for _, x := range r.Results {
			if x.ID == g.ID {
				if note := SlowNote(g, x); note != "" {
					fmt.Fprintln(r.Out, note)
				}
			}
		}
	}
	if busyAtStart != "" {
		fmt.Fprintln(r.Out, "[verify] 始めた時に機械が混んでいました（秒は目安より長く出ています）")
	}
	if len(failed) > 0 {
		fmt.Fprintf(r.Out, "[verify] 赤: %s\n", strings.Join(failed, " "))
		return 1
	}
	if used := r.UsedIDs(); len(used) > 0 {
		fmt.Fprintf(r.Out, "[verify] ledgerから使った門 %d 本（同じ木か前の木で緑。流し直すなら FRESH=1）\n", len(used))
	}
	if len(r.NotRun) > 0 {
		fmt.Fprintf(r.Out, "[verify] OK（流していない門 %d 本: %s）\n", len(r.NotRun), strings.Join(r.NotRun, " "))
		return 0
	}
	fmt.Fprintln(r.Out, "[verify] 全部 OK")
	return 0
}

// nextBatch は gates[i] から同時に流す門の並び。並べられない時は 1 本だけ。
// WhyNot: 離れた門を前へ引き上げて並べない — 並びの前後（sync が作った物を後の門が読む）を壊さないため、続く門だけを見る。
func (r *Runner) nextBatch(gates []Gate, i int) []Gate {
	batch := []Gate{gates[i]}
	if r.Jobs <= 1 || r.ExecTo == nil || !canRunTogether(gates[i]) {
		return batch
	}
	for j := i + 1; j < len(gates) && len(batch) < r.Jobs; j++ {
		g := gates[j]
		if !canRunTogether(g) {
			break
		}
		clash := false
		for _, b := range batch {
			if overlaps(b.Writes, g.Writes) {
				clash = true
			}
		}
		if clash {
			break
		}
		batch = append(batch, g)
	}
	return batch
}

func canRunTogether(g Gate) bool { return len(g.Writes) > 0 && !g.Prereq && !g.Solo && g.Make != "" }

func overlaps(a, b []string) bool {
	for _, x := range a {
		for _, y := range b {
			if x == y {
				return true
			}
		}
	}
	return false
}

func (r *Runner) state() (string, bool) {
	if r.Ledger == nil || r.Ledger.State == nil {
		return "", false
	}
	tree, clean, err := r.Ledger.State()
	return tree, err == nil && clean
}

// runBatch は batch をledgerで選り分けて流し、緑をledgerへ書く。
func (r *Runner) runBatch(batch []Gate, first, total int, extra []string) ([]Result, bool) {
	tree, clean := r.state()
	if r.Ledger != nil {
		r.Ledger.Snapshot()
		defer r.Ledger.Release()
	}
	res := make([]Result, len(batch))
	keys := make([]string, len(batch))
	reusable := make([]bool, len(batch))
	var todo []int
	for k, g := range batch {
		line := g.MakeLine(extra)
		keys[k] = ArgsKey(line, r.Env)
		res[k] = Result{ID: g.ID, Line: ShellLine(line)}
		reusable[k] = r.Ledger != nil && r.NoReuse[g.ID] == ""
		n := first + k + 1
		if reusable[k] && clean && !r.Fresh {
			if e, ok := r.Ledger.Find(tree, g.ID, keys[k]); ok {
				res[k].Used, res[k].Entry = true, e
				fmt.Fprintf(r.Out, "\n[verify] (%d/%d) %s  — 済み（%s・%d 秒。同じ木で緑。流し直すなら FRESH=1）\n", n, total, res[k].Line, e.At.Local().Format("01-02 15:04"), e.Secs)
				continue
			}
			if e, ok := r.Covered[g.ID]; ok && tree == r.CoveredFor {
				res[k].Used, res[k].Entry = true, e
				fmt.Fprintf(r.Out, "\n[verify] (%d/%d) %s  — 済み（前の木 %s で %s に緑・%d 秒。その木からの差では選ばれない。流し直すなら FRESH=1）\n", n, total, res[k].Line, short(r.BaseTree), e.At.Local().Format("01-02 15:04"), e.Secs)
				continue
			}
		}
		todo = append(todo, k)
		fmt.Fprintf(r.Out, "\n[verify] (%d/%d) %s  — %s（目安 %s）\n", n, total, res[k].Line, g.About, g.Time)
		if ng, ok := r.narrowed(g, clean, tree); ok {
			fmt.Fprintf(r.Out, "[verify]   前の木 %s で緑なので、その木からの差の分だけ流します: %s\n", short(r.BaseTree), ShellLine(ng.MakeLine(extra)))
		}
	}
	signaled := false
	if len(todo) == 1 || r.ExecTo == nil || len(todo) == 0 {
		for _, k := range todo {
			start := time.Now()
			res[k].Code, signaled = r.Exec(r.lineFor(batch[k], extra, clean, tree))
			res[k].Took = time.Since(start)
		}
	} else {
		fmt.Fprintf(r.Out, "[verify] 同時に流す: %d 本（出力は終わった後にまとめて出します）\n", len(todo))
		r.batchEnv = ParallelEnv(len(todo), r.Env, r.Mem)
		if len(r.batchEnv) > 0 {
			fmt.Fprintf(r.Out, "[verify]   RAM を本数で割ります: %s\n", strings.Join(r.batchEnv, " "))
		}
		var wg sync.WaitGroup
		bufs := make([]*bytes.Buffer, len(batch))
		sigs := make([]bool, len(batch))
		for _, k := range todo {
			bufs[k] = &bytes.Buffer{}
			wg.Add(1)
			go func(k int) {
				defer wg.Done()
				start := time.Now()
				res[k].Code, sigs[k] = r.ExecTo(r.lineFor(batch[k], extra, clean, tree), bufs[k], bufs[k])
				res[k].Took = time.Since(start)
			}(k)
		}
		wg.Wait()
		r.batchEnv = nil
		for _, k := range todo {
			fmt.Fprintf(r.Out, "\n[verify] ---- %s の出力 ----\n%s", batch[k].ID, bufs[k].String())
			signaled = signaled || sigs[k]
		}
	}
	for k := range res {
		res[k].With = len(todo)
	}
	if r.Ledger != nil {
		for _, k := range todo {
			res[k].Prev, res[k].HasPrev = r.Ledger.Latest(batch[k].ID, keys[k])
		}
	}
	if signaled || r.Ledger == nil || !clean {
		return res, signaled
	}
	tree2, clean2 := r.state()
	if !clean2 || tree2 != tree {
		return res, false
	}
	// 前の木から引き継いだ緑も今の木へ書く — 次の affected がこの木を前の木に選んだ時に、また流さないため。
	for k, x := range res {
		if x.Used && x.Entry.Tree != tree {
			if err := r.Ledger.Add(Entry{Tree: tree, Gate: batch[k].ID, Args: keys[k], At: x.Entry.At, Secs: x.Entry.Secs}); err != nil {
				fmt.Fprintf(r.Err, "[verify] ledgerへ書けません（流した結果は有効）: %v\n", err)
			}
		}
	}
	for _, k := range todo {
		if reusable[k] && res[k].Code == 0 {
			secs := int(res[k].Took.Round(time.Second) / time.Second)
			if err := r.Ledger.Add(Entry{Tree: tree, Gate: batch[k].ID, Args: keys[k], At: time.Now(), Secs: secs}); err != nil {
				fmt.Fprintf(r.Err, "[verify] ledgerへ書けません（流した結果は有効）: %v\n", err)
			}
		}
	}
	return res, false
}

// ByMakeNames は make の口の名前の並びを門の並びにする（id が名前と同じ門）。表に無い名前は、その口をそのまま流す門にする
// （make release TEST=<口> の古い書き方を通すため）。
func ByMakeNames(all []Gate, names []string) []Gate {
	var out []Gate
	for _, n := range names {
		if g, ok := FindGate(all, n); ok && g.Make == n {
			out = append(out, g)
			continue
		}
		out = append(out, Gate{ID: n, About: "make " + n, Make: n, Time: "?"})
	}
	return out
}

// narrowed は g の代わりに流す狭い門（前の木の緑があり、作業ツリーがきれいで、流し直しの指定が無い時だけ）。
func (r *Runner) narrowed(g Gate, clean bool, tree string) (Gate, bool) {
	if !clean || tree != r.CoveredFor || r.Fresh || r.NoReuse[g.ID] != "" {
		return Gate{}, false
	}
	ng, ok := r.Narrow[g.ID]
	return ng, ok
}

func (r *Runner) lineFor(g Gate, extra []string, clean bool, tree string) []string {
	if ng, ok := r.narrowed(g, clean, tree); ok {
		return ng.MakeLine(extra)
	}
	return g.MakeLine(extra)
}

func short(tree string) string {
	if len(tree) > 9 {
		return tree[:9]
	}
	return tree
}
