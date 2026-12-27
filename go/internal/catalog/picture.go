package catalog

import (
	"bytes"
	"cmp"
	"crypto/sha256"
	"errors"
	"fmt"
	"image"
	"image/draw"
	"image/gif"
	_ "image/jpeg" // 絵のファイルは JPEG の事もある
	"image/png"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

// Picture は項目の絵 1 枚か、動く説明 1 本。Image と Still は、読んだ時はゲームの根からの道で、ページに書く時にページから見た道へ替える。
type Picture struct {
	Caption string `json:"caption,omitempty"`
	Image   string `json:"image,omitempty"`
	Still   string `json:"still,omitempty"` // 動く説明の、止まった絵
	From    string `json:"from"`            // 何から描いたか
	source  string // 動く説明にする flow の道
	whole   bool   // 画面の全部を写した物
}

// clipFps は動く説明の 1 秒のコマの数（GameCatalog.clipFps と同じ）。
const clipFps = 20

// maxClipBytes を超える動く説明は、ページが開きにくくなる。
const maxClipBytes = 6 << 20

// 絵の中で、一番多い色（動く説明なら最初のコマ）と違う画素の割合の下限。
const (
	minShown = 0.005
	minMoved = 0.004
	// 圧縮や火のゆらぎのわずかな差を、形や動きと数えないための、1 色の差の下限。
	minDifference = 24
)

// picture は絵 1 枚の道と、何から描いたかを引く。
func (b *Book) picture(ri rawItem, rp rawPicture, src *Source) Picture {
	p := Picture{Caption: rp.Caption, Image: PicturesDir + "/" + rp.File, whole: rp.Area == "whole"}
	switch rp.From {
	case "imageFile":
		p.Image, p.From = rp.Path, "絵のファイル"
	case "glbNode":
		p.From = rp.Path + " の node " + rp.Key
		b.checkNode(ri, rp, src)
	case "shot":
		p.From = "場面 " + rp.Key
	case "clip":
		p.From = "動く説明 " + rp.Key
		p.Image, p.Still, p.source = p.Image+".gif", p.Image+".png", rp.Path
	case "onScreen":
		p.Image, p.From = "", "画面の絵"
	case "model":
		p.From = "コードで作る立体"
	default:
		p.From = "コードで描く絵"
	}
	return p
}

type modelNodes struct {
	nodes  []glbNode
	err    error
	listed map[string]bool // 項目に出ている node
}

func (b *Book) checkNode(ri rawItem, rp rawPicture, src *Source) {
	m, ok := b.nodes[rp.Path]
	if !ok {
		m.listed = map[string]bool{}
		m.nodes, m.err = glbNodes(b.root, rp.Path)
		b.nodes[rp.Path] = m
	}
	switch file, line := b.callSite(src, "glbNode", rp.Path); {
	case m.err != nil:
		b.problem(file, line, "%s: %v", ri.ID, m.err)
	case !slices.Contains(namesOf(m.nodes), rp.Key):
		b.problem(file, line, "%s: %s に node %s が無い%s", ri.ID, rp.Path, rp.Key, nearHint(rp.Key, namesOf(m.nodes)))
	default:
		m.listed[rp.Key] = true
	}
}

// eachItem は全部の項目を、全体・セクションの順に渡す。
func (b *Book) eachItem(f func(*Item) error) error {
	for i := range b.Overview {
		if err := f(&b.Overview[i]); err != nil {
			return err
		}
	}
	for s := range b.Sections {
		for i := range b.Sections[s].Items {
			if err := f(&b.Sections[s].Items[i]); err != nil {
				return err
			}
		}
	}
	return nil
}

// crop は画面の絵（debug/<shot>.png）の area（絵の幅と高さを 1 とした [左, 上, 幅, 高さ]）を to へ切り出す指定。
type crop struct {
	shot, to string
	area     [4]float64
}

// areaOf は、枠の画面の中に出ている所の広さ（画面全体を 1 とする）。
func areaOf(r [4]float64) float64 {
	return max(0, min(1, r[0]+r[2])-max(0, r[0])) * max(0, min(1, r[1]+r[3])-max(0, r[1]))
}

// addPartPictures は onScreen の絵に、その部品が出ている最初の画面の、一番大きい枠を割り当てる。
func (b *Book) addPartPictures(src *Source) {
	largest := func(x, y [4]float64) int { return cmp.Compare(areaOf(x), areaOf(y)) }
	_ = b.eachItem(func(it *Item) error {
		for i := range it.Pictures {
			p := &it.Pictures[i]
			if p.From != "画面の絵" {
				continue
			}
			for _, s := range b.Screens {
				at := slices.IndexFunc(s.Parts, func(part Part) bool { return part.ID == it.ID })
				if at < 0 || len(s.Parts[at].Rects) == 0 {
					continue
				}
				area := slices.MaxFunc(s.Parts[at].Rects, largest)
				if areaOf(area) == 0 {
					continue
				}
				p.From = s.ID
				p.Image = fmt.Sprintf("%s/%s-%d.png", PicturesDir, fileName(it.ID), i)
				b.crops = append(b.crops, crop{s.Shot, p.Image, area})
				break
			}
			if p.Image == "" {
				file, line := b.placeOf(it, src)
				b.problem(file, line, "%s（%s）の絵は onScreen だが、どの画面にも出ていない（出ている場面を screens に足すか、drawing・shotPart で描く）", it.ID, it.Name)
			}
		}
		return nil
	})
}

func (b *Book) placeOf(it *Item, src *Source) (string, int) {
	title, _, _ := strings.Cut(it.ID, "/")
	if from := src.entryOf(title); from != nil {
		return from.place(caseOf(title, it.ID))
	}
	return File, 0
}

// cutParts は画面の部品の絵を、まわりを少し付けて切り出す。時刻は元の画面の絵にそろえる（古い画面から切り出した物を、古いと数えるため）。
func cutParts(root string, book *Book) error {
	screens := map[string]image.Image{}
	for _, c := range book.crops {
		to := filepath.Join(root, filepath.FromSlash(c.to))
		if err := os.RemoveAll(to); err != nil {
			return err
		}
		img, ok := screens[c.shot]
		if !ok {
			img, _ = decodeFile(shotPath(root, c.shot))
			screens[c.shot] = img
		}
		if img == nil {
			continue
		}
		size := img.Bounds()
		w, h := float64(size.Dx()), float64(size.Dy())
		margin := 8 + 0.06*min(c.area[2]*w, c.area[3]*h)
		area := image.Rect(int(c.area[0]*w-margin), int(c.area[1]*h-margin), int((c.area[0]+c.area[2])*w+margin), int((c.area[1]+c.area[3])*h+margin)).Add(size.Min).Intersect(size)
		if area.Empty() {
			continue
		}
		part := image.NewNRGBA(image.Rect(0, 0, area.Dx(), area.Dy()))
		draw.Draw(part, part.Rect, img, area.Min, draw.Src)
		if err := writePNG(to, part); err != nil {
			return err
		}
		if info, err := os.Stat(shotPath(root, c.shot)); err != nil {
			return err
		} else if err := os.Chtimes(to, info.ModTime(), info.ModTime()); err != nil {
			return err
		}
	}
	return nil
}

func decodeFile(name string) (image.Image, error) {
	b, err := os.ReadFile(name)
	if err != nil {
		return nil, err
	}
	img, _, err := image.Decode(bytes.NewReader(b))
	return img, err
}

func writePNG(name string, img image.Image) error {
	var b bytes.Buffer
	if err := png.Encode(&b, img); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(name), 0o755); err != nil {
		return err
	}
	return os.WriteFile(name, b.Bytes(), 0o644)
}

