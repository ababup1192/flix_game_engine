package main

import (
	"strings"
	"testing"

	"github.com/ababup1192/flixlint/go/refactor"
)

// search は宣言だけで答えられるため、呼び出しの索引を更新した証拠にならない。
func TestViewPerfRequestsResolvedIndex(t *testing.T) {
	orig := refactorRun
	defer func() { refactorRun = orig }()
	root := t.TempDir()
	for _, code := range []int{0, 1} {
		var got string
		refactorRun = func(_, _ *strings.Builder, dir string, rest []string, _ refactor.Options) int {
			if dir != root {
				t.Fatalf("dir=%q", dir)
			}
			got = strings.Join(rest, " ")
			return code
		}
		err := refreshSpansIndex(root)
		if got != "index --stage resolved" || (err != nil) != (code != 0) {
			t.Fatalf("args=%q code=%d err=%v", got, code, err)
		}
	}
}
