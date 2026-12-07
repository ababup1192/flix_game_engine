package hooks

// 規約データ (bin/lint-rules/hooks.json) の読み込み。

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// RulesPath は規約データの置き場（リポジトリのルートからの相対）。
var RulesPath = filepath.Join("bin", "lint-rules", "hooks.json")

// MaxDaemons は常駐（bin/fge resident）の数の上限の決め方。
type MaxDaemons struct {
	GBPerDaemon *float64 `json:"gbPerDaemon"`
	Cap         *int     `json:"cap"`
	Fallback    *int     `json:"fallback"`
	EnvVar      *string  `json:"envVar"`
}

// FlixlintPin は make lint-flixlint と bin/fge refactor が使う flixlint の版と、その置き場。
type FlixlintPin struct {
	CacheDir        *string `json:"cacheDir"`
	FlixlintVersion *string `json:"flixlintVersion"`
	ShimJar         *string `json:"shimJar"`
	ShimSHA256      *string `json:"shimSha256"`
	ShimURL         *string `json:"shimUrl"`
	RepoURL         *string `json:"repoUrl"`
}

// FlixWork は作業の区切りの型検査（hook-flix-work）と、触った印（hook-flix-touch）の決め。
type FlixWork struct {
	CacheDir             *string  `json:"cacheDir"`
	StateHashLen         *int     `json:"stateHashLen"`
	PkgSearchDepth       *int     `json:"pkgSearchDepth"`
	CheckTimeoutSec      *float64 `json:"checkTimeoutSec"`
	GitTimeoutSec        *float64 `json:"gitTimeoutSec"`
	MarkerTTLSec         *float64 `json:"markerTtlSec"`
	ErrorBlockMaxLines   *int     `json:"errorBlockMaxLines"`
	TailLinesWhenNoBlock *int     `json:"tailLinesWhenNoBlock"`
	PatchFilePrefixes    []string `json:"patchFilePrefixes"`
	CommentOnlyPrefixes  []string `json:"commentOnlyPrefixes"`
	CommentMark          *string  `json:"commentMark"`
}

// legacyCheckd は flixWork・flixlint の節ができる前の hooks.json の checkd 節（欄の名前は同じ）。
type legacyCheckd struct {
	FlixWork
	Server FlixlintPin `json:"server"`
}

// ArtCheck は「この拡張子を書いたらこの検査」の 1 行。
type ArtCheck struct {
	Suffix string   `json:"suffix"`
	Sub    string   `json:"sub"`
	Args   []string `json:"args"`
	Prefix string   `json:"prefix"`
}

// ArtRemind は「絵を描く View を書いたら、セッションに 1 回だけ絵の決まりを指す」の設定。
// rules の drawing.md は絵の Doc にしか当たらないので、View の .flix からはこの 1 行が入口になる。
type ArtRemind struct {
	Suffix       string `json:"suffix"`
	Pattern      string `json:"pattern"`
	MinHits      int    `json:"minHits"`
	MarkerPrefix string `json:"markerPrefix"`
	Message      string `json:"message"`
}

// ArtEdit は絵に関わるファイルを書いた直後の検査。
type ArtEdit struct {
	Checks []ArtCheck `json:"checks"`
	Remind ArtRemind  `json:"remind"`
}

// AssetGuard は「ゲームの assets/ の素材へエージェントが直に書くのを止める」設定（hook-asset-guard）。
type AssetGuard struct {
	AssetsDir  string   `json:"assetsDir"`
	AtelierDir string   `json:"atelierDir"`
	Suffixes   []string `json:"suffixes"`
	Message    string   `json:"message"`
	// Bash の呼び出しで素材を書く形（BashWriteTargets が使う）。
	BashInPlace []string `json:"bashInPlace"`
	BashCopy    []string `json:"bashCopy"`
}

// ReadGuard は「大きな .flix の丸読みを止める」設定（hook-read-guard）。
type ReadGuard struct {
	Suffix      string   `json:"suffix"`
	MaxLines    int      `json:"maxLines"`
	CatCommands []string `json:"catCommands"`
	Message     string   `json:"message"`
	// ReadCommands は cat のほかに丸ごと画面へ出す道具（head・tail は -n が MaxLines を超える時・less・bat は常に）。
	ReadCommands []string `json:"readCommands"`
	// MaxRangeLines は sed -n 'A,Bp' の範囲がこの行数を超えると丸読みと同じとして止める（0 なら見ない）。
	MaxRangeLines int `json:"maxRangeLines"`
	// Docs は大きな文書（AGENTS*.md・docs/・agents-pack/guide/）の丸読みを止める設定（無ければ文書は見ない）。
	Docs *ReadGuardDocs `json:"docs"`
}

// ReadGuardDocs は文書の丸読みを止める設定。PathMarkers のどれかをパスに含む Suffix の文書が MaxLines 行を超える時に止める。
type ReadGuardDocs struct {
	Suffix      string   `json:"suffix"`
	MaxLines    int      `json:"maxLines"`
	PathMarkers []string `json:"pathMarkers"`
	Message     string   `json:"message"`
}

// matches はそのパスが止める対象の文書か。
func (d *ReadGuardDocs) matches(path string) bool {
	if d == nil || d.MaxLines <= 0 || !strings.HasSuffix(path, d.Suffix) {
		return false
	}
	slash := "/" + filepath.ToSlash(path)
	for _, m := range d.PathMarkers {
		if strings.Contains(slash, m) {
			return true
		}
	}
	return false
}

