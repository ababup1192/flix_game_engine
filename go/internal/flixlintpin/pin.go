// Package flixlintpin は hooks.json の flixlint 節が決める版の flixlint の shim の jar と、索引に使う flix.jar を引く。
package flixlintpin

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"

	"github.com/ababup1192/flixlint/go/launch"

	"github.com/ababup1192/flix_game_engine/go/internal/hooks"
	"github.com/ababup1192/flix_game_engine/go/internal/javacmd"
	"github.com/ababup1192/flix_game_engine/go/internal/shellrun"
	"github.com/ababup1192/flix_game_engine/go/internal/status"
)

// ShimJar は flixlint の shim の jar (無ければリリースから取り、sha256 が合う時だけ置く)。
func ShimJar(r *hooks.Rules) (string, error) {
	fl := r.Flixlint
	if fl.FlixlintVersion == nil {
		return "", fmt.Errorf("hooks.json に flixlint 節が無い")
	}
	path := filepath.Join(hooks.FlixlintDir(r, launch.Version), *fl.ShimJar)
	if sum, err := FileSum(path); err == nil && sum == *fl.ShimSHA256 {
		return path, nil
	}
	url := strings.NewReplacer("{version}", *fl.FlixlintVersion, "{jar}", *fl.ShimJar).Replace(*fl.ShimURL)
	resp, err := http.Get(url)
	if err != nil {
		return "", fmt.Errorf("flixlint の shim を取れない (%s): %v", url, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("flixlint の shim を取れない (%s): %s", url, resp.Status)
	}
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return "", err
	}
	got := sha256.Sum256(body)
	if hex.EncodeToString(got[:]) != *fl.ShimSHA256 {
		return "", fmt.Errorf("flixlint の shim (%s) の sha256 が hooks.json の flixlint.shimSha256 と違うので置かない", url)
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return "", err
	}
	part := path + ".part"
	if err := os.WriteFile(part, body, 0o644); err != nil {
		return "", err
	}
	return path, os.Rename(part, path)
}

// Cmd は fge-go 自身の中の flixlint（`fge-go flixlint --home DIR [--java PATH]`）を起こす頭の argv。
// java は engine の java（javacmd.Resolve の決め方。PATH の java ならその絶対パス）。引けなければ付けず、launcher が PATH から引く。
func Cmd(self, home, engine string) []string {
	cmd := []string{self, "flixlint", "--home", home}
	if java, err := javacmd.Resolve(engine); err == nil {
		if !filepath.IsAbs(java) {
			if p, err := exec.LookPath(java); err == nil {
				java = p
			}
		}
		if filepath.IsAbs(java) {
			cmd = append(cmd, "--java", java)
		}
	}
	return cmd
}

// FileSum はファイルの中身の SHA-256（16 進）。
func FileSum(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// FlixJar は pkg の型検査と同じ flix.jar（bin/flix が使う物。FLIX_PRINT_JAR=1）。
// WhyNot: 標準入力を開いたまま渡さない — FLIX_PRINT_JAR を知らない古い bin/flix は素の java -jar flix.jar（REPL）になり、
// 開いた標準入力を待って止まる。
func FlixJar(root, pkg string) (string, error) {
	cmd, err := shellrun.Command(flixBin(root, pkg))
	if err != nil {
		return "", err
	}
	cmd.Env = append(os.Environ(), "FLIX_PRINT_JAR=1")
	out, err := cmd.Output()
	if err != nil {
		return "", err
	}
	return shellrun.NativePath(runtime.GOOS, strings.TrimSpace(string(out))), nil
}

// flixBin はパッケージの bin/flix → engine の bin/flix（status.ResolveEngineDir）→ root の bin/flix。
func flixBin(root, pkg string) string {
	if cand := filepath.Join(pkg, "bin", "flix"); shellrun.IsRunnable(cand) {
		return cand
	}
	if engine, _ := status.ResolveEngineDir(pkg); engine != "" {
		if cand := filepath.Join(engine, "bin", "flix"); shellrun.IsRunnable(cand) {
			return cand
		}
	}
	return filepath.Join(root, "bin", "flix")
}
