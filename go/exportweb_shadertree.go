package main

import (
	"os"
	"path/filepath"
	"strings"
)

// shaderTrees は式で書いた shader.json を木の JSON に開いた写し（ゲームの根から数えた道 → 写しの道）。
// 書き出しは束・wasm への埋め込み・値として読むテクスチャの見分けに、ゲームの物の代わりにこの写しを使う。
// WhyNot: ブラウザ版の wasm で式を開かない — 式の前段（ShaderJson.Internal.Expr*）が wasm に載り、brotli で約 61 KB 増える。
// ブラウザ版の束（engine_web の ShaderJson.Internal.ExprStage）は受けた JSON をそのまま読む。
type shaderTrees map[string]string

// assetSourceOf は rel の素材を読む道（木に開いた写しがあればそちら）。
func assetSourceOf(game string, trees shaderTrees, rel string) string {
	if t, ok := trees[rel]; ok {
		return t
	}
	return filepath.Join(game, filepath.FromSlash(rel))
}

// shaderJSONFiles はゲームの assets/ の下の *.shader.json の道（ゲームの根から数える）。
func shaderJSONFiles(game string) ([]string, error) {
	files, err := walkFiles(filepath.Join(game, "assets"), nil)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var out []string
	for _, rel := range files {
		if strings.HasSuffix(rel, ".shader.json") {
			out = append(out, "assets/"+filepath.ToSlash(rel))
		}
	}
	return out, nil
}

// openShaderTrees はゲームの *.shader.json を shader-bake の jar で木の JSON に開き、開いた物（式か properties を使う文書）の写しを返す。
// 木だけの文書は写さない（ゲームの物をそのまま束に入れる）。
func openShaderTrees(c exportConfig) (shaderTrees, *exportFailure) {
	p := c.Paths
	rels, err := shaderJSONFiles(p.Game)
	if err != nil {
		return nil, exportFail(1, err)
	}
	if len(rels) == 0 {
		return nil, nil
	}
	dir := filepath.Join(p.Work, "shader-tree")
	list := filepath.Join(p.Work, "shader-tree-list.txt")
	log := filepath.Join(p.Work, "shader-tree.log")
	// WhyNot: 前の回の写しを残さない — 式を木に書き直した文書の古い写しが束に入る。
	os.RemoveAll(dir)
	if err := os.MkdirAll(p.Work, 0o755); err != nil {
		return nil, exportFail(1, err)
	}
	if err := os.WriteFile(list, []byte(strings.Join(rels, "\n")+"\n"), 0o644); err != nil {
		return nil, exportFail(1, err)
	}
	env := append(os.Environ(), "FGE_SHADER_TREE_LIST="+list, "FGE_SHADER_TREE_IN="+p.Game, "FGE_SHADER_TREE_OUT="+dir)
	if code := runLoggedWith(p.Work, log, false, env, c.Java, "-jar", p.ShaderBakeJar); code != 0 {
		return nil, exportFailf(1, "%s\nfge export-web: 式で書いた shader.json を木の JSON に開けない（shader-bake・ログ %s）。\n  次: 上の行の文書をデスクトップ版（make run）で開いて直す（色票の名前の色に場を掛ける式は #rrggbb で書く）\n",
			tailFile(log, 20), log)
	}
	trees := shaderTrees{}
	for _, rel := range rels {
		if t := filepath.Join(dir, filepath.FromSlash(rel)); fileExists(t) {
			trees[rel] = t
		}
	}
	reportShaderLine(log, "shader-tree", "  式で書いた shader.json を木の JSON に開いた %s 本（shader.json %s 本）")
	return trees, nil
}
