package doclookup

import (
	"fmt"
	"io"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
)

// Guide は engine の早見表（agents-pack/AGENTS.core.md の核と agents-pack/guide/ の節）を引く。
// q が分野（3d・web・tools…）か節の名前ならその節を全部、それ以外は全部の節の行から q の語を含む行を
// 「[節] 行」の形で出す。語は空白で区切り、全部の語を含む行を先に、どれかの語を含む行を後に並べる（大小は問わない）。
// 当たりが無ければ、語が節の見出し・summary・keywords に近い節の名前を出す。
// ゲームの AGENTS.md に載せていない節の行も、ここから引ける。
func Guide(out io.Writer, engine, q string) int {
	doc, err := agentdocs.LoadCoreFile(filepath.Join(engine, "agents-pack", "AGENTS.core.md"))
	if err != nil {
		fmt.Fprintf(out, "[guide] engine の agents-pack/AGENTS.core.md と guide/ が読めません: %v\n", err)
		return 1
	}
	q = strings.TrimSpace(q)
	if q == "" {
		fmt.Fprintln(out, "usage: bin/fge guide <分野> で早見表の節を全部・bin/fge guide <語> で全部の節から語を含む行を引く（語は空白で区切れる）。分野:")
		for _, s := range doc.Sections {
			fmt.Fprintf(out, "  %-14s %s（%d 行）%s\n", s.ID, s.Heading, len(s.Rows), summarySuffix(s))
		}
		return 1
	}
	for _, key := range []string{strings.ToLower(q), q} {
		if s, ok := doc.Find(key); ok {
			fmt.Fprintln(out, s.Body)
			return 0
		}
	}
	terms := strings.Fields(strings.ToLower(q))
	var all, some []string
	for _, s := range doc.Sections {
		for _, row := range s.Rows {
			lower := strings.ToLower(row)
			n := 0
			for _, t := range terms {
				if strings.Contains(lower, t) {
					n++
				}
			}
			switch {
			case n == len(terms):
				all = append(all, fmt.Sprintf("[%s] %s", s.ID, row))
			case n > 0:
				some = append(some, fmt.Sprintf("[%s] %s", s.ID, row))
			}
		}
	}
	total := len(all) + len(some)
	if total == 0 {
		fmt.Fprintf(out, "[guide] '%s' に当たりなし。", q)
		if near := nearSections(doc, terms); len(near) > 0 {
			fmt.Fprintf(out, "近い節: %s（bin/fge guide <節> で節ごと）。", strings.Join(near, "・"))
		} else {
			fmt.Fprint(out, "節の一覧は bin/fge guide（引数なし）。")
		}
		fmt.Fprintln(out, "別の言い方で引き直すか、bin/fge module <やりたいこと> でモジュールを引く")
		return 0
	}
	hits := append(all, some...)
	if len(hits) > MaxLines {
		hits = hits[:MaxLines]
	}
	writeLines(out, hits)
	if total > len(hits) {
		fmt.Fprintf(out, "[guide] ほか %d 行（語を足して絞る）\n", total-len(hits))
	}
	return 0
}

func summarySuffix(s agentdocs.CoreSection) string {
	if s.Summary == "" {
		return ""
	}
	return " — " + s.Summary
}

// nearSections は語のどれかを見出し・summary・keywords に含む節の id。
func nearSections(doc agentdocs.CoreDoc, terms []string) []string {
	var out []string
	for _, s := range doc.Sections {
		hay := strings.ToLower(s.Heading + " " + s.Summary + " " + s.Keywords)
		for _, t := range terms {
			if strings.Contains(hay, t) {
				out = append(out, s.ID)
				break
			}
		}
	}
	return out
}
