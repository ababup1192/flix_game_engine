package main

import (
	"fmt"
	"os"
	"os/exec"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/cdp"
	"github.com/ababup1192/flix_game_engine/go/internal/testkey"
)

func init() {
	registerEngineOnly("go-test-key",
		"go-test-full が外の道具を起こす go テストを飛ばしてよいかの鍵。go-test-key [--check <鍵ファイル>]（鍵を標準出力・当たれば 0 / 外れ・作れなければ 1 と理由を標準エラー）",
		cmdGoTestKey)
}

func cmdGoTestKey(out, errOut *strings.Builder, rest []string, _ bool) int {
	root := repoRoot()
	key, err := testkey.Compute(testkey.Env{
		Root: root,
		Run: func(dir, name string, args ...string) (string, error) {
			c := exec.Command(name, args...)
			c.Dir = dir
			b, err := c.Output()
			return string(b), err
		},
		Getenv: os.Getenv,
		Chrome: cdp.FindChrome,
		Web:    func(name string) string { return findWebTool(name, root) },
	})
	if err != nil {
		fmt.Fprintf(errOut, "鍵を作れない（必ず流す）: %v\n", err)
		return 1
	}
	out.WriteString(key + "\n")
	if len(rest) == 2 && rest[0] == "--check" && !testkey.Matches(rest[1], key) {
		fmt.Fprintln(errOut, "前の緑の鍵と違う（流す）")
		return 1
	}
	return 0
}
