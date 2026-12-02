// Package jvmprofile は JFR（`jfr print --json` の出力）の jdk.ExecutionSample を読み、Flix の名前に直した
// 自分の時間・含む時間の表と、flame graph 用の collapsed stacks を作る。
//
// WhyNot: JFR の生バイナリを go で解かない — JDK 付属の jfr が JSON にしてくれるので、ここは JSON を読むだけにする。
// WhyNot: JSON を丸ごと読まない — 1 標本ごとにモジュールの情報まで付き、数十秒の走行で数百 MB になる。1 イベントずつ読んで畳む。
package jvmprofile

import (
	"encoding/json"
	"fmt"
	"io"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/hugemethod"
)

// Sample は 1 つの標本。Frames は先頭（いま実行中の関数）から呼び元の順。
type Sample struct {
	PID    int
	Thread string
	Frames []string
}

// JVMInfo は jdk.JVMInformation の欄のうち、どの JVM かを見分ける物。
type JVMInfo struct {
	PID  int
	Args string
}

type threadRef struct {
	JavaName string `json:"javaName"`
}

func (t *threadRef) name() string {
	if t == nil {
		return ""
	}
	return t.JavaName
}

type rawEvent struct {
	Type   string `json:"type"`
	Values struct {
		PID         int64   `json:"pid"`
		Weight      float64 `json:"weight"`
		SumOfPauses string  `json:"sumOfPauses"`
		ObjectClass *struct {
			Name string `json:"name"`
		} `json:"objectClass"`
		JavaArguments string     `json:"javaArguments"`
		SampledThread *threadRef `json:"sampledThread"`
		EventThread   *threadRef `json:"eventThread"`
		StackTrace    *struct {
			Frames []struct {
				Method struct {
					Name string `json:"name"`
					Type struct {
						Name string `json:"name"`
					} `json:"type"`
				} `json:"method"`
			} `json:"frames"`
		} `json:"stackTrace"`
	} `json:"values"`
}

// Alloc は jdk.ObjectAllocationSample の 1 標本。Bytes は JFR が見積もった、その標本が代表する割り当ての量。
type Alloc struct {
	PID    int
	Thread string
	Frames []string
	Class  string
	Bytes  int64
}

// GCStats は jdk.GarbageCollection の回数と停止の合計。
type GCStats struct {
	Count  int           `json:"count"`
	Pauses time.Duration `json:"pausesNs"`
}

// Recording は 1 つの JFR から読んだ物。
type Recording struct {
	Samples []Sample
	Allocs  []Alloc
	GC      GCStats
	Info    *JVMInfo
}

// Read は jfr print --json の出力から標本と JVM の情報を読む。pid は JFR のファイル名から来る値（JVMInformation が無い時の代わり）。
func Read(r io.Reader, pid int) (Recording, error) {
	var rec Recording
	dec := json.NewDecoder(r)
	for {
		tok, err := dec.Token()
		if err != nil {
			return rec, fmt.Errorf("JFR の JSON に events がありません: %w", err)
		}
		if s, ok := tok.(string); ok && s == "events" {
			break
		}
	}
	if tok, err := dec.Token(); err != nil || tok != json.Delim('[') {
		return rec, fmt.Errorf("JFR の JSON の events が配列ではありません")
	}
	for dec.More() {
		var ev rawEvent
		if err := dec.Decode(&ev); err != nil {
			return rec, fmt.Errorf("JFR の JSON を読めません: %w", err)
		}
		switch ev.Type {
		case "jdk.JVMInformation":
			p := pid
			if ev.Values.PID != 0 {
				p = int(ev.Values.PID)
			}
			rec.Info = &JVMInfo{PID: p, Args: ev.Values.JavaArguments}
		case "jdk.GarbageCollection":
			rec.GC.Count++
			rec.GC.Pauses += parseISODuration(ev.Values.SumOfPauses)
		case "jdk.ExecutionSample", "jdk.ObjectAllocationSample":
			if ev.Values.StackTrace == nil || len(ev.Values.StackTrace.Frames) == 0 {
				continue
			}
			thread := ev.Values.SampledThread.name()
			if ev.Type == "jdk.ObjectAllocationSample" {
				// WhyNot: 割り当ての標本の thread は eventThread で、sampledThread ではない。
				thread = ev.Values.EventThread.name()
			}
			frames := make([]string, 0, len(ev.Values.StackTrace.Frames))
			for _, f := range ev.Values.StackTrace.Frames {
				frames = append(frames, FrameName(f.Method.Type.Name, f.Method.Name))
			}
			if ev.Type == "jdk.ExecutionSample" {
				rec.Samples = append(rec.Samples, Sample{PID: pid, Thread: thread, Frames: frames})
			} else if ev.Values.ObjectClass != nil {
				rec.Allocs = append(rec.Allocs, Alloc{PID: pid, Thread: thread, Frames: frames, Class: TypeName(ev.Values.ObjectClass.Name), Bytes: int64(ev.Values.Weight)})
			}
		}
	}
	return rec, nil
}

