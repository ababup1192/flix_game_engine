package gates

import (
	"bufio"
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"
)

// 前の緑より延びたと知らせる下限。短い門の揺れで鳴らさないため、倍率と差の両方を満たす時だけ。
const (
	slowRatio   = 1.5
	slowMinDiff = 30 * time.Second
)

// Latest は同じ門・引数で緑の、木を問わず一番新しい行（秒の比べ用）。Find は木が同じ物だけ。
func (l *Ledger) Latest(gate, args string) (Entry, bool) {
	f, err := os.Open(l.Path)
	if err != nil {
		return Entry{}, false
	}
	defer f.Close()
	var hit Entry
	found := false
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		c := strings.Split(sc.Text(), "\t")
		if len(c) != 5 || c[1] != gate || c[2] != args {
			continue
		}
		at, err := time.Parse(time.RFC3339, c[3])
		secs, err2 := strconv.Atoi(c[4])
		if err != nil || err2 != nil {
			continue
		}
		if !found || !at.Before(hit.At) {
			hit, found = Entry{c[0], c[1], c[2], at, secs}, true
		}
	}
	return hit, found
}

// SlowNote は流した門 x の秒が前の緑から大きく延びていれば知らせの 1 行を返す（無ければ ""）。
// WhyNot: 門は止めない・終わりの値も変えない — 秒は機械の混み具合で揺れ、門の合否ではない。
// WhyNot: 画面を開く門・web-* の門・make の口を持たない門には jvm-profile を案内しない — JVM の標本では中身（Chrome・外の道具の時間）が見えない。
func SlowNote(g Gate, x Result) string {
	if x.Used || x.Code != 0 || !x.HasPrev {
		return ""
	}
	now := x.Took.Round(time.Second)
	prev := time.Duration(x.Prev.Secs) * time.Second
	if float64(now) < float64(prev)*slowRatio || now-prev < slowMinDiff {
		return ""
	}
	s := fmt.Sprintf("[gates] 延びた: %s %s → %s（前の緑 %s）", x.ID, prev, now, x.Prev.At.Local().Format("2006-01-02 15:04"))
	if g.GUI || strings.HasPrefix(g.ID, "web-") || g.Make == "" {
		return s
	}
	return s + "。調べるなら bin/fge jvm-profile -- " + x.Line
}
