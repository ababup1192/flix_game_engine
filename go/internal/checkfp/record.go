package checkfp

import (
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
)

// Record は dir（flix.toml のある所）で最後に流した check の結果。
type Record struct {
	Dir  string `json:"dir"`
	Sig  string `json:"sig"`
	Code int    `json:"code"`
	// At は流した時刻（unix ナノ秒）。使い回した時も今に進める。
	At int64 `json:"at"`
	// Summary は描画した要約。空なら使い回しの時に全文から作れなかった物。
	Summary string `json:"summary"`
	// Source は流した所（manual: 手の check・同期の check／stop: hook-flix-work）。
	Source string `json:"source"`
	// Files は流した時の .flix の path → hash（差の数え方の基準）。
	Files map[string]string `json:"files"`
}

// ResultsDir は root の下の記録の置き場。
func ResultsDir(root string) string { return filepath.Join(root, "build", "check-nudge", "results") }

func key(root, dir string) string {
	rel, err := filepath.Rel(root, dir)
	if err != nil {
		rel = dir
	}
	sum := sha1.Sum([]byte(filepath.ToSlash(rel)))
	return hex.EncodeToString(sum[:8])
}

// RecordPath は dir の記録。同じ名前の .log が Stop の流した全文。
func RecordPath(root, dir string) string {
	return filepath.Join(ResultsDir(root), key(root, dir)+".json")
}

// LogPath は dir の記録に付く全文（Stop が流した物）。
func LogPath(root, dir string) string { return filepath.Join(ResultsDir(root), key(root, dir)+".log") }

// ReadRecord は dir の記録。無い・壊れていれば nil。
func ReadRecord(root, dir string) *Record {
	data, err := os.ReadFile(RecordPath(root, dir))
	if err != nil {
		return nil
	}
	var r Record
	if json.Unmarshal(data, &r) != nil || r.Sig == "" {
		return nil
	}
	return &r
}

// WriteRecord は記録を 1 度に書き換える（読まれて壊れた JSON にならないよう別名に書いて置き換える）。失敗は黙って捨てる。
func WriteRecord(root, dir string, r *Record) {
	d := ResultsDir(root)
	if os.MkdirAll(d, 0o755) != nil {
		return
	}
	data, err := json.Marshal(r)
	if err != nil {
		return
	}
	tmp, err := os.CreateTemp(d, "rec-*.tmp")
	if err != nil {
		return
	}
	_, werr := tmp.Write(data)
	tmp.Close()
	if werr != nil || os.Rename(tmp.Name(), RecordPath(root, dir)) != nil {
		os.Remove(tmp.Name())
	}
}
