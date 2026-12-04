package tailcallloop

// 何を守るか: ループのラムダ・そこから呼ぶ def が末尾呼び出しで終わる形（§13 の前例の形）を拾い、
// `; ()` や値の式で終わる形・自分自身への再帰・コンストラクタ・cheapCalls は鳴らさないこと。

import (
	"strings"
	"testing"
)

func testRules() *Rules {
	return &Rules{
		ScopeSuffixes: []string{".flix"},
		LoopCalls:     []string{"List.map", "List.forEach", "Array.forEach", "foldLeft"},
		Cheap:         map[string]bool{"Array.get": true},
		Exempt:        map[string]string{},
		Std:           map[string]bool{"Option": true, "List": true, "Float64": true, "println": true},
	}
}

func found(src string) string {
	var out []string
	for _, h := range Scan("engine/src/A.flix", src, testRules()) {
		out = append(out, h.Kind+":"+h.Def+"->"+h.Target)
	}
	return strings.Join(out, " ")
}

func TestLambdaEndingInCallFires(t *testing.T) {
	src := "mod A {\n    def run(xs: List[Int32]): List[Int32] =\n        List.map(x -> step(x), xs)\n}\n"
	if got := found(src); got != "lambda:run->step" {
		t.Fatalf("got %q", got)
	}
}

func TestCalleeEndingInCallFires(t *testing.T) {
	// RenderFrame.emitMerged の形: ラムダが呼ぶ def が、片方の枝で別の def を呼んで終わる
	src := "mod A {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x -> emitOne(x); (), xs)\n\n" +
		"    def emitOne(x: Int32): Unit =\n        if (x > 0)\n            push(x)\n        else\n            ()\n}\n"
	if got := found(src); got != "callee:emitOne->push" {
		t.Fatalf("got %q", got)
	}
}

func TestPipeFormAndMatchBranchFire(t *testing.T) {
	src := "mod A {\n    def run(xs: List[Int32]): List[Int32] =\n        xs |> List.map(placedOf)\n\n" +
		"    def placedOf(i: Int32): Int32 = match i {\n        case 0 => 1\n        case n => build(n)\n    }\n}\n"
	if got := found(src); got != "callee:placedOf->build" {
		t.Fatalf("got %q", got)
	}
}

func TestSplitByMaterialShapeFiresThroughLet(t *testing.T) {
	src := "mod A {\n    def run(xs: List[Int32]): List[Int32] =\n        List.map(x -> {\n            let y = x + 1;\n            finish(y)\n        }, xs)\n}\n"
	if got := found(src); got != "lambda:run->finish" {
		t.Fatalf("got %q", got)
	}
}

func TestQuietShapes(t *testing.T) {
	for name, src := range map[string]string{
		"unit tail":            "mod A {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x -> { push(x); () }, xs)\n}\n",
		"value tail":           "mod A {\n    def run(xs: List[Int32]): List[Int32] =\n        List.map(x -> x + 1, xs)\n}\n",
		"call + op":            "mod A {\n    def run(xs: List[Int32]): List[Int32] =\n        List.map(x -> f(x) + 1, xs)\n}\n",
		"constructor":          "mod A {\n    def run(xs: List[Int32]): List[Option[Int32]] =\n        List.map(x -> Some(x), xs)\n}\n",
		"enum tag":             "mod A {\n    def run(xs: List[Int32]): List[Shape] =\n        List.map(x -> Shape.Circle(x), xs)\n}\n",
		"cheap":                "mod A {\n    def run(xs: List[Int32]): List[Int32] =\n        List.map(x -> Array.get(x, arr), xs)\n}\n",
		"tuple":                "mod A {\n    def run(xs: List[Int32]): List[(Int32, Int32)] =\n        List.map(x -> (f(x), g(x)), xs)\n}\n",
		"self":                 "mod A {\n    def go(xs: List[Int32]): Unit =\n        List.forEach(x -> go(Nil), xs)\n}\n",
		"callee ends in value": "mod A {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x -> emitOne(x), xs)\n\n    def emitOne(x: Int32): Int32 =\n        if (x > 0) 1 else 2\n}\n",
		"not a loop":           "mod A {\n    def run(x: Int32): Int32 =\n        Option.map(y -> step(y), x)\n}\n",
		"comment":              "mod A {\n    def run(xs: List[Int32]): Unit =\n        // List.map(x -> step(x), xs)\n        ()\n}\n",
	} {
		got := found(src)
		// ラムダの末尾が呼び出しの形は "lambda" で鳴る。ここでは「静かな形」だけを入れている
		if name == "callee ends in value" {
			if got != "lambda:run->emitOne" {
				t.Errorf("%s: got %q", name, got)
			}
			continue
		}
		if got != "" {
			t.Errorf("%s: got %q", name, got)
		}
	}
}

