package rounds

// r1 の批評の案内（依頼文・brief.md・合言葉）と、批評の返りを積む rounds note。
//
// WhyNot: 批評済みの証拠を合言葉つきの自己申告にするのは、批評した担当の会話ログ（transcript）の形は
// エージェントごとに違い、読む道は Claude Code にしか効かないため。返りの 1 行目の合言葉は
// 「r1 を積んだ時の束の指紋」で、依頼文を受け取らずに書くことはできない。

import (
	"crypto/sha1"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
)

const (
	briefFile = "brief.md"
	wordFile  = "word.txt"
)

// Fingerprint は見本にした絵の束（上から順の中身）の指紋の先頭 8 字。批評の合言葉に使う。
func Fingerprint(paths []string) string {
	h := sha1.New()
	for _, p := range paths {
		data, _ := os.ReadFile(p)
		h.Write(data)
		h.Write([]byte{0})
	}
	return hex.EncodeToString(h.Sum(nil))[:8]
}

// writeCriticGuide は r1 を積んだ直後に、brief.md の雛形・合言葉・批評の依頼文を出す。
func writeCriticGuide(out io.Writer, rules *Rules, gameRoot, hist, name string, pictures []string, sheet string) error {
	word := Fingerprint(pictures)
	if err := os.WriteFile(filepath.Join(hist, wordFile), []byte(word+"\n"), 0o644); err != nil {
		return err
	}
	brief := filepath.Join(hist, briefFile)
	files := make([]string, len(pictures))
	for i, p := range pictures {
		files[i] = fmt.Sprintf("%d 段目 %s", i+1, relTo(gameRoot, p))
	}
	repl := strings.NewReplacer(
		"{name}", name,
		"{sheet}", relTo(gameRoot, sheet),
		"{brief}", relTo(gameRoot, brief),
		"{word}", word,
		"{files}", strings.Join(files, "・"),
		"{note}", fmt.Sprintf("bin/fge rounds note %s <返りのファイル>", name),
	)
	if !pxlib.HasFile(brief) {
		if err := os.WriteFile(brief, []byte(repl.Replace(strings.Join(rules.BriefLines, "\n"))+"\n"), 0o644); err != nil {
			return err
		}
	}
	fmt.Fprintf(out, "r1 の批評: 描いていない担当を 1 回立てる（r2 以降は要らない）。%s の「お題」を親の依頼文のまま埋めてから、次の依頼文を渡す\n", relTo(gameRoot, brief))
	for _, l := range rules.CriticPrompt {
		fmt.Fprintf(out, "  %s\n", repl.Replace(l))
	}
	return nil
}

// note は批評の返りを rN.critic.md に積む（N は最後の周。第 3 引数 rN で指す）。r1 は返りの 1 行目に合言葉が要る。
func note(out, errOut io.Writer, rules *Rules, gameRoot string, args []string) (int, error) {
	positional, _, err := splitFlags(args)
	if err != nil || len(positional) < 2 || len(positional) > 3 {
		fmt.Fprint(errOut, "rounds note: <名前> <返りのファイル> [rN] が要る\n\n"+Usage)
		return 2, nil
	}
	name, reply := positional[0], resolve(gameRoot, positional[1])
	if err := checkName(name); err != nil {
		fmt.Fprintf(errOut, "rounds: %v\n", err)
		return 2, nil
	}
	hist := filepath.Join(gameRoot, filepath.FromSlash(rules.HistoryDir), name)
	n := NextRound(hist) - 1
	if len(positional) == 3 {
		m := roundPattern.FindStringSubmatch(positional[2])
		if m == nil {
			fmt.Fprintf(errOut, "rounds: 周は r1・r2 … の形で書く: %s\n", positional[2])
			return 2, nil
		}
		fmt.Sscanf(m[1], "%d", &n)
	}
	if n < 1 || !pxlib.HasFile(filepath.Join(hist, fmt.Sprintf("r%d.png", n))) {
		fmt.Fprintf(errOut, "rounds: %s に積んだ周が無い（先に rounds snap）\n", relTo(gameRoot, hist))
		return 1, nil
	}
	data, err := os.ReadFile(reply)
	if err != nil {
		fmt.Fprintf(errOut, "rounds: 返りのファイルを読めない: %s\n", relTo(gameRoot, reply))
		return 2, nil
	}
	if n == 1 {
		wordData, _ := os.ReadFile(filepath.Join(hist, wordFile))
		word := strings.TrimSpace(string(wordData))
		if word != "" && !strings.Contains(firstLine(string(data)), word) {
			fmt.Fprintf(errOut, "rounds: 返りの 1 行目に合言葉 %s が無い（r1 の批評の依頼文にある合言葉を、批評した担当が 1 行目に書く）\n", word)
			return 1, nil
		}
	}
	dst := filepath.Join(hist, fmt.Sprintf("r%d.critic.md", n))
	if err := os.WriteFile(dst, data, 0o644); err != nil {
		return 2, err
	}
	blocking := 0
	for _, l := range strings.Split(string(data), "\n") {
		if strings.Contains(strings.ToUpper(l), "BLOCKING") {
			blocking++
		}
	}
	fmt.Fprintf(out, "批評を積んだ: %s（BLOCKING を含む行 %d）\n", relTo(gameRoot, dst), blocking)
	fmt.Fprintf(out, "次の周は BLOCKING を全部直してから rounds snap %s …\n", name)
	return 0, nil
}

func firstLine(s string) string {
	for _, l := range strings.Split(s, "\n") {
		if t := strings.TrimSpace(l); t != "" {
			return t
		}
	}
	return ""
}
