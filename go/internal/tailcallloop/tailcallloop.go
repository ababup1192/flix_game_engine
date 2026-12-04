package tailcallloop

// tailcall-loop — ループの 1 個ぶんが末尾呼び出しで終わる形を見る
// (docs/performance.md §13「JIT から外れる形」。末尾呼び出しは続き (Thunk) を返し、
// JVM はその while からループを JIT (OSR) できず、インタプリタのまま 2〜5 倍遅く回る)。
//
//	fge-go tailcall-loop                       ステージした .flix を全部
//	fge-go tailcall-loop --all                 規約の scope の .flix を全部
//	fge-go tailcall-loop --all --summary       当たりを出さず、パッケージごとの数だけ
//	fge-go tailcall-loop --list ...            除外を無視して当たりを全部出す (数と傾向を見る時)
//	fge-go tailcall-loop [path/to/X.flix ...]  そのファイルを全部
//	fge-go tailcall-loop --warn ...            終了コードだけ 0 にする
//	fge-go tailcall-loop --root DIR ...        リポジトリのルートを差し替える

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
)

// RulesPath は規約データの置き場（リポジトリのルートからの相対）。
var RulesPath = filepath.Join("bin", "lint-rules", "tailcall-loop.json")

// LocalPath はゲームが自分の除外だけを置く所（無くてよい）。
// WhyNot: 除外を RulesPath に書かせないのは、bin/lint-rules/ はエンジンが配るたびに上書きされるため。
var LocalPath = filepath.Join("bin", "lint-rules", "tailcall-loop.local.json")

type rulesFile struct {
	ScopeSuffixes *[]string          `json:"scopeSuffixes"`
	ScopePrefixes *[]string          `json:"scopePrefixes"`
	SkipPrefixes  *[]string          `json:"skipPrefixes"`
	SkipDirNames  *[]string          `json:"skipDirNames"`
	LoopCalls     *[]string          `json:"loopCalls"`
	CheapCalls    *map[string]string `json:"cheapCalls"`
	Exempt        *map[string]string `json:"exempt"`
}

// Rules は検査が使う規約。すべて JSON から来る。
type Rules struct {
	ScopeSuffixes []string
	// ScopePrefixes は --all で見るパスの頭 (空なら全部)。
	ScopePrefixes []string
	SkipPrefixes  []string
	SkipDirNames  []string
	// LoopCalls は 1 個ずつラムダを呼ぶ関数の名前。
	LoopCalls []string
	// Cheap は末尾にあっても数えない呼び出し (インライン展開される小さな物)。
	Cheap map[string]bool
	// Exempt は残すと決めた所。鍵は "パス::def"。
	Exempt map[string]string
}

// LoadRules は規約データを読む。読めないときは止める (空の規約で黙って通さない)。
func LoadRules(root string) (*Rules, error) {
	path := filepath.Join(root, RulesPath)
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("規約ファイルを読めません: %v", err)
	}
	var f rulesFile
	if err := json.Unmarshal(data, &f); err != nil {
		return nil, fmt.Errorf("規約ファイルが JSON として壊れています (%s): %v", path, err)
	}
	if f.ScopeSuffixes == nil || f.ScopePrefixes == nil || f.SkipPrefixes == nil || f.SkipDirNames == nil ||
		f.LoopCalls == nil || f.CheapCalls == nil || f.Exempt == nil {
		return nil, fmt.Errorf("規約ファイルに scopeSuffixes / scopePrefixes / skipPrefixes / skipDirNames / loopCalls / cheapCalls / exempt のどれかがありません (%s)", path)
	}
	cheap := map[string]bool{}
	for name, reason := range *f.CheapCalls {
		if strings.TrimSpace(reason) == "" {
			return nil, fmt.Errorf("規約ファイルの cheapCalls %q に理由 1 行がありません (%s)", name, path)
		}
		cheap[name] = true
	}
	exempt := map[string]string{}
	if err := addExempt(exempt, *f.Exempt, path, nil); err != nil {
		return nil, err
	}
	if err := mergeLocal(filepath.Join(root, LocalPath), exempt); err != nil {
		return nil, err
	}
	return &Rules{ScopeSuffixes: *f.ScopeSuffixes, ScopePrefixes: *f.ScopePrefixes, SkipPrefixes: *f.SkipPrefixes,
		SkipDirNames: *f.SkipDirNames, LoopCalls: *f.LoopCalls, Cheap: cheap, Exempt: exempt}, nil
}

