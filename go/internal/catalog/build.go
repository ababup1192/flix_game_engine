package catalog

import (
	"bytes"
	_ "embed"
	"encoding/json"
	"fmt"
	"image/png"
	"io"
	"net/url"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

// PageFile はページの置き場。
const PageFile = "build/catalog/index.html"

//go:embed page.html
var pageHTML string

// Runner は JVM の要る作業（ゲームの根で流す）。
type Runner struct {
	Prebuild func() int               // run・render の前の作り置き
	Write    func() int               // 一覧の JSON を書く入口
	Render   func(shots []string) int // debug/<場面>.png を描く
}

// Build は JSON を書き、無いか古い場面の絵を描き、ページを作り、最後に Check を流す。
// only があれば、名前にその字を含む絵だけを描き直し、ほかは前の絵を使う。
func Build(out, errOut io.Writer, root string, run Runner, only string) (int, error) {
	// 作り置きは src を書き換えうるので、時刻を取る前に済ませる。
	if code := run.Prebuild(); code != 0 {
		return code, nil
	}
	if err := removePictures(root, fileName(only)); err != nil {
		return 1, err
	}
	// 一部だけを描く時も消す — ほかの絵は、前の元から描いた物のまま残る。
	if err := forgetInputs(root); err != nil {
		return 1, err
	}
	drawn, err := currentInputs(root)
	if err != nil {
		return 1, err
	}
	if err := os.Setenv("FGE_CATALOG_ONLY", fileName(only)); err != nil {
		return 1, err
	}
	started := time.Now()
	if code := run.Write(); code != 0 {
		// 塗る途中で止まった絵を残すと、次の check が通る。
		return code, removePictures(root, fileName(only))
	}
	file := filepath.Join(root, filepath.FromSlash(File))
	if info, err := os.Stat(file); err != nil {
		return 1, fmt.Errorf("書き出しは通ったが %s が無い（CatalogOut.write を呼んでいるか）", File)
	} else if info.ModTime().Before(started) {
		return 1, fmt.Errorf("書き出しは通ったが %s が書き直されていない（CatalogOut.write を呼んでいるか）", File)
	}
	// WhyNot: 書き終わりの時刻にしない — 組んでいる間に直した src が、この一覧より古く見える。
	if err := os.Chtimes(file, started, started); err != nil {
		return 1, err
	}
	if err := packClips(root); err != nil {
		return 1, err
	}
	if err := datePictures(root, started); err != nil {
		return 1, err
	}
	if made, err := countPictures(root, fileName(only)); err != nil {
		return 1, err
	} else if only != "" && made == 0 {
		return 1, fmt.Errorf("ID に「%s」を含む項目に、描く絵が無い（ID は bin/fge catalog find <名前> で引く）", only)
	}
	src, err := LoadSource(root)
	if err != nil {
		return 1, err
	}
	book, err := Load(root, src)
	if err != nil {
		return 1, err
	}
	latest, err := latestInput(root)
	if err != nil {
		return 1, err
	}
	var stale []string
	for _, s := range book.Screens {
		if info, err := os.Stat(shotPath(root, s.Shot)); (err != nil || latest.After(info.ModTime())) && !slices.Contains(stale, s.Shot) {
			stale = append(stale, s.Shot)
		}
	}
	rendered := 0
	if len(stale) > 0 {
		rendered = run.Render(stale)
	}
	if err := cutParts(root, book); err != nil {
		return 1, err
	}
	if err := writePage(out, root, book); err != nil {
		return 1, err
	}
	fmt.Fprintf(out, "[catalog] ページ: %s\n", PageFile)
	if only == "" && rendered == 0 {
		if err := drawn.stillSame(root).save(root); err != nil {
			return 1, err
		}
	}
	code, err := Check(out, errOut, root)
	if code == 0 && rendered != 0 {
		return rendered, err
	}
	return code, err
}

// compressPNG は画素を変えずに PNG を縮める。読めない絵はそのまま返す。
// 描き出しは速さのためにほとんど縮めず書く（4K で 1 枚 20 MB を超える）ので、並べたページが開きにくくなる。
func compressPNG(b []byte) []byte {
	img, err := png.Decode(bytes.NewReader(b))
	if err != nil {
		return b
	}
	var out bytes.Buffer
	if err := png.Encode(&out, img); err != nil || out.Len() >= len(b) {
		return b
	}
	return out.Bytes()
}

func shotPath(root, shot string) string { return filepath.Join(root, "debug", shot+".png") }

// latestInput は絵の元（src・assets・登録した Doc と schema）の一番新しい時刻。
func latestInput(root string) (time.Time, error) {
	docs, err := LoadDocs(root)
	if err != nil {
		return time.Time{}, err
	}
	_, latest, err := newest(root, []string{"src", "assets"}, docs)
	return latest, err
}

// copyImage は root からの道 from の PNG を縮めて、ページのフォルダの下の to へ写す。PNG でなければそのまま写す。
func copyImage(root, dir, from, to string) error {
	b, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(from)))
	if err != nil {
		return err
	}
	p := filepath.Join(dir, filepath.FromSlash(to))
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return err
	}
	return os.WriteFile(p, compressPNG(b), 0o644)
}

