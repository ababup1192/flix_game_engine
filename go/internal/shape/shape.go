// Package shape は bin/fge shape の中身。*.shape.json を schema で検査して既定値を埋め、
// 埋め込んだ台本（build.py）を Blender で画面なしに流して glb・.col.glb・.lights.json・4 方向の絵・report.json を出す。
//
// 決め（plans/fge-shape.md）:
//   - 既定値の持ち主は docs/shape.schema.json 1 つ。go:embed のため同じ物をこのフォルダに写して持つ
//     （写しがずれたらテストが止める）。
//   - 古いかどうかは glb の asset.extras.fgeShape（と report.json の fgeShape）の json と script の
//     ハッシュで見る。blender は版の文字を書くだけで比べない。
package shape

import (
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/toolfind"
)

// 台本は build.py（入口）と隣の shape_*.py（類ごとに分けた中身）。
//
//go:embed build.py shape_*.py
var scriptFS embed.FS

//go:embed shape.schema.json
var schemaJSON []byte

// ExtrasKey は glb の asset.extras と report.json に書く欄の名前。
const ExtrasKey = "fgeShape"

// Stamp は組んだ時の元を表す 3 つと、組んだ時に飛ばした部品の誤り。
// WhyNot: 誤りを report.json だけに置かないのは、report.json が build/ の下で git に入らず、
// clone の後の precommit が「飛ばした部品のある glb」を見分けられなくなるため。
type Stamp struct {
	JSON    string   `json:"json"`
	Script  string   `json:"script"`
	Blender string   `json:"blender"`
	Errors  []string `json:"errors,omitempty"`
}

// Options は 1 回の bin/fge shape の決め。
type Options struct {
	Inputs    []string
	OutDir    string // glb の置き場。空ならゲームの assets/models（assets の外なら入力の隣の out）
	ReportDir string // 絵と report.json の置き場。空ならゲームの build/shapes（assets の外なら OutDir）
	CheckOnly bool
	Stats     bool
	Expand    bool
	NoRender  bool
	Focus     []string // 寄って撮るノードの名前（<名前>.<ノード名>.png）
	Getenv    func(string) string
	LookPath  func(string) (string, error)
	Cwd       string
}

// SchemaBytes は埋め込んだ schema。
func SchemaBytes() []byte { return schemaJSON }

// ScriptHash は台本と schema の中身のハッシュ（台本の版）。
func ScriptHash() string {
	h := sha256.New()
	for _, f := range scriptFiles() {
		b, _ := scriptFS.ReadFile(f)
		h.Write([]byte(f))
		h.Write(b)
	}
	h.Write(schemaJSON)
	return hex.EncodeToString(h.Sum(nil))
}

