package shape

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// 古いかどうかの見方（plans/fge-shape.md の 4 節）:
//   - 正は glb の asset.extras.fgeShape。glb はゲームの git に入り、CI と clone の後にも残る。
//   - report.json は build/ の下で git に入らないので、glb にスタンプが無い時（外の道具が extras を落とした時）の補いにする。
//   - 比べるのは json と script だけ。blender は版の文字で、比べると Blender の無い所で決められない。

// Freshness は 1 つの *.shape.json の組んだ物の状態。
type Freshness struct {
	Input  string
	GLB    string
	Reason string // 空なら新しい
	HasGLB bool
}

// Stale は組み直しが要るか。
func (f Freshness) Stale() bool { return f.Reason != "" }

// GameRoot は形の JSON を持つゲームの根（assets の 1 つ上）。assets の外なら空。
func GameRoot(input string) string {
	abs, _ := filepath.Abs(input)
	for d := filepath.Dir(abs); d != filepath.Dir(d); d = filepath.Dir(d) {
		if filepath.Base(d) == "assets" {
			return filepath.Dir(d)
		}
	}
	return ""
}

// GameShapes はゲームの assets の下の *.shape.json を全部（無ければ空）。
func GameShapes(game string) ([]string, error) {
	assets := filepath.Join(game, "assets")
	if st, err := os.Stat(assets); err != nil || !st.IsDir() {
		return nil, nil
	}
	return ExpandInputs([]string{assets})
}

// CheckFreshness は input を検査し、既定の置き場の glb のスタンプと今のハッシュを比べる。
func CheckFreshness(input string) Freshness {
	glbDir, reportDir := Dirs(input, Options{})
	base := BaseName(input)
	f := Freshness{Input: input, GLB: filepath.Join(glbDir, base+".glb")}
	_, err := os.Stat(f.GLB)
	f.HasGLB = err == nil
	ck, err := CheckFile(input)
	if err != nil {
		f.Reason = err.Error()
		return f
	}
	if len(ck.Errors) > 0 {
		f.Reason = fmt.Sprintf("形の JSON に誤り %d 件（最初: %s）", len(ck.Errors), ck.Errors[0])
		return f
	}
	if !f.HasGLB {
		f.Reason = "glb がまだ無い"
		return f
	}
	stamp, ok := readStamp(f.GLB, filepath.Join(reportDir, base+".report.json"))
	switch {
	case !ok:
		f.Reason = "glb に組んだ時のスタンプ（asset.extras." + ExtrasKey + "）が無い"
	case stamp.JSON != DocHash(ck.Doc):
		f.Reason = "JSON を直した後に組み直していない"
	case stamp.Script != ScriptHash():
		f.Reason = "組み立てスクリプトが変わった（engine を上げた）後に組み直していない"
	case len(stamp.Errors) > 0:
		f.Reason = fmt.Sprintf("組んだ時に飛ばした部品がある（%d 件・最初: %s）", len(stamp.Errors), stamp.Errors[0])
	}
	return f
}

func readStamp(glb, report string) (Stamp, bool) {
	if v, err := AssetExtras(glb, ExtrasKey); err == nil && v != nil {
		if s, ok := decodeStamp(v); ok {
			return s, true
		}
	}
	raw, err := os.ReadFile(report)
	if err != nil {
		return Stamp{}, false
	}
	var rep map[string]any
	if json.Unmarshal(raw, &rep) != nil {
		return Stamp{}, false
	}
	s, ok := decodeStamp(rep[ExtrasKey])
	if ok && len(s.Errors) == 0 {
		s.Errors = anyStrings(rep["errors"])
	}
	return s, ok
}

func decodeStamp(v any) (Stamp, bool) {
	b, err := json.Marshal(v)
	if err != nil {
		return Stamp{}, false
	}
	var s Stamp
	if json.Unmarshal(b, &s) != nil || s.JSON == "" || s.Script == "" {
		return Stamp{}, false
	}
	return s, true
}

// RebuildStale はゲームの古い形だけを組み直す（bin/fge run と、引数なしの bin/fge shape）。
// 戻り値は誤りの数と古かった数。keepGoing（run）なら、Blender が無くても古い形の glb が全部あれば 1 行言って誤り 0 を返す（遊ぶのは止めない）。
func RebuildStale(game string, o Options, keepGoing bool, out io.Writer) (errs, stales int, err error) {
	files, err := GameShapes(game)
	if err != nil || len(files) == 0 {
		return 0, 0, err
	}
	var stale []Freshness
	for _, f := range files {
		if fr := CheckFreshness(f); fr.Stale() {
			stale = append(stale, fr)
		}
	}
	if len(stale) == 0 {
		return 0, 0, nil
	}
	blender, version, err := prepareBlender(o)
	if err != nil {
		return 0, len(stale), reportNoBlender(stale, err, keepGoing, out)
	}
	total := 0
	for _, fr := range stale {
		fmt.Fprintf(out, "shape: %s を組み直す（%s）\n", rel(game, fr.Input), fr.Reason)
		n, err := runOne(fr.Input, o, blender, version, out)
		if err != nil {
			fmt.Fprintf(out, "%s: %v\n", fr.Input, err)
			n++
		}
		total += n
	}
	return total, len(stale), nil
}

func reportNoBlender(stale []Freshness, cause error, keepGoing bool, out io.Writer) error {
	missing := 0
	for _, fr := range stale {
		if !fr.HasGLB {
			missing++
		}
		fmt.Fprintf(out, "shape: %s が古い（%s）\n", fr.Input, fr.Reason)
	}
	if missing > 0 || !keepGoing {
		return cause
	}
	fmt.Fprintf(out, "shape: Blender が無いので組み直さず、前に組んだ glb のまま続ける（入れ方は bin/fge guide 3d-shape）\n")
	return nil
}

func rel(base, p string) string {
	if r, err := filepath.Rel(base, p); err == nil {
		return r
	}
	return p
}

// StaleGate は precommit の shape-stale の門。paths はステージしたファイル（根からの相対）。
// 当たったゲームの形を全部見る: glb だけを直したコミットも、use で呼ばれたファイルだけを直したコミットも、
// 呼んだ側のスタンプと食い違うので、触ったファイルだけを見ると抜ける。
func StaleGate(out io.Writer, root string, paths []string) int {
	games := map[string]bool{}
	for _, p := range paths {
		if !filepath.IsAbs(p) {
			p = filepath.Join(root, p)
		}
		if g := GameRoot(p); g != "" {
			games[g] = true
		}
	}
	keys := make([]string, 0, len(games))
	for g := range games {
		keys = append(keys, g)
	}
	sort.Strings(keys)
	var bad []Freshness
	for _, g := range keys {
		files, err := GameShapes(g)
		if err != nil {
			fmt.Fprintf(out, "[shape-stale] %s: %v\n", g, err)
			return 1
		}
		for _, f := range files {
			if fr := CheckFreshness(f); fr.Stale() {
				bad = append(bad, fr)
			}
		}
	}
	if len(bad) == 0 {
		return 0
	}
	for _, fr := range bad {
		fmt.Fprintf(out, "[shape-stale] %s: %s\n", rel(root, fr.Input), fr.Reason)
	}
	fmt.Fprintf(out, "[shape-stale] 組み直して glb も一緒にコミットする: bin/fge shape（古い物だけ組む）・誤りは bin/fge shape --check %s\n",
		strings.TrimSuffix(rel(root, filepath.Dir(bad[0].Input)), "/"))
	return 1
}
