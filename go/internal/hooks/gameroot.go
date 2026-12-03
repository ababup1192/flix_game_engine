package hooks

// hook が規約を探すゲームの根を、渡されたパスと cwd から探す。

import (
	"path/filepath"
	"regexp"
)

// Cwd はエージェントが今いるフォルダ（取れなければ空）。
func (p Payload) Cwd() string { return p.str("cwd") }

// IsGameRoot はそのフォルダが hook の規約（bin/lint-rules/hooks.json）を持つゲームか engine の根か。
// WhyNot: flix.toml だけで見ないのは、パッケージごとに flix.toml があり、ゲームの中の test/ などで
// 根を取り違えるため。ゲームは sync-agents が .agents-pack.json を、engine の根は bin/lint-rules を持つ。
func IsGameRoot(dir string) bool {
	if dir == "" || !isFile(filepath.Join(dir, "flix.toml")) {
		return false
	}
	return isFile(filepath.Join(dir, ".agents-pack.json")) || isFile(filepath.Join(dir, RulesPath))
}

// GameRoot はこの hook が規約を探すゲームの根。取れなければ空（空なら hook は何もしないで 0 を返す）。
//
// 順番は、projectDir（CLAUDE_PROJECT_DIR）がそのままゲームならそれ。違えば、渡されたファイルのパス
// → Bash の先頭の `cd <dir> &&` → ペイロードの cwd から上へ辿って最初に見つかったゲームの根。最後に fallback
// （bin/fge の置き場の根）がゲームならそれ。
//
// WhyNot: projectDir だけを信じないのは、ワークスペースなどゲームの外で始めたセッションでは
// CLAUDE_PROJECT_DIR がゲームでなく、そのまま使うとゲームの作業に hook が 1 本も効かないため。
// ゲームが見つからない時に projectDir へ倒さないのは、ゲームの外の作業を hook が止めないため。
func GameRoot(p Payload, projectDir, fallback string) string {
	if IsGameRoot(projectDir) {
		return projectDir
	}
	for _, start := range rootCandidates(p) {
		if root := climbToGameRoot(start); root != "" {
			return root
		}
	}
	if IsGameRoot(fallback) {
		return fallback
	}
	return ""
}

// GameRootFromDir は hook のペイロードが無い所（bin/fge の道具の入口）で、いるフォルダから上へ辿ってゲームの根を探す。
func GameRootFromDir(dir string) string { return climbToGameRoot(dir) }

// rootCandidates は根探しを始めるフォルダの候補を、確かな順に返す。
func rootCandidates(p Payload) []string {
	cwd := p.Cwd()
	var out []string
	ti := p.sub("tool_input")
	for _, path := range []string{ti.str("file_path"), ti.str("path")} {
		if path != "" {
			out = append(out, filepath.Dir(resolveAgainst(cwd, path)))
		}
	}
	if dir := bashCdTarget(ti.str("command")); dir != "" {
		out = append(out, resolveAgainst(cwd, dir))
	}
	if cwd != "" {
		out = append(out, cwd)
	}
	return out
}

func resolveAgainst(cwd, path string) string {
	path = expandHome(path)
	if filepath.IsAbs(path) || cwd == "" {
		return path
	}
	return filepath.Join(cwd, path)
}

var bashCd = regexp.MustCompile(`^\s*cd\s+("[^"]+"|'[^']+'|[^\s&;|]+)\s*(?:&&|;)`)

// bashCdTarget は Bash の先頭の `cd <dir> &&`（か `;`）の行き先。無ければ空。
func bashCdTarget(command string) string {
	m := bashCd.FindStringSubmatch(command)
	if m == nil {
		return ""
	}
	t := m[1]
	if len(t) >= 2 && (t[0] == '"' || t[0] == '\'') {
		t = t[1 : len(t)-1]
	}
	return t
}

// climbToGameRoot は start から上へ辿って最初のゲームの根を返す（無ければ空）。
// 存在しないパス（これから作るファイル）でも、いちばん近い上の親から辿る。
func climbToGameRoot(start string) string {
	d := mustAbs(start)
	if real, err := filepath.EvalSymlinks(d); err == nil {
		d = real
	}
	for {
		if IsGameRoot(d) {
			return d
		}
		parent := filepath.Dir(d)
		if parent == d {
			return ""
		}
		d = parent
	}
}