// DocHash は既定値を埋めた後の doc のハッシュ。encoding/json は map の鍵を並べて書くので、
// 鍵の順と、既定値を書いたか省いたかに左右されない。
func DocHash(doc map[string]any) string {
	b, _ := json.Marshal(doc)
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

// CheckFile は 1 つのファイルを読んで検査し、別のファイルを呼ぶ use を defs へ写す。
func CheckFile(path string) (Checked, error) {
	ck, err := checkOne(path)
	if err != nil {
		return ck, err
	}
	resolveUses(&ck, path)
	return ck, nil
}

func checkBytes(raw []byte) (Checked, error) {
	var doc any
	if err := json.Unmarshal(raw, &doc); err != nil {
		return Checked{}, fmt.Errorf("JSON が読めない: %w", err)
	}
	s, err := LoadSchema(schemaJSON)
	if err != nil {
		return Checked{}, err
	}
	return s.Check(doc), nil
}

// ExpandInputs はファイルとフォルダの列を *.shape.json の列にする（フォルダは中を全部辿る）。
func ExpandInputs(inputs []string) ([]string, error) {
	var out []string
	for _, in := range inputs {
		info, err := os.Stat(in)
		if err != nil {
			return nil, err
		}
		if !info.IsDir() {
			out = append(out, in)
			continue
		}
		err = filepath.WalkDir(in, func(p string, d os.DirEntry, err error) error {
			if err == nil && !d.IsDir() && strings.HasSuffix(p, ".shape.json") {
				out = append(out, p)
			}
			return err
		})
		if err != nil {
			return nil, err
		}
	}
	sort.Strings(out)
	return out, nil
}

// BaseName は house.shape.json → house。
func BaseName(path string) string {
	b := filepath.Base(path)
	if s := strings.TrimSuffix(b, ".shape.json"); s != b {
		return s
	}
	return strings.TrimSuffix(b, filepath.Ext(b))
}

// Dirs は glb と report の置き場を決める。
func Dirs(input string, o Options) (glbDir, reportDir string) {
	abs, _ := filepath.Abs(input)
	game := ""
	for d := filepath.Dir(abs); d != filepath.Dir(d); d = filepath.Dir(d) {
		if filepath.Base(d) == "assets" {
			game = filepath.Dir(d)
			break
		}
	}
	glbDir, reportDir = o.OutDir, o.ReportDir
	if glbDir == "" {
		glbDir = filepath.Join(filepath.Dir(abs), "out")
		if game != "" {
			glbDir = filepath.Join(game, "assets", "models")
		}
	}
	if reportDir == "" {
		reportDir = glbDir
		if game != "" && o.OutDir == "" {
			reportDir = filepath.Join(game, "build", "shapes")
		}
	}
	return glbDir, reportDir
}

// ErrNoBlender は Blender が見つからない時。
var ErrNoBlender = errors.New("Blender が見つからない")

// NoBlenderHelp は Blender が無い時に出す文。
const NoBlenderHelp = "Blender 5.2.x が要る（組む時だけ。遊ぶ人と CI には要らない）。次のどれかで渡す:\n" +
	"  - devbox add blender@5.2.3（ゲームの devbox に入れる）\n" +
	"  - PATH に blender を置く\n" +
	"  - FGE_BLENDER=<blender の場所>\n" +
	"検査だけなら Blender なしで bin/fge shape --check <file|dir>"

// blenderPlaces は OS の決まった置き場の Blender（テストが替える）。
var blenderPlaces = func() []string { return toolfind.Native().BlenderPlaces() }

// FindBlender は FGE_BLENDER → PATH → 足元から上の .devbox → OS の決まった置き場（版の合う物だけ）の順に探す。
func FindBlender(o Options) (string, error) {
	if p := o.Getenv("FGE_BLENDER"); p != "" {
		if _, err := os.Stat(p); err != nil {
			return "", fmt.Errorf("%w: FGE_BLENDER=%s が無い", ErrNoBlender, p)
		}
		return p, nil
	}
	if p, err := o.LookPath("blender"); err == nil {
		return p, nil
	}
	abs, _ := filepath.Abs(o.Cwd)
	for d := abs; ; d = filepath.Dir(d) {
		p := filepath.Join(d, ".devbox", "nix", "profile", "default", "bin", "blender")
		if _, err := os.Stat(p); err == nil {
			return p, nil
		}
		if d == filepath.Dir(d) {
			break
		}
	}
	// WhyNot: 版の合わない物をここで返さない — 組める Blender が無いのに「版が違う」で止まり、起動の前の組み直しが遊ぶのを止める。
	for _, p := range blenderPlaces() {
		if v, err := BlenderVersion(p); err == nil && CheckVersion(v, o.Getenv) == nil {
			return p, nil
		}
	}
	return "", ErrNoBlender
}

var blenderVersionRe = regexp.MustCompile(`Blender (\d+\.\d+\.\d+)`)

// BlenderVersion は blender --version の版（5.2.3 など）。
func BlenderVersion(blender string) (string, error) {
	out, err := exec.Command(blender, "--version").Output()
	if err != nil {
		return "", fmt.Errorf("%s --version が通らない: %w", blender, err)
	}
	m := blenderVersionRe.FindSubmatch(out)
	if m == nil {
		return "", fmt.Errorf("%s --version から版が読めない", blender)
	}
	return string(m[1]), nil
}

// CheckVersion は版を 5.2.x に固定する（版が変わると glb のバイトが変わり、形を直していないのに差分が出る）。
func CheckVersion(v string, getenv func(string) string) error {
	if strings.HasPrefix(v, "5.2.") || getenv("FGE_BLENDER_ANY") == "1" {
		return nil
	}
	return fmt.Errorf("Blender %s では組まない（5.2.x に固定。違う版で通すなら FGE_BLENDER_ANY=1）", v)
}

// Result は 1 つのファイルを組んだ結果。
type Result struct {
	Input   string
	GLB     string
	Report  string
	Stamp   Stamp
	Seconds float64
	Errors  int
}

// Run は検査し、CheckOnly でなければ組む。戻り値は誤りの数の合計。
func Run(o Options, out io.Writer) (int, error) {
	files, err := ExpandInputs(o.Inputs)
	if err != nil {
		return 0, err
	}
	if len(files) == 0 {
		return 0, errors.New("*.shape.json が無い")
	}
	var blender, version string
	if !o.CheckOnly {
		if blender, version, err = prepareBlender(o); err != nil {
			return 0, err
		}
	}
	total := 0
	for _, f := range files {
		n, err := runOne(f, o, blender, version, out)
		if err != nil {
			fmt.Fprintf(out, "%s: %v\n", f, err)
			n++
		}
		total += n
	}
	return total, nil
}

func prepareBlender(o Options) (string, string, error) {
	blender, err := FindBlender(o)
	if err != nil {
		return "", "", fmt.Errorf("%v\n%s", err, NoBlenderHelp)
	}
	version, err := BlenderVersion(blender)
	if err != nil {
		return "", "", err
	}
	if err := CheckVersion(version, o.Getenv); err != nil {
		return "", "", err
	}
	return blender, version, nil
}

func runOne(f string, o Options, blender, version string, out io.Writer) (int, error) {
	ck, err := CheckFile(f)
	if err != nil {
		return 0, err
	}
	printIssues(out, f, ck)
	if o.CheckOnly {
		if len(ck.Errors) == 0 {
			fmt.Fprintf(out, "%s: 検査 OK（注意 %d）\n", f, len(ck.Warnings))
		}
		return len(ck.Errors), nil
	}
	stamp := Stamp{JSON: DocHash(ck.Doc), Script: ScriptHash(), Blender: version}
	res, err := build(f, o, ck, stamp, blender)
	if err != nil {
		return len(ck.Errors), err
	}
	fmt.Fprintf(out, "%s: %.1f 秒 → %s（%s）\n", f, res.Seconds, res.GLB, res.Report)
	return res.Errors, nil
}

func printIssues(out io.Writer, f string, ck Checked) {
	for _, e := range ck.Errors {
		fmt.Fprintf(out, "%s: 誤り  %s（この部品は組まない）\n", f, e)
	}
	for _, w := range ck.Warnings {
		fmt.Fprintf(out, "%s: 注意  %s\n", f, w)
	}
}

// scriptFiles は台本のファイルの名前（embed.FS は名前の順に並べて返す）。
func scriptFiles() []string {
	es, _ := scriptFS.ReadDir(".")
	var out []string
	for _, e := range es {
		out = append(out, e.Name())
	}
	return out
}

// writeScript は台本と schema を build/shapes/.script/<台本のハッシュの頭 12 字>/ へ書き出し、入口の build.py の場所を返す。
func writeScript(reportDir string) (script, schema string, err error) {
	dir := filepath.Join(reportDir, ".script", ScriptHash()[:12])
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", "", err
	}
	for _, f := range scriptFiles() {
		b, _ := scriptFS.ReadFile(f)
		if err := os.WriteFile(filepath.Join(dir, f), b, 0o644); err != nil {
			return "", "", err
		}
	}
	schema = filepath.Join(dir, "shape.schema.json")
	return filepath.Join(dir, "build.py"), schema, os.WriteFile(schema, schemaJSON, 0o644)
}

