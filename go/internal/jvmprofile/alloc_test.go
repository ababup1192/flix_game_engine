package jvmprofile

import (
	"os"
	"strings"
	"testing"
)

func readAlloc(t *testing.T) Recording {
	t.Helper()
	f, err := os.Open("testdata/jfr-alloc-sample.json")
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	rec, err := Read(f, 7)
	if err != nil {
		t.Fatal(err)
	}
	return rec
}

func TestReadKeepsAllocationsAndGarbageCollections(t *testing.T) {
	rec := readAlloc(t)
	if len(rec.Allocs) != 6 || rec.GC.Count != 2 {
		t.Fatalf("割り当て %d・GC %d", len(rec.Allocs), rec.GC.Count)
	}
	if rec.Allocs[0].Thread != "main" || rec.Allocs[0].Bytes != 16743072 {
		t.Errorf("%+v", rec.Allocs[0])
	}
}

func TestAllocTablesByPlaceAndType(t *testing.T) {
	rec := readAlloc(t)
	rep := BuildAlloc(rec.Allocs, rec.GC, "", 10)
	if rep.TotalBytes != 16743072+1005680*2+1000+500+24 {
		t.Fatalf("合計 %d", rep.TotalBytes)
	}
	if rep.ByPlace[0].Name != "Bar.alloc" || rep.ByPlace[0].Bytes != 16743072+1005680*2 {
		t.Errorf("場所の先頭 %+v", rep.ByPlace[0])
	}
	if rep.ByType[0].Name != "int[]" {
		t.Errorf("型の先頭 %+v", rep.ByType[0])
	}
	names := map[string]int64{}
	for _, r := range rep.ByPlace {
		names[r.Name] = r.Bytes
	}
	if names["Render3d.ScenePlan.shrinkByArea"] != 1500 {
		t.Errorf("複製 2 つが 1 つの関数にまとまらない: %v", names)
	}
	types := map[string]bool{}
	for _, r := range rep.ByType {
		types[r.Name] = true
	}
	for _, want := range []string{"Render3d.Tuple3", "java.lang.Object[]", "java.lang.Integer"} {
		if !types[want] {
			t.Errorf("型 %s が無い: %v", want, types)
		}
	}
}

func TestAllocThreadFilter(t *testing.T) {
	rec := readAlloc(t)
	rep := BuildAlloc(rec.Allocs, rec.GC, "worker", 10)
	if rep.Samples != 1 || rep.ByType[0].Name != "java.lang.Integer" {
		t.Fatalf("%+v", rep)
	}
}

func TestGCLineSumsPauses(t *testing.T) {
	rec := readAlloc(t)
	if got := GCLine(BuildAlloc(rec.Allocs, rec.GC, "", 10)); got != "GC: 2 回・停止の合計 7.6 ms" {
		t.Errorf("%q", got)
	}
}

func TestCollapsedAllocWeighsInBytes(t *testing.T) {
	rec := readAlloc(t)
	got := CollapsedAlloc(rec.Allocs, "")
	if !strings.Contains(got, "jvm-7;Render3d.ScenePlan.shrinkByArea 1500\n") {
		t.Errorf("%s", got)
	}
}

func TestParseISODuration(t *testing.T) {
	for in, want := range map[string]float64{"PT0.5S": 0.5, "PT1M2.5S": 62.5, "PT1H": 3600, "": 0, "x": 0} {
		if got := parseISODuration(in).Seconds(); got != want {
			t.Errorf("%q = %v, want %v", in, got, want)
		}
	}
}

func TestTypeNameOfArraysAndFlixClasses(t *testing.T) {
	for in, want := range map[string]string{
		"[I":                     "int[]",
		"[[D":                    "double[][]",
		"[Ljava/lang/Object;":    "java.lang.Object[]",
		"java/util/HashMap$Node": "java.util.HashMap$Node",
		"$pkg$github$ababup1192$flix_game_engine/Render3d/Clo$f$7$3": "Render3d.f の中のラムダ",
	} {
		if got := TypeName(in); got != want {
			t.Errorf("TypeName(%q) = %q, want %q", in, got, want)
		}
	}
}
