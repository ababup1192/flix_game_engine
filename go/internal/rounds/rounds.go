package rounds

// rounds — 絵の周回（描き直すたびの絵と台本）を debug/history/<名前>/ に積み、
// 止まって依頼主に聞く所で案内を出す。
//
//	fge-go rounds snap <名前> <PNG か sprite.json か WAV> <台本> [--new] [--max N] [--bg "#2a2a33"]
//	fge-go rounds restore <名前> rN <台本>
//	fge-go rounds note <名前> <返りのファイル> [rN]
//	fge-go rounds --help
//
// snap は rN.png（絵）と rN.<台本のファイル名>（台本の写し）を空いている次の番号で積む。
// PNG はそのまま写し、*.sprite.json は全コマを並べた見本のシート（等倍と拡大を横に並べる）に描く。
// WAV（音の周回）は rN.wav に写し、波形とスペクトログラムを rN.png に描く。
// ゲームのルートはカレントディレクトリ。周の数の決まりは bin/lint-rules/rounds.json。
//
// WhyNot: 案内の文言をコードが持つのは、文書に書いた決まりは呼ぶ側の prompt（「5 周まで」等）に
// 上書きされるが、口の出力は周ごとに必ず目に入るため。止める理由は docs/drawing-floor.md の
// 「絵の周回の理由」。批評の依頼文と brief.md の雛形は文言だけを rounds.json の欄に置く（無いと LoadRules が止まる）。

import (
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/ababup1192/flix_game_engine/go/internal/pxlib"
	"github.com/ababup1192/flix_game_engine/go/internal/waveform"
)

// RulesPath は規約データの置き場（リポジトリのルートからの相対）。
var RulesPath = filepath.Join("bin", "lint-rules", "rounds.json")

type rulesFile struct {
	MaxRounds  *int    `json:"maxRounds"`
	AskAt      *int    `json:"askAt"`
	HistoryDir *string `json:"historyDir"`
	DefaultBg  *string `json:"defaultBg"`
	// Critic は r1 を積んだ時に出す批評の案内（行の配列。{name} {sheet} {brief} {word} {files} {note} を置き換える）。
	CriticPrompt []string `json:"criticPrompt"`
	BriefLines   []string `json:"briefLines"`
}

// Rules は周回の決まり。すべて JSON から来る。
type Rules struct {
	MaxRounds  int
	AskAt      int
	HistoryDir string
	DefaultBg  string
	// CriticPrompt は r1 の批評の依頼文、BriefLines は brief.md の雛形（どちらも 1 行ずつ）。
	CriticPrompt []string
	BriefLines   []string
}

// LoadRules は規約データを読む。
// WhyNot: 読めないときに既定値で続けないのは、上限を消しただけで黙って止まらなくなるため。
func LoadRules(root string) (*Rules, error) {
	data, err := os.ReadFile(filepath.Join(root, RulesPath))
	if err != nil {
		return nil, fmt.Errorf("規約ファイルを読めません: %v", err)
	}
	var f rulesFile
	if err := json.Unmarshal(data, &f); err != nil {
		return nil, fmt.Errorf("%s が壊れています: %v", RulesPath, err)
	}
	switch {
	case f.MaxRounds == nil:
		return nil, fmt.Errorf("%s に maxRounds がありません", RulesPath)
	case f.AskAt == nil:
		return nil, fmt.Errorf("%s に askAt がありません", RulesPath)
	case f.HistoryDir == nil:
		return nil, fmt.Errorf("%s に historyDir がありません", RulesPath)
	case f.DefaultBg == nil:
		return nil, fmt.Errorf("%s に defaultBg がありません", RulesPath)
	case len(f.CriticPrompt) == 0:
		return nil, fmt.Errorf("%s に criticPrompt がありません", RulesPath)
	case len(f.BriefLines) == 0:
		return nil, fmt.Errorf("%s に briefLines がありません", RulesPath)
	}
	return &Rules{*f.MaxRounds, *f.AskAt, *f.HistoryDir, *f.DefaultBg, f.CriticPrompt, f.BriefLines}, nil
}

