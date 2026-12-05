# island-s1 引き継ぎメモ

## S1-shadow 実装

やったこと
- `MultiMesh3d.withCastShadows(on, mm)`（pub +1・11 個目）。`MultiMeshFields` に `castShadows` を足し、`build`・`Internal.withSimulation` の literal は真。
- `headOf` と `toInstances` は非 pub の `applyMaterialAndShadows(r, placed)` 1 つに出して同じ式を通す。
- `InstanceValues.numberedMultiOf` の `shadows` に `castShadows and ...`（GL・WebGPU の影の選びはここ 1 か所）。
- `DrawHash.putMultiMesh` は偽の時だけ 1 バイト（真は何も書かず、今までの鍵は不変）。
- `Scene3d.withInstanceCastShadows` の doc 直し・`docs/scene3d.md` に 1 行・`make api-digest` 再生成。
- 控えの鍵の直し（review2 N1）: `packOrCarry` の鍵を `r#transforms` の参照に。値を非 pub の enum `Carried(colors, emission, data)` にし、鍵が当たっても colors（Vector の参照）か emission が違えば詰め直す。`rotateCarry` は `Carried` から data を取る。

確かめ
- test-engine 1727 緑・test-render_gl 1266 緑・test-engine_tools 437 緑（新テスト 8: TestMultiMesh3d 3・TestMultiMeshPlan 4・TestSoftRaster3dSun 1・TestDrawHash 1。うち控えの取り違え 2・掛け直しで控えが外れない 1）。
- `bench/scene3d/multi-parity.sh pc`: GL・Dawn の opaque/cutout/shadow 6 つとも一致。
- `make gl-capture-check`（WebGPU）: 54 枚合格（バイト一致 30・小さい差 24 = 変更前から同じ 2D のスターター 4 場面）。`BACKEND=gl`: 12 枚 NG は sound-novel-starter の 2 場面で、変更前の版でも同じ 12 枚（GL の画素の基準が無い）。差の原因は今回の変更ではない。基準は触っていない。

残り（やっていない）
- multi-parity の `shadow` に `withCastShadows(false)` の変種（bench/scene3d の旗が要る・pc 4 つと web の確かめ）。
- web 側（multi-parity web・web-load-check・web-load-check-2d）。
- 測り（§2-4 の前後 frame-stats・`flix check --top` の前後）。
- S1-shadow-0 の測り直し。