func writePage(out io.Writer, root string, book *Book) error {
	dir := filepath.Join(root, filepath.FromSlash(filepath.Dir(PageFile)))
	shots := filepath.Join(dir, "shots")
	// 消えた場面の絵を残さない。
	if err := os.RemoveAll(shots); err != nil {
		return err
	}
	if err := os.MkdirAll(shots, 0o755); err != nil {
		return err
	}
	latest, err := latestInput(root)
	if err != nil {
		return err
	}
	if err := copyPictures(root, dir, book); err != nil {
		return err
	}
	var old []string
	for i := range book.Screens {
		s := &book.Screens[i]
		info, err := os.Stat(shotPath(root, s.Shot))
		if err != nil {
			continue
		}
		if err := copyImage(root, dir, "debug/"+s.Shot+".png", "shots/"+s.Shot+".png"); err != nil {
			return err
		}
		s.Image = "shots/" + url.PathEscape(s.Shot) + ".png"
		if s.Old = latest.After(info.ModTime()); s.Old {
			old = append(old, s.Shot)
		}
	}
	if len(old) > 0 {
		fmt.Fprintf(out, "  ・絵が今のコードより古い場面: %s（bin/fge render %s の後にもう一度 build）\n", strings.Join(old, " "), strings.Join(old, " "))
	}
	data, err := json.Marshal(book)
	if err != nil {
		return err
	}
	// json.Marshal は < と > を \u003c の形にするので、script の中に置いても閉じない。
	html := strings.Replace(pageHTML, "/*DATA*/null", string(data), 1)
	return os.WriteFile(filepath.Join(root, filepath.FromSlash(PageFile)), []byte(html), 0o644)
}

// copyPictures は項目の絵をページの下へ写し、道をページから見た物に替える。まだ無い絵は空にする（止めるのは Check）。
func copyPictures(root, dir string, book *Book) error {
	if err := os.RemoveAll(filepath.Join(dir, "images")); err != nil {
		return err
	}
	done := map[string]string{}
	move := func(from string) (string, error) {
		if to, ok := done[from]; ok || from == "" {
			return to, nil
		}
		if _, err := os.Stat(filepath.Join(root, filepath.FromSlash(from))); err != nil {
			done[from] = ""
			return "", nil
		}
		done[from] = fmt.Sprintf("images/%d%s", len(done), path.Ext(from))
		return done[from], copyImage(root, dir, from, done[from])
	}
	return book.eachItem(func(it *Item) error {
		for i := range it.Pictures {
			p := &it.Pictures[i]
			var err error
			if p.Image, err = move(p.Image); err != nil {
				return err
			}
			if p.Still, err = move(p.Still); err != nil {
				return err
			}
		}
		return nil
	})
}
