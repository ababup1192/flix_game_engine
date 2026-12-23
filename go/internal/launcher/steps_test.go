package launcher

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// 手順の中の 1 つの命令として、このテストの実行ファイル自身を起こす（sh の無い Windows でも同じテストが流れる）。
func TestStepHelper(t *testing.T) {
	args := os.Args
	for i, a := range args {
		if a == "--" {
			args = args[i+1:]
			break
		}
	}
	if os.Getenv("STEP_HELPER") != "1" || len(args) == 0 {
		t.Skip("手順の中からだけ起こす")
	}
	switch args[0] {
	case "add":
		f, err := os.OpenFile(args[1], os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
		if err != nil {
			t.Fatal(err)
		}
		_, _ = f.WriteString(args[2] + "\n")
		f.Close()
	case "fail":
		os.Stdout.WriteString("だめな理由\n")
		os.Exit(7)
	case "sleep":
		time.Sleep(30 * time.Second)
	}
}

func helper(t *testing.T, args ...string) []string {
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	return append([]string{self, "-test.run=^TestStepHelper$", "--"}, args...)
}

func runTask(t *testing.T, tasks map[string]Task, vars map[string]string) (int, string, string) {
	t.Helper()
	t.Setenv("STEP_HELPER", "1")
	root := t.TempDir()
	var out strings.Builder
	l := &Launcher{Root: root, Project: Project{Tasks: tasks}, Stdout: &out, Stderr: &out}
	code := l.Task("main", vars)
	return code, root, out.String()
}

func TestStepsRunInOrderWithVariables(t *testing.T) {
	code, root, out := runTask(t, map[string]Task{
		"main": {Env: map[string]string{"NAME": "既定"}, Steps: []Step{
			{Cmd: helper(t, "add", "a.txt", "1")}, {Task: "sub"}, {Cmd: helper(t, "add", "a.txt", "${NAME}")}}},
		"sub": {Steps: []Step{{Cmd: helper(t, "add", "a.txt", "2")}}},
	}, map[string]string{"NAME": "渡した値"})
	b, _ := os.ReadFile(filepath.Join(root, "a.txt"))
	if code != 0 || string(b) != "1\n2\n渡した値\n" {
		t.Fatalf("code %d %q\n%s", code, b, out)
	}
}

func TestFailedStepStopsTheRestAndShowsTheLog(t *testing.T) {
	start := time.Now()
	code, root, out := runTask(t, map[string]Task{"main": {Steps: []Step{
		{Parallel: []Step{{Cmd: helper(t, "sleep")}, {Cmd: helper(t, "fail"), Log: "debug/x.log"}}},
		{Cmd: helper(t, "add", "a.txt", "後")}}}}, nil)
	if code != 1 || !strings.Contains(out, "だめな理由") {
		t.Fatalf("code %d\n%s", code, out)
	}
	if time.Since(start) > 15*time.Second {
		t.Fatal("同時に流れていた手順を止めていない")
	}
	if _, err := os.Stat(filepath.Join(root, "a.txt")); err == nil {
		t.Fatal("失敗の後の手順を流した")
	}
	if _, err := os.Stat(filepath.Join(root, "debug", "x.log")); err != nil {
		t.Fatal(err)
	}
}

func TestMissingVariableStops(t *testing.T) {
	if code, _, out := runTask(t, map[string]Task{"main": {Steps: []Step{{Cmd: helper(t, "add", "${NO_SUCH_NAME}", "1")}}}}, nil); code != 1 || !strings.Contains(out, "NO_SUCH_NAME") {
		t.Fatalf("code %d\n%s", code, out)
	}
}

func TestProjectRejectsBadSteps(t *testing.T) {
	for name, tasks := range map[string]string{
		"輪":           `{"a":{"steps":[{"task":"b"}]},"b":{"steps":[{"parallel":[{"task":"a"}]}]}}`,
		"無い作業":        `{"a":{"steps":[{"task":"x"}]}}`,
		"2 つ書いた":      `{"a":{"steps":[{"cmd":["x"],"entry":"A.b"}]}}`,
		"空の手順":        `{"a":{"steps":[{}]}}`,
		"steps と cmd": `{"a":{"cmd":["x"],"steps":[{"cmd":["x"]}]}}`,
	} {
		root := t.TempDir()
		if err := os.WriteFile(filepath.Join(root, "project.json"), []byte(`{"tasks":`+tasks+`}`), 0o644); err != nil {
			t.Fatal(err)
		}
		if _, err := LoadProject(root); err == nil {
			t.Errorf("%s を受けた", name)
		}
	}
}

func TestCalledTaskKeepsItsOwnRules(t *testing.T) {
	t.Setenv("NAME", "外")
	code, root, out := runTask(t, map[string]Task{
		"main":  {Steps: []Step{{Task: "raw"}, {Task: "steps"}}},
		"raw":   {Cmd: helper(t, "add", "a.txt", "${UNSET_IN_SHELL}")},
		"steps": {Env: map[string]string{"NAME": "既定"}, Steps: []Step{{Cmd: helper(t, "add", "a.txt", "${NAME}")}}},
	}, nil)
	got, _ := os.ReadFile(filepath.Join(root, "a.txt"))
	if code != 0 || string(got) != "${UNSET_IN_SHELL}\n外\n" {
		t.Fatalf("終了コード %d・%q\n%s", code, got, out)
	}
}
