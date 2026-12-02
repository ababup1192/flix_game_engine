package jvmprofile

import (
	"os"
	"strings"
	"testing"
)

func readSample(t *testing.T) ([]Sample, *JVMInfo) {
	t.Helper()
	f, err := os.Open("testdata/jfr-sample.json")
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	samples, info, err := Read(f, 7)
	if err != nil {
		t.Fatal(err)
	}
	return samples, info
}

func TestReadKeepsSamplesAndJvmInformation(t *testing.T) {
	samples, info := readSample(t)
	if len(samples) != 6 {
		t.Fatalf("標本 %d 個", len(samples))
	}
	if info == nil || info.PID != 64026 || info.Args != "Foo" {
		t.Fatalf("JVM の情報 %+v", info)
	}
}

func TestFrameNamesAreFlixNamesForGeneratedClasses(t *testing.T) {
	cases := []struct{ class, method, want string }{
		{"$pkg$github$ababup1192$flix_game_engine/Render3d/ScenePlan/Def$shrinkByArea$1063480", "staticApply", "Render3d.ScenePlan.shrinkByArea"},
		{"$pkg$github$ababup1192$flix_game_engine/Render3d/ScenePlan/Clo$render$77$3", "invoke", "Render3d.ScenePlan.render の中のラムダ"},
		{"Main/Def$main$9", "staticApply", "Main.main"},
		{"java/util/HashMap", "get", "java.util.HashMap.get"},
		{"$pkg$github$ababup1192$flix_game_engine/Render3d/Shade/Tuple3$1", "apply", "Render3d.Shade.Tuple3$1.apply"},
	}
	for _, c := range cases {
		if got := FrameName(c.class, c.method); got != c.want {
			t.Errorf("FrameName(%q, %q) = %q, want %q", c.class, c.method, got, c.want)
		}
	}
}

func TestSelfAndInclusiveTablesCountRecursionOncePerSample(t *testing.T) {
	samples, info := readSample(t)
	rep := Build(samples, map[int]JVMInfo{7: *info}, "", 10, 1)
	if rep.Samples != 6 || rep.TableSamples != 6 {
		t.Fatalf("標本 %d・表 %d", rep.Samples, rep.TableSamples)
	}
	for _, r := range rep.Self {
		if r.Name == "Render3d.ScenePlan.shrinkByArea" && r.Samples != 2 {
			t.Errorf("自分の時間 %+v（複製 $1063480 と $1063481 は同じ関数）", r)
		}
	}
	for _, r := range rep.Inclusive {
		if r.Name == "Render3d.ScenePlan.shrinkByArea" && r.Samples != 2 {
			t.Errorf("再帰を 2 回数えた: %+v", r)
		}
		if r.Name == "Main.main" && r.Samples != 3 {
			t.Errorf("含む時間 Main.main %+v", r)
		}
	}
}

func TestThreadFilterKeepsOnlyThatThread(t *testing.T) {
	samples, _ := readSample(t)
	rep := Build(samples, nil, "worker", 10, 1)
	if rep.Samples != 1 || rep.Self[0].Name != "java.util.HashMap.get" {
		t.Fatalf("%+v", rep)
	}
}

func TestSparseJvmIsSummarizedInOneLineAndLeftOutOfTables(t *testing.T) {
	samples, _ := readSample(t)
	for i := 0; i < 60; i++ {
		samples = append(samples, Sample{PID: 9, Thread: "main", Frames: []string{"Big.run"}})
	}
	rep := Build(samples, nil, "", 10, 50)
	if rep.TableSamples != 60 || rep.Self[0].Name != "Big.run" || !rep.JVMs[1].Sparse {
		t.Fatalf("%+v", rep)
	}
	text := Text(rep)
	if !strings.Contains(text, "標本が 50 個未満の JVM が 1 個（計 6 標本）") {
		t.Errorf("まとめの 1 行が無い:\n%s", text)
	}
}

func TestCollapsedIsRootFirstWithCounts(t *testing.T) {
	samples, _ := readSample(t)
	got := Collapsed(samples, "")
	want := "jvm-7;Main.main;Render3d.ScenePlan.shrinkByArea;Render3d.ScenePlan.shrinkByArea 1\n"
	if !strings.Contains(got, want) {
		t.Errorf("collapsed に %q が無い:\n%s", want, got)
	}
	if !strings.Contains(got, "Render3d.ScenePlan.render_の中のラムダ;Render3d.ScenePlan.shrinkByArea 1\n") {
		t.Errorf("空白が残っている:\n%s", got)
	}
}
