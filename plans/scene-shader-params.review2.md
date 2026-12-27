# scene-shader-params のレビュー 2（実装）

2026-12-27。未コミットの差分と文書を読んだだけ。テスト・型検査・ゲームは動かしていない（通ったかどうかは確かめていない）。

## 採点: 91 / 100

値の buffer の持ち越し（`WebGpuStatic.ValueSet`）に、絵を壊す不具合は見つからなかった。コミットの前に直したいのは 1・2・3。

| 減点 | 指摘 | 確信度 |
|---|---|---|
| −3 | 1. 奥行きの書き出しが、共通の値の違う場面の深度を使い回す | 高（起きる画面はまれ） |
| −2 | 2. GL の描き手に「引く順」のテストが無い・buffer を手放す道のテストが無い | 高 |
| −1 | 3. `DrawHash` の印 0x58 が `putPsx` と同じ | 高（実害はほぼ無い） |
| −1 | 4. 古い案内が残る（知らせの文面・visual-dict） | 高 |
| −1 | 5. 案の文書に無い節への案内・実測がまだ | 高 |
| −1 | 6. 小さな物（二重の書き込み・名前・頭の語の勧め） | 中 |

## 指摘

1. `render_gl/src/Render3d/WebGpuScreenPasses.flix:425` `sceneKeysOf` に `shaderParams` が無い。
   - 条件: WebGPU で、1 コマに同じ `instances`・`groups`・カメラの参照で `shaderParams` だけが違う色の場面を 2 つ描き、値で抜き方が変わる材質があり、奥行きの書き出し（DoF・SSAO など）をする時。`drawnColorFor` が先に見つけた方の深度を返す。
   - 前は値が材質に入っていて `instances` の参照が違ったので当たらなかった。この口で新しく起きる。
   - 直し方: 並びに `unchecked_cast(scene#shaderParams as Object)` を足す。`depthItemOf` は同じ参照を写すので、普通の場面の使い回しは残る。
2. テストの漏れ。
   - GL: `GlMaterial.bindMaterial` の引く順（案のテスト 1 は「3 つの描き手で同じ」）。`FakeGl` で uniform の値を見れば足りる。
   - WebGPU: 2 場面 → 1 場面を 130 コマ → 2 場面（`sweepValues` が手放し、番号 1 を使い直す）で device の誤りが 0・色が正しい。
   - WebGPU: `time` だけが違う 2 場面・3 場面で A→B→A。案の「時刻の制限も無くなった」を支えるテストが無い。
   - 作り直しの途中で値が変わる場合（review1 の 4）。
3. `engine_tools/src/DrawHash.flix:262` の印 0x58 は、直前に書く `putPsx`（同 303）の頭と同じ。空いている 0x59 にする。まだ公開していないので今なら鍵の互換に触れない。
4. `withParams` だけを勧める文が残る: `render_gl/src/Render3d/ScenePlan.flix:101-114`（`@material-rebuild-hint` の文面）・`docs/scene3d.md:380`・`:672`・`docs/art-ref/visual-dict/3d.md:87`・`reference-3d.md:89`。従うと新しい規則 `material-params` の知らせが出る。
5. `plans/scene-shader-params.md:118` が「下の『実装した後の実測』」を指すが、その節が無い。notes の頭の「エンジンのコードは変えていない」も古い。
6. 小さな物。
   - `WebGpuStatic.writeValues`: 時刻と共通の値の両方が変わったコマ（目が動く普通のコマ）は、同じ区画へ時刻の 4 バイトと区画全体の 2 回書く。共通の値が違う時は、`slots` に無い区画だけ時刻を書く。
   - `StaticRows` の `SharedValues`・`shared` は、同じファイルの `shareSameValues`（行どうしが値を分け合う）と語が重なる。`SceneParams`・`SceneParamSlot` のように分ける。`open` も `writes` の方が読める。
   - `placeCarried` は `valueSetOf(…, 0i64, …)` の `lastUsed` を後から -1 に替えている。初めから `-1i64` を渡せば足りる。
   - docs: 「渡さなければ 0」に頼る名前（`Water3d.Planar` の `wportOn`）を場面に書くと効いてしまう。場面の値の名前に頭の語を付ける勧めを 1 行。

## 前からある不具合（採点に入れない）

WebGPU の `staticGroup` の中で `withNormalLayers` の流れが止まる。流れのずれは CPU が時刻から計算して値の 20〜23 番に書く（`MaterialValues.put`・`NormalLayers.valuesOf`）が、`StaticRows.setTime` が書き直すのは `uTime` だけ。
自動の集まりでも同じ。別の変更で直す。案の「時刻の制限が無くなった」は、この材質には当たらない。

## 前の指摘 8 つ

1 直った（`ValueSet`）・2 直った（印の重なりだけ残る）・3 直った（区画ごと）・4 直った（`SharedValues#last`。テストは無い）・5 直った・6 直った（`withShaderParams`）・7 文書に書いた・8 直った（実測は段階 4）。
「知っておく事」の 2 つ（深度の使い回し・頭の語）は手つかず（上の 1 と 6）。

## 確かめて問題の無かった所

- 世代は `WebGpuPaint.present` の submit の後に 1 回だけ進む（prepare ごとではない）。途中の flush で増えないので、余分な buffer ができる事はあっても、読まれる前の buffer を上書きしない。
- 場面は 1 つずつ stage → 描き込みの順なので、`current` はその場面の物。
- bundle の `lastUsed` は buffer の `lastUsed` を超えず、同じ期限で bundle を先に手放す。番号を使い直しても古い bundle は残らない。
- `sweepValues` は捨てた後に `current` を番号 0（捨てない物）へ戻す。
- 3 場面以上は場面の数まで buffer が増えて止まる。値が戻れば同じ buffer を共用する。
- 値が NaN だと毎コマ書き直すが、絵は正しく、buffer も場面の数より増えない。
- `shareSameValues` の後の区画だけを数え、分け合う行は材質の値が同じ。`setTime` とも食い違わない。
- 影の地図・ビルボードは材質の値を読まない。MultiMesh・デカールは `MaterialValues.put` を通る。先読みは `keep` だけで値に触らず、描く時に `stage` が書き直す。
- GL の `flagSameBinding` は 1 つの行の並びの中だけの印で、場面ごとに付け直す。
