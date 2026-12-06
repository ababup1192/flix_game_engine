package gates

import (
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// releaseOrder は Makefile の RELEASE_GATES の並び（RELEASE_TEST は既定の test-release）。
func releaseOrder(t *testing.T, root string) []string {
	t.Helper()
	body, err := os.ReadFile(filepath.Join(root, "Makefile"))
	if err != nil {
		t.Fatal(err)
	}
	m := regexp.MustCompile(`(?m)^RELEASE_GATES := (.+)$`).FindStringSubmatch(string(body))
	if m == nil {
		t.Fatal("Makefile に RELEASE_GATES がありません")
	}
	return strings.Fields(strings.ReplaceAll(m[1], "$(RELEASE_TEST)", "test-release"))
}

// release の並びは、本物の gates.json の writes から組 G1〜G5 になる（組を狙いどおりに保つ照らし）。
func TestReleaseGatesBatches(t *testing.T) {
	root := repoRoot(t)
	f, err := Load(root)
	if err != nil {
		t.Fatal(err)
	}
	all, err := All(root, f)
	if err != nil {
		t.Fatal(err)
	}
	var gs []Gate
	for _, id := range releaseOrder(t, root) {
		g, ok := FindGate(all, id)
		if !ok {
			t.Fatalf("門 %s がありません", id)
		}
		gs = append(gs, g)
	}
	r := &Runner{Out: io.Discard, Err: io.Discard, Jobs: 3, ExecTo: func([]string, io.Writer, io.Writer) (int, bool) { return 0, false }}
	var got []string
	for i := 0; i < len(gs); {
		b := r.nextBatch(gs, i)
		var ids []string
		for _, g := range b {
			ids = append(ids, g.ID)
		}
		got = append(got, strings.Join(ids, ","))
		i += len(b)
	}
	want := []string{"release-guard", "sync", "test-release",
		"web-load-check,go-test-full,gl-parity",
		"determinism,physics2d-same,new-game-check",
		"gl-capture-check,web-telemetry-check,tape-check",
		"smoke-devtools", "webgpu-v1-check-web",
		"web-telemetry-check-game-starter,smoke-devtools-game-starter", "webgpu-v1-check-web-game-starter"}
	if strings.Join(got, "|") != strings.Join(want, "|") {
		t.Errorf("組 = %v\n狙い = %v", got, want)
	}
}

// TeaVM を起こす門（writes の teavm）は同じ組に 2 本入らない。
func TestTeavmGatesNeverShareABatch(t *testing.T) {
	a := Gate{ID: "a", Make: "a", Writes: []string{"build/a", "teavm"}}
	b := Gate{ID: "b", Make: "b", Writes: []string{"build/b", "teavm"}}
	r := &Runner{Jobs: 3, ExecTo: func([]string, io.Writer, io.Writer) (int, bool) { return 0, false }}
	if n := len(r.nextBatch([]Gate{a, b}, 0)); n != 1 {
		t.Errorf("teavm の 2 本が並んだ: %d", n)
	}
}

func TestParallelEnvDividesRam(t *testing.T) {
	mem := func() (uint64, bool) { return 16 << 30, true }
	if got := ParallelEnv(1, nil, mem); got != nil {
		t.Errorf("1 本は絞らない: %v", got)
	}
	got := strings.Join(ParallelEnv(3, []string{"HOME=/x"}, mem), " ")
	// 16 GiB の 16% = 2621 MiB（既定の 6g より小さいので絞る）。
	if got != "FGE_MAX_RAM_PERCENT=16 FLIX_GE_TEAVM_XMX=2621m" {
		t.Errorf("got %q", got)
	}
	big := func() (uint64, bool) { return 64 << 30, true }
	if got := strings.Join(ParallelEnv(3, nil, big), " "); got != "FGE_MAX_RAM_PERCENT=16" {
		t.Errorf("大きい機械は TeaVM の既定のまま: %q", got)
	}
	if got := ParallelEnv(2, []string{"FGE_MAX_RAM_PERCENT=5", "FLIX_GE_TEAVM_XMX=1g"}, mem); len(got) != 0 {
		t.Errorf("人の値を上書きした: %v", got)
	}
	if got := strings.Join(ParallelEnv(20, nil, nil), " "); got != "FGE_MAX_RAM_PERCENT=10" {
		t.Errorf("下限 10%%: %q", got)
	}
}

// 並べた組の子へだけ RAM の上限が渡り、単独の門と組の後には渡らない。
func TestBatchEnvOnlyDuringParallelBatch(t *testing.T) {
	var seen []string
	r := &Runner{Out: io.Discard, Err: io.Discard, Jobs: 2, Env: []string{"PATH=/bin"}, Mem: func() (uint64, bool) { return 16 << 30, true }}
	r.ExecTo = func(line []string, o, e io.Writer) (int, bool) {
		seen = append(seen, strings.Join(r.batchEnv, " "))
		return 0, false
	}
	r.Exec = func(line []string) (int, bool) {
		seen = append(seen, "solo:"+strings.Join(r.batchEnv, " "))
		return 0, false
	}
	gs := []Gate{{ID: "a", Make: "a", Writes: []string{"x"}}, {ID: "b", Make: "b", Writes: []string{"y"}}, {ID: "c", Make: "c"}}
	if code := r.Run(gs, "", nil, false); code != 0 {
		t.Fatal(code)
	}
	if len(seen) != 3 || !strings.HasPrefix(seen[0], "FGE_MAX_RAM_PERCENT=25") || !strings.HasPrefix(seen[1], "FGE_MAX_RAM_PERCENT=25") || seen[2] != "solo:" {
		t.Errorf("seen=%q", seen)
	}
	if r.batchEnv != nil {
		t.Error("組の後も環境が残っている")
	}
	if r.Results[0].With != 2 || r.Results[2].With != 1 {
		t.Errorf("With = %d,%d", r.Results[0].With, r.Results[2].With)
	}
}

// writes が親子（字が違う）だと重ならない扱いになるので --check が言う。
func TestCheckReportsParentChildWrites(t *testing.T) {
	f := baseFile()
	f.Gates[0].Writes = []string{"build/x"}
	f.Gates[1].Writes = []string{"build/x/y"}
	errs := strings.Join(Check(repoRoot(t), f, baseFacts()), "\n")
	if !strings.Contains(errs, "親子") {
		t.Errorf("親子を言わない:\n%s", errs)
	}
}
