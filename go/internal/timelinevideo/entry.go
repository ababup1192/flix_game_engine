package timelinevideo

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

var (
	modRe   = regexp.MustCompile(`(?m)^\s*(?:pub\s+)?mod\s+([A-Za-z0-9_.]+)`)
	entryRe = regexp.MustCompile(`(?m)^\s*pub\s+def\s+([A-Za-z0-9_]+)\(\):\s*Unit\s*\\\s*IO\s*=`)
)

// CheckEntry は entry（Mod.関数）を bin/headless-run が拾えるかを、JVM を起こす前に確かめる。
//
// WhyNot: headless-run に任せない — 拾えない入口は黙って flix run に回り、担当の数だけパッケージ全体をコンパイルする。
func CheckEntry(root, entry string) error {
	i := strings.LastIndexByte(entry, '.')
	if i <= 0 {
		return fmt.Errorf("entry は Mod.関数 の形で書く（%s）", entry)
	}
	mod, name := entry[:i], entry[i+1:]
	why := fmt.Errorf("entry %s が src/ に無い（`pub def %s(): Unit \\ IO =` を 1 行で、mod が 1 つだけのファイルに書く）", entry, name)
	err := filepath.WalkDir(filepath.Join(root, "src"), func(p string, e fs.DirEntry, err error) error {
		if err != nil || e.IsDir() || !strings.HasSuffix(p, ".flix") {
			return err
		}
		b, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		mods := modRe.FindAllSubmatch(b, -1)
		for _, m := range mods {
			if string(m[1]) != mod {
				continue
			}
			for _, d := range entryRe.FindAllSubmatch(b, -1) {
				if string(d[1]) != name {
					continue
				}
				if len(mods) == 1 {
					why = nil
					return fs.SkipAll
				}
				why = fmt.Errorf("entry %s のファイル %s に mod が %d つある（入口は mod が 1 つだけのファイルに置く）", entry, p, len(mods))
			}
		}
		return nil
	})
	if err != nil {
		return err
	}
	return why
}
