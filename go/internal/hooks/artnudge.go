package hooks

// hook-art-nudge (PostToolUse・Write / Edit / MultiEdit / Bash) — sprite.json の束が変わった直後に、
// 次の 1 手（rounds snap で見本を作る・r1 を批評させる）を名指しする。
//
// 単位は「生成スクリプト 1 本（か 1 回の Write|Edit）が変えた sprite.json の束」。束の名前は機械で決める:
// Bash は command の最初の `python3 <path>.py` の basename、取れなければ変わった sprite.json が 1 枚ならそのファイル名・
// 複数なら置き場のフォルダ名。Write|Edit は sprite.json のファイル名。束の中身は「その名前でこれまでに変わった
// sprite.json の和」で減らさない（r1 も r2 も同じ集合を 1 枚のシートに並べるため）。
//
// 状態と log は <根>/build/art-nudge/{state.json,log}。セッションが変わった（payload の session_id が状態と違う）最初の走りは
// 指紋を取るだけで知らせない（テンプレが持つ描いていない絵に出さないため）。知らせは止めない（いつも 0・additionalContext）。
//
// WhyNot: 担当ごとに数えず根ごとに 1 つの状態にするのは、絵の担当が描いた直後に主担当へも同じ知らせが出る 2 通を避けるため。
// 描いていない側に出ることがあるが、文に束の名前と周が入るので害は小さい。
// WhyNot: cache（ユーザーのホーム）に置かず根の build/ に置くのは、ゲームごとに分かれ、ゲームを消せば一緒に消え、掃除の手間が要らないため。
// WhyNot: r2 以降は黙るのは、rounds の止まり方（askAt・maxRounds）に逆らわないため。
// WhyNot: 周の数を rounds.json から読まずに debug/history の r<N>.png を数えるのは、周を積む唯一の道が rounds snap で、
// 数え方を rounds と同じ（r1.png から連番）にするため。historyDir だけは rounds.json の値を読む（置き場を 2 か所に書かない）。

import (
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
)

// ArtNudge は hook-art-nudge の設定（bin/lint-rules/hooks.json の artNudge）。
type ArtNudge struct {
	// Dirs は見張る置き場（根からの相対）、Suffix は見張るファイルの末尾。
	Dirs   []string `json:"dirs"`
	Suffix string   `json:"suffix"`
	// StateDir は state.json と log を置く所（根からの相対）。
	StateDir string `json:"stateDir"`
	// ThrottleSec は同じ束に知らせる最短の間隔（最初の 1 回は必ず出す）。
	ThrottleSec int `json:"throttleSec"`
	// LogMaxBytes を超えたら log の先頭を捨てる。
	LogMaxBytes int `json:"logMaxBytes"`
	// ScriptPattern は Bash の command から生成スクリプト（.py）を取る正規表現（1 つ目の括弧がパス）。
	ScriptPattern string `json:"scriptPattern"`
	// FallbackHistoryDir は根の rounds.json が読めない時の周の置き場。
	FallbackHistoryDir string `json:"fallbackHistoryDir"`
	// Messages は周に合わせた文。{name} {count} {files} {script} {round} を置き換える。
	Messages ArtNudgeMessages `json:"messages"`
}

// ArtNudgeMessages は周ごとの文。r2 以降は黙るので文が無い。
type ArtNudgeMessages struct {
	// First は周がまだ無い時（r1 の前）。
	First string `json:"first"`
	// NoCritic は r1 を積んだのに批評が無い時（束ごとに 1 回）。
	NoCritic string `json:"noCritic"`
	// AfterCritic は r1 が批評済みの時（r2 は BLOCKING を直してから）。
	AfterCritic string `json:"afterCritic"`
	// Renew は束の中身の半分以上が前と入れ替わった時に足す 1 行。
	Renew string `json:"renew"`
}

type artFile struct {
	Mtime int64  `json:"mtime"`
	Size  int64  `json:"size"`
	Hash  string `json:"hash"`
}

type artBundle struct {
	Files        []string `json:"files"`
	LastAt       int64    `json:"lastAt"`
	Count        int      `json:"count"`
	NoCriticSaid bool     `json:"noCriticSaid"`
	AfterSaid    bool     `json:"afterSaid"`
}

type artState struct {
	SessionID string                `json:"sessionId"`
	Files     map[string]artFile    `json:"files"`
	Bundles   map[string]*artBundle `json:"bundles"`
}

// artNudgeNow はテストが時刻を差し替える口。
var artNudgeNow = time.Now

