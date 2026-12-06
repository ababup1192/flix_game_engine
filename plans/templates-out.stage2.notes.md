# templates-out 段 2a（game-starter を「その場で組める 2D の骨組み」へ）引き継ぎ（2026-12-06）

枝: worktree-agent-a0606d9c446712b58（worktree .claude/worktrees/agent-a0606d9c446712b58）・コミット 5d8e4a4b1。push・main への merge はしていない。
（このメモは worktree の plans/ に置いた。main の plans/ は worktree からは書けないので、親が写す。）

## できた物
- 字（__NAME__・__TITLE__・__W__・__H__・__WW__・__WH__・assets/__NAME__.*）を無くし、本物の既定値（名前 mygame・題 My Game・480×300・窓 960×600）にした。
  assets は `assets/mygame.*`。World の寸法は `World.designWidth()`・`designHeight()`（Int32・1 行ずつ）から導く。SceneRender の frameW・frameH も World から導く（`__WW__` は無し）。
- scaffold（go/internal/scaffold）: `ApplyDefaults`（mygame→名前・My Game→題。名前が先）・`ApplyDimensions`（project.json の 4 行・project.schema.json の default 4 行・src/World.flix の 2 行だけ。窓は design の 2 倍）・
  `renameNameAssets` が `mygame.` と `__NAME__.` の両方を受ける。`ApplyTokens`・`Tokens` は古い版用に残した。W/H 未指定の案内（トークン式の既定）は消した。
  実テンプレートの大きさの行を規則が全部見つけるテストを足した。
- agentdocs の residueSet は `mygame.` と `__NAME__.` の両方。hooks/pkg.go・docshape・newgame・agentdocs の字の前提はコメントを「古い版」へ直しただけ（コードは残した）。
- 削った物: a（atelier の描き出し・task・Makefile の口・フォルダ）・b（Palette.flix・TestPalette・palette.json・prebuild・palette task・art/game.colorgate.json。colorgate は写しを読むので丸ごと外した）・
  c（src/sample・test/sample・SampleDoc・sample.kind.json・sample.schema.json・「見本の部分」の節。KeysDoc は src/KeysDoc.flix へ移して残し、keys.schema.json も残した。主人公の速さは World の定数）・
  d（PxShade の欄 7→3。rim・contact・dither。光の向きと粒は ThemeDoc.pxShade が固定）・e（How・What のコメントを削った）。f（GPU の render）・g（終了の確認の窓）は残した。
- 足した物: title 場面（`World.Screen.Title`・Enter かクリックで `World.begin`・View の字 2 つ・Starts の title（起動の既定）と play・Shots の title・e2e/title.flow・probe `screen`・scenes.json の行・project.json の shots）。
  場面は title・main・quit の 3 つ。
- Makefile: `TEMPLATE_DIRS` の filter-out を外した（game-starter が test ALL・render-all・template-rules の対象に入る）。WhyNot 3 つと new-game の説明を直した。bin/check-external.sh・determinism.sh・gl-capture.sh の WhyNot は「段 5・6 で入れる」へ。
- gates.json: game-starter 行を `test: true`・gates [lint:template-rules, render-all, new-game-check] に。門 `test-game-starter` を足した。lint:template-rules の about に game-starter を足した。
- engine/test/TestShaderExprRoundTrip.flix の読み先を `game-starter/assets/mygame.shader.json` へ（段 2-0 の別担当が assets の写しを進めているなら、食い違わないよう確認してほしい）。
- add-template の SKILL.md のトークン式の説明を直した。

## 門の結果（ロックの中で 1 本ずつ）
templates/game-starter で check・test（19 本）・render-all・lint-flixlint 緑 / make new-game-check 緑（2 回）/ make lint ONLY=template-rules・palette・forbid 緑 / make test-engine 緑（1731）/
go test: scaffold・agentdocs・hooks・docshape・newgame・dashboard・status・gates・根の package 緑、testselect は既知の TestEngineWorldSrcSkipsOtherLayers だけ赤（それ以外は緑）。
make render SHOT=title（GPU）は落ちない。コードだけの行数 584（上限 800）・src の wc -l 938。

## 計画とずれた点
1. **テーマの Doc に accentLight・accentDark を足した**（Palette の写しを外すと lint:palette が legend の意味色キー A・d を解けないため）。派生計算をやめ、Doc の値にした。8 ビットの hex に丸めたので絵の画素が 1/255 ずれる可能性がある（絵は 2b で作り直す。render-all の基準比べはしていない）。
2. gates.json の engine_full の `feeds` に game-starter を**足さなかった**。足すと engine を 1 行触っただけで new-game-check（70 秒）が選ばれ、testselect の TestNarrowGatesFollowOnlyTheirOwnFiles が落ちる。engine 側を直した時に game-starter の test を自動で選ぶかは 2b か 5 で決める。
3. testselect_test の 2 本（全パッケージの PKGS・フォントの PKGS）と agentdocs_test の tidepool の期待（2d-pixel が増える。古い game-starter の sprite.json の写しを持つため）を新しい形に直した。
4. 起動の既定を title にしたので、e2e/quit.flow は表紙から始まる（Esc の確認は表紙でも出る）。walk・tape は `start at` で遊びへ入る。
5. 作業の頭に make sync-engine-full が要った（main の engine_full.fpkg が古く VideoOut.writeTape が無かった）。

## 2b へ渡す物
- reference/（SHA256SUMS.txt が無い）・reference-check・gl-capture・determinism の台本（段 5）・web/WebMain.flix と project.json の web 欄・webgpu-v1 の title・web-load-check-2d・smoke-devtools・web-telemetry-check は触っていない。
- 画風 B（4 色のドット絵）はこれから。ThemeDoc は bg・accent・accentLight・accentDark・shade（rim・contact・dither）。PxShade の光の向きは左上で固定。
- check-external に game-starter を足す（行 26）・gates.json の game-starter の writes・agent-eval のお題の直し（pause-over-scene は終了の確認の窓を前提にしたまま）は残り。

## 2b-1（game-starter の絵を画風 B＝4 色のドット絵へ・2026-12-06）

- 色は 4 色（bg #081820・accentDark #346856・accent #88c070・accentLight #e0f8d0）。PxShade（rim・contact・dither）・halo・塵・アルファの幕は外した。ThemeDoc は 4 欄・Res は作るだけ（withTheme は絵を引数に取らない）。
- sprite.json は gen 台本（scratchpad）で作った 9 種（hero 3 コマ・影・丘 3・木 2・草・小石・花・手前の草）。legend は k=bg・d・a・A。空は shader.json を quantize 2 段にして 2 色だけ出す。
- World: SessionRec に facing・walking。歩きのコマは時刻で交互（World.heroFrame）。足は地面（groundTop+16）より下だけ歩く（minCenterY）。start at の y は 124 以上へ寄る → walk.flow・tape.flow・TestStarts の y を直した。
- 場面は title・main・walk・quit の 4 つ（Shots・project.json・scenes.json）。コードだけの行数 629。
- 門（ロックの中）: check・test(19)・render-all・new-game-check・lint template-rules・lint view,palette,ui すべて緑。reference は撮り直していない（reference/title.png は古い絵のまま・SHA256SUMS 無し）。
- 2b-2 へ: 絵の画素は変わったので reference-update は人の承認後。title.png（Studio のカード）の差し替えも。
