package main

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestAssetSourceOfPrefersOpenedTree(t *testing.T) {
	trees := shaderTrees{"assets/water.shader.json": "/work/shader-tree/assets/water.shader.json"}
	if got := assetSourceOf("/game", trees, "assets/water.shader.json"); got != "/work/shader-tree/assets/water.shader.json" {
		t.Fatalf("木に開いた写しを読まなかった: %s", got)
	}
}

func TestAssetSourceOfFallsBackToGame(t *testing.T) {
	trees := shaderTrees{"assets/water.shader.json": "/work/shader-tree/assets/water.shader.json"}
	if got := assetSourceOf("/game", trees, "assets/rock.shader.json"); got != filepath.Join("/game", "assets", "rock.shader.json") {
		t.Fatalf("写しの無い素材をゲームから読まなかった: %s", got)
	}
}

func TestShaderJSONFilesListsOnlyShaderDocsUnderAssets(t *testing.T) {
	game := t.TempDir()
	writeFile(t, filepath.Join(game, "assets", "fx", "water.shader.json"), `{}`)
	writeFile(t, filepath.Join(game, "assets", "theme.json"), `{}`)
	writeFile(t, filepath.Join(game, "src", "x.shader.json"), `{}`)
	got, err := shaderJSONFiles(game)
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(got, []string{"assets/fx/water.shader.json"}) {
		t.Fatalf("shader.json の一覧が違う: %v", got)
	}
}

// 式の字の tex('flow') は Go の JSON の読みでは見えないので、木に開いた写しの方から値として読むテクスチャを拾う。
func TestShaderTexturesReadFromOpenedTree(t *testing.T) {
	game := t.TempDir()
	writeFile(t, filepath.Join(game, "assets", "water.shader.json"), `{"version": 2, "out": {"kind": "fill", "shade": "tex('flow').rgb", "alpha": 1.0}}`)
	tree := filepath.Join(t.TempDir(), "water.shader.json")
	if err := os.WriteFile(tree, []byte(`{"out": {"kind": "fill", "shade": {"kind": "rgb", "r": {"kind": "tex", "name": "flow", "chan": "r"}}}}`), 0o644); err != nil {
		t.Fatal(err)
	}
	pr := exportProject{Textures: []webTexture{{Name: "flow", Path: "assets/fx/flow.png"}}}
	got := loadWebShaderTexturesWith(game, shaderTrees{"assets/water.shader.json": tree}, pr)
	if !got["assets/fx/flow.png"] {
		t.Fatalf("木に開いた写しの tex を拾わなかった: %v", got)
	}
}

func TestShaderJSONFilesIsEmptyWhenTheGameHasNoAssets(t *testing.T) {
	got, err := shaderJSONFiles(t.TempDir())
	if err != nil || len(got) != 0 {
		t.Fatalf("assets/ の無いゲームで %v, %v", got, err)
	}
}
