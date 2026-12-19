package px

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const eyeFile = `{
 "legend":{"k":"#232342","g":"#ffe080","h":"#ffffff"},
 "parts":{"fox.ear":[".hk","gg."], "fox.eye":[".hk","gg."]}
}`
const eyeScript = `s=px.parts("eyes.parts.json")
frames={"f0":s.frame(5,2,[("fox.ear",0,0),("fox.eye",1,0,True)]),
        "f1":s.frame(5,2,[("fox.ear",0,0)]),
        "f2":s.frame(5,2,[("fox.eye",0,0)],base=["kkk..","ggggg"])}
px.write_json("eyes.sprite.json",{"legend":s.legend,"sprites":{"fox":{"frames":frames}}})
`

func partsFixture(t *testing.T) (string, func(...string) string) {
	t.Helper()
	root := t.TempDir()
	for name, src := range map[string]string{"eyes.parts.json": eyeFile, "eyes.px.star": eyeScript} {
		if e := os.WriteFile(filepath.Join(root, name), []byte(src), 0644); e != nil {
			t.Fatal(e)
		}
	}
	return root, func(args ...string) string {
		t.Helper()
		var out, errs strings.Builder
		if code := Run(&out, &errs, engineRoot, root, args, true); code != 0 {
			t.Fatal(args, errs.String())
		}
		return out.String()
	}
}

func TestPartsCoordinatesAndSharing(t *testing.T) {
	root, run := partsFixture(t)
	run("gen", "eyes.px.star")
	before, _ := os.ReadFile(filepath.Join(root, "eyes.sprite.json"))
	if e := os.WriteFile(filepath.Join(root, "old.sprite.json"), before, 0644); e != nil {
		t.Fatal(e)
	}
	var hit partHit
	if e := json.Unmarshal([]byte(run("locate", "eyes.px.star", "fox", "f0", "1", "0")), &hit); e != nil {
		t.Fatal(e)
	}
	if hit.Name != "fox.eye" || hit.X != 2 || hit.Symbol != "k" || hit.Row != ".hk" {
		t.Fatal(hit)
	}
	run("edit", "eyes.parts.json", "fox.eye", "0", ".hk", ".gk")
	run("gen", "eyes.px.star")
	var diff struct{ ChangedFrames, ChangedPixels int }
	if e := json.Unmarshal([]byte(run("sprite-diff", "old.sprite.json", "eyes.sprite.json")), &diff); e != nil {
		t.Fatal(e)
	}
	if diff.ChangedFrames != 2 || diff.ChangedPixels != 2 {
		t.Fatal(diff)
	}
	run("edit", "eyes.parts.json", "fox.ear", "0", ".hk", ".kk")
	run("undo", "eyes.parts.json", "fox.eye")
	after, _ := os.ReadFile(filepath.Join(root, "eyes.parts.json"))
	if string(after) != strings.Replace(eyeFile, ".hk", ".kk", 1) {
		t.Fatalf("unexpected rewrite %s", after)
	}
}

func TestPartsEditConflicts(t *testing.T) {
	root, run := partsFixture(t)
	for _, a := range [][]string{{"0", "gg.", ".hk"}, {"-1", ".hk", ".gk"}, {"1", "gg.", "k"}, {"0", ".hk", "..x"}} {
		if _, e := runParts(root, append([]string{"edit", "eyes.parts.json", "fox.eye"}, a...)); e == nil {
			t.Fatal(a)
		}
	}
	run("edit", "eyes.parts.json", "fox.eye", "0", ".hk", ".gk")
	file := filepath.Join(root, "eyes.parts.json")
	if e := os.WriteFile(file, []byte(eyeFile), 0644); e != nil {
		t.Fatal(e)
	}
	if _, e := runParts(root, []string{"undo", "eyes.parts.json", "fox.eye"}); e == nil {
		t.Fatal("stale undo")
	}
}

func TestPartsRejectInvalidInput(t *testing.T) {
	root, _ := partsFixture(t)
	for _, src := range []string{eyeFile + eyeFile, strings.Replace(eyeFile, "fox.ear", "fox.eye", 1), strings.Replace(eyeFile, "gg.", "g", 1), strings.Replace(eyeFile, ".hk", "xxx", 1)} {
		if _, e := parseBook([]byte(src)); e == nil {
			t.Fatal(src)
		}
	}
	for _, src := range []string{`px.parts("../eyes.parts.json")`, `px.write_json("eyes.parts.json",{})`, `px.parts("eyes.parts.json").frame(8,8,[("fox.missing",1,2)])`} {
		if e := os.WriteFile(filepath.Join(root, "broken.px.star"), []byte(src), 0644); e != nil {
			t.Fatal(e)
		}
		if _, e := runStar(root, "broken.px.star", starOptions{}); e == nil {
			t.Fatal(src)
		}
	}
}

