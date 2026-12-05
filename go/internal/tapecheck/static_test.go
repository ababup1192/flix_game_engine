package tapecheck

import (
	"os"
	"regexp"
	"strconv"
	"strings"
	"testing"
)

// 頁（template.html）を Chrome も JS 実行も無しで読む検査。
// WhyNot: 表（tape check）が頁を開いて確かめる物のうち、文字だけで決まる 2 つ（id の綴りと MQ の境目）は
// 頁を開かなくても落とせるので、Chrome の無い go test でも毎回回す。

const templatePath = "../tape/template.html"

func readTemplate(t *testing.T) string {
	t.Helper()
	b, err := os.ReadFile(templatePath)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

var (
	idLookup  = regexp.MustCompile(`(?:\$|getElementById)\(\s*["']([A-Za-z][\w-]*)["']\s*\)`)
	idDeclare = regexp.MustCompile(`\bid\s*=\s*\\?["']([A-Za-z][\w-]*)\\?["']`)
	idSet     = regexp.MustCompile(`\.id\s*=\s*["']([A-Za-z][\w-]*)["']`)
)

func TestEveryIdTheScriptLooksUpIsInTheMarkup(t *testing.T) {
	src := readTemplate(t)
	declared := map[string]bool{}
	for _, re := range []*regexp.Regexp{idDeclare, idSet} {
		for _, m := range re.FindAllStringSubmatch(src, -1) {
			declared[m[1]] = true
		}
	}
	looked := 0
	for _, m := range idLookup.FindAllStringSubmatch(src, -1) {
		looked++
		if !declared[m[1]] {
			t.Errorf("頁の JS が引く id %q が template.html のどこにも無い", m[1])
		}
	}
	if looked < 50 {
		t.Fatalf("引く id を %d 個しか読めていない（正規表現が頁の書き方から外れた）", looked)
	}
}

var (
	mqBlock = regexp.MustCompile(`(?s)const MQ = \{(.*?)\};`)
	mqLine  = regexp.MustCompile(`(\w+):\s*matchMedia\("([^"]+)"\)`)
	mqTerm  = regexp.MustCompile(`\((min|max)-(width|height):\s*([\d.]+)px\)|\(orientation:\s*(portrait|landscape)\)|\(([\w-]+):\s*([\w-]+)\)`)
)

// mqMatches は template.html の MQ が使う書き方（min/max の width・height と orientation の and と「,」の or）だけを評価する。
// hover と pointer は大きさに関わらないので真にする。
func mqMatches(t *testing.T, q string, v view) bool {
	t.Helper()
	for _, alt := range strings.Split(q, ",") {
		all := true
		for _, term := range strings.Split(alt, " and ") {
			m := mqTerm.FindStringSubmatch(strings.TrimSpace(term))
			if m == nil {
				t.Fatalf("読めない MQ の項: %q", term)
			}
			switch {
			case m[1] != "":
				n, _ := strconv.ParseFloat(m[3], 64)
				x := float64(v.w)
				if m[2] == "height" {
					x = float64(v.h)
				}
				if (m[1] == "min" && x < n) || (m[1] == "max" && x > n) {
					all = false
				}
			case m[4] != "":
				if portrait := v.h >= v.w; portrait != (m[4] == "portrait") {
					all = false
				}
			}
		}
		if all {
			return true
		}
	}
	return false
}

func TestMediaQueriesAgreeWithFormOf(t *testing.T) {
	blk := mqBlock.FindStringSubmatch(readTemplate(t))
	if blk == nil {
		t.Fatal("template.html に const MQ = {…} が無い")
	}
	mq := map[string]string{}
	for _, m := range mqLine.FindAllStringSubmatch(blk[1], -1) {
		mq[m[1]] = m[2]
	}
	for _, k := range []string{"phone", "portrait", "three"} {
		if mq[k] == "" {
			t.Fatalf("MQ に %s が無い", k)
		}
	}
	// 境目（720・500・1024）の前後と、縦横が入れ替わる所
	for _, w := range []int{300, 499, 500, 719, 720, 721, 800, 1023, 1024, 1025, 1600} {
		for _, h := range []int{300, 499, 500, 501, 719, 720, 721, 800, 1023, 1024, 1200} {
			v := view{w: w, h: h}
			got := "two"
			switch {
			case mqMatches(t, mq["phone"], v):
				got = "phone"
			case mqMatches(t, mq["portrait"], v):
				got = "portrait"
			case mqMatches(t, mq["three"], v):
				got = "three"
			}
			if want := formOf(v); got != want {
				t.Errorf("%dx%d: 頁の MQ は %s・formOf は %s", w, h, got, want)
			}
		}
	}
}