// parseISODuration は JFR の JSON の時間（PT0.0123S・PT1M2.5S）を読む。読めなければ 0。
func parseISODuration(s string) time.Duration {
	rest, ok := strings.CutPrefix(s, "PT")
	if !ok {
		return 0
	}
	var total time.Duration
	num := ""
	for _, c := range rest {
		if (c >= '0' && c <= '9') || c == '.' {
			num += string(c)
			continue
		}
		v, err := strconv.ParseFloat(num, 64)
		num = ""
		if err != nil {
			return 0
		}
		switch c {
		case 'H':
			total += time.Duration(v * float64(time.Hour))
		case 'M':
			total += time.Duration(v * float64(time.Minute))
		case 'S':
			total += time.Duration(v * float64(time.Second))
		}
	}
	return total
}

// TypeName は割り当てた型（objectClass の名前・/ 区切り）を表に出す名前へ直す。
// Flix の def・closure は FrameName と同じ「モジュール.関数」、配列は int[] や java.lang.Object[]、ほかは Java のクラス名。
func TypeName(class string) string {
	dims := 0
	for strings.HasPrefix(class, "[") {
		dims++
		class = class[1:]
	}
	if dims > 0 {
		prims := map[string]string{"I": "int", "J": "long", "D": "double", "F": "float", "Z": "boolean", "B": "byte", "C": "char", "S": "short"}
		if p, ok := prims[class]; ok {
			class = p
		} else {
			class = strings.TrimSuffix(strings.TrimPrefix(class, "L"), ";")
		}
	}
	name := class
	if n, ok := hugemethod.FlixName(class); ok {
		name = trimCopyNumbers(n)
	} else {
		name = strings.TrimPrefix(strings.ReplaceAll(class, "/", "."), flixPkgPrefix)
	}
	return name + strings.Repeat("[]", dims)
}

const flixPkgPrefix = "$pkg$github$ababup1192$flix_game_engine."

// FrameName は JFR の frame（クラス名は / 区切り・メソッド名）を表に出す名前へ直す。
// Flix の def と closure は「モジュール.関数」（closure は末尾に「 の中のラムダ」）、同じ def の複製を分ける末尾の番号は落とす。
// JDK などの Java のクラスは「パッケージ.クラス.メソッド」のまま。
func FrameName(class, method string) string {
	if name, ok := hugemethod.FlixName(class); ok {
		return trimCopyNumbers(name)
	}
	cls := strings.ReplaceAll(class, "/", ".")
	cls = strings.TrimPrefix(cls, flixPkgPrefix)
	return cls + "." + method
}

// trimCopyNumbers は FlixName が 1 つだけ落とす末尾の「$数字」の、残りを落とす（ラムダの入れ子は Def$f$12$3 のように続く）。
func trimCopyNumbers(name string) string {
	suffix := ""
	if i := strings.Index(name, " の中のラムダ"); i >= 0 {
		name, suffix = name[:i], name[i:]
	}
	for {
		i := strings.LastIndex(name, "$")
		if i <= 0 || !allDigits(name[i+1:]) {
			break
		}
		name = name[:i]
	}
	return name + suffix
}

func allDigits(s string) bool {
	if s == "" {
		return false
	}
	for _, c := range s {
		if c < '0' || c > '9' {
			return false
		}
	}
	return true
}

// Row は表の 1 行。
type Row struct {
	Name    string  `json:"name"`
	Samples int     `json:"samples"`
	Share   float64 `json:"share"`
}

// JVM は 1 つの JVM の内訳。
type JVM struct {
	PID     int    `json:"pid"`
	Args    string `json:"args,omitempty"`
	Samples int    `json:"samples"`
	// Sparse は標本が少なく（MinSamples 未満）、表に混ぜなかった JVM。
	Sparse bool `json:"sparse,omitempty"`
}

// Report は表と内訳。
type Report struct {
	Samples      int    `json:"samples"`
	TableSamples int    `json:"tableSamples"`
	Interval     string `json:"interval,omitempty"`
	Thread       string `json:"thread,omitempty"`
	JVMs         []JVM  `json:"jvms"`
	Self         []Row  `json:"self"`
	Inclusive    []Row  `json:"inclusive"`
	// Alloc は --alloc の時だけ付く。
	Alloc *AllocReport `json:"alloc,omitempty"`
}

// MinSamples は表に混ぜる JVM の標本の下限。これより少ない JVM（コンパイルだけで終わる flix など）は 1 行にまとめる。
const MinSamples = 50