func toNRGBA(img image.Image) *image.NRGBA {
	size := img.Bounds()
	out := image.NewNRGBA(image.Rect(0, 0, size.Dx(), size.Dy()))
	draw.Draw(out, out.Rect, img, size.Min, draw.Src)
	return out
}

// fileName は項目の ID を、どの OS でもファイルの名前にできる字にした物（GameCatalog.fileName と同じ）。
func fileName(id string) string {
	return strings.Map(func(c rune) rune {
		if strings.ContainsRune(`/\:*?"<>|`, c) {
			return '_'
		}
		return c
	}, id)
}

// removePictures は、名前に only を含む絵を消す。
// WhyNot: 前の絵に上書きさせるだけにしない — 描けなかった項目に前の絵が残り、描けたように見える。
func removePictures(root, only string) error {
	dir := filepath.Join(root, filepath.FromSlash(PicturesDir))
	entries, err := os.ReadDir(dir)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	for _, e := range entries {
		if strings.Contains(e.Name(), only) {
			if err := os.RemoveAll(filepath.Join(dir, e.Name())); err != nil {
				return err
			}
		}
	}
	return nil
}

// countPictures は、名前に only を含む絵の数。
func countPictures(root, only string) (int, error) {
	entries, err := os.ReadDir(filepath.Join(root, filepath.FromSlash(PicturesDir)))
	if errors.Is(err, os.ErrNotExist) {
		return 0, nil
	}
	n := 0
	for _, e := range entries {
		if strings.Contains(e.Name(), only) {
			n++
		}
	}
	return n, err
}

