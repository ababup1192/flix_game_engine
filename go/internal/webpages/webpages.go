// Package webpages は、ブラウザ版を GitHub Pages の枝（gh-pages）のサブフォルダへ置いてコミットするまで（bin/fge web-pages-stage）。
// push は人に任せ、打つ 1 行を出す。手順の全文は docs/web-export.md の「GitHub Pages に出す」。
//
// WhyNot: 音を既定で止める — 外から持ってきた BGM・効果音は配る許しが要る物が多い（docs/audio.md）。自分で作った音だけなら AUDIO=ok。
// WhyNot: 書き出しを build/web と分ける（build/web-pages）— 手元で曲を足して書き出した build/web の残りを、そのまま公開へ回さない。
// WhyNot: push しない — 公開は取り消しが効かないので、人が差分を見てから打つ。
package webpages

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

const Usage = `使い方: bin/fge web-pages-stage DEST=<サブフォルダ> [SRC=<書き出し済みのフォルダ>] [AUDIO=ok] [BRANCH=gh-pages] [PAGES_WT=<worktree>] [NO_BROWSER_CHECK=1]
        ブラウザ版を gh-pages の <DEST>/ に置いてコミットする（音が残れば止める・push は人）`

// Options は 1 回の置き方。
type Options struct {
	Game, Dest, Src, Branch, Worktree string
	AudioOK, NoBrowserCheck           bool
	// EngineVersion はコミットの字に入れる engine の版。
	EngineVersion string
	// Python は手元で開く案内に出す python。
	Python   []string
	Out, Err io.Writer
	// Fge は bin/fge を args で流す（画面へ出す）。
	Fge func(args ...string) error
}

type stage struct{ Options }

func (s *stage) say(format string, args ...any) {
	fmt.Fprintf(s.Out, "[web-pages-stage] "+format+"\n", args...)
}

// Run は書き出し → 音の検査 → 公開前の門 → worktree → コミット → 開けるかの確かめ、の順に流す。
func Run(o Options) int {
	if o.Branch == "" {
		o.Branch = "gh-pages"
	}
	s := &stage{o}
	if err := s.run(); err != nil {
		fmt.Fprintf(o.Err, "[web-pages-stage] %v\n", err)
		return 1
	}
	return 0
}

func (s *stage) run() error {
	dest, err := cleanDest(s.Dest)
	if err != nil {
		return err
	}
	repo, err := git(s.Game, "rev-parse", "--show-toplevel")
	if err != nil {
		return fmt.Errorf("%s は git の中にない（gh-pages の枝を置く先が無い）", s.Game)
	}
	out, err := s.export()
	if err != nil {
		return err
	}
	if err := s.checkAudio(out); err != nil {
		return err
	}
	// WhyNot: worktree に触ってから確かめない — 赤の束がコミットに残る。
	// WhyNot: 書き出した時は --browser を付けない — export-web が今流した確かめが bundle.json にあり、Chrome を 2 回起こすだけになる。
	check := []string{"web-check", out}
	if s.Src != "" {
		check = append(check, "--browser")
	}
	if s.Fge(check...) != nil {
		return errors.New("公開前の門で止めた（上の字を見る。予算を超えたなら次に打つ手を試すか、理由があれば project.json の web.startupBudget に why を書いて書き出し直す）")
	}
	wt, err := s.worktree(repo)
	if err != nil {
		return err
	}
	if err := s.commit(out, wt, dest); err != nil {
		return err
	}
	if !s.NoBrowserCheck {
		shot := filepath.Join(s.Game, "build", "web-pages-check.png")
		if s.Fge("web-capture", dest+"/index.html", shot, "--dir", wt, "--dev", "capture:3,deferred:all", "--wait", "90") != nil {
			return fmt.Errorf("置いた頁を %s/ の道で開けなかった（上の字を見る。コミットは残っているので、直したら流し直す）", dest)
		}
		s.say("ヘッドレスの Chrome で %s/index.html を開き、3 コマ目まで描けた（%s）", dest, shot)
	}
	s.next(repo, wt, dest)
	return nil
}

