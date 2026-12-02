package doclookup

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
)

// Guide は engine の agents-pack/AGENTS.core.md の早見表を引く。q が分野（3d・web・tools…）か節の名前ならその節を全部、
// それ以外は全部の節の行から q を（固定の字として・大小を問わず）含む行を「[分野] 行」の形で出す。
// ゲームの AGENTS.md に載せていない節の行も、ここから引ける。
func Guide(out io.Writer, engine, q string) int {
	text, err := os.ReadFile(filepath.Join(engine, "agents-pack", "AGENTS.core.md"))
	if err != nil {
		fmt.Fprintf(out, "[guide] engine の agents-pack/AGENTS.core.md が読めません: %v\n", err)
		return 1
	}
	doc, err := agentdocs.ParseCore(string(text))
	if err != nil {
		fmt.Fprintf(out, "[guide] %v\n", err)
		return 1
	}
	q = strings.TrimSpace(q)
	if q == "" {
		fmt.Fprintln(out, "usage: bin/fge guide <分野> で早見表の節を全部・bin/fge guide <語> で全部の節から語を含む行を引く。分野:")
		for _, s := range doc.Sections {
			fmt.Fprintf(out, "  %-12s %s（%d 行）\n", s.ID, s.Heading, len(s.Rows))
		}
		return 1
	}
	for _, key := range []string{strings.ToLower(q), q} {
		if s, ok := doc.Find(key); ok {
			fmt.Fprintln(out, s.Body)
			return 0
		}
	}
	re := regexp.MustCompile("(?i)" + regexp.QuoteMeta(q))
	var hits []string
	total := 0
	for _, s := range doc.Sections {
		for _, row := range s.Rows {
			if !re.MatchString(row) {
				continue
			}
			total++
			if len(hits) < MaxLines {
				hits = append(hits, fmt.Sprintf("[%s] %s", s.ID, row))
			}
		}
	}
	if total == 0 {
		fmt.Fprintf(out, "[guide] '%s' に当たりなし。別の言い方で引き直すか、bin/fge module <やりたいこと> でモジュールを引く\n", q)
		return 0
	}
	writeLines(out, hits)
	if total > len(hits) {
		fmt.Fprintf(out, "[guide] ほか %d 行（語を足して絞る）\n", total-len(hits))
	}
	return 0
}
