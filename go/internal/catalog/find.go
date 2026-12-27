package catalog

import (
	"fmt"
	"io"
	"slices"
	"sort"
	"strings"
	"unicode"
	"unicode/utf8"
)

// 当たる強さ。nameOnly から下は、query の全部には答えていない。
const (
	exact    = iota // 名前か ID と同じ
	inName          // 名前に含む
	inID            // ID に含む
	allWords        // 空白で区切った語が全部当たり、名前にも当たる
	allParts        // 「の」「を」で分けた語が全部当たり、名前にも当たる
	nameOnly        // 分けた語のどれかが名前か ID と同じだが、ほかの語は当たらない（「ダッシュを速く」）
	textOnly        // 説明・値・つながりにだけ当たる
)

// rank は query が当たる強さ（小さいほど強い・当たらなければ -1）。page.html の rank と同じ規則。
func rank(query, itemName, itemID, rest string) int {
	q, name, id := compact(query), compact(itemName), compact(itemID)
	parts := partsOf(query)
	if len(parts) == 0 {
		return -1
	}
	_, short, _ := strings.Cut(id, "/")
	head, isTail := strings.CutSuffix(q, "の"+name)
	isTail = isTail && name != ""
	switch {
	case name == q || id == q || short == q:
		return exact
	case hasWord(name, q), isTail && strings.Contains(compact(rest), head): // 「戦闘予測の自分の予測」のように、名前の前に分類や画面を付けた言い方。
		return inName
	case strings.Contains(id, q):
		return inID
	}
	all := name + "\n" + id + "\n" + compact(rest)
	// 数だけの語は番号なので、名前（番号の無い名前なら ID）だけで見る。説明の「地下 2 階」は「壁 2」の答えではない。
	numbered := name
	if !strings.ContainsAny(name, "0123456789") {
		numbered = short
	}
	has := func(words []string) bool {
		return !slices.ContainsFunc(words, func(w string) bool {
			if isDigits(w) {
				return !hasNumber(numbered, w)
			}
			return !hasWord(all, w)
		})
	}
	named := func(words []string) bool {
		return slices.ContainsFunc(words, func(w string) bool { return !isDigits(w) && hasWord(name, w) })
	}
	words := wordsOf(strings.Fields(query))
	switch {
	case has(words) && named(words):
		return allWords
	case has(parts) && named(parts):
		return allParts
	case isTail, slices.Contains(parts, name), slices.Contains(parts, short) && !isDigits(short):
		return nameOnly
	case has(words), has(parts), hasWord(compact(rest), q): // find が出した見出し（「レベル 1 の速さ」）で引き直した時。
		return textOnly
	}
	return -1
}

// partsOf は「の」「を」と区切りの字で分けた語（比べる時の字）。記号だけなら空。
func partsOf(query string) []string {
	return wordsOf(strings.FieldsFunc(query, func(r rune) bool {
		return r == 'の' || r == 'を' || !unicode.IsLetter(r) && !unicode.IsNumber(r) && !strings.ContainsRune("ー_./", r)
	}))
}

func wordsOf(xs []string) []string {
	var out []string
	for _, x := range xs {
		if w := compact(x); strings.ContainsFunc(w, func(r rune) bool { return unicode.IsLetter(r) || unicode.IsNumber(r) }) {
			out = append(out, w)
		}
	}
	return out
}

func isDigits(w string) bool { return strings.Trim(w, "0123456789") == "" }

// hasWord は text に w が出るか。w の端が数字なら、その隣も数字の所は数えない（「11番」の中の「1番」）。
func hasWord(text, w string) bool {
	digit := func(s string, i int) bool { return i >= 0 && i < len(s) && s[i] >= '0' && s[i] <= '9' }
	for from := 0; ; {
		i := strings.Index(text[from:], w)
		if i < 0 {
			return false
		}
		i += from
		if !(digit(w, 0) && digit(text, i-1)) && !(digit(w, len(w)-1) && digit(text, i+len(w))) {
			return true
		}
		from = i + len(w)
	}
}

// hasNumber は text に数 n が、ほかの数の一部でなく出るか（12 の中の 2 は数えない）。
func hasNumber(text, n string) bool {
	return slices.Contains(strings.FieldsFunc(text, func(r rune) bool { return r < '0' || r > '9' }), n)
}