func cleanDest(dest string) (string, error) {
	dest = strings.TrimSuffix(filepath.ToSlash(dest), "/")
	if dest == "" || dest == "." || strings.HasPrefix(dest, "/") || strings.HasPrefix(dest, "./") || strings.Contains(dest, "..") || filepath.VolumeName(dest) != "" ||
		dest == ".git" || strings.HasPrefix(dest, ".git/") {
		return "", errors.New("DEST=<サブフォルダ> を渡す（例 bin/fge web-pages-stage DEST=hd2d-town。/ で始めない・.. を含めない）")
	}
	return dest, nil
}

func (s *stage) export() (string, error) {
	if s.Src != "" {
		out, err := filepath.Abs(s.Src)
		if err != nil {
			return "", err
		}
		if _, err := os.Stat(filepath.Join(out, "index.html")); err != nil {
			return "", fmt.Errorf("SRC=%s に index.html が無い（書き出したフォルダを渡す）", out)
		}
		return out, nil
	}
	out := filepath.Join(s.Game, "build", "web-pages")
	if err := os.RemoveAll(out); err != nil {
		return "", err
	}
	s.say("書き出す: bin/fge export-web %s --out %s", s.Game, out)
	if s.Fge("export-web", s.Game, "--out", out) != nil {
		return "", errors.New("書き出しで止まった（上の字を見る）")
	}
	return out, nil
}

var audioExt = map[string]bool{".ogg": true, ".mp3": true, ".m4a": true, ".wav": true, ".opus": true, ".webm": true, ".flac": true, ".aac": true}

func isAudio(path string) bool { return audioExt[strings.ToLower(filepath.Ext(path))] }

// audioLeft は書き出しに残っている音（ファイル・bundle.json の sounds と deferred）。
func audioLeft(out string) ([]string, error) {
	var left []string
	err := filepath.WalkDir(out, func(p string, d fs.DirEntry, err error) error {
		if err == nil && !d.IsDir() && isAudio(p) {
			rel, _ := filepath.Rel(out, p)
			left = append(left, "ファイル: "+filepath.ToSlash(rel))
		}
		return err
	})
	if err != nil {
		return nil, err
	}
	sort.Strings(left)
	var bundle struct {
		Sounds   []struct{ Name, Path string } `json:"sounds"`
		Deferred []struct{ Path string }       `json:"deferred"`
	}
	b, err := os.ReadFile(filepath.Join(out, "bundle.json"))
	if err == nil {
		err = json.Unmarshal(b, &bundle)
	}
	if err != nil {
		// WhyNot: 読めない束を音なしとみなさない — 音が残っているか分からないまま公開へ回る。
		return append(left, fmt.Sprintf("bundle.json を読めない: %v", err)), nil
	}
	for _, x := range bundle.Sounds {
		left = append(left, fmt.Sprintf("sounds: %s（%s）", x.Name, x.Path))
	}
	for _, x := range bundle.Deferred {
		if isAudio(x.Path) {
			left = append(left, "deferred: "+x.Path)
		}
	}
	return left, nil
}

func (s *stage) checkAudio(out string) error {
	left, err := audioLeft(out)
	if err != nil || len(left) == 0 {
		return err
	}
	s.say("音が残っている:")
	for i, line := range left {
		if i == 12 {
			fmt.Fprintf(s.Out, "  … ほか %d 件（全 %d 件）\n", len(left)-12, len(left))
			break
		}
		fmt.Fprintln(s.Out, "  "+line)
	}
	if !s.AudioOK {
		return errors.New("止めた。配ってよい音（自分で作った・許しのある素材）だけなら AUDIO=ok を付けて流し直す。外す音は project.json の sounds と web.deferred から抜くか、書き出し用に写した先で消す（docs/web-export.md）")
	}
	s.say("AUDIO=ok なので音を入れたまま進む")
	return nil
}

