// Package checkfp は、型検査（bin/flix check）の入力の fingerprint と、検査の結果の記録を持つ。
//
// 手の check（launcher）・同期の check（hook-check-nudge）・Stop の検査（hook-flix-work）が同じ記録を読み書きし、
// 入力が同じなら java を起こさず前の結果を返す。標準ライブラリだけで書く（hooks と launcher の両方から読むため）。
//
// WhyNot: .flix の中身の hash を取るのは、mtime だけだと同じ中身への置換（python・sed）が変化に数えられるため。
// WhyNot: lib/ は中身の hash を取らず path・size・mtime だけを見る。fpkg・jar は大きく、版の番号が同じまま
// 入れ替わった時（手元の engine を差し替えて試す）に気づければ足りる。
// WhyNot: lib/cache は辿らない。共有の Maven の置き場への symlink で、他のゲームの取得で sig が変わるため。
package checkfp

import (
	"crypto/sha1"
	"encoding/hex"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
)

// Entry は .flix 1 本の指紋。
type Entry struct {
	Mtime int64  `json:"mtime"`
	Size  int64  `json:"size"`
	Hash  string `json:"hash"`
	// Link は symlink の指す先（層の検査用フォルダ）。実体の中身を見て Hash に入れる。
	Link string `json:"link,omitempty"`
}

// FP は dir から見た相対パス（/ 区切り）→ 指紋。flix.toml も含む。
type FP map[string]Entry

// skipDir は歩かない dir の名前。lib は Sig が別に見る（fpkg・jar の stat）。
func skipDir(name string, top bool) bool {
	return top && (name == "build" || name == "lib") || name == "node_modules" || strings.HasPrefix(name, ".")
}

// Scan は dir の下の *.flix と flix.toml の指紋を取る。prev を渡すと mtime・size が同じ物の hash を使い回す。
// 別の flix.toml を持つ子 dir は入れない（そのパッケージの物）。
func Scan(dir string, prev FP) FP {
	out := FP{}
	_ = filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if d.IsDir() {
			if path == dir {
				return nil
			}
			if skipDir(d.Name(), filepath.Dir(path) == dir) {
				return filepath.SkipDir
			}
			if _, err := os.Stat(filepath.Join(path, "flix.toml")); err == nil {
				return filepath.SkipDir
			}
			return nil
		}
		name := d.Name()
		if !strings.HasSuffix(name, ".flix") && !(name == "flix.toml" && filepath.Dir(path) == dir) {
			return nil
		}
		rel, err := filepath.Rel(dir, path)
		if err != nil {
			return nil
		}
		rel = filepath.ToSlash(rel)
		e := Entry{}
		if d.Type()&fs.ModeSymlink != 0 {
			e.Link, _ = os.Readlink(path)
		}
		info, err := os.Stat(path) // symlink は先の中身を見る
		if err != nil || info.IsDir() {
			return nil
		}
		e.Mtime, e.Size = info.ModTime().UnixNano(), info.Size()
		if p, ok := prev[rel]; ok && p.Mtime == e.Mtime && p.Size == e.Size && p.Link == e.Link && p.Hash != "" {
			e.Hash = p.Hash
		} else {
			data, err := os.ReadFile(path)
			if err != nil {
				return nil
			}
			sum := sha1.Sum(data)
			e.Hash = hex.EncodeToString(sum[:8])
		}
		out[rel] = e
		return nil
	})
	return out
}

// Diff は a と b で中身が違う・片方にしか無い path（昇順）。
func (a FP) Diff(b FP) []string {
	var out []string
	for p, e := range a {
		if o, ok := b[p]; !ok || o.Hash != e.Hash || o.Link != e.Link {
			out = append(out, p)
		}
	}
	for p := range b {
		if _, ok := a[p]; !ok {
			out = append(out, p)
		}
	}
	sort.Strings(out)
	return out
}

// Hashes は記録へ書く path → hash（Diff の相手にできる形）。
func (a FP) Hashes() map[string]string {
	m := make(map[string]string, len(a))
	for p, e := range a {
		m[p] = e.Hash
	}
	return m
}

// FromHashes は記録の path → hash から Diff の相手を作る。
func FromHashes(m map[string]string) FP {
	fp := make(FP, len(m))
	for p, h := range m {
		fp[p] = Entry{Hash: h}
	}
	return fp
}

// Sig は結果を使い回してよいかの鍵。fp（Scan の結果）に、lib/ の path・size・mtime、
// その検査が使う bin/flix の隣の flix.jar の size・mtime を足して 1 つにする。
func Sig(dir string, fp FP, binPath string) string {
	h := sha1.New()
	paths := make([]string, 0, len(fp))
	for p := range fp {
		paths = append(paths, p)
	}
	sort.Strings(paths)
	for _, p := range paths {
		e := fp[p]
		w(h, "f", p, e.Hash, e.Link)
	}
	libDir := filepath.Join(dir, "lib")
	_ = filepath.WalkDir(libDir, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		rel, _ := filepath.Rel(libDir, path)
		if rel == "cache" {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if d.IsDir() {
			return nil
		}
		info, err := d.Info()
		if err != nil {
			return nil
		}
		w(h, "l", filepath.ToSlash(rel), strconv.FormatInt(info.Size(), 10), strconv.FormatInt(info.ModTime().UnixNano(), 10))
		return nil
	})
	if binPath != "" {
		w(h, "b", binPath)
		if info, err := os.Stat(filepath.Join(filepath.Dir(binPath), "flix.jar")); err == nil {
			w(h, "j", strconv.FormatInt(info.Size(), 10), strconv.FormatInt(info.ModTime().UnixNano(), 10))
		}
	}
	return hex.EncodeToString(h.Sum(nil))
}

func w(h interface{ Write([]byte) (int, error) }, parts ...string) {
	for _, p := range parts {
		h.Write([]byte(p))
		h.Write([]byte{0})
	}
}
