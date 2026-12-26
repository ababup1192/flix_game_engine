package docscaffold

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

const Usage = `使い方: bin/fge doc new <名前> <欄>… [--prefix <JSON の頭>]
  欄は key:型[=default][[min,max]][@label]（[ ] は shell に取られるので欄ごとに引用符で囲む）
  型: text・textList（default は ; 区切り）・int・float・bool・hex（#rrggbb）・rgb（r,g,b）・vec2（x,y）。choice・record・group は手書き
  例: bin/fge doc new tuning 'title:text=My Game@表紙の題' 'speed:float=3.0[0,10]@速さ' 'tint:hex=#88c070'
  書く物: src/doc/<Name>Doc.flix（1 回だけ・上書きしない）と src/Res.flix への 3 行。JSON と schema は bin/fge task doc-schema が書く`

// Run はゲームの根 root で doc new を行う。戻りは終了コード（Res の 3 か所が無い時の案内は out へ出して 1）。
func Run(out, errOut *strings.Builder, root string, args []string) int {
	d, err := parseArgs(root, args)
	if err != nil {
		fmt.Fprintf(errOut, "doc new: %v\n%s\n", err, Usage)
		return 2
	}
	docFile := filepath.Join(root, "src", "doc", d.Mod()+".flix")
	if _, err := os.Stat(docFile); err == nil {
		fmt.Fprintf(errOut, "doc new: %s が既にあります（生成後の .flix は人の物なので上書きしません。欄を足すのは手書き）\n", relTo(root, docFile))
		return 1
	}
	if other := fileOfMod(filepath.Join(root, "src"), d.Mod()); other != "" {
		fmt.Fprintf(errOut, "doc new: mod %s が %s に既にあります（同じ名前の mod を 2 つ作らない）\n", d.Mod(), relTo(root, other))
		return 1
	}
	resPath := filepath.Join(root, "src", "Res.flix")
	src, readErr := os.ReadFile(resPath)
	newRes, missing, err := AddToRes(string(src), d)
	if readErr != nil {
		missing = []string{"型の欄", "defaults", "docRows"}
	} else if err != nil {
		fmt.Fprintf(errOut, "doc new: %v\n", err)
		return 1
	}
	if len(missing) > 0 {
		out.WriteString(MissingMessage(d, missing))
		return 1
	}
	if err := writeNew(docFile, d.Flix()); err != nil {
		fmt.Fprintf(errOut, "doc new: %v\n", err)
		return 1
	}
	if err := os.WriteFile(resPath, []byte(newRes), 0o644); err != nil {
		fmt.Fprintf(errOut, "doc new: Res.flix を書けません: %v（%s は書いた後です。Res へ足す 3 行は次の通り）\n%s", err, relTo(root, docFile), MissingMessage(d, []string{"全部"}))
		return 1
	}
	if newRes == string(src) {
		fmt.Fprintf(out, "書いた: %s（src/Res.flix には 3 行がもうあるので、変えていません）\n", relTo(root, docFile))
	} else {
		fmt.Fprintf(out, "書いた: %s・src/Res.flix（型の欄・defaults・docRows の 3 行）\n", relTo(root, docFile))
	}
	fmt.Fprintf(out, "次の 1 手: bin/fge task doc-schema（%s と %s を書く）。Studio に出すなら project.json の editor.resources へ id %q を足す\n", d.DocPath(), d.SchemaPath(), d.ID)
	return 0
}

// fileOfMod は dir の下で mod name を宣言している .flix（無ければ空）。
func fileOfMod(dir, name string) string {
	pat := regexp.MustCompile(`(?m)^\s*(?:pub )?mod ` + regexp.QuoteMeta(name) + `\b`)
	found := ""
	_ = filepath.WalkDir(dir, func(p string, e os.DirEntry, err error) error {
		if err != nil || e.IsDir() || !strings.HasSuffix(p, ".flix") {
			return nil
		}
		if b, err := os.ReadFile(p); err == nil && pat.Match(b) {
			found = p
			return filepath.SkipAll
		}
		return nil
	})
	return found
}

func parseArgs(root string, args []string) (Doc, error) {
	var pos []string
	prefix := ""
	for i := 0; i < len(args); i++ {
		switch {
		case args[i] == "--prefix" && i+1 < len(args):
			prefix = args[i+1]
			i++
		case strings.HasPrefix(args[i], "--") && !strings.Contains(args[i], ":"):
			return Doc{}, fmt.Errorf("知らない口 %s", args[i])
		default:
			pos = append(pos, args[i])
		}
	}
	if len(pos) == 0 {
		return Doc{}, fmt.Errorf("名前がありません")
	}
	name := pos[0]
	if !namePat.MatchString(name) || strings.HasSuffix(name, "Doc") {
		return Doc{}, fmt.Errorf("名前 %q は英数字で（Doc は付けない。mod 名は <Name>Doc になる）", name)
	}
	d := Doc{Name: strings.ToUpper(name[:1]) + name[1:], ID: strings.ToLower(name[:1]) + name[1:], Prefix: prefix}
	if reserved[d.ID] {
		return Doc{}, fmt.Errorf("名前 %q は Flix の予約語です。別の名前に", name)
	}
	if d.Prefix == "" {
		d.Prefix = inferPrefix(root)
	}
	var err error
	d.Fields, err = ParseFields(pos[1:])
	return d, err
}

var docPathPat = regexp.MustCompile(`doc = "assets/([^./"]+)\.[A-Za-z0-9_-]+\.json"`)

// inferPrefix は既にある Doc の JSON の頭で一番多い物（無ければ mygame）。ゲームの名前を別に持たず、既存の置き場にそろえる。
func inferPrefix(root string) string {
	files, _ := filepath.Glob(filepath.Join(root, "src", "doc", "*Doc.flix"))
	count := map[string]int{}
	for _, f := range files {
		b, err := os.ReadFile(f)
		if err != nil {
			continue
		}
		if m := docPathPat.FindSubmatch(b); m != nil {
			count[string(m[1])]++
		}
	}
	best, n := "mygame", 0
	keys := make([]string, 0, len(count))
	for k := range count {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		if count[k] > n {
			best, n = k, count[k]
		}
	}
	return best
}

func writeNew(path, content string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o644)
	if err != nil {
		return err
	}
	if _, err := f.WriteString(content); err != nil {
		f.Close()
		return err
	}
	return f.Close()
}

func relTo(root, p string) string {
	if r, err := filepath.Rel(root, p); err == nil {
		return r
	}
	return p
}
