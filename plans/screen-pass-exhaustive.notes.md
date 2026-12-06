# 引き継ぎメモ（screen-pass-exhaustive・12-07・main df310231c）

## 測った数
- ScreenPassKind（8 case）: match 9（5 ファイル・src 9）・catch-all 7（ScreenPasses 3・GlScreenPasses 2・WebGpuScreenPasses 2）。監査どおり。網羅済み: ShaderSourceKey.screenPassName（8 腕）・Render3dShaders.glslSourceOf（17 腕・内側）。
- ScenePassSpec（2 case）: match 13（8 ファイル・src 12・test 1）・catch-all 1（SceneGroup.clearOf）。ほかは全腕（fragmentOf は Color に guard 付き腕+無 guard 腕）。
- 行数: ScenePlan 1024・StaticRows 1054・ScreenPasses 287・GlScreenPasses 213・WebGpuScreenPasses 409・SceneGroup 88・ShaderSourceKey 47。max-lines の上限は 1200。ScenePlan・StaticRows は触らない。
- enum-catch-all.json の enums は今 Render.Item 1 つ（13 か所に印・緑）。`bin/fge layers check` は OK。

## 結論
- go の直しは要らない見込み（match-sites の引数の名前をそのまま enums へ。symlink は canonicalFile）。段 0 で足した直後の出方を作業 worktree で確かめる。
- 絵は変わらない見込みだが、`make shader-dump`（TestShaderDump.singles 23 本）に ScreenPasses の字が無い。段 0 で 16 本（8 種×GLSL・WGSL）を test へ足してから before を取る。
- ScreenPasses.fragment の 2 つの match は 1 本へまとめる案。

## 未決・未確認
- expand-wildcard で書き出せる数（dry-run は段 1）。tuple の腕（1・2）と変数の腕（3・4）が書き出せるか。
- 足した直後の enum-catch-all が guard 付きの fragmentOf を catch-all と数えないか。
- AO on の場面の reference が game-starter-3d にあるか（無ければ bin/fge render の 1 枚を前後で）。
- plans/layer-split.md が ScreenPasses 系の Mod 名・場所を動かすか（先後）。
- 新しい pub（pingPongOf・sharedKindOf を ScreenPasses へ寄せる）は人の相談（この計画は入れない）。
- 実行の記録: refactor は match-sites 4・show 14（--cached）・outline 1・search 1・usages 1（hook が代わりに流した）・layers check 1。.flix への grep は 1 回（render_gl/test の ScreenPass 使用箇所を探したが hook が止めて usages を流した・結果は使っていない）。

## 段 A の結果（worktree）
- review1 の必須 3・推奨 4〜7・小さな点を計画へ入れた。人の決め 4 つを第 9 節へ。見積もり 約 4.5 h。

## 段 0〜4 の結果
- 字: shader-dump before/after は diff -r が空（2727 本 + screen pass 13 本）。PNG: gl_parity の debug 187 枚の SHA 前後で同じ（make gl-parity・make webgpu-v1-check とも OK）。game-starter-3d reference-check 5 枚 OK。go test 緑。enum-catch-all は 3 enum とも 0 か所・一時の case _ で 2 enum とも止まるのを確認して戻した。
- diff を読んだ: programOf・sharedKindOf は AoBlurV だけ AoBlurH へ・ほかは自分自身。drawMask・encodeMask は AoBlurH だけ (b,a)・ほか 7 腕 (a,b)。
