package hooks

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func bashAt(dir, cmd string) map[string]any {
	return map[string]any{"cwd": dir, "tool_name": "Bash", "tool_input": map[string]any{"command": cmd}}
}

// cat 以外の丸読みの道も止める（cat を止められた担当が次に別の道具で同じ量を出した）。
func TestReadGuardBlocksOtherWholeReadShapes(t *testing.T) {
	dir := gameDir(t)
	n := maxLines(t) + 1
	flixOf(t, dir, n)
	for _, cmd := range []string{
		fmt.Sprintf("head -n %d src/A.flix", n),
		fmt.Sprintf("head -%d src/A.flix", n),
		fmt.Sprintf("tail -n %d src/A.flix", n),
		"less src/A.flix",
		"bat src/A.flix",
		"awk '{print}' src/A.flix",
		fmt.Sprintf("cat src/A.flix | head -n %d", n),
		"cat src/A.flix | less",
		"sed -n '1,200p' src/A.flix",
		"sed -n '1,200p' src/A.flix 2>/dev/null",
	} {
		if code, msg := runRead(t, dir, bashAt(dir, cmd)); code != 2 || !strings.Contains(msg, "refactor") {
			t.Errorf("止まらなかった: %q → code=%d msg=%q", cmd, code, msg)
		}
	}
}

// 絞って読む形・短い範囲・既定の head は通す。
func TestReadGuardLetsNarrowReadsThrough(t *testing.T) {
	dir := gameDir(t)
	flixOf(t, dir, maxLines(t)+100)
	for _, cmd := range []string{
		"head -n 40 src/A.flix",
		"head src/A.flix",
		"tail -n 20 src/A.flix",
		"sed -n '10,60p' src/A.flix",
		"cat src/A.flix | head",
		"cat src/A.flix | head -n 50",
		"cat src/A.flix | grep foo",
		"awk 'NR>=10 && NR<=40' src/A.flix",
		"awk '/def foo/' src/A.flix",
		"grep -n foo src/A.flix | head -n 400",
		"head -n 400 src/A.flix | grep foo",
	} {
		if code, msg := runRead(t, dir, bashAt(dir, cmd)); code != 0 {
			t.Errorf("止めてしまった: %q → %q", cmd, msg)
		}
	}
}

func docOf(t *testing.T, dir, rel string, lines int) string {
	t.Helper()
	path := filepath.Join(dir, rel)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(strings.Repeat("x\n", lines)), 0o644); err != nil {
		t.Fatal(err)
	}
	return path
}

// 大きな AGENTS.md・docs の丸読みは止め、guide と見出し → offset を案内する。
func TestReadGuardBlocksWholeReadOfBigDocs(t *testing.T) {
	dir := gameDir(t)
	max := load(t).ReadGuard.Docs.MaxLines
	for _, rel := range []string{"AGENTS.md", "docs/scene3d.md", "agents-pack/guide/3d.md"} {
		path := docOf(t, dir, rel, max+1)
		for _, v := range []map[string]any{
			{"tool_name": "Read", "tool_input": map[string]any{"file_path": path}},
			bashAt(dir, "cat "+rel),
		} {
			code, msg := runRead(t, dir, v)
			if code != 2 || !strings.Contains(msg, "bin/fge guide") || !strings.Contains(msg, "grep -n '^#'") {
				t.Errorf("%s: code=%d msg=%q", rel, code, msg)
			}
		}
	}
}

// 範囲を決めた Read・小さな文書・文書でない .md は通す。
func TestReadGuardLetsDocReadsThrough(t *testing.T) {
	dir := gameDir(t)
	max := load(t).ReadGuard.Docs.MaxLines
	big := docOf(t, dir, "docs/big.md", max+1)
	if code, _ := runRead(t, dir, map[string]any{"tool_name": "Read", "tool_input": map[string]any{"file_path": big, "offset": 10, "limit": 80}}); code != 0 {
		t.Errorf("範囲つきの Read: code=%d", code)
	}
	small := docOf(t, dir, "docs/small.md", max)
	if code, _ := runRead(t, dir, map[string]any{"tool_name": "Read", "tool_input": map[string]any{"file_path": small}}); code != 0 {
		t.Errorf("小さな文書: code=%d", code)
	}
	other := docOf(t, dir, "notes/big.md", max+1)
	if code, _ := runRead(t, dir, map[string]any{"tool_name": "Read", "tool_input": map[string]any{"file_path": other}}); code != 0 {
		t.Errorf("文書の置き場でない .md: code=%d", code)
	}
}
