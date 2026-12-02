package gates

import (
	"bufio"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// LedgerPath は門の結果のledger（engine のリポの根からの相対）。git の外（build/ は無視）に置く。
// WhyNot: コミットする印にしない — 緑の証拠は手元の機械のもので、別の機械の緑を信じる根拠にならない。
const LedgerPath = "build/gates/passed.tsv"

// LedgerEnv は門の結果を変える環境変数。ledgerの鍵の引数へ足す。
var LedgerEnv = []string{"FGE_HASH_COLLIDE", "WEB_LOAD_GAMES", "WEB_EXPORT", "CPU", "BACKEND", "TARGETS", "SCENES"}

// Entry はledgerの 1 行（木・門・引数・時刻・かかった秒）。
type Entry struct {
	Tree string
	Gate string
	Args string
	At   time.Time
	Secs int
}

// Ledger は同じ木で緑だった門の記録。
type Ledger struct {
	Path string
	// State は今の木のハッシュと、作業ツリーがきれいか。差し替えられる（テストで git を起こさない）。
	State func() (tree string, clean bool, err error)
}

// NewLedger は root のledger。ignoreUntracked に当たる追跡していないファイルは汚れに数えない（nil なら全部数える）。
func NewLedger(root string, ignoreUntracked func(path string) bool) *Ledger {
	return &Ledger{Path: filepath.Join(root, LedgerPath), State: func() (string, bool, error) { return GitState(root, ignoreUntracked) }}
}

// GitState は HEAD の木のハッシュと、作業ツリーがきれいか。
// 追跡していないファイル（.gitignore の外）も汚れとして数える — 新しいテストや .flix 1 本で結果が変わるため。
// ignoreUntracked に当たる追跡していないファイルだけは数えない（計画・手元の記録の置き場。門が読まない所）。
func GitState(root string, ignoreUntracked func(path string) bool) (string, bool, error) {
	run := func(args ...string) (string, error) {
		cmd := exec.Command("git", args...)
		cmd.Dir = root
		out, err := cmd.Output()
		return string(out), err
	}
	tree, err := run("rev-parse", "HEAD^{tree}")
	tree = strings.TrimSpace(tree)
	if err != nil {
		return "", false, err
	}
	st, err := run("status", "--porcelain", "-z", "--untracked-files=normal")
	if err != nil {
		return "", false, err
	}
	return tree, cleanStatus(st, ignoreUntracked), nil
}

// cleanStatus は git status --porcelain -z の出力がきれいか。追跡した物の変更は全部汚れ。
func cleanStatus(st string, ignoreUntracked func(path string) bool) bool {
	for _, e := range strings.Split(st, "\x00") {
		if e == "" {
			continue
		}
		path, untracked := strings.CutPrefix(e, "?? ")
		if !untracked || ignoreUntracked == nil || !ignoreUntracked(path) {
			return false
		}
	}
	return true
}

// ArgsKey はledgerの鍵の引数（make の行の口の後ろ＋結果を変える環境変数）。
func ArgsKey(line []string, env []string) string {
	var parts []string
	for _, w := range line[min(2, len(line)):] {
		// JOBS は流す速さだけを変え、結果は変えない。
		if !strings.HasPrefix(w, "JOBS=") {
			parts = append(parts, w)
		}
	}
	for _, name := range LedgerEnv {
		for _, kv := range env {
			if v, ok := strings.CutPrefix(kv, name+"="); ok && v != "" {
				parts = append(parts, kv)
			}
		}
	}
	return strings.Join(parts, " ")
}

// Find は同じ木・門・引数で緑の最新の行。
func (l *Ledger) Find(tree, gate, args string) (Entry, bool) {
	f, err := os.Open(l.Path)
	if err != nil {
		return Entry{}, false
	}
	defer f.Close()
	var hit Entry
	found := false
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		c := strings.Split(sc.Text(), "\t")
		if len(c) != 5 || c[0] != tree || c[1] != gate || c[2] != args {
			continue
		}
		at, err := time.Parse(time.RFC3339, c[3])
		secs, err2 := strconv.Atoi(c[4])
		if err != nil || err2 != nil {
			continue
		}
		hit, found = Entry{c[0], c[1], c[2], at, secs}, true
	}
	return hit, found
}

// Add は 1 行を足す。
func (l *Ledger) Add(e Entry) error {
	if err := os.MkdirAll(filepath.Dir(l.Path), 0o755); err != nil {
		return err
	}
	f, err := os.OpenFile(l.Path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	defer f.Close()
	_, err = fmt.Fprintf(f, "%s\t%s\t%s\t%s\t%d\n", e.Tree, e.Gate, e.Args, e.At.UTC().Format(time.RFC3339), e.Secs)
	return err
}

// RecentTrees は新しい行から数えて、別々の木を n 個まで（新しい順）。
func (l *Ledger) RecentTrees(n int) []string {
	data, err := os.ReadFile(l.Path)
	if err != nil {
		return nil
	}
	rows := strings.Split(strings.TrimSpace(string(data)), "\n")
	seen := map[string]bool{}
	var out []string
	for i := len(rows) - 1; i >= 0 && len(out) < n; i-- {
		c := strings.Split(rows[i], "\t")
		if len(c) != 5 || seen[c[0]] {
			continue
		}
		seen[c[0]] = true
		out = append(out, c[0])
	}
	return out
}

// Entries はledgerの全部の行（古い順）。読めない行は飛ばす。
func (l *Ledger) Entries() []Entry {
	data, err := os.ReadFile(l.Path)
	if err != nil {
		return nil
	}
	var out []Entry
	for _, row := range strings.Split(string(data), "\n") {
		c := strings.Split(row, "\t")
		if len(c) != 5 {
			continue
		}
		at, err := time.Parse(time.RFC3339, c[3])
		secs, err2 := strconv.Atoi(c[4])
		if err != nil || err2 != nil {
			continue
		}
		out = append(out, Entry{c[0], c[1], c[2], at, secs})
	}
	return out
}