func build(f string, o Options, ck Checked, stamp Stamp, blender string) (Result, error) {
	base := BaseName(f)
	glbDir, reportDir := Dirs(f, o)
	for _, d := range []string{glbDir, reportDir, filepath.Join(reportDir, ".work")} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			return Result{}, err
		}
	}
	script, schema, err := writeScript(reportDir)
	if err != nil {
		return Result{}, err
	}
	// 当たりや灯りの無くなった形で前の .col.glb・.lights.json が残らないように
	for _, ext := range []string{".col.glb", ".lights.json"} {
		if err := os.Remove(filepath.Join(glbDir, base+ext)); err != nil && !os.IsNotExist(err) {
			return Result{}, err
		}
	}
	docPath := filepath.Join(reportDir, ".work", base+".json")
	docJSON, _ := json.MarshalIndent(ck.Doc, "", " ")
	if err := os.WriteFile(docPath, docJSON, 0o644); err != nil {
		return Result{}, err
	}
	res := Result{Input: f, GLB: filepath.Join(glbDir, base+".glb"), Report: filepath.Join(reportDir, base+".report.json"), Stamp: stamp}
	start := time.Now()
	if err := runBlender(blender, script, docPath, glbDir, reportDir, base, schema, o, filepath.Join(reportDir, base+".log")); err != nil {
		return res, err
	}
	res.Seconds = time.Since(start).Seconds()
	errs, err := finishReport(&res, ck)
	res.Errors = len(errs)
	if err != nil {
		return res, err
	}
	return res, stampGLBs(glbDir, base, res.Stamp)
}

