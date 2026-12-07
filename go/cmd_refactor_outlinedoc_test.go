package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const outlineDocSrc = `mod D {
    /// 1 行目の説明。
    /// 2 行目は出ない。
    pub def two(): Int32 =
        1

    pub def none(): Int32 =
        2

    /// 注記の上の説明。
    @Test
    pub def annotated(): Int32 =
        3

    /// 区切りの記号より長い説明を書いて、六十字の切りが働くことを確かめる。ここから先は出ない、出ない、出ない、出ない、出ない、出ない、出ない、出ない、出ない、出ない。
    pub def long(): Int32 =
        4

    /// 段。
    pub enum Step {
        /// 始まり。
        case Begin
        case End
    }
}
`

func outlineDocRoot(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	if err := os.MkdirAll(filepath.Join(root, "src"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "src/D.flix"), []byte(outlineDocSrc), 0o644); err != nil {
		t.Fatal(err)
	}
	return root
}

const outlineDocJava = "outline src/D.flix\n" +
	"  4  pub def two(): Int32 =\n" +
	"  7  pub def none(): Int32 =\n" +
	"  12  pub def annotated(): Int32 =\n" +
	"  16  pub def long(): Int32 =\n" +
	"  20  pub enum Step {\n" +
	"      22  case Begin\n" +
	"      23  case End\n"

func TestOutlineDocAppendsFirstLineOfTripleSlash(t *testing.T) {
	got := addOutlineDocsText(outlineDocRoot(t), outlineDocJava)
	if !strings.Contains(got, "  4  pub def two(): Int32 =  — 1 行目の説明。\n") {
		t.Errorf("got %s", got)
	}
}

func TestOutlineDocLeavesDeclWithoutTripleSlashUntouched(t *testing.T) {
	got := addOutlineDocsText(outlineDocRoot(t), outlineDocJava)
	if !strings.Contains(got, "  7  pub def none(): Int32 =\n") {
		t.Errorf("got %s", got)
	}
}

func TestOutlineDocSkipsSecondLineOfTripleSlash(t *testing.T) {
	got := addOutlineDocsText(outlineDocRoot(t), outlineDocJava)
	if strings.Contains(got, "2 行目は出ない") {
		t.Errorf("got %s", got)
	}
}

func TestOutlineDocReadsPastAnnotationLine(t *testing.T) {
	got := addOutlineDocsText(outlineDocRoot(t), outlineDocJava)
	if !strings.Contains(got, "pub def annotated(): Int32 =  — 注記の上の説明。\n") {
		t.Errorf("got %s", got)
	}
}

func TestOutlineDocClipsLongLineWithEllipsis(t *testing.T) {
	got := addOutlineDocsText(outlineDocRoot(t), outlineDocJava)
	if !strings.Contains(got, "  — 区切りの記号より長い説明を書いて、六十字の切りが働くことを確かめる。ここから先は出ない、出ない、出ない、出ない、出ない、…\n") {
		t.Errorf("got %s", got)
	}
	if strings.Contains(got, "出ない、出ない、出ない、出ない、出ない、出ない") {
		t.Errorf("not clipped: %s", got)
	}
}

func TestOutlineDocAppendsToCaseLine(t *testing.T) {
	got := addOutlineDocsText(outlineDocRoot(t), outlineDocJava)
	if !strings.Contains(got, "      22  case Begin  — 始まり。\n") || !strings.Contains(got, "      23  case End\n") {
		t.Errorf("got %s", got)
	}
}

func TestOutlineDocJSONAddsDocField(t *testing.T) {
	in := `{"exit":0,"found":[{"sym":"D.two","kind":"def","file":"src/D.flix","line":4},{"sym":"D.none","kind":"def","file":"src/D.flix","line":7}]}`
	got := addOutlineDocsJSON(outlineDocRoot(t), in)
	if !strings.Contains(got, `"doc":"1 行目の説明。"`) || strings.Count(got, `"doc"`) != 1 {
		t.Errorf("got %s", got)
	}
}

func TestCachedOutlineJSONHasDocField(t *testing.T) {
	out, _, _ := runCachedLine(cachedRoot(t), "outline src/R.flix --cached --json")
	if !strings.Contains(out, `"doc":"足す。"`) {
		t.Errorf("out = %s", out)
	}
}
