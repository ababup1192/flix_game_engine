package fontcatalog

import (
	"crypto/sha1"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"time"
)

var allowedHosts = map[string]bool{"raw.githubusercontent.com": true}

func checkURL(u *url.URL) error {
	if u.Scheme != "https" || !allowedHosts[u.Host] {
		return fmt.Errorf("取得先が決めた外です: %s://%s。次: 通信の設定（プロキシ）を確かめる", u.Scheme, u.Host)
	}
	return nil
}

func verify(body []byte, f File) error {
	if int64(len(body)) != f.Bytes {
		return fmt.Errorf("%s: 大きさがカタログと違います。次: もう一度打つ・続くなら人に知らせる", f.Path)
	}
	g := sha1.New()
	fmt.Fprintf(g, "blob %d\x00", len(body))
	g.Write(body)
	s := sha256.Sum256(body)
	if hex.EncodeToString(g.Sum(nil)) != f.GitSHA1 || hex.EncodeToString(s[:]) != f.SHA256 {
		return fmt.Errorf("%s: 中身がカタログと違います。次: もう一度打つ・続くなら人に知らせる", f.Path)
	}
	return nil
}

func (env Env) cachePath(f File) string {
	return filepath.Join(env.Home, "fonts", env.Catalog.Commit, filepath.FromSlash(f.Path))
}

// Cached は取りに行かずに使えるか。
func (env Env) Cached(e Entry, f File) bool {
	_, err := env.load(e, f, false)
	return err == nil
}

// load は f の中身を返す。download が false なら同梱と置き場だけを見る。
func (env Env) load(e Entry, f File, download bool) ([]byte, error) {
	if e.Bundled {
		var body []byte
		var err error
		if body, err = os.ReadFile(filepath.Join(env.Engine, filepath.FromSlash(f.Path))); err != nil {
			return nil, err
		}
		return body, verify(body, f)
	}
	cache := env.cachePath(f)
	if body, err := os.ReadFile(cache); err == nil && verify(body, f) == nil {
		return body, nil
	}
	if !download {
		return nil, fmt.Errorf("%s は手元にありません。bin/fge font plan で表を出し、人の許可を取ってから add --plan で取ります", f.Path)
	}
	body, err := env.download(f)
	if err != nil {
		return nil, err
	}
	// WhyNot: 置き場へ直に書かない — 途中で止まった物と照合に落ちた物を、次の回が使わないようにする。
	if err := os.MkdirAll(filepath.Dir(cache), 0o755); err != nil {
		return nil, err
	}
	tmp, err := os.CreateTemp(filepath.Dir(cache), "tmp-*")
	if err != nil {
		return nil, err
	}
	defer os.Remove(tmp.Name())
	_, werr := tmp.Write(body)
	if cerr := tmp.Close(); werr != nil || cerr != nil {
		return nil, fmt.Errorf("%s を置き場に書けません。次: $FGE_HOME の権限と空きを確かめる", f.Path)
	}
	return body, os.Rename(tmp.Name(), cache)
}

func (env Env) download(f File) ([]byte, error) {
	u, err := url.Parse(env.Catalog.URL(f))
	if err != nil {
		return nil, err
	}
	if err := checkURL(u); err != nil {
		return nil, err
	}
	client := &http.Client{Transport: env.Transport, Timeout: 5 * time.Minute,
		CheckRedirect: func(r *http.Request, via []*http.Request) error {
			if len(via) > 5 {
				return fmt.Errorf("転送が多すぎます")
			}
			return checkURL(r.URL)
		}}
	res, err := client.Get(u.String())
	if err != nil {
		return nil, fmt.Errorf("%s を取れません（通信が無ければ add の名前の形で手元の書体を選ぶ）: %w", f.Path, err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%s を取れません: HTTP %d。次: 時間を置いて打ち直すか、手元の書体を名前で add する", f.Path, res.StatusCode)
	}
	body, err := io.ReadAll(io.LimitReader(res.Body, f.Bytes+1))
	if err != nil {
		return nil, err
	}
	return body, verify(body, f)
}
