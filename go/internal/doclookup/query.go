package doclookup

import (
	"strings"
	"unicode"
	"unicode/utf8"
)

// Term は検索の語 1 つと重み。Covers はこの語が当たった時に「含む」と数える元の語（Query.Terms の頭の Primary 個）の番号。
type Term struct {
	Text   string
	Weight float64
	Covers []int
}

// Query は切って synonym を足した問い。Terms の頭の Primary 個が問いそのものの語、残りが synonym。
type Query struct {
	Raw          string
	Terms        []Term
	Primary      int
	WithSynonyms bool
}

// BuildQuery は問い raw を規約 r で語に切り、短い問いには synonym を足す。
func BuildQuery(raw string, r *Rules) Query {
	q := Query{Raw: raw}
	seen := map[string]bool{}
	type chunk struct {
		text, tail  string
		first, last int
	}
	var chunks []chunk
	words := queryWords(raw, r.SplitAtHiragana)
	tails := hiraganaTails(raw, words)
	for wi, h := range words {
		c := chunk{text: h, tail: tails[wi], first: len(q.Terms)}
		for _, w := range splitWords(h, false, r.SplitAtScriptChange) {
			k := strings.ToLower(w)
			if seen[k] {
				continue
			}
			seen[k] = true
			q.Terms = append(q.Terms, Term{Text: w, Weight: r.TermWeight, Covers: []int{len(q.Terms)}})
		}
		c.last = len(q.Terms)
		chunks = append(chunks, c)
	}
	q.Primary = len(q.Terms)
	count := len(chunks)
	if r.SynonymCountBy == countByFullSplit {
		count = q.Primary
	}
	if count > r.SynonymMaxWords {
		return q
	}
	q.WithSynonyms = true
	add := func(word string, covers []int) {
		for _, s := range r.synonyms[strings.ToLower(word)] {
			if seen[s] {
				continue
			}
			seen[s] = true
			q.Terms = append(q.Terms, Term{Text: s, Weight: r.SynonymWeight, Covers: covers})
		}
	}
	for _, c := range chunks {
		var covers []int
		for i := c.first; i < c.last; i++ {
			covers = append(covers, i)
		}
		add(c.text, covers)
		// 送り仮名を足した形でも synonym を引く（「重い」の「重」・「光らせる」の「光」）。
		tail := []rune(c.tail)
		for k := 1; k <= len(tail); k++ {
			add(c.text+string(tail[:k]), covers)
		}
	}
	for i := 0; i < q.Primary; i++ {
		add(q.Terms[i].Text, []int{i})
	}
	return q
}

// queryWords は問いを語に切る。hiragana ならひらがなの連なりも区切りにするが、ひらがな 2 字以上だけのかたまりは 1 語として残す。
// WhyNot: ひらがなを全部は捨てない — 「ばね」「ほこり」のような語が、書いてあるのに当たりなしになる。
func queryWords(raw string, hiragana bool) []string {
	if !hiragana {
		return splitWords(raw, false, false)
	}
	var out []string
	for _, block := range splitWords(raw, false, false) {
		words := splitWords(block, true, false)
		if len(words) == 0 && utf8.RuneCountInString(block) >= 2 {
			words = []string{block}
		}
		out = append(out, words...)
	}
	return out
}

// hiraganaTails は words の各々の語の、raw の中ですぐ後に続くひらがなの連なり（無ければ空）。
func hiraganaTails(raw string, words []string) []string {
	out := make([]string, len(words))
	rest := raw
	for i, w := range words {
		at := strings.Index(rest, w)
		if at < 0 {
			continue
		}
		rest = rest[at+len(w):]
		var tail []rune
		for _, r := range rest {
			if !unicode.Is(unicode.Hiragana, r) {
				break
			}
			tail = append(tail, r)
		}
		out[i] = string(tail)
	}
	return out
}

// splitWords は空白と記号（. と _ を除く）で切り、hiragana なら ひらがなの連なりも区切りにし、
// script なら 漢字・カタカナ・ほか（英数など）の境でも切る。
func splitWords(s string, hiragana, script bool) []string {
	var out []string
	var run []rune
	flush := func() {
		if len(run) > 0 {
			out = append(out, string(run))
		}
		run = run[:0]
	}
	for _, r := range s {
		switch {
		case unicode.IsSpace(r), unicode.IsSymbol(r), unicode.IsPunct(r) && r != '.' && r != '_':
			flush()
		case hiragana && unicode.Is(unicode.Hiragana, r):
			flush()
		default:
			if script && len(run) > 0 && scriptClass(run[len(run)-1]) != scriptClass(r) {
				flush()
			}
			run = append(run, r)
		}
	}
	flush()
	return out
}

func scriptClass(r rune) int {
	switch {
	case unicode.Is(unicode.Han, r):
		return 1
	case unicode.Is(unicode.Katakana, r) || r == 'ー':
		return 2
	case unicode.Is(unicode.Hiragana, r):
		return 3
	default:
		return 4
	}
}