// Usage は --help の本文。
const Usage = `使い方: bin/fge rounds <口> ...   絵の周回を debug/history/<名前>/ に積む（ゲームのルートで流す）

  rounds snap <名前> <PNG か sprite.json か WAV> <台本> [--new] [--max N] [--bg "#2a2a33"]
  rounds snap <名前> <a.sprite.json> <b.sprite.json> … <台本>   sprite.json が 2 枚以上なら、幅をそろえて上から順に縦へ積んだ 1 枚の見本にする
      rN.png（WAV なら rN.wav と波形の rN.png）と rN.<台本のファイル名> を空いている次の番号で積み、次にすることを出す。
      sprite.json は全コマを並べた見本のシートに描く。
      --new  前の周回を debug/history/<名前>-old-<日時> へ退けて r1 から始める（別の作業のとき）
      --max  依頼主か親に「N 周まで任せる」と言われた時の上限（maxRounds まで）。一度書けば同じ周回の間は覚えていて、
             N 周までは止まって聞かずに前の周と比べて進み、N 周目で報告へ積む案内を出す
      --bg   見本のシートの背景
  rounds restore <名前> rN <台本>
      その周に保存した台本を <台本> の場所へ戻す（戻したら流し直して描く）。
  rounds note <名前> <返りのファイル> [rN]
      批評の返りを rN.critic.md に積む（N は最後の周）。r1 は返りの 1 行目に、r1 の snap の案内にある合言葉が要る。

周の数の決まりは bin/lint-rules/rounds.json。出る案内に従う。
`

var roundPattern = regexp.MustCompile(`^r([1-9][0-9]*)$`)

// Run は rounds の入口。rulesRoot は規約データの置き場、gameRoot は周回を積むゲームのルート。
func Run(out, errOut io.Writer, rulesRoot, gameRoot string, args []string) (int, error) {
	if len(args) == 0 {
		fmt.Fprint(errOut, Usage)
		return 2, nil
	}
	if args[0] == "--help" || args[0] == "-h" || args[0] == "help" {
		fmt.Fprint(out, Usage)
		return 0, nil
	}
	rules, err := LoadRules(rulesRoot)
	if err != nil {
		return 2, err
	}
	switch args[0] {
	case "snap":
		return snap(out, errOut, rules, gameRoot, args[1:])
	case "restore":
		return restore(out, errOut, rules, gameRoot, args[1:])
	case "note":
		return note(out, errOut, rules, gameRoot, args[1:])
	}
	fmt.Fprintf(errOut, "rounds: 知らない口: %s\n\n", args[0])
	fmt.Fprint(errOut, Usage)
	return 2, nil
}

// snapFlags は snap の指定。
type snapFlags struct {
	isNew bool
	bg    string
	max   int // --max N（0 は書いていない）
}

// splitFlags は --new・--max N・--bg 値 を取り出し、残りの位置引数を返す。
func splitFlags(args []string) (positional []string, f snapFlags, err error) {
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch {
		case a == "--new":
			f.isNew = true
		case a == "--bg":
			if i+1 >= len(args) {
				return nil, f, fmt.Errorf("--bg に色がありません")
			}
			f.bg = args[i+1]
			i++
		case strings.HasPrefix(a, "--bg="):
			f.bg = strings.TrimPrefix(a, "--bg=")
		case a == "--max":
			if i+1 < len(args) {
				f.max, _ = strconv.Atoi(args[i+1])
			}
			if f.max < 1 {
				return nil, f, fmt.Errorf("--max の後に任された周の数（1 以上の整数）を書く")
			}
			i++
		case a == "--json":
			return nil, f, fmt.Errorf("--json は未対応（出力は人と依頼主に向けた案内の文だけ）")
		case strings.HasPrefix(a, "--"):
			return nil, f, fmt.Errorf("知らない指定: %s", a)
		default:
			positional = append(positional, a)
		}
	}
	return positional, f, nil
}

// delegatedFile は --max で任された上限を覚えておく所（周回のフォルダの中。--new で前の周回と一緒に退く）。
const delegatedFile = "delegated-max.txt"

// DelegatedMax は周回のフォルダに覚えた、任された上限（無ければ 0）。
func DelegatedMax(hist string) int {
	data, err := os.ReadFile(filepath.Join(hist, delegatedFile))
	if err != nil {
		return 0
	}
	n, _ := strconv.Atoi(strings.TrimSpace(string(data)))
	return n
}

