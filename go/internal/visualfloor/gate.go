package visualfloor

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

const Receipt = "visual-quality.json"

type report struct {
	Version                    int
	Fingerprint, Action, Still string
	Changes                    int
}

// Stamp uses game inputs only. Build caches, tests and the report are excluded.
func Stamp(root string) (string, error) {
	h := sha256.New()
	for _, name := range []string{"src", "assets", "project.json", "flix.toml"} {
		e := filepath.WalkDir(filepath.Join(root, name), func(path string, d fs.DirEntry, e error) error {
			if e != nil {
				return e
			}
			if d.IsDir() {
				// ゲームの画面と動作に出ない、カタログの説明。
				if path == filepath.Join(root, "src", "dev", "catalog") {
					return filepath.SkipDir
				}
				return nil
			}
			rel, e := filepath.Rel(root, path)
			if e != nil {
				return e
			}
			f, e := os.Open(path)
			if e != nil {
				return e
			}
			defer f.Close()
			sum := sha256.New()
			if _, e = io.Copy(sum, f); e != nil {
				return e
			}
			fmt.Fprintf(h, "%s\x00%x\n", filepath.ToSlash(rel), sum.Sum(nil))
			return nil
		})
		if e != nil {
			return "", e
		}
	}
	return fmt.Sprintf("%x", h.Sum(nil)), nil
}
func Save(root, stamp, action, still string, count int) error {
	now, e := Stamp(root)
	if e != nil {
		return e
	}
	if now != stamp {
		return fmt.Errorf("検証中にゲームが変更されました。再実行してください")
	}
	b, e := json.MarshalIndent(report{1, stamp, action, still, count}, "", "  ")
	if e != nil {
		return e
	}
	return os.WriteFile(filepath.Join(root, Receipt), append(b, '\n'), 0644)
}
func Verify(root, initial string) error       { return verify(root, initial, false) }
func VerifyCommit(root, initial string) error { return verify(root, initial, true) }
func verify(root, initial string, staged bool) error {
	if initial == "" {
		return nil
	}
	stamp, e := Stamp(root)
	if e != nil {
		return e
	}
	if stamp == initial {
		return nil
	}
	var r report
	b, e := os.ReadFile(filepath.Join(root, Receipt))
	if e != nil || json.Unmarshal(b, &r) != nil || r.Version != 1 || r.Fingerprint != stamp || r.Changes < 3 || r.Still == "" || strings.TrimSpace(r.Action) == "" {
		return fmt.Errorf("現在の画面と動作を未確認です。bin/fge visual-check <主要操作のrole> を実行し %s を含めてください", Receipt)
	}
	if staged {
		// Untracked artwork and partially staged edits cannot be reproduced from the commit.
		cmd := exec.Command("git", "status", "--porcelain=v1", "-z", "--no-renames", "--untracked-files=all", "--", "src", "assets", "project.json", "flix.toml", ".plugin-baseline.json", Receipt)
		cmd.Dir = root
		data, e := cmd.Output()
		if e != nil {
			return fmt.Errorf("画面検証のステージ確認: %w", e)
		}
		for _, line := range strings.Split(string(data), "\x00") {
			if len(line) > 3 && line[1] != ' ' {
				return fmt.Errorf("検証した内容とコミット対象が異なります。git add の対象を確認してください（%s）", line[3:])
			}
		}
	}
	return nil
}
