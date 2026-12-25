package syncagents

// *.local.json はそのリポジトリの持ち物なので、copyDirs で配らない。
// 前の版は engine の forbid.local.json までゲームへ上書きで配っていた。その後始末もここでする。

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"strings"
)

const localSuffix = ".local.json"

// retiredExempt は、engine の forbid.local.json に昔あって今は無い除外。古い版が配った写しから外すのに要る。
var retiredExempt = []string{
	"bench/crossing/noon/bake.py::game-blender-python",
	"examples/netplay-demo/client/src/Main.flix::launch-for-bench",
	"examples/netplay-demo/client/web/WebMain.flix::launch-for-bench",
}

func isLocalFile(rel string) bool { return strings.HasSuffix(rel, localSuffix) }

// splitLocal は一覧を、配る物と *.local.json に分ける。
func splitLocal(files []string) (shared, local []string) {
	for _, f := range files {
		if isLocalFile(f) {
			local = append(local, f)
		} else {
			shared = append(shared, f)
		}
	}
	return shared, local
}

// cleanDistributedLocal は、前の版が配った *.local.json から engine の行だけを外す。
//
// WhyNot: 一覧に載っていても丸ごと消さない。配られた写しへゲームが自分の除外を書き足していることがある。
func cleanDistributedLocal(out *strings.Builder, game, src, dst string, distributed []string) error {
	for _, rel := range distributed {
		if !isSafeRel(rel) || hasSymlinkBetween(dst, rel) {
			continue
		}
		path := pyJoin(dst, rel)
		info, err := os.Lstat(fsPath(path))
		if err != nil || !info.Mode().IsRegular() {
			continue
		}
		mine, err := os.ReadFile(fsPath(path))
		if err != nil {
			return err
		}
		engine, err := os.ReadFile(fsPath(pyJoin(src, rel)))
		if err != nil {
			continue
		}
		name := strings.TrimPrefix(path, game+"/")
		rest, empty, ok := withoutEngineRows(mine, engine)
		switch {
		case !ok:
			fmt.Fprintf(out, "[sync-agents] 注意: %s を読めないので触りません（engine の行が混ざっていれば手で外す）\n", name)
		case empty:
			if err := os.Remove(fsPath(path)); err != nil {
				return err
			}
			fmt.Fprintf(out, "[sync-agents] 消しました: %s (engine だけの除外でした)\n", name)
		case !bytes.Equal(rest, mine):
			if err := writeTextLF(path, string(rest)); err != nil {
				return err
			}
			fmt.Fprintf(out, "[sync-agents] %s から engine の行を外しました (ゲームの行は残しています)\n", name)
		}
	}
	return nil
}

// withoutEngineRows は mine の rules と exempt から engine にもある行を外す。empty は何も残らないか。
func withoutEngineRows(mine, engine []byte) (rest []byte, empty, ok bool) {
	var m, e map[string]json.RawMessage
	if json.Unmarshal(mine, &m) != nil || json.Unmarshal(engine, &e) != nil {
		return nil, false, false
	}
	var mineRules, engineRules []json.RawMessage
	var mineExempt, engineExempt map[string]string
	for _, x := range []struct {
		raw json.RawMessage
		to  any
	}{{m["rules"], &mineRules}, {e["rules"], &engineRules}, {m["exempt"], &mineExempt}, {e["exempt"], &engineExempt}} {
		if len(x.raw) > 0 && json.Unmarshal(x.raw, x.to) != nil {
			return nil, false, false
		}
	}
	engineIDs := map[string]bool{}
	for _, r := range engineRules {
		engineIDs[ruleID(r)] = true
	}
	kept := []json.RawMessage{}
	for _, r := range mineRules {
		if !engineIDs[ruleID(r)] {
			kept = append(kept, r)
		}
	}
	dropped := len(kept) != len(mineRules)
	before := len(mineExempt)
	for k := range engineExempt {
		delete(mineExempt, k)
	}
	for _, k := range retiredExempt {
		delete(mineExempt, k)
	}
	if !dropped && len(mineExempt) == before {
		return mine, false, true
	}
	left := map[string]any{}
	for k, v := range m {
		if k != "rules" && k != "exempt" {
			left[k] = v
		}
	}
	if len(kept) > 0 {
		left["rules"] = kept
	}
	if len(mineExempt) > 0 {
		left["exempt"] = mineExempt
	}
	if len(left) == 0 {
		return nil, true, true
	}
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	if enc.Encode(left) != nil {
		return nil, false, false
	}
	return buf.Bytes(), false, true
}

func ruleID(raw json.RawMessage) string {
	var r struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(raw, &r)
	return r.ID
}