func runBlender(blender, script, doc, glbDir, reportDir, base, schema string, o Options, logPath string) error {
	args := []string{"-b", "--factory-startup", "--python-exit-code", "3", "--python", script, "--", doc, glbDir, reportDir, base, schema}
	if o.Expand {
		args = append(args, "--expand")
	}
	if o.NoRender {
		args = append(args, "--no-render")
	}
	for _, f := range o.Focus {
		args = append(args, "--focus", f)
	}
	cmd := exec.Command(blender, args...)
	logBytes, err := cmd.CombinedOutput()
	_ = os.WriteFile(logPath, logBytes, 0o644)
	var ee *exec.ExitError
	// 台本は形の誤りがあると 1 で終わる（それでも glb は出す）。それ以外の終わり方は台本か Blender の誤り
	if err != nil && !(errors.As(err, &ee) && ee.ExitCode() == 1) {
		return fmt.Errorf("Blender が途中で止まった（%v）。記録: %s\n%s", err, logPath, tail(string(logBytes), 15))
	}
	return nil
}

func tail(s string, n int) string {
	lines := strings.Split(strings.TrimRight(s, "\n"), "\n")
	if len(lines) > n {
		lines = lines[len(lines)-n:]
	}
	return strings.Join(lines, "\n")
}

// finishReport は台本の report.json に、検査の誤り・注意と元のハッシュと組んだ秒と、細かい部品の組み合わせを足す。
func finishReport(res *Result, ck Checked) ([]string, error) {
	raw, err := os.ReadFile(res.Report)
	if err != nil {
		return nil, fmt.Errorf("台本が report.json を出さなかった: %w", err)
	}
	var rep map[string]any
	if err := json.Unmarshal(raw, &rep); err != nil {
		return nil, err
	}
	errs := append(issueStrings(ck.Errors), anyStrings(rep["errors"])...)
	rep["errors"] = errs
	res.Stamp.Errors = errs
	rep["warnings"] = append(issueStrings(ck.Warnings), anyStrings(rep["warnings"])...)
	rep[ExtrasKey] = res.Stamp
	rep["seconds"] = float64(int(res.Seconds*10)) / 10
	if own, err := checkOne(res.Input); err == nil {
		rep["combos"] = CountCombos(Combos(own.Doc))
	}
	b, _ := json.MarshalIndent(rep, "", " ")
	return errs, os.WriteFile(res.Report, b, 0o644)
}

func stampGLBs(glbDir, base string, stamp Stamp) error {
	for _, p := range []string{filepath.Join(glbDir, base+".glb"), filepath.Join(glbDir, base+".col.glb")} {
		if _, err := os.Stat(p); err != nil {
			continue
		}
		if err := SetAssetExtras(p, ExtrasKey, stamp); err != nil {
			return err
		}
	}
	return nil
}

func issueStrings(is []Issue) []string {
	out := []string{}
	for _, i := range is {
		out = append(out, i.String())
	}
	return out
}

func anyStrings(v any) []string {
	var out []string
	for _, e := range asList(v) {
		if s, ok := e.(string); ok {
			out = append(out, s)
		}
	}
	return out
}
