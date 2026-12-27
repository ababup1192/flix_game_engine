package catalog

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// inputsFile は、最後に全部を描いた時の、元のファイルの中身の指紋。
const inputsFile = "build/catalog-inputs.json"

// inputs はファイルの道から中身の指紋。
type inputs map[string]string

// readInputs は記録を読む。無いか読めなければ空（時刻だけで比べる）。
func readInputs(root string) inputs {
	var in inputs
	if b, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(inputsFile))); err != nil || json.Unmarshal(b, &in) != nil {
		return nil
	}
	return in
}

func forgetInputs(root string) error {
	return os.RemoveAll(filepath.Join(root, filepath.FromSlash(inputsFile)))
}

func (in inputs) save(root string) error {
	b, err := json.Marshal(in)
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(root, filepath.FromSlash(inputsFile)), b, 0o644)
}

// stillSame は、今も中身の変わっていない物だけ。描いている間に直した物は、どちらの中身で描いたか分からない。
func (in inputs) stillSame(root string) inputs {
	out := inputs{}
	for rel := range in {
		if in.isSame(root, rel) {
			out[rel] = in[rel]
		}
	}
	return out
}

// isSame は、rel の中身が記録した時と同じか。
//
// WhyNot: 時刻だけで古さを決めない。ブランチの切り替えや、直してから戻した時も、中身が同じなのに全部を描き直す事になる。
func (in inputs) isSame(root, rel string) bool {
	want, ok := in[rel]
	return ok && want == contentOf(root, rel)
}

func contentOf(root, rel string) string {
	f, err := os.Open(filepath.Join(root, filepath.FromSlash(rel)))
	if err != nil {
		return ""
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return ""
	}
	return fmt.Sprintf("%x", h.Sum(nil))
}

// currentInputs は今の元のファイルの指紋（動く説明にする flow も含む）。
func currentInputs(root string) (inputs, error) {
	docs, err := LoadDocs(root)
	if err != nil {
		return nil, err
	}
	in := inputs{}
	err = eachInput(root, []string{"src", "assets", "e2e"}, docs, func(rel string, _ time.Time) { in[rel] = contentOf(root, rel) })
	return in, err
}

// isSound は音の素材か。絵には出ない。
func isSound(name string) bool {
	switch strings.ToLower(filepath.Ext(name)) {
	case ".wav", ".ogg", ".mp3", ".flac":
		return true
	}
	return false
}