func addExempt(into, from map[string]string, path string, engine map[string]string) error {
	for key, reason := range from {
		if !strings.Contains(key, "::") || strings.TrimSpace(reason) == "" {
			return fmt.Errorf("除外 %q は \"パス::def\" と理由 1 行の形にしてください (%s)", key, path)
		}
		if _, dup := engine[key]; dup {
			return fmt.Errorf("除外 %q がエンジンの規約とゲームの除外の両方にあります (%s)", key, path)
		}
		into[key] = reason
	}
	return nil
}

func mergeLocal(path string, exempt map[string]string) error {
	data, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("ゲームの除外を読めません: %v", err)
	}
	var local struct {
		Exempt *map[string]string `json:"exempt"`
	}
	if err := json.Unmarshal(data, &local); err != nil {
		return fmt.Errorf("ゲームの除外が JSON として壊れています (%s): %v", path, err)
	}
	if local.Exempt == nil {
		return fmt.Errorf("ゲームの除外に exempt がありません (%s)", path)
	}
	engine := map[string]string{}
	for k, v := range exempt {
		engine[k] = v
	}
	return addExempt(exempt, *local.Exempt, path, engine)
}

// InScope は .flix で、skip に入っていない所か。
func (r *Rules) InScope(rel string) bool {
	ok := false
	for _, s := range r.ScopeSuffixes {
		if strings.HasSuffix(rel, s) {
			ok = true
		}
	}
	if !ok {
		return false
	}
	for _, p := range r.SkipPrefixes {
		if strings.HasPrefix(rel, p) {
			return false
		}
	}
	parts := strings.Split(rel, "/")
	for _, dir := range parts[:len(parts)-1] {
		for _, name := range r.SkipDirNames {
			if dir == name {
				return false
			}
		}
	}
	return true
}

func (r *Rules) inScopePrefix(rel string) bool {
	if len(r.ScopePrefixes) == 0 {
		return true
	}
	for _, p := range r.ScopePrefixes {
		if strings.HasPrefix(rel, p) {
			return true
		}
	}
	return false
}

func (r *Rules) allFiles(root string) ([]string, error) {
	var files []string
	err := filepath.WalkDir(root, func(path string, d os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(root, path)
		rel = filepath.ToSlash(rel)
		if d.IsDir() {
			if path != root && (strings.HasPrefix(d.Name(), ".") || !r.dirOK(rel)) {
				return filepath.SkipDir
			}
			return nil
		}
		// WhyNot: リンクを読まないのは、ルートの src/ が各パッケージの .flix へのリンクの写しで、同じ所を 2 回数えるため。
		if d.Type()&os.ModeSymlink == 0 && r.InScope(rel) && r.inScopePrefix(rel) {
			files = append(files, rel)
		}
		return nil
	})
	sort.Strings(files)
	return files, err
}

func (r *Rules) dirOK(rel string) bool {
	for _, p := range r.SkipPrefixes {
		if strings.HasPrefix(rel+"/", p) {
			return false
		}
	}
	for _, name := range r.SkipDirNames {
		if filepath.Base(rel) == name {
			return false
		}
	}
	return true
}

func stagedFiles(root string, r *Rules) ([]string, error) {
	cmd := exec.Command("git", "-C", root, "diff", "--cached", "--name-only", "--diff-filter=ACMR")
	var out, errOut strings.Builder
	cmd.Stdout = &out
	cmd.Stderr = &errOut
	if err := cmd.Run(); err != nil {
		return nil, fmt.Errorf("git diff --cached が失敗しました: %v %s", err, errOut.String())
	}
	var files []string
	for _, l := range strings.Split(out.String(), "\n") {
		if l = strings.TrimSpace(l); l != "" && r.InScope(l) && r.inScopePrefix(l) {
			files = append(files, l)
		}
	}
	return files, nil
}

