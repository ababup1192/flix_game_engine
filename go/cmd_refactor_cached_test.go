package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const cachedSrc = `mod R {
    /// 足す。
    pub def add(a: Int32, b: Int32): Int32 =
        let c = a + b;
        c

    pub type alias State = {
        a = Int32,
        b = Int32
    }
}
`

// cachedRoot は src/R.flix と、それを索引した decl.tsv（#file のハッシュは書いた時の中身）を持つ根を作る。
func cachedRoot(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	write := func(rel, body string) {
		p := filepath.Join(root, rel)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write("src/R.flix", cachedSrc)
	decl := strings.Join([]string{
		cachedDeclHeader + " src=s env=e",
		"#file src/R.flix " + fileHash16(filepath.Join(root, "src/R.flix")),
		"def-decl\tsrc/R.flix\t3\t13\t3\t16\tR.add\tR.add\tpub ext=2:5:5:10",
		"alias-decl\tsrc/R.flix\t7\t20\t7\t25\tR.State\tR.State\t",
	}, "\n") + "\n"
	write("build/refactor/spans-resolved.decl.tsv", decl)
	return root
}

func runCachedLine(root, line string) (string, string, int) {
	var o, e strings.Builder
	code := runCached(&o, &e, root, strings.Fields(line))
	return o.String(), e.String(), code
}

// 頭の 1 行に索引を作った時刻と、その後に直したファイルの数を出す。
func TestCachedHeadLineSaysWhenAndHowManyChanged(t *testing.T) {
	root := cachedRoot(t)
	out, _, _ := runCachedLine(root, "search add --cached")
	head, _, _ := strings.Cut(out, "\n")
	if !strings.Contains(head, "に作った") || !strings.HasSuffix(head, "直したファイル 0") {
		t.Errorf("head = %q", head)
	}
}

// 索引の後に直したファイルの宣言は、今の字から探し直した行で「直した」の目印つき。
func TestCachedSearchMarksAndRelocatesChangedFiles(t *testing.T) {
	root := cachedRoot(t)
	os.WriteFile(filepath.Join(root, "src/R.flix"), []byte("// 足した行\n"+cachedSrc), 0o644)
	out, _, _ := runCachedLine(root, "search add --cached")
	if !strings.Contains(out, "src/R.flix:4  def R.add  pub  直した") {
		t.Errorf("out = %s", out)
	}
}

// show の本文は索引の ext= の範囲（/// から本文の終わりまで）。
func TestCachedShowUsesIndexedRange(t *testing.T) {
	out, _, _ := runCachedLine(cachedRoot(t), "show R.add --cached")
	if !strings.Contains(out, "── src/R.flix:2-5  R.add（def）") {
		t.Errorf("out = %s", out)
	}
}

// 型 alias は括弧を数えて終わりを決める。
func TestCachedShowCountsBracketsForAlias(t *testing.T) {
	out, _, _ := runCachedLine(cachedRoot(t), "show R.State --cached")
	if !strings.Contains(out, "── src/R.flix:7-10  R.State（alias）") {
		t.Errorf("out = %s", out)
	}
}

// 直したファイルの def は、今の字から探し、字下げで本文の終わりを決める。
func TestCachedShowRelocatesDefInChangedFile(t *testing.T) {
	root := cachedRoot(t)
	os.WriteFile(filepath.Join(root, "src/R.flix"), []byte("// 足した行\n"+cachedSrc), 0o644)
	out, _, _ := runCachedLine(root, "show R.add --cached")
	if !strings.Contains(out, "── src/R.flix:3-6  R.add（def・索引の後に直したファイル") {
		t.Errorf("out = %s", out)
	}
}

// 索引が無ければ作りに行かず、無いと言って止まる。
func TestCachedStopsWithoutIndex(t *testing.T) {
	_, errOut, code := runCachedLine(t.TempDir(), "search add --cached")
	if code != 2 || !strings.Contains(errOut, "索引が無い") {
		t.Errorf("code = %d err = %s", code, errOut)
	}
}

// 索引の無い worktree では main の作業ツリーの索引を読み、worktree で替わったファイルに目印を付ける。
func TestCachedFallsBackToMainCheckoutIndex(t *testing.T) {
	main := cachedRoot(t)
	wt := t.TempDir()
	gitdir := filepath.Join(main, ".git", "worktrees", "w")
	if err := os.WriteFile(filepath.Join(wt, ".git"), []byte("gitdir: "+gitdir+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Join(wt, "src"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(wt, "src/R.flix"), []byte("// 足した行\n"+cachedSrc), 0o644); err != nil {
		t.Fatal(err)
	}
	out, errOut, code := runCachedLine(wt, "search add --cached")
	if code != 0 || !strings.Contains(out, "R.add") || !strings.Contains(out, "直したファイル 1") {
		t.Errorf("code = %d out = %s err = %s", code, out, errOut)
	}
}

// search・show・outline のほかは断る。
func TestCachedRefusesUsages(t *testing.T) {
	_, errOut, code := runCachedLine(cachedRoot(t), "usages R.add --cached")
	if code != 2 || !strings.Contains(errOut, "search・show・outline だけ") {
		t.Errorf("code = %d err = %s", code, errOut)
	}
}

// outline はファイルの宣言を行の順に、頭の行つきで。
func TestCachedOutlineListsDeclsInLineOrder(t *testing.T) {
	out, _, _ := runCachedLine(cachedRoot(t), "outline src/R.flix --cached")
	if !strings.Contains(out, "  3  pub def add(a: Int32, b: Int32): Int32 =  — 足す。\n  7  pub type alias State = {") {
		t.Errorf("out = %s", out)
	}
}

// --numbered は本文の各行の頭に元のファイルの行番号とタブを付ける。
func TestNumberShownPrefixesOriginalLineNumbers(t *testing.T) {
	in := "── src/R.flix:9-10  R.f（def）\n    def f(): Int32 =\n        1\n"
	want := "── src/R.flix:9-10  R.f（def）\n 9\t    def f(): Int32 =\n10\t        1\n"
	if got := numberShown(in); got != want {
		t.Errorf("got %q", got)
	}
}

// 切った目印の行と、宣言の間の空行には番号を付けない。
func TestNumberShownSkipsClipNoteAndSeparator(t *testing.T) {
	in := "── a.flix:1-3  A.f（def）\n    x\n    …（あと 2 行。全部は --head・--lines を外す）\n\n── a.flix:5-5  A.g（def）\n    y\n"
	want := "── a.flix:1-3  A.f（def）\n1\t    x\n    …（あと 2 行。全部は --head・--lines を外す）\n\n── a.flix:5-5  A.g（def）\n5\t    y\n"
	if got := numberShown(in); got != want {
		t.Errorf("got %q", got)
	}
}
