package layers

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

const usage = `使い方: fge layers <check|cover|edges|testroles|commits|docs|add|freeze> [旗]
  check [--info] [--if-fresh]  L1〜L7 を流す（役の向き・登録・名札・使われない pub・行数・Internal・manifest 自身）。凍結の物は通し、増えたら 1。
                      --info は置き場が高い疑い（L3 の b）も 1 件ずつ出す・--if-fresh は索引が古い時に索引を読む検査を飛ばす（コミット時）
  cover               規則と例外表が src と test を 1 度ずつ覆うか・manifest 自身が正しいか（効かない規則・消せる例外も止める）
  edges [--check]     役をまたぐ参照のうち許した向きと逆の組を数える。--check は manifest の frozen と組ごとに照らして食い違えば 1
  testroles [--check] test の「引く物の一番上の役」を数え、manifest の test の振りと照らす（--check は食い違えば 1）
  commits [--fresh]   過去コミット（manifest の pinned・--fresh なら直近から選び直す）を役に当てる
  docs [--check]      docs/layers.md を manifest から作る（--check は食い違えば 1）
  add <ファイル> [役]  一覧に無い新しいファイルの振りを manifest へ 1 行足す（役を省くと字から引いた候補）
  freeze [--init]     凍結（逆向き・effect の逆向き・Internal・IO・使われない pub）を今の値へ縮める。増える物は止める（--init は最初の 1 回だけ全部書く）`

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
	check, fresh, info, ifFresh, initF := false, false, false, false, false
	var pos []string
	for _, a := range args[1:] {
		switch a {
		case "--check":
			check = true
		case "--fresh":
			fresh = true
		case "--info":
			info = true
		case "--if-fresh":
			ifFresh = true
		case "--init":
			initF = true
		default:
			if strings.HasPrefix(a, "-") {
				fmt.Fprintf(errOut, "知らない旗 %s\n%s\n", a, usage)
				return 2, nil
			}
			pos = append(pos, a)
		}
	}
	switch args[0] {
	case "check":
		return Check(out, errOut, root, m, CheckOptions{Info: info, IfFresh: ifFresh})
	case "cover":
		return runCover(out, errOut, root, m)
	case "edges":
		return runEdges(out, errOut, root, m, check)
	case "testroles":
		return runTestRoles(out, errOut, root, m, check)
	case "commits":
		return runCommits(out, errOut, root, m, fresh)
	case "docs":
		return runDocs(out, errOut, root, m, check)
	case "add":
		return runAdd(out, errOut, root, m, pos)
	case "freeze":
		return runFreeze(out, errOut, root, m, initF)
	}
	fmt.Fprintf(errOut, "知らないサブコマンド %s\n%s\n", args[0], usage)
	return 2, nil
}

func runDocs(out, errOut *strings.Builder, root string, m *Manifest, check bool) (int, error) {
	want, err := GenDocs(m)
	if err != nil {
		return 2, err
	}
	p := filepath.Join(root, DocsPath)
	if check {
		got, _ := os.ReadFile(p)
		if string(got) != want {
			fmt.Fprintf(errOut, "!! %s が manifest と食い違っています（bin/fge layers docs で作り直す）\n", DocsPath)
			return 1, nil
		}
		fmt.Fprintf(out, "[layers docs] %s は manifest と一致\n", DocsPath)
		return 0, nil
	}
	if err := os.WriteFile(p, []byte(want), 0o644); err != nil {
		return 2, err
	}
	fmt.Fprintf(out, "[layers docs] %s を書いた\n", DocsPath)
	return 0, nil
}

func runAdd(out, errOut *strings.Builder, root string, m *Manifest, pos []string) (int, error) {
	if len(pos) == 0 || len(pos) > 2 {
		fmt.Fprintln(errOut, "使い方: fge layers add <ファイル> [役]")
		return 2, nil
	}
	role := ""
	if len(pos) == 2 {
		role = pos[1]
	}
	ix, err := LoadIndex(root)
	if err != nil {
		ix = nil // 索引が無くても、役を渡せば足せる
	}
	msg, err := AddFile(root, m, ix, pos[0], role)
	if err != nil {
		fmt.Fprintf(errOut, "!! %v\n", err)
		return 1, nil
	}
	if err := m.Save(root); err != nil {
		return 2, err
	}
	fmt.Fprintf(out, "[layers add] %s\n", msg)
	return 0, nil
}

func runFreeze(out, errOut *strings.Builder, root string, m *Manifest, init bool) (int, error) {
	files, err := ListFiles(root, m)
	if err != nil {
		return 2, err
	}
	ix, err := LoadIndex(root)
	if err != nil {
		return 2, err
	}
	edges, err := Edges(m, ix, files)
	if err != nil {
		return 2, err
	}
	st, err := Measure(root, m, ix, files)
	if err != nil {
		return 2, err
	}
	res := Freeze(root, m, edges, st, init)
	if len(res.Grew) > 0 {
		for _, g := range res.Grew {
			fmt.Fprintf(errOut, "!! 増える物は凍結へ書けません: %s\n", g)
		}
		return 1, nil
	}
	if err := m.Save(root); err != nil {
		return 2, err
	}
	fmt.Fprintf(out, "[layers freeze] 凍結を書いた（変わった項目 %d）\n", res.Changed)
	return 0, nil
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
