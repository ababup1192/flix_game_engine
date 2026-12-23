package launcher

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strings"
)

// Project は project.json のうち bin/fge が読む欄（plans/windows.md の 4 節）。ほかの欄（題・画面・editor など）は読まない。
type Project struct {
	// Shots は render の場面の名前（source of truth はゲームの Shots.names。ここは使い方に出す写し）。
	Shots []string `json:"shots"`
	// Prebuild は run・render の前に、入力が出力より新しければ作り直す物（パレットなど）。
	Prebuild []Prebuild `json:"prebuild"`
	// Tasks はゲーム固有の作業（bin/fge task <名前>）。
	Tasks map[string]Task `json:"tasks"`
	// Lint は lint に足す作業の名前（中身は Tasks）。
	Lint []string `json:"lint"`
	// Precommit は pre-commit で流す作業の名前（Tasks の名前か engine の検査の名前）。
	Precommit []string `json:"precommit"`
}

// Prebuild は 1 つの作り置き。Deps のどれかが Out より新しい（か Out が無い）時に Entry を流す。
type Prebuild struct {
	Out   string   `json:"out"`
	Deps  []string `json:"deps"`
	Entry string   `json:"entry"`
}

// Task は 1 つのゲーム固有の作業。Entry（ヘッドレスの入口）・Cmd（コマンドの並び）・Steps（手順）のどれか 1 つ。
type Task struct {
	Entry string   `json:"entry"`
	Cmd   []string `json:"cmd"`
	About string   `json:"about"`
	// Env は作業に渡す環境変数の既定（K=V の引数と、外の環境変数が上書きする）。
	Env map[string]string `json:"env"`
	// Window は Entry をウィンドウありで流すか（GL を開く入口）。
	Window bool `json:"window"`
	// Steps は順に流す手順。
	Steps []Step `json:"steps"`
}

// defaults は env の既定のうち、外の環境変数に無い物。
func (t Task) defaults() map[string]string {
	env := map[string]string{}
	for k, v := range t.Env {
		if _, set := os.LookupEnv(k); !set {
			env[k] = v
		}
	}
	return env
}

// Step は手順の 1 つ。Cmd・Entry・Task（別の作業の名前）・Steps（順に）・Parallel（同時に）のどれか 1 つ。
type Step struct {
	Cmd      []string `json:"cmd"`
	Entry    string   `json:"entry"`
	Task     string   `json:"task"`
	Steps    []Step   `json:"steps"`
	Parallel []Step   `json:"parallel"`
	// Log は出力を書くファイル（ゲームの根から）。無ければ画面へ流す。
	Log string `json:"log"`
	// window と raw は、別の作業を呼んだ時にその作業の宣言から来る（ウィンドウありで流す・cmd の ${名前} を開かずシェルへ渡す）。
	window, raw bool
}

// LoadProject は root の project.json の bin/fge の欄。project.json が無ければ空の Project（古いゲームは Makefile のまま動く）。
func LoadProject(root string) (Project, error) {
	var p Project
	b, err := os.ReadFile(filepath.Join(root, "project.json"))
	if os.IsNotExist(err) {
		return p, nil
	}
	if err != nil {
		return p, err
	}
	if err := json.Unmarshal(b, &p); err != nil {
		return p, fmt.Errorf("project.json を読めない: %w", err)
	}
	for name, t := range p.Tasks {
		if countSet(t.Entry != "", len(t.Cmd) > 0, len(t.Steps) > 0) != 1 {
			return p, fmt.Errorf("project.json の tasks.%s は entry・cmd・steps のどれか 1 つを書く", name)
		}
	}
	for _, name := range p.TaskNames() {
		if err := p.checkSteps(name, p.Tasks[name].Steps, []string{name}); err != nil {
			return p, err
		}
	}
	for i, pb := range p.Prebuild {
		if pb.Out == "" || pb.Entry == "" {
			return p, fmt.Errorf("project.json の prebuild[%d] は out と entry を書く", i)
		}
	}
	return p, nil
}

// TaskNames は Tasks の名前を並べた物。
func (p Project) TaskNames() []string {
	names := make([]string, 0, len(p.Tasks))
	for n := range p.Tasks {
		names = append(names, n)
	}
	sort.Strings(names)
	return names
}

// Stale は pb の Out を作り直す要があるか。Deps に無いファイルがあれば誤り（make の「作り方の無い前提」と同じく止める）。
func (pb Prebuild) Stale(root string) (bool, error) {
	out, err := os.Stat(filepath.Join(root, pb.Out))
	if err != nil {
		return true, nil
	}
	stale := false
	for _, d := range pb.Deps {
		info, err := os.Stat(filepath.Join(root, d))
		if err != nil {
			return false, fmt.Errorf("prebuild の %s の入力 %s がありません（project.json の prebuild を直す）", pb.Out, d)
		}
		if info.ModTime().After(out.ModTime()) {
			stale = true
		}
	}
	return stale, nil
}

func countSet(flags ...bool) int {
	n := 0
	for _, f := range flags {
		if f {
			n++
		}
	}
	return n
}

// checkSteps は手順の形と、作業どうしの呼び合いが輪になっていないかを見る。path は今たどっている作業の名前。
func (p Project) checkSteps(name string, steps []Step, path []string) error {
	at := "project.json の tasks." + name
	for i, s := range steps {
		if countSet(len(s.Cmd) > 0, s.Entry != "", s.Task != "", len(s.Steps) > 0, len(s.Parallel) > 0) != 1 {
			return fmt.Errorf("%s の %d 番目の手順は cmd・entry・task・steps・parallel のどれか 1 つを書く", at, i+1)
		}
		if s.Log != "" && len(s.Cmd) == 0 && s.Entry == "" {
			return fmt.Errorf("%s の %d 番目の手順: log は cmd か entry に付ける", at, i+1)
		}
		if s.Task != "" {
			next, ok := p.Tasks[s.Task]
			if !ok {
				return fmt.Errorf("%s が呼ぶ作業 %s が無い", at, s.Task)
			}
			if slices.Contains(path, s.Task) {
				return fmt.Errorf("project.json の tasks が輪になっている（%s → %s）", strings.Join(path, " → "), s.Task)
			}
			if err := p.checkSteps(s.Task, next.Steps, append(slices.Clone(path), s.Task)); err != nil {
				return err
			}
		}
		if err := p.checkSteps(name, append(slices.Clone(s.Steps), s.Parallel...), path); err != nil {
			return err
		}
	}
	return nil
}