// Rules はフックが使う規約。すべて JSON から来る。
// AssetGuard・ReadGuard は LoadRules では必須にしない（古い hooks.json のゲームで
// ほかのフックまで止めないため）。欠けていれば各フックが読み直し先を探す（LoadGuardRules）。
type Rules struct {
	FlixWork FlixWork    `json:"flixWork"`
	Flixlint FlixlintPin `json:"flixlint"`
	// WhyNot: 古い checkd 節だけの hooks.json で止めない。bin/lint-rules はゲームへ sync-agents で配るので、fge-go より古い
	// hooks.json のゲームがあり、読めないとどのフックも止まる。
	Legacy     *legacyCheckd `json:"checkd"`
	ArtEdit    ArtEdit       `json:"artEdit"`
	AssetGuard *AssetGuard   `json:"assetGuard"`
	ReadGuard  *ReadGuard    `json:"readGuard"`
	// SearchNudge は hook-search-nudge の設定（searchnudge.go）。
	SearchNudge *SearchNudge `json:"searchNudge"`
	// StarterRead は雛形の丸読みを止める設定（starterread.go）。無い hooks.json では何もしない。
	StarterRead *StarterRead `json:"starterRead"`
	// MakePrint は make -p を止める設定（makeprint.go）。無い hooks.json では何もしない。
	MakePrint *MakePrint `json:"makePrint"`
	// ApiFirst は engine の .flix の読みを api の節で返す設定（apifirst.go）。無い hooks.json では何もしない。
	ApiFirst *ApiFirst `json:"apiFirst"`
	// ArtNudge は hook-art-nudge の設定（artnudge.go）。
	ArtNudge *ArtNudge `json:"artNudge"`
	// CheckNudge は hook-check-nudge の設定（checknudge.go）。無い hooks.json では何もしない。
	CheckNudge *CheckNudge `json:"checkNudge"`
}

// LoadRules は規約データを読む。
// WhyNot: 読めないときに既定値へ倒さないのは、規約ファイルを消しただけで
// 閾値が別物に化けたまま黙って走るため。
func LoadRules(root string) (*Rules, error) {
	path := filepath.Join(root, RulesPath)
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("規約ファイルを読めません: %v", err)
	}
	var r Rules
	if err := json.Unmarshal(data, &r); err != nil {
		return nil, fmt.Errorf("規約ファイルが JSON として壊れています (%s): %v", path, err)
	}
	if r.Legacy != nil {
		if r.FlixWork.CacheDir == nil {
			r.FlixWork = r.Legacy.FlixWork
		}
		if r.Flixlint.FlixlintVersion == nil && r.Legacy.Server.FlixlintVersion != nil && r.Legacy.CacheDir != nil {
			r.Flixlint = r.Legacy.Server
			dir := filepath.Join(*r.Legacy.CacheDir, "flixlint")
			r.Flixlint.CacheDir = &dir
		}
		r.Legacy = nil
	}
	fw, fl := r.FlixWork, r.Flixlint
	missing := ""
	switch {
	case fw.CacheDir == nil:
		missing = "flixWork.cacheDir"
	case fw.StateHashLen == nil:
		missing = "flixWork.stateHashLen"
	case fw.PkgSearchDepth == nil:
		missing = "flixWork.pkgSearchDepth"
	case fw.CheckTimeoutSec == nil:
		missing = "flixWork.checkTimeoutSec"
	case fw.GitTimeoutSec == nil:
		missing = "flixWork.gitTimeoutSec"
	case fw.MarkerTTLSec == nil:
		missing = "flixWork.markerTtlSec"
	case fw.ErrorBlockMaxLines == nil:
		missing = "flixWork.errorBlockMaxLines"
	case fw.TailLinesWhenNoBlock == nil:
		missing = "flixWork.tailLinesWhenNoBlock"
	case len(fw.PatchFilePrefixes) == 0:
		missing = "flixWork.patchFilePrefixes"
	case len(fw.CommentOnlyPrefixes) == 0:
		missing = "flixWork.commentOnlyPrefixes"
	case fw.CommentMark == nil:
		missing = "flixWork.commentMark"
	case fl.FlixlintVersion != nil && (fl.CacheDir == nil || fl.ShimJar == nil || fl.ShimSHA256 == nil || fl.ShimURL == nil || fl.RepoURL == nil):
		missing = "flixlint (cacheDir・shimJar・shimSha256・shimUrl・repoUrl)"
	case len(r.ArtEdit.Checks) == 0:
		missing = "artEdit.checks"
	case r.ArtEdit.Remind.Suffix == "" || r.ArtEdit.Remind.Pattern == "" ||
		r.ArtEdit.Remind.MinHits <= 0 || r.ArtEdit.Remind.MarkerPrefix == "" || r.ArtEdit.Remind.Message == "":
		missing = "artEdit.remind (suffix・pattern・minHits・markerPrefix・message)"
	}
	if missing != "" {
		return nil, fmt.Errorf("規約ファイルに %s がありません (%s)", missing, path)
	}
	for i, c := range r.ArtEdit.Checks {
		if c.Suffix == "" || c.Sub == "" {
			return nil, fmt.Errorf("artEdit.checks[%d] に suffix か sub がありません (%s)", i, path)
		}
	}
	return &r, nil
}
