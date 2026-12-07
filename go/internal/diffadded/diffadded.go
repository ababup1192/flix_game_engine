// Package diffadded は「基準の版との差で足された行」を作業ツリーから取る（precommit --early が quadratic・view-perf に渡す）。
//
// WhyNot: ステージ（git diff --cached）を見ないのは、書いている途中の担当はまだ add しておらず、commit の前に見せたいため。
// WhyNot: 追跡外の .flix は git diff に出ないので、全行を足した行として数える。
package diffadded

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
)

var hunkLine = regexp.MustCompile(`\+(\d+)`)

// ResolveBase は base が引ける版ならそのまま、引けない時（HEAD の無い新しいリポジトリ）は空の木を返す。
// WhyNot: 引けない base を git diff へ渡すと落ちて、早い検査が「止めた」に化けるため。空の木なら全部が足した行になる。
func ResolveBase(root, base string) string {
	if _, err := git(root, "rev-parse", "--verify", "-q", base+"^{commit}"); err == nil {
		return base
	}
	if h, err := git(root, "hash-object", "-t", "tree", os.DevNull); err == nil {
		return strings.TrimSpace(h)
	}
	return "4b825dc642cb6eb9a160e8e5db1d78ae5df1c4a"
}

// Rel は p（絶対パスでも相対でも）を root からの相対にする。
func Rel(root, p string) string {
	if filepath.IsAbs(p) {
		if rel, err := filepath.Rel(root, p); err == nil {
			return filepath.ToSlash(rel)
		}
	}
	return filepath.ToSlash(p)
}

// Lines は root からの相対のパス → 行番号 → 足された行の中身。base は git の版（HEAD など）。
// only が空でなければ、そのパスの物だけ。
func Lines(root, base string, only []string) (map[string]map[int]string, error) {
	added, err := lines(root, ResolveBase(root, base))
	if err != nil || len(only) == 0 {
		return added, err
	}
	keep := map[string]bool{}
	for _, o := range only {
		keep[Rel(root, o)] = true
	}
	for p := range added {
		if !keep[p] {
			delete(added, p)
		}
	}
	return added, nil
}

func lines(root, base string) (map[string]map[int]string, error) {
	diff, err := git(root, "diff", base, "-U0", "--diff-filter=ACMR", "--no-color")
	if err != nil {
		return nil, err
	}
	added := map[string]map[int]string{}
	path, lineno := "", 0
	for _, line := range pxlib.SplitLines(diff) {
		switch {
		case strings.HasPrefix(line, "+++ b/"):
			path = line[6:]
		case strings.HasPrefix(line, "@@"):
			lineno = 0
			if m := hunkLine.FindStringSubmatch(line); m != nil {
				lineno, _ = strconv.Atoi(m[1])
			}
		case path != "" && strings.HasPrefix(line, "+") && !strings.HasPrefix(line, "+++"):
			if added[path] == nil {
				added[path] = map[int]string{}
			}
			added[path][lineno] = line[1:]
			lineno++
		}
	}
	untracked, err := git(root, "ls-files", "--others", "--exclude-standard", "-z")
	if err != nil {
		return nil, err
	}
	for _, p := range strings.Split(untracked, "\x00") {
		if !strings.HasSuffix(p, ".flix") {
			continue
		}
		body, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(p)))
		if err != nil {
			continue
		}
		added[p] = map[int]string{}
		for i, l := range pxlib.SplitLines(string(body)) {
			added[p][i+1] = l
		}
	}
	return added, nil
}

func git(root string, args ...string) (string, error) {
	cmd := exec.Command("git", append([]string{"-C", root}, args...)...)
	var out, errOut strings.Builder
	cmd.Stdout = &out
	cmd.Stderr = &errOut
	if err := cmd.Run(); err != nil {
		return "", fmt.Errorf("git %s が失敗しました: %v %s", strings.Join(args, " "), err, errOut.String())
	}
	return out.String(), nil
}