// CheckNext は次の周を積めるかを見る（描く前に断るため px snap も呼ぶ）。max は --max N（0 は書いていない）。
// 積めない時は案内の文を error で返す。
func CheckNext(rules *Rules, hist string, max int) error {
	if max > rules.MaxRounds {
		return fmt.Errorf("--max %d は %s の maxRounds（%d）まで", max, filepath.ToSlash(RulesPath), rules.MaxRounds)
	}
	limit, delegated := rules.MaxRounds, max
	if delegated == 0 {
		delegated = DelegatedMax(hist)
	}
	if delegated > 0 {
		limit = min(delegated, rules.MaxRounds)
	}
	if NextRound(hist) <= limit {
		return nil
	}
	if delegated > 0 {
		return fmt.Errorf("任された %d 周を超える。ここで止め、選んだ周を報告に積む（続けるかは依頼主が決める）", limit)
	}
	return fmt.Errorf("%d 周を超える。依頼主に終わりを聞くか、--new で別の作業として始める", rules.MaxRounds)
}

// checkName は周回の名前がフォルダ 1 つに収まるかを見る。
func checkName(name string) error {
	if name == "" || name == "." || name == ".." || strings.ContainsAny(name, `/\`) {
		return fmt.Errorf("名前はフォルダ 1 つ分にする（/ を含めない）: %q", name)
	}
	return nil
}

func relTo(root, path string) string {
	if rel, err := filepath.Rel(root, path); err == nil && !strings.HasPrefix(rel, "..") {
		return filepath.ToSlash(rel)
	}
	return path
}

func resolve(root, path string) string {
	if filepath.IsAbs(path) {
		return path
	}
	return filepath.Join(root, path)
}

// NextRound は historyDir に空いている次の番号（r1 から）。
func NextRound(hist string) int {
	n := 1
	for pxlib.HasFile(filepath.Join(hist, fmt.Sprintf("r%d.png", n))) {
		n++
	}
	return n
}

func snap(out, errOut io.Writer, rules *Rules, gameRoot string, args []string) (int, error) {
	positional, fl, err := splitFlags(args)
	isNew, bg := fl.isNew, fl.bg
	if err != nil {
		fmt.Fprintf(errOut, "rounds: %v\n", err)
		return 2, nil
	}
	if len(positional) < 3 {
		fmt.Fprint(errOut, "rounds snap: <名前> <PNG か sprite.json か WAV> <台本> の 3 つが要る（sprite.json は複数枚並べられる）\n\n"+Usage)
		return 2, nil
	}
	name, script := positional[0], resolve(gameRoot, positional[len(positional)-1])
	pictureArgs := positional[1 : len(positional)-1]
	pictures := make([]string, len(pictureArgs))
	for i, a := range pictureArgs {
		pictures[i] = resolve(gameRoot, a)
	}
	picture := pictures[0]
	if err := checkName(name); err != nil {
		fmt.Fprintf(errOut, "rounds: %v\n", err)
		return 2, nil
	}
	if bg == "" {
		bg = rules.DefaultBg
	}
	isSprite := strings.HasSuffix(picture, ".sprite.json")
	isWAV := strings.HasSuffix(strings.ToLower(picture), ".wav")
	if !isSprite && !isWAV && !strings.HasSuffix(strings.ToLower(picture), ".png") {
		fmt.Fprintf(errOut, "rounds: 絵は PNG か *.sprite.json、音は WAV にする: %s\n", pictureArgs[0])
		return 2, nil
	}
	if len(pictures) > 1 {
		for i, p := range pictures {
			if !strings.HasSuffix(p, ".sprite.json") {
				fmt.Fprintf(errOut, "rounds: 2 枚以上を並べるのは *.sprite.json だけ（PNG・WAV は 1 枚ずつ）: %s\n", pictureArgs[i])
				return 2, nil
			}
		}
	}
	for _, p := range append(append([]string{}, pictures...), script) {
		if !pxlib.HasFile(p) {
			fmt.Fprintf(errOut, "rounds: %s が無い\n", relTo(gameRoot, p))
			return 2, nil
		}
	}

	hist := filepath.Join(gameRoot, filepath.FromSlash(rules.HistoryDir), name)
	if isNew && pxlib.HasDir(hist) {
		old := hist + "-old-" + time.Now().Format("20060102-150405")
		if err := os.Rename(hist, old); err != nil {
			return 2, err
		}
		fmt.Fprintf(out, "前の周回は %s へ退けた\n", relTo(gameRoot, old))
	}
	if err := CheckNext(rules, hist, fl.max); err != nil {
		fmt.Fprintf(errOut, "rounds: %v\n", err)
		return 1, nil
	}
	n := NextRound(hist)
	if err := os.MkdirAll(hist, 0o755); err != nil {
		return 2, err
	}
	if fl.max > 0 {
		if err := os.WriteFile(filepath.Join(hist, delegatedFile), []byte(fmt.Sprintf("%d\n", fl.max)), 0o644); err != nil {
			return 2, err
		}
	}
	delegated := DelegatedMax(hist)
	pngPath := filepath.Join(hist, fmt.Sprintf("r%d.png", n))
	if isSprite {
		counts, err := WriteSpriteSheets(gameRoot, pictures, pngPath, bg, errOut)
		if err != nil {
			fmt.Fprintf(errOut, "rounds: %v\n", err)
			return 1, nil
		}
		if len(pictures) == 1 {
			fmt.Fprintf(out, "見本: %d コマ\n", counts[0])
		} else {
			fmt.Fprintf(out, "見本: %d 枚を上から順に縦へ積んだ\n", len(pictures))
			for i, p := range pictures {
				fmt.Fprintf(out, "  %d 段目: %s（%d コマ）\n", i+1, relTo(gameRoot, p), counts[i])
			}
		}
	} else if isWAV {
		// 音: rN.wav をそのまま積み、聞く前に目で見る波形とスペクトログラムを rN.png に描く
		if err := copyFile(picture, filepath.Join(hist, fmt.Sprintf("r%d.wav", n))); err != nil {
			return 2, err
		}
		if err := waveform.WriteSheet([]string{picture}, pngPath); err != nil {
			fmt.Fprintf(errOut, "rounds: %v\n", err)
			return 1, nil
		}
		fmt.Fprintf(out, "音: %s\n", relTo(gameRoot, filepath.Join(hist, fmt.Sprintf("r%d.wav", n))))
	} else if err := copyFile(picture, pngPath); err != nil {
		return 2, err
	}
	if err := copyFile(script, filepath.Join(hist, fmt.Sprintf("r%d.%s", n, filepath.Base(script)))); err != nil {
		return 2, err
	}
	fmt.Fprintf(out, "周: %s（台本も同じ番号で保存）\n", relTo(gameRoot, pngPath))
	switch {
	case delegated > 0:
		// 任された周回: 上限までは止まって聞かない。前の周と比べて悪くなったら戻し、最後の周で報告へ積む
		if n > 1 {
			fmt.Fprintf(out, "r%d: r%d と比べ、悪くなっていたら戻す: bin/fge rounds restore %s r%d %s\n", n, n-1, name, n-1, relTo(gameRoot, script))
		}
		if n >= delegated {
			fmt.Fprintf(out, "r%d が任された最後の周（--max %d）。良い方の周を選び、その周と 1 つ前の周の PNG を並べて報告に積む（続けるかは依頼主が決める）\n", n, delegated)
		} else {
			fmt.Fprintf(out, "任された %d 周まで止めずに続けてよい（残り %d 周）。拡大で見つけた欠陥は実寸で読める物だけ直す\n", delegated, delegated-n)
		}
	case n == rules.AskAt:
		fmt.Fprintf(out, "r%d: ここで止める。依頼主に「①r%d と r%d のどちらが良いか ②続けるか終わりか ③続けるなら直す所を 1 つ」だけ聞き、返事まで r%d を描かない\n",
			n, n-1, n, n+1)
		fmt.Fprintf(out, "  ②が「終わり」なら①で選ばれた周を提出する。続けるなら、拡大で見つけた欠陥は実寸で読める物だけ直す\n")
	case n > rules.AskAt:
		fmt.Fprintf(out, "r%d: 依頼主に「①r%d と r%d のどちらが良いか」を聞く。前が良ければ戻す:\n", n, n-1, n)
		fmt.Fprintf(out, "  bin/fge rounds restore %s r%d %s\n", name, n-1, relTo(gameRoot, script))
		if n == rules.MaxRounds {
			fmt.Fprintf(out, "r%d が最後の周（%d 周まで）。選ばれた周を提出する\n", n, rules.MaxRounds)
		}
	}
	if n == 1 && !isWAV {
		if err := writeCriticGuide(out, rules, gameRoot, hist, name, pictures, pngPath); err != nil {
			return 2, err
		}
	}
	return 0, nil
}

func restore(out, errOut io.Writer, rules *Rules, gameRoot string, args []string) (int, error) {
	positional, _, err := splitFlags(args)
	if err != nil || len(positional) != 3 {
		fmt.Fprint(errOut, "rounds restore: <名前> rN <台本> の 3 つが要る\n\n"+Usage)
		return 2, nil
	}
	name, round, script := positional[0], positional[1], resolve(gameRoot, positional[2])
	if err := checkName(name); err != nil {
		fmt.Fprintf(errOut, "rounds: %v\n", err)
		return 2, nil
	}
	if !roundPattern.MatchString(round) {
		fmt.Fprintf(errOut, "rounds: 周は r1・r2 … の形で書く: %s\n", round)
		return 2, nil
	}
	saved := filepath.Join(gameRoot, filepath.FromSlash(rules.HistoryDir), name, round+"."+filepath.Base(script))
	if !pxlib.HasFile(saved) {
		fmt.Fprintf(errOut, "rounds: %s が無い\n", relTo(gameRoot, saved))
		return 1, nil
	}
	// 戻す前の台本を退ける（積んでいない書きかけを restore で失わない）
	if pxlib.HasFile(script) {
		stamp := "before-restore-" + time.Now().Format("20060102-150405")
		keep := filepath.Join(filepath.Dir(saved), stamp+"."+filepath.Base(script))
		for i := 2; pxlib.HasFile(keep); i++ { // 同じ秒に 2 度戻しても前の退避を潰さない
			keep = filepath.Join(filepath.Dir(saved), fmt.Sprintf("%s-%d.%s", stamp, i, filepath.Base(script)))
		}
		if err := copyFile(script, keep); err != nil {
			return 2, err
		}
		fmt.Fprintf(out, "戻す前の台本は %s に残した\n", relTo(gameRoot, keep))
	}
	if err := copyFile(saved, script); err != nil {
		return 2, err
	}
	fmt.Fprintf(out, "%s を %s の版に戻した（流し直して描く）\n", relTo(gameRoot, script), round)
	return 0, nil
}

func copyFile(src, dst string) error {
	data, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	return os.WriteFile(dst, data, 0o644)
}

// 見本のシートの割り付け（bin/pxkit の sheet と同じ: 等倍の隣に拡大を置き、横幅 sheetMaxWidth で折り返す）。
const (
	sheetGap      = 6
	sheetMaxWidth = 1600
	zoomSmallSide = 64 // コマの長い辺がこれ以下なら 4 倍、超えたら 2 倍
)

var missingColor = pxlib.RGBA{0xFF, 0x00, 0xFF, 0xFF} // legend に無い・解けない色は目立つ色で塗る

// spriteFrames は sprites のコマを名前順に並べて取り出す（"//" で始まる名前と文字列でない行は飛ばす）。
func spriteFrames(doc map[string]any) [][]string {
	sprites, _ := pxlib.AsObject(doc["sprites"])
	names := make([]string, 0, len(sprites))
	for n := range sprites {
		names = append(names, n)
	}
	sort.Strings(names)
	var frames [][]string
	for _, name := range names {
		spec, ok := pxlib.AsObject(sprites[name])
		if strings.HasPrefix(name, "//") || !ok {
			continue
		}
		byName, _ := pxlib.AsObject(spec["frames"])
		frameNames := make([]string, 0, len(byName))
		for n := range byName {
			frameNames = append(frameNames, n)
		}
		sort.Strings(frameNames)
		for _, fn := range frameNames {
			rowsAny, ok := byName[fn].([]any)
			if !ok || len(rowsAny) == 0 {
				continue
			}
			rows := make([]string, 0, len(rowsAny))
			for _, r := range rowsAny {
				if s, ok := r.(string); ok {
					rows = append(rows, s)
				}
			}
			if len(rows) == len(rowsAny) {
				frames = append(frames, rows)
			}
		}
	}
	return frames
}

// WriteSpriteSheet は sprite.json の全コマを並べた見本を outPNG に書き、コマの数を返す（1 枚の呼び方）。
func WriteSpriteSheet(gameRoot, spritePath, outPNG, bg string, warn io.Writer) (int, error) {
	counts, err := WriteSpriteSheets(gameRoot, []string{spritePath}, outPNG, bg, warn)
	if err != nil {
		return 0, err
	}
	return counts[0], nil
}

// WriteSpriteSheets は複数の sprite.json の見本を、幅を最大の幅にそろえて（左寄せ・余白は背景色）上から順に縦に積んだ
// 1 枚にして outPNG に書き、枚ごとのコマの数を返す。
func WriteSpriteSheets(gameRoot string, spritePaths []string, outPNG, bg string, warn io.Writer) ([]int, error) {
	back, ok := pxlib.RGBAOfValue(bg)
	if !ok {
		return nil, fmt.Errorf("--bg の色が読めない: %s", bg)
	}
	imgs := make([]*image.NRGBA, len(spritePaths))
	counts := make([]int, len(spritePaths))
	for i, p := range spritePaths {
		img, n, err := spriteSheetImage(gameRoot, p, back, warn)
		if err != nil {
			return nil, err
		}
		imgs[i], counts[i] = img, n
	}
	img := stackSheets(imgs, back)
	f, err := os.Create(outPNG)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	if err := png.Encode(f, img); err != nil {
		return nil, err
	}
	return counts, nil
}

func toNRGBA(c pxlib.RGBA) color.NRGBA { return color.NRGBA{c[0], c[1], c[2], c[3]} }

// stackSheets は見本を上から順に縦に積む。幅は最大にそろえ、足りない右側は背景色。
func stackSheets(imgs []*image.NRGBA, back pxlib.RGBA) *image.NRGBA {
	if len(imgs) == 1 {
		return imgs[0]
	}
	w, h := 0, 0
	for _, im := range imgs {
		w = max(w, im.Bounds().Dx())
		h += im.Bounds().Dy()
	}
	out := image.NewNRGBA(image.Rect(0, 0, w, h))
	bc := toNRGBA(back)
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			out.SetNRGBA(x, y, bc)
		}
	}
	y := 0
	for _, im := range imgs {
		b := im.Bounds()
		for yy := 0; yy < b.Dy(); yy++ {
			for xx := 0; xx < b.Dx(); xx++ {
				out.SetNRGBA(xx, y+yy, im.NRGBAAt(b.Min.X+xx, b.Min.Y+yy))
			}
		}
		y += b.Dy()
	}
	return out
}

// spriteSheetImage は sprite.json 1 枚の全コマを並べた見本の画像とコマの数を返す。
// 色名は gameRoot の下の *.theme.json・paletteFile・palette から解く（pxlib.LegendColorsOf）。
func spriteSheetImage(gameRoot, spritePath string, back pxlib.RGBA, warn io.Writer) (*image.NRGBA, int, error) {
	doc, ok := pxlib.AsObject(pxlib.LoadJSON(spritePath))
	if !ok {
		return nil, 0, fmt.Errorf("読めない: %s", relTo(gameRoot, spritePath))
	}
	legend, unresolved := pxlib.LegendColorsOf(gameRoot, doc)
	if len(unresolved) > 0 {
		fmt.Fprintf(warn, "!! 解けない色（マゼンタで塗った）: %s\n", strings.Join(unresolved, " "))
	}
	frames := spriteFrames(doc)
	if len(frames) == 0 {
		return nil, 0, fmt.Errorf("見本にするコマが無い: %s", relTo(gameRoot, spritePath))
	}
	fw, fh := 0, 0
	runeFrames := make([][][]rune, len(frames))
	for i, rows := range frames {
		runeFrames[i] = make([][]rune, len(rows))
		for y, r := range rows {
			runeFrames[i][y] = []rune(r)
			if len(runeFrames[i][y]) > fw {
				fw = len(runeFrames[i][y])
			}
		}
		if len(rows) > fh {
			fh = len(rows)
		}
	}
	zoom := 2
	if max(fw, fh) <= zoomSmallSide {
		zoom = 4
	}
	cellW, cellH := fw+sheetGap+fw*zoom, fh*zoom
	cols := max(1, min(len(frames), sheetMaxWidth/(cellW+sheetGap)))
	nrows := (len(frames) + cols - 1) / cols
	img := image.NewNRGBA(image.Rect(0, 0, sheetGap+cols*(cellW+sheetGap), sheetGap+nrows*(cellH+sheetGap)))
	b := img.Bounds()
	for y := b.Min.Y; y < b.Max.Y; y++ {
		for x := b.Min.X; x < b.Max.X; x++ {
			img.SetNRGBA(x, y, toNRGBA(back))
		}
	}
	for i, rows := range runeFrames {
		ox, oy := sheetGap+(i%cols)*(cellW+sheetGap), sheetGap+(i/cols)*(cellH+sheetGap)
		for y, row := range rows {
			for x, ch := range row {
				if ch == '.' || ch == ' ' {
					continue
				}
				c, ok := legend[string(ch)]
				if !ok {
					c = missingColor
				}
				img.SetNRGBA(ox+x, oy+y, toNRGBA(c))
				for dy := 0; dy < zoom; dy++ {
					for dx := 0; dx < zoom; dx++ {
						img.SetNRGBA(ox+fw+sheetGap+x*zoom+dx, oy+y*zoom+dy, toNRGBA(c))
					}
				}
			}
		}
	}
	return img, len(frames), nil
}