// RunArtNudge は sprite.json の束が変わった呼び出しの後に、周に合わせた知らせを返す。いつも 0（止めない）。
func RunArtNudge(out io.Writer, root, fallback string, in io.Reader) int {
	payload, ok := ReadPayload(in)
	if !ok {
		return 0
	}
	r := LoadGuardRules(root, fallback, func(r *Rules) bool { return r.ArtNudge != nil && r.ArtNudge.Suffix != "" && len(r.ArtNudge.Dirs) > 0 })
	if r == nil {
		return 0
	}
	return artNudge(out, root, fallback, r.ArtNudge, payload)
}

// artNudge は RunArtNudge の本体（規約を引数で受ける）。
func artNudge(out io.Writer, root, fallback string, g *ArtNudge, payload Payload) int {
	switch payload.str("tool_name") {
	case "", "Write", "Edit", "MultiEdit", "Bash":
	default:
		return 0
	}
	stateDir := filepath.Join(root, filepath.FromSlash(g.StateDir))
	st := loadArtState(filepath.Join(stateDir, "state.json"))
	now := artNudgeNow()
	session := payload.SessionID()
	changed, current := scanSprites(root, g, st.Files)

	if st.Files == nil || st.SessionID != session {
		// セッションの始まり: 指紋だけ取る。束の集合は引き継ぐが、知らせた時刻は捨てて間引きを数え直す。
		for _, b := range st.Bundles {
			b.LastAt, b.Count, b.NoCriticSaid, b.AfterSaid = 0, 0, false, false
		}
		st.SessionID, st.Files = session, current
		saveArtState(stateDir, st)
		appendArtLog(stateDir, g, now, payload, "", 0, "baseline")
		return 0
	}
	st.Files = current
	if len(changed) == 0 {
		saveArtState(stateDir, st)
		return 0
	}

	name, script := artBundleName(payload, g, changed)
	if st.Bundles == nil {
		st.Bundles = map[string]*artBundle{}
	}
	b := st.Bundles[name]
	if b == nil {
		b = &artBundle{}
		st.Bundles[name] = b
	}
	before := map[string]bool{}
	for _, f := range b.Files {
		before[f] = true
	}
	added := 0
	for _, f := range changed {
		if !before[f] {
			b.Files = append(b.Files, f)
			added++
		}
	}
	sort.Strings(b.Files)
	renewed := len(before) > 0 && added*2 >= len(before)
	if script == "" && len(b.Files) > 0 {
		script = b.Files[0]
	}

	hist := filepath.Join(root, filepath.FromSlash(historyDirOf(root, fallback, g)), name)
	rounds := countRounds(hist)
	kind := ""
	due := b.Count == 0 || now.Unix()-b.LastAt >= int64(g.ThrottleSec)
	switch {
	case rounds == 0 && due:
		kind = "first"
	case rounds >= 1 && !isFile(filepath.Join(hist, "r1.critic.md")) && !b.NoCriticSaid:
		kind = "noCritic"
		b.NoCriticSaid = true
	case rounds == 1 && isFile(filepath.Join(hist, "r1.critic.md")) && !b.AfterSaid:
		kind = "afterCritic"
		b.AfterSaid = true
	}
	if kind == "" {
		saveArtState(stateDir, st)
		return 0
	}
	if kind == "first" { // 批評なし・批評後の知らせは束ごとに 1 回の別の数え方で、間引きの時計を進めない
		b.Count++
		b.LastAt = now.Unix()
	}
	saveArtState(stateDir, st)

	msg := map[string]string{"first": g.Messages.First, "noCritic": g.Messages.NoCritic, "afterCritic": g.Messages.AfterCritic}[kind]
	if msg == "" {
		return 0
	}
	if renewed && g.Messages.Renew != "" {
		msg += g.Messages.Renew
	}
	msg = strings.NewReplacer(
		"{name}", name,
		"{count}", fmt.Sprint(len(b.Files)),
		"{files}", strings.Join(b.Files, " "),
		"{script}", script,
		"{round}", fmt.Sprint(rounds),
	).Replace(msg)
	appendArtLog(stateDir, g, now, payload, name, rounds, kind)
	js, _ := json.Marshal(map[string]any{"hookSpecificOutput": map[string]any{
		"hookEventName": "PostToolUse", "additionalContext": msg}})
	fmt.Fprintln(out, string(js))
	return 0
}