func TestPartsUndoSurvivesFailedWrite(t *testing.T) {
	root, run := partsFixture(t)
	run("edit", "eyes.parts.json", "fox.eye", "0", ".hk", ".gk")
	tmp := filepath.Join(root, "eyes.parts.json.tmp")
	if err := os.WriteFile(tmp, nil, 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := runParts(root, []string{"edit", "eyes.parts.json", "fox.eye", "1", "gg.", "g.."}); err == nil {
		t.Fatal("expected write failure")
	}
	if err := os.Remove(tmp); err != nil {
		t.Fatal(err)
	}
	run("undo", "eyes.parts.json", "fox.eye")
	data, e := os.ReadFile(filepath.Join(root, "eyes.parts.json"))
	if e != nil || string(data) != eyeFile {
		t.Fatal("lost previous undo")
	}
}

func TestPartsLocateLastWriteAndBase(t *testing.T) {
	root, run := partsFixture(t)
	src := eyeScript + `
last=s.frame(5,2,[("fox.ear",0,0)],base=frames["f0"])
px.write_json("eyes.sprite.json",{"sprites":{"fox":{"frames":{"f0":last}}}})
`
	if e := os.WriteFile(filepath.Join(root, "eyes.px.star"), []byte(src), 0644); e != nil {
		t.Fatal(e)
	}
	if !strings.Contains(run("locate", "eyes.px.star", "fox", "f0", "1", "0"), "fox.ear") {
		t.Fatal("overlay")
	}
	if !strings.Contains(run("locate", "eyes.px.star", "fox", "f0", "3", "1"), "fox.eye") {
		t.Fatal("base")
	}
}

func TestLocateDrawingStages(t *testing.T) {
	root, run := partsFixture(t)
	src := `book=px.parts("eyes.parts.json")
c=[["k","k","k","k","k"]]
px.stage(c,"sky")
c[0][1]="g"
px.stage(c,"sleeve")
c[0][4]="h"
a=book.frame(5,1,[("fox.eye",1,0)],base=c)
c[0][0]="."
px.stage(c,"erase")
b=book.frame(5,1,[],base=c)
px.write_json("test.sprite.json",{"sprites":{"fox":{"frames":{"a":a,"b":b}}}})
`
	if err := os.WriteFile(filepath.Join(root, "test.px.star"), []byte(src), 0644); err != nil {
		t.Fatal(err)
	}
	run("gen", "test.px.star")
	get := func(frame, x string) partHit {
		t.Helper()
		var h partHit
		if err := json.Unmarshal([]byte(run("locate", "test.px.star", "fox", frame, x, "0")), &h); err != nil {
			t.Fatal(err)
		}
		return h
	}
	if h := get("a", "0"); h.Stage != "sky" || h.Line != 3 || h.Source != "test.px.star" || h.Symbol != "k" {
		t.Fatal(h)
	}
	if h := get("a", "1"); h.Stage != "sleeve" || h.Line != 5 || h.Name != "" || h.X != 1 {
		t.Fatal(h)
	}
	if h := get("a", "2"); h.Stage != "" || h.Name != "fox.eye" || h.X != 1 {
		t.Fatal(h)
	}
	if _, e := locate(root, []string{"locate", "test.px.star", "fox", "a", "4", "0"}); e == nil {
		t.Fatal("unmarked change")
	}
	if h := get("b", "1"); h.Stage != "sleeve" {
		t.Fatal(h)
	}
	if _, e := locate(root, []string{"locate", "test.px.star", "fox", "b", "0", "0"}); e == nil {
		t.Fatal("erased pixel")
	}
	for _, grid := range []string{`[["hk"]]`, `[["z"]]`, `[[1]]`, `[[]]`} {
		if err := os.WriteFile(filepath.Join(root, "invalid.px.star"), []byte(`px.parts("eyes.parts.json").frame(1,1,[],base=`+grid+`)`), 0644); err != nil {
			t.Fatal(err)
		}
		if _, e := runStar(root, "invalid.px.star", starOptions{}); e == nil {
			t.Fatal(grid)
		}
	}
}