func git(dir string, args ...string) (string, error) {
	cmd := exec.Command("git", append([]string{"-C", dir}, args...)...)
	out, err := cmd.Output()
	if err != nil {
		var ee *exec.ExitError
		if errors.As(err, &ee) && len(ee.Stderr) > 0 {
			err = fmt.Errorf("git %s: %s", strings.Join(args, " "), strings.TrimSpace(string(ee.Stderr)))
		}
	}
	return strings.TrimSpace(string(out)), err
}

func (s *stage) worktree(repo string) (string, error) {
	wt := s.Worktree
	if wt == "" {
		list, err := git(repo, "worktree", "list", "--porcelain")
		if err != nil {
			return "", err
		}
		at := ""
		for _, line := range strings.Split(list, "\n") {
			line = strings.TrimRight(line, "\r")
			if p, ok := strings.CutPrefix(line, "worktree "); ok {
				at = p
			}
			if line == "branch refs/heads/"+s.Branch {
				wt = at
				break
			}
		}
	}
	if wt == "" {
		wt = filepath.Join(s.Game, "build", "gh-pages")
		args := []string{"worktree", "add", "-q"}
		if _, err := git(repo, "show-ref", "--verify", "--quiet", "refs/heads/"+s.Branch); err == nil {
			args = append(args, wt, s.Branch)
		} else if _, err := git(repo, "show-ref", "--verify", "--quiet", "refs/remotes/origin/"+s.Branch); err == nil {
			args = append(args, "-b", s.Branch, wt, "origin/"+s.Branch)
		} else {
			s.say("%s の枝が無いので、何も無い枝として作る（push すると GitHub の Settings → Pages で %s を選べる）", s.Branch, s.Branch)
			args = append(args, "--orphan", "-b", s.Branch, wt)
		}
		if _, err := git(repo, args...); err != nil {
			return "", err
		}
		s.say("gh-pages の worktree を作った: %s", wt)
	}
	if info, err := os.Stat(wt); err != nil || !info.IsDir() {
		return "", fmt.Errorf("PAGES_WT=%s が無い", wt)
	}
	if head, _ := git(wt, "symbolic-ref", "--short", "HEAD"); head != s.Branch {
		return "", fmt.Errorf("%s は %s の枝でない", wt, s.Branch)
	}
	if dirty, err := git(wt, "status", "--porcelain"); err != nil {
		return "", err
	} else if dirty != "" {
		return "", fmt.Errorf("%s に未コミットの変更がある（混ぜないので、先に片付ける: git -C %s status）", wt, wt)
	}
	if _, err := git(wt, "rev-parse", "--verify", "--quiet", "origin/"+s.Branch); err == nil {
		if behind, err := git(wt, "rev-list", "--count", "HEAD..origin/"+s.Branch); err == nil && behind != "0" {
			s.say("注意: %s が origin より %s 個遅れている（最後に取ってきた時点で。push の前に git -C %s pull --ff-only）", s.Branch, behind, wt)
		}
	}
	return wt, nil
}

func (s *stage) commit(out, wt, dest string) error {
	target := filepath.Join(wt, filepath.FromSlash(dest))
	if err := replaceDir(out, target); err != nil {
		return err
	}
	// WhyNot: .nojekyll を省かない — GitHub Pages の Jekyll は _ で始まるファイルを配らず、束の中の名前によっては頁が欠ける。
	mark := filepath.Join(wt, ".nojekyll")
	if _, err := os.Stat(mark); err != nil {
		if err := os.WriteFile(mark, nil, 0o644); err != nil {
			return err
		}
	}
	if _, err := git(wt, "add", "-A", "--", dest, ".nojekyll"); err != nil {
		return err
	}
	if _, err := git(wt, "diff", "--cached", "--quiet"); err == nil {
		s.say("前のコミットと同じ中身なので、コミットしない（%s）", target)
		return nil
	}
	rev, err := git(s.Game, "rev-parse", "--short", "HEAD")
	if err != nil {
		rev = "?"
	}
	version := s.EngineVersion
	if version == "" {
		version = "?"
	}
	message := fmt.Sprintf("pages: %s に %s の書き出しを置く（ゲーム %s・engine %s）", dest, filepath.Base(s.Game), rev, version)
	if _, err := git(wt, "commit", "-q", "-m", message); err != nil {
		return err
	}
	line, _ := git(wt, "log", "--oneline", "-1")
	s.say("コミットした: %s", line)
	return nil
}

