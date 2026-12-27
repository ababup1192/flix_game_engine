package fontcatalog

import (
	"regexp"
	"strings"
	"testing"
)

func TestEveryEntryCanBeVerified(t *testing.T) {
	c := Load()
	hex40, hex64 := regexp.MustCompile(`^[0-9a-f]{40}$`), regexp.MustCompile(`^[0-9a-f]{64}$`)
	for _, e := range c.Fonts {
		files := e.Files
		if !e.Bundled || e.LicenseFile.Path != "" {
			files = append([]File{e.LicenseFile}, files...)
		}
		for _, f := range files {
			if f.Bytes <= 0 || !hex40.MatchString(f.GitSHA1) || !hex64.MatchString(f.SHA256) || e.License == "" {
				t.Errorf("%s %s: 照合の値かライセンスが欠けている", e.ID, f.Path)
			}
			if !e.Bundled && !strings.HasPrefix(c.URL(f), "https://raw.githubusercontent.com/google/fonts/"+c.Commit+"/ofl/") {
				t.Errorf("%s: URL が commit 固定でない: %s", f.Path, c.URL(f))
			}
		}
	}
}

// 同梱の書体は取りに行かないので、エンジンの中の書体とライセンス文がカタログの値と合うこと。
func TestBundledFilesMatchTheCatalog(t *testing.T) {
	env := Env{Engine: "../../..", Catalog: Load()}
	for _, e := range env.Catalog.Fonts {
		if !e.Bundled {
			continue
		}
		for _, f := range append([]File{e.LicenseFile}, e.Files...) {
			if _, err := env.load(e, f, false); err != nil {
				t.Errorf("%s: %v", e.ID, err)
			}
		}
	}
}

func TestSearchByMood(t *testing.T) {
	got := ids(Load().Search([]string{"ホラー"}))
	if got != "shippori-mincho" {
		t.Errorf("ホラー = %q", got)
	}
}

func TestSearchNeedsEveryWord(t *testing.T) {
	if got := ids(Load().Search([]string{"丸ゴシック", "ホラー"})); got != "" {
		t.Errorf("got %q", got)
	}
}

func TestFindIgnoresCase(t *testing.T) {
	if _, ok := Load().Find("PixelMplus10"); !ok {
		t.Error("PixelMplus10 が引けない")
	}
}

func ids(es []Entry) string {
	var out []string
	for _, e := range es {
		out = append(out, e.ID)
	}
	return strings.Join(out, ",")
}

func (c Catalog) mustFind(id string) Entry {
	e, ok := c.Find(id)
	if !ok {
		panic(id)
	}
	return e
}