func TestSelfRecursionInCalleeIsQuiet(t *testing.T) {
	src := "mod A {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x -> { walk(x); () }, xs)\n\n" +
		"    def walk(x: Int32): Unit =\n        if (x > 0)\n            walk(x - 1)\n        else\n            ()\n}\n"
	if got := found(src); got != "" {
		t.Fatalf("got %q", got)
	}
}

func TestNestedIfElseChainFires(t *testing.T) {
	src := "mod A {\n    def run(xs: List[Int32]): List[Int32] =\n        List.map(x -> if (x > 0) 1 else if (x < 0) 2 else other(x), xs)\n}\n"
	if got := found(src); got != "lambda:run->other" {
		t.Fatalf("got %q", got)
	}
}

func TestEffectOperationDeclarationIsNotABody(t *testing.T) {
	src := "eff E {\n    def a(x: Int32): Unit\n    def b(x: Int32): Unit\n}\n\npub mod M {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x -> { a(x); () }, xs)\n}\n"
	if got := found(src); got != "" {
		t.Fatalf("got %q", got)
	}
}

func TestRecursiveLoopCalleeFires(t *testing.T) {
	// SpatialGrid.countCells -> cellIndexOf の形: 再帰で回る def が呼ぶ def が、呼び出しで終わる
	src := "mod A {\n    def cellIndexOf(v: Float64): Int32 =\n        if (v <= 0.0) 0 else clampInt(0, 9, floorInt(v))\n\n" +
		"    def countCells(i: Int32, n: Int32): Unit =\n        if (i >= n) ()\n        else {\n            let c = cellIndexOf(1.0);\n            countCells(i + c, n)\n        }\n}\n"
	if got := found(src); got != "callee:cellIndexOf->clampInt" {
		t.Fatalf("got %q", got)
	}
}

func TestStdlibAndJavaTailCallsAreDropped(t *testing.T) {
	for name, tail := range map[string]string{
		"stdlib mod":      "Option.map(f, x)",
		"stdlib float":    "Float64.max(x, 1.0)",
		"stdlib function": "println(x)",
		"java receiver":   "gl.scissor(x)",
	} {
		src := "mod A {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x -> " + tail + ", xs)\n}\n"
		if got := found(src); got != "" {
			t.Errorf("%s: got %q", name, got)
		}
	}
}

func TestImportedJavaTypeAndUsedStdNameAreDropped(t *testing.T) {
	src := "import java.util.ArrayList\nuse List.{map}\nmod A {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x -> ArrayList.of(x), xs)\n}\n"
	if got := found(src); got != "" {
		t.Fatalf("got %q", got)
	}
	src = "use List.{map}\nmod A {\n    def run(xs: List[Int32]): List[Int32] =\n        List.forEach(x -> map(x), xs)\n}\n"
	if got := found(src); got != "" {
		t.Fatalf("use: got %q", got)
	}
}

func TestOwnModAndSameFileDefStillFire(t *testing.T) {
	src := "mod A {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x -> SpatialGrid.cellIndexOf(x), xs)\n}\n"
	if got := found(src); got != "lambda:run->SpatialGrid.cellIndexOf" {
		t.Fatalf("got %q", got)
	}
}

func TestIncludeStdKeepsStdlibTailCalls(t *testing.T) {
	r := testRules()
	r.IncludeStd = true
	src := "mod A {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x -> gl.scissor(x), xs)\n}\n"
	if hits := Scan("engine/src/A.flix", src, r); len(hits) != 1 {
		t.Fatalf("got %d", len(hits))
	}
}

func TestHitCarriesLineRangeForDiffMatching(t *testing.T) {
	src := "mod A {\n    def run(xs: List[Int32]): Unit =\n        List.forEach(x ->\n            step(x), xs)\n}\n"
	hits := Scan("engine/src/A.flix", src, testRules())
	if len(hits) != 1 || hits[0].Line != 3 || hits[0].End != 4 {
		t.Fatalf("got %+v", hits)
	}
	if !touches(map[int]bool{4: true}, hits[0]) || touches(map[int]bool{5: true}, hits[0]) {
		t.Fatal("touches")
	}
}
