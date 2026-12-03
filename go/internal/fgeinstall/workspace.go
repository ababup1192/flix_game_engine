package fgeinstall

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"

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

// WorkspaceSettingsSrc は engine の根から見た、ワークスペースのフォルダへ写す .claude/settings.json の元。
// hook の呼び出しは {{FGE}} を全体の fge の絶対パスに替えて写す。
const WorkspaceSettingsSrc = "agents-pack/workspace/settings.json"

// settingsMark は engine が写した settings.json の目印（hook の名前）。人が自分で書いた物と見分ける。
const settingsMark = "hook-read-guard"

// syncWorkspaceSettings はワークスペースの .claude/settings.json に hook の配線を写す。
// 目的は、ワークスペースで始めたセッションでもゲームの作業に hook を効かせること（hook はパスからゲームの根を探す）。
//
// WhyNot: 人が書いた settings.json は上書きしない（skipped を返す）。ワークスペースは人のフォルダで、
// 権限などを自分で書いていることがあり、黙って潰すと困るため。engine が写した物かは hook の名前の有無で見る。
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
	if old, err := os.ReadFile(target); err == nil && !bytes.Contains(old, []byte(settingsMark)) {
		return false, true, nil
	}
	if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
		return false, false, fmt.Errorf("%s を作れません: %v", filepath.Dir(target), err)
	}
	changed, err = writeIfDifferent(target, body)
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