// packClips はコマのフォルダを、同じ名前の .gif と、真ん中のコマの .png にする。
func packClips(root string) error {
	dir := filepath.Join(root, filepath.FromSlash(PicturesDir))
	entries, err := os.ReadDir(dir)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		from := filepath.Join(dir, e.Name())
		names, err := os.ReadDir(from)
		if err != nil {
			return err
		}
		var frames []*image.NRGBA
		for _, n := range names {
			if path.Ext(n.Name()) != ".png" {
				continue
			}
			img, err := decodeFile(filepath.Join(from, n.Name()))
			if err != nil {
				return fmt.Errorf("%s/%s: %w", from, n.Name(), err)
			}
			frames = append(frames, toNRGBA(img))
		}
		if len(frames) == 0 {
			continue
		}
		var b bytes.Buffer
		if err := writeGIF(&b, frames, 100/clipFps); err != nil {
			return fmt.Errorf("%s: %w", from, err)
		}
		if err := os.WriteFile(from+".gif", b.Bytes(), 0o644); err != nil {
			return err
		}
		if err := writePNG(from+".png", frames[len(frames)/2]); err != nil {
			return err
		}
		if err := os.RemoveAll(from); err != nil {
			return err
		}
	}
	return nil
}

// datePictures は、started の後に描いた絵の時刻を started にする。描いている間に直した src が、その絵より古く見えないため。
func datePictures(root string, started time.Time) error {
	dir := filepath.Join(root, filepath.FromSlash(PicturesDir))
	entries, err := os.ReadDir(dir)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	for _, e := range entries {
		info, err := e.Info()
		if err != nil {
			return err
		}
		if info.ModTime().After(started) {
			if err := os.Chtimes(filepath.Join(dir, e.Name()), started, started); err != nil {
				return err
			}
		}
	}
	return nil
}

// isOldPicture は、絵が元（latest は src・assets・Doc の一番新しい時刻）より古いか。
func (b *Book) isOldPicture(p Picture, latest time.Time) bool {
	if !strings.HasPrefix(p.Image, PicturesDir+"/") {
		return false // 絵のファイルは、それ自身が元
	}
	info, err := os.Stat(filepath.Join(b.root, filepath.FromSlash(p.Image)))
	if err != nil {
		return false // 無い絵は別に止める
	}
	if p.source != "" {
		if flow, err := os.Stat(filepath.Join(b.root, filepath.FromSlash(p.source))); err == nil && flow.ModTime().After(latest) && !readInputs(b.root).isSame(b.root, p.source) {
			latest = flow.ModTime()
		}
	}
	return latest.After(info.ModTime())
}