// replaceDir は to の中身を from と同じにする。どちらかがもう片方の中にあれば止める（元を消すか、写しながら自分の中へ入り続ける）。
func replaceDir(from, to string) error {
	if err := os.MkdirAll(to, 0o755); err != nil {
		return err
	}
	a, err := filepath.EvalSymlinks(from)
	if err != nil {
		return err
	}
	b, err := filepath.EvalSymlinks(to)
	if err != nil {
		return err
	}
	if within(a, b) || within(b, a) {
		return fmt.Errorf("置く元 %s と置き先 %s が重なっている（別のフォルダへ書き出して渡す）", from, to)
	}
	old, err := os.ReadDir(to)
	if err != nil {
		return err
	}
	for _, e := range old {
		if e.Name() != ".git" {
			if err := os.RemoveAll(filepath.Join(to, e.Name())); err != nil {
				return err
			}
		}
	}
	return filepath.WalkDir(a, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(a, p)
		if err != nil {
			return err
		}
		if d.Name() == ".git" {
			if d.IsDir() {
				return fs.SkipDir
			}
			return nil
		}
		dst := filepath.Join(to, rel)
		if d.IsDir() {
			return os.MkdirAll(dst, 0o755)
		}
		return copyFile(p, dst)
	})
}

func within(child, parent string) bool {
	rel, err := filepath.Rel(parent, child)
	return err == nil && rel != ".." && !strings.HasPrefix(rel, ".."+string(filepath.Separator))
}

func copyFile(from, to string) error {
	in, err := os.Open(from)
	if err != nil {
		return err
	}
	defer in.Close()
	info, err := in.Stat()
	if err != nil {
		return err
	}
	out, err := os.OpenFile(to, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, info.Mode().Perm())
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}

var githubRe = regexp.MustCompile(`github\.com[:/]([^/]+)/([^/.]+)(\.git)?$`)

func pagesURL(remote, dest string) string {
	m := githubRe.FindStringSubmatch(remote)
	if m == nil {
		return ""
	}
	return fmt.Sprintf("https://%s.github.io/%s/%s/", m[1], m[2], dest)
}

func (s *stage) next(repo, wt, dest string) {
	fmt.Fprintln(s.Out)
	if len(s.Python) > 0 {
		s.say("手元で開く: %s -m http.server 8000 --bind 0.0.0.0 --directory %s", strings.Join(s.Python, " "), wt)
		s.say("  PC は http://127.0.0.1:8000/%s/ ・スマホ（同じ Wi-Fi）は http://%s:8000/%s/?fge=fps", dest, lanAddress(), dest)
		s.say("  見終えたら Ctrl-C でサーバーを止める")
	}
	s.say("公開する（人が打つ）: git -C %s push origin %s", wt, s.Branch)
	remote, _ := git(repo, "remote", "get-url", "origin")
	if url := pagesURL(remote, dest); url != "" {
		s.say("  公開の後の URL: %s（Pages の反映に 1〜2 分）", url)
	}
}

// lanAddress は同じ Wi-Fi の機械から見えるこの機械の番地。
func lanAddress() string {
	addrs, _ := net.InterfaceAddrs()
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok && n.IP.To4() != nil && n.IP.IsPrivate() {
			return n.IP.String()
		}
	}
	return "<この機械の IP>"
}