// scanSprites は見張る置き場の sprite.json の指紋を取り、前の指紋と違う（無かった）物を返す。
// 変わっていない物は mtime と大きさが同じなら中身を読まずに前の指紋を使う。
func scanSprites(root string, g *ArtNudge, prev map[string]artFile) (changed []string, current map[string]artFile) {
	current = map[string]artFile{}
	for _, dir := range g.Dirs {
		filepath.WalkDir(filepath.Join(root, filepath.FromSlash(dir)), func(path string, d fs.DirEntry, err error) error {
			if err != nil || d.IsDir() || !strings.HasSuffix(path, g.Suffix) {
				return nil
			}
			info, err := d.Info()
			if err != nil {
				return nil
			}
			rel, err := filepath.Rel(root, path)
			if err != nil {
				return nil
			}
			rel = filepath.ToSlash(rel)
			f := artFile{Mtime: info.ModTime().UnixNano(), Size: info.Size()}
			if p, ok := prev[rel]; ok && p.Mtime == f.Mtime && p.Size == f.Size {
				current[rel] = p
				return nil
			}
			data, err := os.ReadFile(path)
			if err != nil {
				return nil
			}
			sum := sha1.Sum(data)
			f.Hash = hex.EncodeToString(sum[:8])
			current[rel] = f
			if p, ok := prev[rel]; !ok || p.Hash != f.Hash {
				changed = append(changed, rel)
			}
			return nil
		})
	}
	sort.Strings(changed)
	return changed, current
}

// artBundleName は束の名前と台本（生成スクリプト。無ければ空）を決める。
func artBundleName(p Payload, g *ArtNudge, changed []string) (name, script string) {
	ti := p.sub("tool_input")
	if cmd := ti.str("command"); cmd != "" && g.ScriptPattern != "" {
		if re, err := regexp.Compile(g.ScriptPattern); err == nil {
			if m := re.FindStringSubmatch(cmd); m != nil {
				base := filepath.Base(m[1])
				return strings.TrimSuffix(base, filepath.Ext(base)), m[1]
			}
		}
	}
	if fp := ti.str("file_path"); strings.HasSuffix(fp, g.Suffix) {
		return strings.TrimSuffix(filepath.Base(fp), g.Suffix), ""
	}
	if len(changed) == 1 {
		return strings.TrimSuffix(filepath.Base(changed[0]), g.Suffix), ""
	}
	return filepath.Base(filepath.Dir(changed[0])), ""
}

// historyDirOf は rounds の周を積む置き場（根の rounds.json の historyDir。読めなければ fallback の根・設定の既定）。
func historyDirOf(root, fallback string, g *ArtNudge) string {
	for _, dir := range []string{root, fallback} {
		if dir == "" {
			continue
		}
		data, err := os.ReadFile(filepath.Join(dir, "bin", "lint-rules", "rounds.json"))
		if err != nil {
			continue
		}
		var f struct {
			HistoryDir string `json:"historyDir"`
		}
		if json.Unmarshal(data, &f) == nil && f.HistoryDir != "" {
			return f.HistoryDir
		}
	}
	return g.FallbackHistoryDir
}

// countRounds は hist に r1.png から連番で積まれた周の数。
func countRounds(hist string) int {
	n := 0
	for isFile(filepath.Join(hist, fmt.Sprintf("r%d.png", n+1))) {
		n++
	}
	return n
}

func loadArtState(path string) *artState {
	st := &artState{}
	if data, err := os.ReadFile(path); err == nil {
		if json.Unmarshal(data, st) != nil {
			st = &artState{}
		}
	}
	return st
}

// saveArtState は状態を 1 度に書き換える（途中で読まれて壊れた JSON にならないよう、別名に書いて置き換える）。
func saveArtState(dir string, st *artState) {
	if os.MkdirAll(dir, 0o755) != nil {
		return
	}
	data, err := json.Marshal(st)
	if err != nil {
		return
	}
	tmp, err := os.CreateTemp(dir, "state-*.tmp")
	if err != nil {
		return
	}
	_, werr := tmp.Write(data)
	tmp.Close()
	if werr != nil || os.Rename(tmp.Name(), filepath.Join(dir, "state.json")) != nil {
		os.Remove(tmp.Name())
	}
}

// appendArtLog は log に 1 行足す。上限を超えていたら先頭の半分を捨てる。
func appendArtLog(dir string, g *ArtNudge, now time.Time, p Payload, name string, round int, kind string) {
	if os.MkdirAll(dir, 0o755) != nil {
		return
	}
	line, _ := json.Marshal(map[string]any{
		"time": now.Format(time.RFC3339), "session": p.SessionID(), "agent": p.str("agent_id"),
		"name": name, "round": round, "kind": kind, "tool_use_id": p.str("tool_use_id"),
	})
	path := filepath.Join(dir, "log")
	if info, err := os.Stat(path); err == nil && g.LogMaxBytes > 0 && info.Size() > int64(g.LogMaxBytes) {
		if data, err := os.ReadFile(path); err == nil {
			half := data[len(data)/2:]
			if i := strings.IndexByte(string(half), '\n'); i >= 0 {
				half = half[i+1:]
			}
			os.WriteFile(path, half, 0o644)
		}
	}
	f, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
	if err != nil {
		return
	}
	defer f.Close()
	f.Write(append(line, '\n'))
}
