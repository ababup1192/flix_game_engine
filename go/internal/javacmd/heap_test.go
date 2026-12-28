package javacmd

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/shellrun"
)

func TestHeadlessCapPercent(t *testing.T) {
	for _, c := range []struct {
		name  string
		total int64
		want  string
	}{
		{"48 GB の 6 GB", 48 << 30, "12.5000"},
		{"物理メモリが分からない", 0, "100.0000"},
		{"6 GB より小さい機械", 4 << 30, "100.0000"},
	} {
		if got := FormatPercent(HeadlessCapPercent(c.total)); got != c.want {
			t.Errorf("%s: %q（狙い %q）", c.name, got, c.want)
		}
	}
}

func TestContainerMemoryIsTheSmallerLimit(t *testing.T) {
	dir := t.TempDir()
	write := func(name, body string) string {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
		return p
	}
	limited, unlimited := write("limited", "8589934592\n"), write("unlimited", "max\n")
	if got := containerMemory(64<<30, []string{limited}); got != 8<<30 {
		t.Errorf("上限のあるコンテナ: %d", got)
	}
	if got := containerMemory(64<<30, []string{unlimited, filepath.Join(dir, "none")}); got != 64<<30 {
		t.Errorf("上限の無いコンテナ: %d", got)
	}
}

// シェルの fge_headless_ram_percent と Go の HeadlessRAMPercent は同じ値を出す。
func TestHeadlessRAMPercentMatchesShell(t *testing.T) {
	script := filepath.Join("..", "..", "..", "bin", "java-resolve.sh")
	for _, env := range []string{"", "33"} {
		t.Setenv("FGE_MAX_RAM_PERCENT", env)
		cmd, err := shellrun.Shell(`. "` + filepath.ToSlash(script) + `"; fge_headless_ram_percent`)
		if err != nil {
			t.Fatal(err)
		}
		out, err := cmd.Output()
		if err != nil {
			t.Fatal(err)
		}
		if got, want := strings.TrimSpace(string(out)), HeadlessRAMPercent(); got != want {
			t.Errorf("FGE_MAX_RAM_PERCENT=%q: シェル %q・Go %q", env, got, want)
		}
	}
}