// compact は比べる時の字。大文字と小文字・全角と半角・空白のあるなし（HP バーと ＨＰバー）を同じに見る。
func compact(s string) string {
	return strings.Map(func(r rune) rune {
		switch {
		case r >= '！' && r <= '～':
			r -= '！' - '!'
		case r != '\n' && unicode.IsSpace(r): // 改行は、見出しと値の境目。消すと「1000」と「1 刻」がつながる。
			return -1
		}
		return unicode.ToLower(r)
	}, s)
}

// similarNames は、query と続けて 2 字が重なる名前を、重なりの多い順に 3 つまで。
func similarNames(query string, names []string) []string {
	q := []rune(compact(query))
	score := func(name string) (n int) {
		for i := 0; i+1 < len(q); i++ {
			if strings.Contains(compact(name), string(q[i:i+2])) {
				n++
			}
		}
		return n
	}
	var out []string
	for _, n := range names {
		if score(n) > 0 && !slices.Contains(out, n) {
			out = append(out, n)
		}
	}
	sort.SliceStable(out, func(a, b int) bool { return score(out[a]) > score(out[b]) })
	return out[:min(len(out), 3)]
}

// Find は一覧から query に一番よく当たる項目と画面を、値と直す所つきで出す。弱く当たる物は 1 行ずつ。1 つも無ければ 1。
func Find(out, errOut io.Writer, root, query string) (int, error) {
	if len(partsOf(query)) == 0 {
		fmt.Fprintf(errOut, "[catalog] 「%s」には探す語が無い\n", query)
		return 1, nil
	}
	src, err := LoadSource(root)
	if err != nil {
		return 2, err
	}
	book, err := Load(root, src)
	if err != nil {
		return 2, err
	}
	type hit struct {
		rank int
		text string
	}
	var hits []hit
	var names []string
	see := func(items []Item) {
		for _, it := range items {
			names = append(names, it.Name)
			if r := rank(query, it.Name, it.ID, itemRest(it)); r >= 0 {
				hits = append(hits, hit{r, itemText(it)})
			}
		}
	}
	see(book.Overview)
	for _, s := range book.Sections {
		see(s.Items)
	}
	for _, s := range book.Screens {
		names = append(names, s.Name)
		if r := rank(query, s.Name, s.ID, screenRest(s)); r >= 0 {
			hits = append(hits, hit{r, screenText(s)})
		}
	}
	sort.SliceStable(hits, func(a, b int) bool { return hits[a].rank < hits[b].rank })
	near := ""
	if utf8.RuneCountInString(compact(query)) > 1 {
		near = nearHint(query, names)
	}
	if similar := similarNames(query, names); near == "" && len(similar) > 0 {
		near = "（近い名前: " + strings.Join(similar, "・") + "）"
	}
	if len(hits) > 0 && hits[0].rank == textOnly {
		fmt.Fprintf(out, "「%s」という名前の物は無い%s。説明や値に当たった物:\n", query, near)
	} else if len(hits) > 0 && hits[0].rank == nameOnly {
		fmt.Fprintf(out, "「%s」の全部に当たる物は無い。名前が当たった物:\n", query)
	}
	var more, last []string
	for _, h := range hits {
		if h.rank == hits[0].rank {
			blocks := blocksOf(h.text)
			fmt.Fprint(out, withoutRepeats(blocks, last))
			last = blocks
			continue
		}
		head, _, _ := strings.Cut(h.text, "\n")
		more = append(more, head)
	}
	if len(more) > 0 {
		fmt.Fprintf(out, "ほかに当たる物 %d 個（その名前で引き直すと全部出る）:\n", len(more))
		for _, m := range more {
			fmt.Fprintf(out, "  %s\n", m)
		}
	}
	if book.stale != "" {
		fmt.Fprintf(errOut, "注意: %s\n", book.stale)
	}
	if len(hits) == 0 {
		fmt.Fprintf(errOut, "[catalog] 「%s」に当たる項目は無い%s\n", query, near)
		return 1, nil
	}
	return 0, nil
}

