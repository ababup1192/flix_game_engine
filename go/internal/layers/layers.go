package layers

import (
	"fmt"
	"sort"
	"strings"
)

const usage = `使い方: fge layers <cover|edges|testroles|commits> [旗]
  cover               規則と例外表が src と test を 1 度ずつ覆うか・manifest 自身が正しいか（効かない規則・消せる例外も止める）
  edges [--check]     役をまたぐ参照のうち許した向きと逆の組を数える。--check は manifest の frozen と組ごとに照らして食い違えば 1
  testroles [--check] test の「引く物の一番上の役」を数え、manifest の test の振りと照らす（--check は食い違えば 1）
  commits [--fresh]   過去コミット（manifest の pinned・--fresh なら直近から選び直す）を役に当てる`

// Run は fge layers の本体。
func Run(out, errOut *strings.Builder, root string, args []string) (int, error) {
	if len(args) == 0 {
		fmt.Fprintln(errOut, usage)
		return 2, nil
	}
	m, err := Load(root)
	if err != nil {
		return 2, err
	}
	check, fresh := false, false
	for _, a := range args[1:] {
		switch a {
		case "--check":
			check = true
		case "--fresh":
			fresh = true
		default:
			fmt.Fprintf(errOut, "知らない旗 %s\n%s\n", a, usage)
			return 2, nil
		}
	}
	switch args[0] {
	case "cover":
		return runCover(out, errOut, root, m)
	case "edges":
		return runEdges(out, errOut, root, m, check)
	case "testroles":
		return runTestRoles(out, errOut, root, m, check)
	case "commits":
		return runCommits(out, errOut, root, m, fresh)
	}
	fmt.Fprintf(errOut, "知らないサブコマンド %s\n%s\n", args[0], usage)
	return 2, nil
}

func runCover(out, errOut *strings.Builder, root string, m *Manifest) (int, error) {
	rep, err := Cover(root, m)
	if err != nil {
		return 2, err
	}
	for _, p := range rep.Problems {
		fmt.Fprintf(errOut, "!! %s\n", p)
	}
	fmt.Fprintf(out, "[layers cover] src %d 本・test %d 本・規則 %d/%d が効く・例外 %d 件\n",
		rep.SrcFiles, rep.TestFiles, rep.RulesUsed, len(m.Rules), rep.Exceptions)
	fmt.Fprintf(out, "  %-22s %5s %5s\n", "振り先", "src", "test")
	for _, n := range m.Nodes() {
		fmt.Fprintf(out, "  %-22s %5d %5d\n", n, rep.SrcCount[n], rep.TestCount[n])
	}
	if len(rep.Problems) > 0 {
		return 1, nil
	}
	return 0, nil
}

func runEdges(out, errOut *strings.Builder, root string, m *Manifest, check bool) (int, error) {
	files, err := ListFiles(root, m)
	if err != nil {
		return 2, err
	}
	ix, err := LoadIndex(root)
	if err != nil {
		return 2, err
	}
	rep, err := Edges(m, ix, files)
	if err != nil {
		return 2, err
	}
	fmt.Fprintf(out, "[layers edges] 役（区画）をまたぐ参照 %d 件のうち逆向き %d 件・%d 組（役の境 %d・区画の間 %d）\n",
		rep.AllCross, rep.TotalReverse, len(rep.Reverse), rep.RoleBoundary, rep.SectionOnly)
	for _, r := range rep.Reverse {
		fmt.Fprintf(out, "  %s → %s: %d  %s\n", r.From, r.To, r.Refs, strings.Join(r.Top, "・"))
	}
	if !check {
		return 0, nil
	}
	diffs := CompareFrozen(m, rep)
	for _, d := range diffs {
		fmt.Fprintf(errOut, "!! 逆向きが frozen と食い違います: %s\n", d)
	}
	if len(diffs) > 0 {
		return 1, nil
	}
	fmt.Fprintf(out, "[layers edges] frozen（%d 組）と一致\n", len(m.Frozen.ReverseEdges))
	return 0, nil
}

func runTestRoles(out, errOut *strings.Builder, root string, m *Manifest, check bool) (int, error) {
	files, err := ListFiles(root, m)
	if err != nil {
		return 2, err
	}
	ix, err := LoadIndex(root)
	if err != nil {
		return 2, err
	}
	derived := TestRoles(m, ix, files)
	count := map[string]int{}
	var diffs []string
	for _, f := range files {
		if f.Kind != Test {
			continue
		}
		d := derived[f.Path]
		if d == "" {
			count["（自前の道具だけ）"]++
			continue
		}
		count[d]++
		if got := m.Assign(f).Node; got != d {
			diffs = append(diffs, fmt.Sprintf("%s: manifest は %s・引く物の一番上は %s", f.Path, got, d))
		}
	}
	keys := sortedKeys(count)
	sort.SliceStable(keys, func(i, j int) bool { return count[keys[i]] > count[keys[j]] })
	fmt.Fprintf(out, "[layers testroles] 引く物の一番上の役ごとの test の本数\n")
	for _, k := range keys {
		fmt.Fprintf(out, "  %-22s %4d\n", k, count[k])
	}
	for _, d := range diffs {
		fmt.Fprintf(errOut, "  差: %s\n", d)
	}
	fmt.Fprintf(out, "[layers testroles] manifest の振りとの差 %d 本\n", len(diffs))
	if check && len(diffs) > 0 {
		return 1, nil
	}
	return 0, nil
}

func runCommits(out, errOut *strings.Builder, root string, m *Manifest, fresh bool) (int, error) {
	files, err := ListFiles(root, m)
	if err != nil {
		return 2, err
	}
	cur := map[string]bool{}
	for _, f := range files {
		if f.Kind == Src {
			cur[f.Path] = true
		}
	}
	samples, err := PickCommits(root, m, cur, fresh)
	if err != nil {
		return 2, err
	}
	perf, look := 0, 0
	for _, s := range samples {
		if s.Kind == "perf" {
			perf++
		} else {
			look++
		}
	}
	fmt.Fprintf(out, "[layers commits] %d 本（性能 %d・表現 %d）を当てる\n", len(samples), perf, look)
	fmt.Fprintf(out, "  %-24s %4s %8s %10s %10s %14s\n", "切り方", "単位", "平均行", "1 つに収まる", "2 つ以内", "小さい変更で")
	for _, f := range FitCommits(m, files, samples) {
		fmt.Fprintf(out, "  %-24s %4d %8d %6d/%-4d %6d/%-4d %8d/%-4d\n",
			f.Name, f.Units, f.MeanLines, f.One, f.SampleSize, f.Two, f.SampleSize, f.SmallOne, f.Small)
	}
	if fresh {
		fmt.Fprintln(errOut, "選び直した 50 本の hash（pinned に入れる時用）:")
		var hs []string
		for _, s := range samples {
			hs = append(hs, s.Hash)
		}
		fmt.Fprintln(errOut, strings.Join(hs, " "))
	}
	return 0, nil
}
