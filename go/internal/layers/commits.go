package layers

import (
	"fmt"
	"os/exec"
	"regexp"
	"strings"
)

// CommitSample は当てはめに使うコミット 1 本（今もある src の .flix だけを残した物）。
type CommitSample struct {
	Hash    string
	Subject string
	Kind    string // perf / look
	Files   []string
}

// UnitFit は 1 つの切り方（役・区画・package）での、1 本の変更が収まる割合。
type UnitFit struct {
	Name       string
	Units      int
	MeanLines  int
	One, Two   int
	Small      int // 小さい変更（3 ファイル以内）の本数
	SmallOne   int
	SampleSize int
}

func gitOut(root string, args ...string) (string, error) {
	cmd := exec.Command("git", args...)
	cmd.Dir = root
	b, err := cmd.Output()
	return string(b), err
}

// PickCommits は性能・表現のコミットを新しい方から Take 本ずつ選ぶ。fresh でなければ manifest の pinned を使う。
func PickCommits(root string, m *Manifest, cur map[string]bool, fresh bool) ([]CommitSample, error) {
	cf := m.CommitFit
	perf, err := regexp.Compile(cf.PerfRegex)
	if err != nil {
		return nil, fmt.Errorf("commitFit.perfRegex: %v", err)
	}
	look, err := regexp.Compile(cf.LookRegex)
	if err != nil {
		return nil, fmt.Errorf("commitFit.lookRegex: %v", err)
	}
	classify := func(subject string) string {
		switch {
		case perf.MatchString(subject):
			return "perf"
		case look.MatchString(subject):
			return "look"
		}
		return ""
	}
	keep := func(files []string) []string {
		var out []string
		for _, f := range files {
			if cur[f] {
				out = append(out, f)
			}
		}
		return out
	}
	if !fresh {
		var out []CommitSample
		for _, h := range cf.Pinned {
			text, err := gitOut(root, "show", "--name-only", "--format=@@%h|%s", h)
			if err != nil {
				return nil, fmt.Errorf("pinned のコミット %s を読めません: %v", h, err)
			}
			s := parseLog(text)
			if len(s) != 1 {
				return nil, fmt.Errorf("pinned の %s を読み解けません", h)
			}
			s[0].Kind = classify(s[0].Subject)
			s[0].Files = keep(s[0].Files)
			out = append(out, s[0])
		}
		return out, nil
	}
	text, err := gitOut(root, "log", fmt.Sprintf("-%d", cf.Window), "--name-only", "--format=@@%h|%s", "--", "*.flix")
	if err != nil {
		return nil, fmt.Errorf("git log: %v", err)
	}
	var out []CommitSample
	taken := map[string]int{}
	for _, c := range parseLog(text) {
		c.Files = keep(c.Files)
		c.Kind = classify(c.Subject)
		if len(c.Files) == 0 || c.Kind == "" || taken[c.Kind] >= cf.Take {
			continue
		}
		taken[c.Kind]++
		out = append(out, c)
	}
	return out, nil
}

func parseLog(text string) []CommitSample {
	var out []CommitSample
	for _, ln := range strings.Split(text, "\n") {
		switch {
		case strings.HasPrefix(ln, "@@"):
			h, s, _ := strings.Cut(ln[2:], "|")
			out = append(out, CommitSample{Hash: h, Subject: s})
		case ln != "" && len(out) > 0 && strings.HasSuffix(ln, ".flix"):
			out[len(out)-1].Files = append(out[len(out)-1].Files, ln)
		}
	}
	return out
}

// FitCommits は選んだコミットを 3 つの切り方（区画まで割った役・区画をまとめた役・package）に当てる。
func FitCommits(m *Manifest, files []File, samples []CommitSample) []UnitFit {
	nodeOf := map[string]string{}
	lines := map[string]int{}
	for _, f := range files {
		if f.Kind != Src {
			continue
		}
		if a := m.Assign(f); a.Rule != -2 {
			nodeOf[f.Path] = a.Node
			lines[f.Path] = f.Lines
		}
	}
	cuts := []struct {
		name string
		unit func(path string) string
	}{
		{"役（区画まで割る）", func(p string) string { return nodeOf[p] }},
		{"役（区画をまとめる）", func(p string) string { return RoleOf(nodeOf[p]) }},
		{"今の package", func(p string) string { return strings.SplitN(p, "/", 2)[0] }},
	}
	var out []UnitFit
	for _, c := range cuts {
		sizes := map[string]int{}
		for p := range nodeOf {
			sizes[c.unit(p)] += lines[p]
		}
		total := 0
		for _, n := range sizes {
			total += n
		}
		fit := UnitFit{Name: c.name, Units: len(sizes), SampleSize: len(samples)}
		if len(sizes) > 0 {
			fit.MeanLines = total / len(sizes)
		}
		for _, s := range samples {
			set := map[string]bool{}
			for _, f := range s.Files {
				set[c.unit(f)] = true
			}
			if len(set) == 1 {
				fit.One++
			}
			if len(set) <= 2 {
				fit.Two++
			}
			if len(s.Files) <= 3 {
				fit.Small++
				if len(set) == 1 {
					fit.SmallOne++
				}
			}
		}
		out = append(out, fit)
	}
	return out
}
