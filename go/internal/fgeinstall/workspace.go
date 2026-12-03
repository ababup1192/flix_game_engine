package fgeinstall

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/fgehome"
)

// WorkspaceAgentsSrc は engine の根から見た、ワークスペースのフォルダへ写す AGENTS.md。
const WorkspaceAgentsSrc = "agents-pack/workspace/AGENTS.md"

// workspaceClaudeMD はゲームの CLAUDE.md と同じ形の 1 行。
const workspaceClaudeMD = "@AGENTS.md\n"

// WorkspaceSync は SyncWorkspaceFolder の結果。
type WorkspaceSync struct {
	Dir           string `json:"dir"`
	EngineVersion string `json:"engineVersion,omitempty"`
	Updated       bool   `json:"updated"`
	// MissingSource は手元の最新の engine が agents-pack/workspace/AGENTS.md を持たない（それより前の版）。
	MissingSource bool `json:"missingSource,omitempty"`
	// SettingsSkipped は人が自分で書いた .claude/settings.json があるので hook の配線を写さなかった。
	SettingsSkipped bool `json:"settingsSkipped,omitempty"`
}

// SyncWorkspaceFolder はワークスペースのフォルダ（workspace.json の dir）を作り、手元の最新の engine の
// agents-pack/workspace/AGENTS.md を写し、CLAUDE.md を @AGENTS.md の 1 行で置く。中身が同じなら書かない。
// create が false の時は、フォルダが既にある時だけ写し直す。
func SyncWorkspaceFolder(create bool) (WorkspaceSync, error) {
	ws, err := fgehome.ReadWorkspace()
	if err != nil {
		return WorkspaceSync{}, fmt.Errorf("workspace.json を読めません: %v", err)
	}
	res := WorkspaceSync{Dir: ws.Dir}
	if info, err := os.Stat(ws.Dir); err != nil || !info.IsDir() {
		if !create {
			return res, nil
		}
		if err := os.MkdirAll(ws.Dir, 0o755); err != nil {
			return res, fmt.Errorf("%s を作れません: %v", ws.Dir, err)
		}
		res.Updated = true
	}
	version := NewestInstalled()
	if version == "" {
		return res, nil
	}
	res.EngineVersion = version
	src, err := os.ReadFile(filepath.Join(fgehome.EngineDir(version), WorkspaceAgentsSrc))
	if errors.Is(err, os.ErrNotExist) {
		// WhyNot: fge に文を埋め込んで代わりに置かない — engine の版と合わない書き方を Claude に読ませることになる。
		res.MissingSource = true
		return res, nil
	}
	if err != nil {
		return res, err
	}
	for _, f := range []struct {
		name string
		body []byte
	}{{"AGENTS.md", src}, {"CLAUDE.md", []byte(workspaceClaudeMD)}} {
		changed, err := writeIfDifferent(filepath.Join(ws.Dir, f.name), f.body)
		if err != nil {
			return res, err
		}
		res.Updated = res.Updated || changed
	}
	changed, skipped, err := syncWorkspaceSettings(ws.Dir, version)
	if err != nil {
		return res, err
	}
	res.Updated = res.Updated || changed
	res.SettingsSkipped = skipped
	return res, nil
}

// SettingsSkippedNote は SettingsSkipped の時にワークスペースの利用者へ見せる 1 行（それ以外は空）。
func (w WorkspaceSync) SettingsSkippedNote() string {
	if !w.SettingsSkipped {
		return ""
	}
	return fmt.Sprintf("%s/.claude/settings.json は手で書き替えてあるので、hook の配線を写していません。入れるなら engine の %s の hooks の節を手で足してください（{{FGE}} は全体の fge の絶対パス）",
		w.Dir, WorkspaceSettingsSrc)
}

// WorkspaceSettingsSrc は engine の根から見た、ワークスペースのフォルダへ写す .claude/settings.json の元。
// hook の呼び出しは {{FGE}} を全体の fge の絶対パスに替えて写す。
const WorkspaceSettingsSrc = "agents-pack/workspace/settings.json"

// settingsSumFile は engine が最後に写した settings.json の sha256 を残すファイル（.claude の中）。
// 今の settings.json がこの値と同じ時だけ engine が書き替える（人が手を入れていない物だけ）。
const settingsSumFile = "settings.json.fge-sha256"

// syncWorkspaceSettings はワークスペースの .claude/settings.json に hook の配線を写す。
// 目的は、ワークスペースで始めたセッションでもゲームの作業に hook を効かせること（hook はパスからゲームの根を探す）。
//
// WhyNot: 人が書いた settings.json は上書きしない（skipped を返す）。ワークスペースは人のフォルダで、
// 権限などを自分で書いていることがあり、黙って潰すと困るため。engine が写した物かは、写した時の sha256 と今の中身が
// 同じかで見る（hook の名前の有無で見ると、人が足した permissions などが次の写しで消える）。
// 元が無い版の engine では何もしない（それより前の版の配線を fge に埋め込んで代わりに置かない）。
func syncWorkspaceSettings(dir, version string) (changed, skipped bool, err error) {
	src, err := os.ReadFile(filepath.Join(fgehome.EngineDir(version), WorkspaceSettingsSrc))
	if errors.Is(err, os.ErrNotExist) {
		return false, false, nil
	}
	if err != nil {
		return false, false, err
	}
	fge, err := json.Marshal(filepath.Join(fgehome.BinDir(), fgeBinName()))
	if err != nil {
		return false, false, err
	}
	// json.Marshal の外側の引用符を外し、文字列の中へそのまま入る形（\\ のエスケープ済み）にする。
	body := bytes.ReplaceAll(src, []byte("{{FGE}}"), fge[1:len(fge)-1])
	target := filepath.Join(dir, ".claude", "settings.json")
	sumPath := filepath.Join(filepath.Dir(target), settingsSumFile)
	newSum := sha256Hex(body)
	if old, err := os.ReadFile(target); err == nil {
		recorded, _ := os.ReadFile(sumPath)
		// 今の中身が新しい元と同じなら書き替えは要らない（記録だけ作り直す）。違う時は、前に写した中身のままの時だけ書き替える。
		if sha256Hex(old) != newSum && strings.TrimSpace(string(recorded)) != sha256Hex(old) {
			return false, true, nil
		}
	}
	if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
		return false, false, fmt.Errorf("%s を作れません: %v", filepath.Dir(target), err)
	}
	changed, err = writeIfDifferent(target, body)
	if err != nil {
		return changed, false, err
	}
	_, err = writeIfDifferent(sumPath, []byte(newSum+"\n"))
	return changed, false, err
}

func fgeBinName() string {
	if runtime.GOOS == "windows" {
		return "fge.exe"
	}
	return "fge"
}

func writeIfDifferent(path string, body []byte) (bool, error) {
	if old, err := os.ReadFile(path); err == nil && bytes.Equal(old, body) {
		return false, nil
	}
	if err := os.WriteFile(path, body, 0o644); err != nil {
		return false, fmt.Errorf("%s を書けません: %v", path, err)
	}
	return true, nil
}