// blocksOf は itemText・screenText の字を、頭の行と、4 字下げの行（その下の深い行を含む）に分ける。
func blocksOf(text string) []string {
	var out []string
	for _, line := range strings.SplitAfter(text, "\n") {
		if strings.HasPrefix(line, "     ") && len(out) > 0 {
			out[len(out)-1] += line
		} else if line != "" {
			out = append(out, line)
		}
	}
	return out
}

// withoutRepeats は、番号だけ違う項目が並ぶ時に、すぐ上の項目と同じ所を省いた字。
func withoutRepeats(blocks, last []string) string {
	var b strings.Builder
	same := 0
	for _, block := range blocks {
		if slices.Contains(last, block) {
			same++
			continue
		}
		b.WriteString(block)
	}
	if same < 2 {
		return strings.Join(blocks, "")
	}
	return b.String() + "    （ほかはすぐ上の項目と同じ）\n"
}

func itemText(it Item) string {
	var b strings.Builder
	fmt.Fprintf(&b, "%s  %s（%s）  %s\n    %s\n", it.ID, it.Name, it.Group, it.Where, it.Text)
	writeRefs(&b, "出る画面", it.In)
	writeRefs(&b, "つながり", it.Links)
	for _, p := range it.Pictures {
		label := "絵"
		if p.Caption != "" {
			label += "（" + p.Caption + "）"
		}
		fmt.Fprintf(&b, "    %s: %s  ← %s\n", label, p.Image, p.From)
	}
	for _, f := range it.Facts {
		fmt.Fprintf(&b, "    %s: %s", f.Label, f.Value)
		if f.Where != "" {
			fmt.Fprintf(&b, "  ← %s", f.Where)
		} else {
			b.WriteString("  ← 計算で出た値")
		}
		if f.Note != "" {
			fmt.Fprintf(&b, "（%s）", f.Note)
		}
		b.WriteByte('\n')
	}
	if len(it.Uses) > 0 {
		writeUses(&b, "使う所（名前の字で探した候補）", it.Uses)
	} else if len(it.Near) > 0 {
		writeUses(&b, "名指しで使う所は無い。この種類を受け取る関数", it.Near)
	}
	if len(it.Mentions) > 0 {
		b.WriteString("    名前と同じ数が一緒に出てくる文（値を直すなら一緒に見る）:\n")
		for _, m := range it.Mentions {
			fmt.Fprintf(&b, "      %s  %s\n", m.Where, m.Text)
		}
	}
	return b.String()
}

func screenText(s Screen) string {
	var b strings.Builder
	fmt.Fprintf(&b, "%s  %s\n    開き方: %s\n    絵: bin/fge render %s\n", s.ID, s.Name, s.HowToOpen, s.Shot)
	if len(s.Places) > 0 {
		fmt.Fprintf(&b, "    場面を書いた所: %s\n", strings.Join(s.Places, "・"))
	}
	var parts []Ref
	for _, p := range s.Parts {
		parts = append(parts, Ref{p.ID, p.Name})
	}
	writeRefs(&b, "出ている部品", parts)
	writeRefs(&b, "つながり", s.Links)
	return b.String()
}

func writeRefs(b *strings.Builder, label string, refs []Ref) {
	if len(refs) == 0 {
		return
	}
	texts := make([]string, len(refs))
	for i, r := range refs {
		texts[i] = r.Name + "（" + r.ID + "）"
	}
	fmt.Fprintf(b, "    %s: %s\n", label, strings.Join(texts, "・"))
}

func writeUses(b *strings.Builder, label string, uses []Use) {
	fmt.Fprintf(b, "    %s:\n", label)
	for _, u := range uses {
		fmt.Fprintf(b, "      %s  %s\n", u.Where, u.In)
		if u.Draw != "" {
			fmt.Fprintf(b, "        描く関数: %s\n", u.Draw)
		}
	}
}

// itemRest は、名前と ID のほかに検索が見る字。
func itemRest(it Item) string {
	rest := it.Group + "\n" + it.Text
	for _, f := range it.Facts {
		rest += "\n" + f.Label + "\n" + f.Value
	}
	for _, r := range append(slices.Clone(it.Links), it.In...) {
		rest += "\n" + r.Name
	}
	return rest
}

func screenRest(s Screen) string {
	rest := s.HowToOpen
	for _, p := range s.Parts {
		rest += "\n" + p.Name
	}
	return rest
}