// checkPictures は、無い絵・古い絵・何も写っていない絵・動かない動く説明・同じセクションの別の項目と同じ絵を直す所に足す。
func (b *Book) checkPictures(src *Source) {
	first := map[string]string{}  // セクションの題 + 絵の中身 → 項目の ID
	byName := map[string]string{} // 小文字にした絵の道 → 項目の ID
	latest, err := latestInput(b.root)
	if err != nil {
		b.problem(File, 0, "絵の元の時刻を読めない: %v", err)
	}
	var old []string
	_ = b.eachItem(func(it *Item) error {
		file, line := b.placeOf(it, src)
		add := func(format string, args ...any) {
			b.problem(file, line, "%s（%s）の"+format, append([]any{it.ID, it.Name}, args...)...)
		}
		if len(it.Pictures) == 0 {
			add("絵が無い")
		}
		for i, p := range it.Pictures {
			if p.Image == "" {
				continue // addPartPictures が止めている
			}
			if i > 0 && strings.TrimSpace(p.Caption) == "" {
				add("%d 枚目の絵に見出しが無い", i+1)
			}
			// WhyNot: 大文字と小文字を分けない — macOS と Windows では同じファイルになり、後の絵が前の絵を消す。
			if name := strings.ToLower(p.Image); strings.HasPrefix(p.Image, PicturesDir+"/") {
				if other := byName[name]; other != "" {
					add("絵のファイルの名前が %s と重なる（どちらかの名前を変える）", other)
				}
				byName[name] = it.ID
			}
			if b.isOldPicture(p, latest) && !slices.Contains(old, it.ID) {
				old = append(old, it.ID)
			}
			data, err := os.ReadFile(filepath.Join(b.root, filepath.FromSlash(p.Image)))
			if err != nil {
				add("絵 %s が無い（%s。描けなかった理由は build の出力に出る）", p.Image, p.From)
				continue
			}
			if why := pictureProblem(data, p.Still != ""); why != "" {
				add("絵 %s は%s（%s）", p.Image, why, p.From)
			}
			title, _, _ := strings.Cut(it.ID, "/")
			// 全体の説明は 1 つずつ読む物で、絵で見分ける一覧ではない。
			if i > 0 || title == "全体" {
				continue
			}
			key := fmt.Sprintf("%s %x", title, sha256.Sum256(data))
			if other := first[key]; other != "" {
				add("絵が %s と同じ（一覧で見分けられない）", other)
			} else {
				first[key] = it.ID
			}
		}
		return nil
	})
	if len(old) > 0 {
		b.problem("絵:", 0, "%d 個の項目の絵が、今のソースより古い: %s（語を付けない %s で描き直す）", len(old), firstFew(old), "bin/fge catalog build")
	}
}

func firstFew(ids []string) string {
	if len(ids) <= 5 {
		return strings.Join(ids, " ")
	}
	return strings.Join(ids[:5], " ") + " ほか"
}

// pictureProblem は、絵として役に立たない理由の 1 句。良ければ空。
func pictureProblem(data []byte, moving bool) string {
	if !moving {
		img, _, err := image.Decode(bytes.NewReader(data))
		if err != nil {
			return "読めない"
		}
		if shownShare(toNRGBA(img)) < minShown {
			return "ほとんど 1 色で、何も写っていない"
		}
		return ""
	}
	g, err := gif.DecodeAll(bytes.NewReader(data))
	switch {
	case err != nil:
		return "読めない"
	case len(data) > maxClipBytes:
		return fmt.Sprintf("%.1f MB あって重い（短くするか、clipPart で要る所だけにする）", float64(len(data))/(1<<20))
	case movedShare(g) < minMoved:
		return "ほとんど動かない（動きの起きる長さにするか、clipPart で動く所だけにする）"
	}
	return ""
}

func differs(a, b []uint8) bool {
	for c := range 3 {
		if d := int(a[c]) - int(b[c]); d > minDifference || d < -minDifference {
			return true
		}
	}
	return false
}

// shownShare は、一番多い色と違う画素の割合。
func shownShare(img *image.NRGBA) float64 {
	count := map[int]int{}
	back, most := []uint8{0, 0, 0}, 0
	for i := 0; i+3 < len(img.Pix); i += 4 {
		k := keyOf(img.Pix[i], img.Pix[i+1], img.Pix[i+2])
		if count[k]++; count[k] > most {
			most, back = count[k], img.Pix[i:i+3]
		}
	}
	n := 0
	for i := 0; i+3 < len(img.Pix); i += 4 {
		if img.Pix[i+3] > 0 && differs(img.Pix[i:i+3], back) {
			n++
		}
	}
	return float64(n) / float64(max(1, len(img.Pix)/4))
}

// movedShare は、最初のコマから一番変わったコマの、変わった画素の割合。
func movedShare(g *gif.GIF) float64 {
	screen := image.NewNRGBA(image.Rect(0, 0, g.Config.Width, g.Config.Height))
	var start []uint8
	most := 0
	for _, f := range g.Image {
		draw.Draw(screen, f.Rect, f, f.Rect.Min, draw.Over)
		if start == nil {
			start = slices.Clone(screen.Pix)
			continue
		}
		n := 0
		for i := 0; i+3 < len(start); i += 4 {
			if differs(screen.Pix[i:i+3], start[i:i+3]) {
				n++
			}
		}
		most = max(most, n)
	}
	return float64(most) / float64(max(1, len(start)/4))
}