// Run は fge tailcall-loop の本体。
func Run(out, errOut *strings.Builder, root string, args []string) (int, error) {
	rules, err := LoadRules(root)
	if err != nil {
		return 2, err
	}
	all, warn, list, summary := false, false, false, false
	var named []string
	for _, a := range args {
		switch {
		case a == "--all":
			all = true
		case a == "--warn":
			warn = true
		case a == "--list":
			list = true
		case a == "--summary":
			summary = true
		case strings.HasPrefix(a, "--"):
		default:
			named = append(named, a)
		}
	}
	files := named
	switch {
	case all:
		if files, err = rules.allFiles(root); err != nil {
			return 2, err
		}
	case len(named) == 0:
		if files, err = stagedFiles(root, rules); err != nil {
			return 2, err
		}
	}
	var hits []Hit
	for _, f := range files {
		abs := f
		if !filepath.IsAbs(abs) {
			abs = filepath.Join(root, f)
		}
		body, err := os.ReadFile(abs)
		if err != nil {
			return 2, fmt.Errorf("読めません: %v", err)
		}
		rel, _ := filepath.Rel(root, abs)
		hits = append(hits, Scan(filepath.ToSlash(rel), string(body), rules)...)
	}
	if list || summary {
		return survey(out, hits, summary), nil
	}
	return report(out, errOut, root, rules, hits, all, warn), nil
}

// packageOf はパスの頭 (templates/ だけは次の 1 つまで)。
func packageOf(path string) string {
	parts := strings.Split(path, "/")
	if (parts[0] == "templates" || parts[0] == "bench") && len(parts) > 1 {
		return parts[0] + "/" + parts[1]
	}
	return parts[0]
}

// survey は除外を無視した当たりの数と (--summary でなければ) 全件を出す。
func survey(out *strings.Builder, hits []Hit, summary bool) int {
	count := map[string]map[string]int{}
	for _, h := range hits {
		p := packageOf(h.Path)
		if count[p] == nil {
			count[p] = map[string]int{}
		}
		count[p][h.Kind]++
		if !summary {
			fmt.Fprintf(out, "%s:%d (%s) %s via %s -> %s\n", h.Path, h.Line, h.Def, h.Kind, h.Loop, h.Target)
		}
	}
	var pkgs []string
	for p := range count {
		pkgs = append(pkgs, p)
	}
	sort.Strings(pkgs)
	for _, p := range pkgs {
		fmt.Fprintf(out, "%-32s lambda %4d  callee %4d\n", p, count[p]["lambda"], count[p]["callee"])
	}
	return 0
}

func report(out, errOut *strings.Builder, root string, rules *Rules, hits []Hit, all, warn bool) int {
	var bad []Hit
	live := map[string]bool{}
	for _, h := range hits {
		live[h.key()] = true
		if _, ok := rules.Exempt[h.key()]; !ok {
			bad = append(bad, h)
		}
	}
	code := 0
	if all {
		var stale []string
		for key := range rules.Exempt {
			path := key[:strings.Index(key, "::")]
			if !live[key] && isFile(filepath.Join(root, filepath.FromSlash(path))) {
				stale = append(stale, key)
			}
		}
		sort.Strings(stale)
		for _, key := range stale {
			fmt.Fprintf(errOut, "  %s は exempt に載っていますが、もう鳴る所がありません\n", key)
		}
		if len(stale) > 0 {
			fmt.Fprintf(errOut, "[lint-tailcall-loop] 古い除外 %d 件。exempt から消してください\n", len(stale))
			code = 1
		}
	}
	if len(bad) == 0 {
		if code == 0 {
			fmt.Fprintf(out, "[lint-tailcall-loop] OK (除外 %d 件)\n", len(rules.Exempt))
		}
		return finish(errOut, code, warn)
	}
	for _, h := range bad {
		switch h.Kind {
		case "lambda":
			fmt.Fprintf(errOut, "!! %s:%d (%s) %s に渡したラムダが %s の呼び出しで終わっています\n", h.Path, h.Line, h.Def, h.Loop, h.Target)
		default:
			fmt.Fprintf(errOut, "!! %s:%d (%s) %s から呼ばれるこの def が %s の呼び出しで終わっています\n", h.Path, h.Line, h.Def, h.Loop, h.Target)
		}
	}
	fmt.Fprintf(errOut, "[lint-tailcall-loop] %d 件。末尾呼び出しは続き (Thunk) を返し、ループが JVM の JIT (OSR) から外れてインタプリタのまま回ります。"+
		"\n  末尾を呼び出しでない式にする (Unit は `; ()`・値は if の枝を値にするか Option に包んで match で開く。docs/performance.md §13)。"+
		"\n  小さな列しか回らない所は exempt (ゲームは tailcall-loop.local.json) に \"パス::def\" と理由 1 行\n", len(bad))
	return finish(errOut, 1, warn)
}

func isFile(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.Mode().IsRegular()
}

func finish(errOut *strings.Builder, code int, warn bool) int {
	if warn && code != 0 {
		fmt.Fprintln(errOut, "[lint-tailcall-loop] --warn なので止めません")
		return 0
	}
	return code
}