// Build は標本から表を作る。thread が空でなければ、そのスレッドの標本だけを数える。
// WhyNot: 含む時間は同じ名前を 1 標本に 1 回しか数えない — 再帰で 100% を超えて読めなくなる。
func Build(samples []Sample, infos map[int]JVMInfo, thread string, top, minSamples int) Report {
	var kept []Sample
	for _, s := range samples {
		if thread == "" || s.Thread == thread {
			kept = append(kept, s)
		}
	}
	perJVM := map[int]int{}
	for _, s := range kept {
		perJVM[s.PID]++
	}
	rep := Report{Samples: len(kept), Thread: thread}
	for pid, n := range perJVM {
		rep.JVMs = append(rep.JVMs, JVM{PID: pid, Args: infos[pid].Args, Samples: n, Sparse: n < minSamples})
	}
	sort.Slice(rep.JVMs, func(i, j int) bool {
		if rep.JVMs[i].Samples != rep.JVMs[j].Samples {
			return rep.JVMs[i].Samples > rep.JVMs[j].Samples
		}
		return rep.JVMs[i].PID < rep.JVMs[j].PID
	})
	// WhyNot: 全部の JVM が少ない時は 1 行にまとめない — 短い走行で表が空になる。
	if len(rep.JVMs) > 0 && rep.JVMs[0].Sparse {
		for i := range rep.JVMs {
			rep.JVMs[i].Sparse = false
		}
	}
	sparse := map[int]bool{}
	for _, j := range rep.JVMs {
		sparse[j.PID] = j.Sparse
	}
	self, incl := map[string]int{}, map[string]int{}
	for _, s := range kept {
		if sparse[s.PID] {
			continue
		}
		rep.TableSamples++
		self[s.Frames[0]]++
		seen := map[string]bool{}
		for _, f := range s.Frames {
			if !seen[f] {
				seen[f] = true
				incl[f]++
			}
		}
	}
	rep.Self = rows(self, rep.TableSamples, top)
	rep.Inclusive = rows(incl, rep.TableSamples, top)
	return rep
}

func rows(counts map[string]int, total, top int) []Row {
	out := make([]Row, 0, len(counts))
	for n, c := range counts {
		r := Row{Name: n, Samples: c}
		if total > 0 {
			r.Share = float64(c) / float64(total)
		}
		out = append(out, r)
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Samples != out[j].Samples {
			return out[i].Samples > out[j].Samples
		}
		return out[i].Name < out[j].Name
	})
	if top > 0 && len(out) > top {
		out = out[:top]
	}
	return out
}

// Collapsed は flame graph 用の collapsed stacks（根から先頭へ `;` でつなぎ、空白のあとに数）。
// 根は JVM ごとの `jvm-<pid>`（JVM を分けて見るため）。frame の空白は _ にする（flamegraph.pl は最後の空白で数を切る）。
func Collapsed(samples []Sample, thread string) string {
	counts := map[string]int{}
	for _, s := range samples {
		if thread != "" && s.Thread != thread {
			continue
		}
		parts := make([]string, 0, len(s.Frames)+1)
		parts = append(parts, fmt.Sprintf("jvm-%d", s.PID))
		for i := len(s.Frames) - 1; i >= 0; i-- {
			parts = append(parts, strings.ReplaceAll(strings.ReplaceAll(s.Frames[i], " ", "_"), ";", ":"))
		}
		counts[strings.Join(parts, ";")]++
	}
	keys := make([]string, 0, len(counts))
	for k := range counts {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var b strings.Builder
	for _, k := range keys {
		fmt.Fprintf(&b, "%s %d\n", k, counts[k])
	}
	return b.String()
}

// Text は標準出力に出す表。
func Text(rep Report) string {
	var b strings.Builder
	fmt.Fprintf(&b, "標本 %d 個（%d 個の JVM", rep.Samples, len(rep.JVMs))
	if rep.Interval != "" {
		fmt.Fprintf(&b, "・間隔 %s", rep.Interval)
	}
	if rep.Thread != "" {
		fmt.Fprintf(&b, "・スレッド %s", rep.Thread)
	}
	b.WriteString("）\n")
	if rep.Alloc != nil {
		b.WriteString(GCLine(rep.Alloc) + "\n")
	}
	for _, j := range rep.JVMs {
		if j.Sparse {
			continue
		}
		fmt.Fprintf(&b, "  pid %d  %d 標本  %s\n", j.PID, j.Samples, shorten(j.Args, 70))
	}
	table := func(title string, rs []Row) {
		fmt.Fprintf(&b, "\n%s（表の標本 %d 個に対する割合）\n", title, rep.TableSamples)
		for _, r := range rs {
			fmt.Fprintf(&b, "  %5.1f%%  %6d  %s\n", r.Share*100, r.Samples, r.Name)
		}
	}
	table("自分の時間（stack の先頭）", rep.Self)
	table("含む時間（stack のどこかにある）", rep.Inclusive)
	if rep.Alloc != nil {
		b.WriteString(AllocText(rep.Alloc))
	}
	n, total := 0, 0
	for _, j := range rep.JVMs {
		if j.Sparse {
			n++
			total += j.Samples
		}
	}
	if n > 0 {
		fmt.Fprintf(&b, "\n標本が %d 個未満の JVM が %d 個（計 %d 標本）あり、表には混ぜていない（コンパイルだけで終わる flix など。collapsed.txt と summary.json には入っている）\n", MinSamples, n, total)
	}
	return b.String()
}

func shorten(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return string(r[:n]) + "…"
}
