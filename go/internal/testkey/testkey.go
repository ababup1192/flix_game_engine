// Package testkey は go-test-full が「外の道具（Chrome・ffmpeg・cwebp）を起こす go テスト」を
// 前の緑から飛ばしてよいかを決める鍵を作る。
//
// WhyNot: ledger（gates の済み）を使わない — ledger は木が同じ時しか当たらず、版上げで木は必ず変わるので 1 回も当たらない。
// WhyNot: 前のタグを鍵に入れない — 入れると次のリリースで必ず外れる。
package testkey

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// Env は鍵の材料を取る口（テストで差し替える）。
type Env struct {
	Root   string                                                 // リポジトリの根（git の問い合わせの cwd）
	Run    func(dir, name string, args ...string) (string, error) // 標準出力を返す
	Getenv func(string) string
	Chrome func() (string, error)   // cdp.FindChrome が選ぶ実行ファイル
	Web    func(name string) string // cwebp・dwebp の道（無ければ空）
}

// envNames は go のテストが読む環境変数。値が空でも名前を鍵に入れる。
var envNames = []string{"FGE_CHROME", "FFMPEG"}

// Compute は鍵を返す。作れない（材料が取れない・go/ が汚れている）時は理由つきの誤りを返し、呼ぶ側は必ず流す。
func Compute(e Env) (string, error) {
	var parts []string
	add := func(k, v string) { parts = append(parts, k+"="+v) }

	tree, err := e.Run(e.Root, "git", "rev-parse", "HEAD:go")
	if err != nil {
		return "", fmt.Errorf("go/ の木が取れない: %w", err)
	}
	add("go-tree", strings.TrimSpace(tree))

	dirty, err := e.Run(e.Root, "git", "status", "--porcelain", "--", "go")
	if err != nil {
		return "", fmt.Errorf("go/ の状態が取れない: %w", err)
	}
	if strings.TrimSpace(dirty) != "" {
		return "", fmt.Errorf("go/ に未コミットの差がある")
	}

	chrome, err := e.Chrome()
	if err != nil {
		return "", fmt.Errorf("Chrome が見つからない")
	}
	ver, err := firstLine(e, chrome, "--version")
	if err != nil {
		return "", fmt.Errorf("Chrome の版が取れない: %w", err)
	}
	add("chrome", ver)

	ffmpeg := e.Getenv("FFMPEG")
	if ffmpeg == "" {
		ffmpeg = "ffmpeg"
	}
	for _, t := range []struct{ label, exe string }{
		{"ffmpeg", ffmpeg}, {"ffprobe", ffprobeOf(ffmpeg)},
	} {
		ver, err := firstLine(e, t.exe, "-version")
		if err != nil {
			return "", fmt.Errorf("%s の版が取れない: %w", t.label, err)
		}
		add(t.label, ver)
	}
	for _, name := range []string{"cwebp", "dwebp"} {
		p := e.Web(name)
		if p == "" {
			return "", fmt.Errorf("%s が見つからない", name)
		}
		ver, err := firstLine(e, p, "-version")
		if err != nil {
			return "", fmt.Errorf("%s の版が取れない: %w", name, err)
		}
		add(name, ver)
	}
	for _, c := range [][]string{{"git", "--version"}, {"make", "--version"}} {
		ver, err := firstLine(e, c[0], c[1])
		if err != nil {
			return "", fmt.Errorf("%s の版が取れない: %w", c[0], err)
		}
		add(c[0], ver)
	}
	os, err := e.Run(e.Root, "sw_vers", "-productVersion")
	if err != nil {
		return "", fmt.Errorf("macOS の版が取れない: %w", err)
	}
	cpu, err := e.Run(e.Root, "sysctl", "-n", "machdep.cpu.brand_string")
	if err != nil {
		return "", fmt.Errorf("CPU 名が取れない: %w", err)
	}
	add("os", strings.TrimSpace(os))
	add("cpu", strings.TrimSpace(cpu))
	for _, n := range envNames {
		add("env."+n, e.Getenv(n))
	}

	sum := sha256.Sum256([]byte(strings.Join(parts, "\n")))
	return hex.EncodeToString(sum[:]), nil
}

// ffprobeOf は ffmpeg と同じ所の ffprobe（migrate の ffprobePath と同じ置き換え）。
func ffprobeOf(ffmpeg string) string {
	dir, base := filepath.Split(ffmpeg)
	return dir + strings.Replace(base, "ffmpeg", "ffprobe", 1)
}

func firstLine(e Env, name string, args ...string) (string, error) {
	out, err := e.Run(e.Root, name, args...)
	if err != nil {
		return "", err
	}
	line, _, _ := strings.Cut(strings.TrimSpace(out), "\n")
	if line == "" {
		return "", fmt.Errorf("版の出力が空")
	}
	return line, nil
}

// Matches は keyFile の中身が key と同じか。ファイルが無い・読めないなら false。
func Matches(keyFile, key string) bool {
	b, err := os.ReadFile(keyFile)
	return err == nil && strings.TrimSpace(string(b)) == key
}
