v2 は、このまま実装に入ると危ないので **NO-GO** です。v1 の指摘は形の上ではすべて反映されていますが、v2 で書き直した設計を実コードと突き合わせると、CRITICAL 1 件・MAJOR 10 件・MINOR 6 件の穴が残っています。例外は Phase 1-1（PostStack の Param 配線）で、uParam の本数検査を外せば先に着手してかまいません。

レビューは plan モードの制約で `~/.claude/plans/plans-engine-live-perf-extract-swirling-mitten-of-ed12445e-8843-4a8e-b805-e4b1331fc981.md` に書きました（空の `plans/engine-live-perf-extraction-plan.review-v2.md` には書けませんでした）。テストと描き出しは回していません。どれもコードを読んで確かめた結論です。

## [CRITICAL]
**N1. 点光源の上限を 6 未満にすると `pickPointLights` が落ちる**
- `pointPickWeightOf`（`PointLights.flix:77`）は、候補の点数の並びの 6 番目（`Vector.get(pointFullRanks() - 1, scores)`）を固定で読んでいます。
- 上限 2 で、視錐台に入る候補が 4 本だと範囲外の例外になります。範囲内でも、境目でなめらかに弱める処理が効かなくなり、光がパッと切り替わります。
- **直し**: 元の強さのまま残す本数（`pointFullRanks`）を上限から求めます。テストに「上限 1・2・4 × 候補が上限+1〜8 本」を足します。
- 上限を通すのは `pickPointLights` と `droppedLightsOf` だけにします。`Baked.slotsOf`・`Uniforms`・`UniformLayout`・`SoftRaster3d` の `maxPointLights()` は配列の大きさなので 8 のまま残します。v2 の「`slotsOf` や CPU 側まで通す」は誤りです。

## [MAJOR]
- **N2 activeDocs が空だと欄ごと消える**: `App.renderStatusFields`（`App.flix:518`）は空の値を出しません。Title などで activeDocs が空になると、エディタは「古いエンジン」とみなして文字列の推測に戻ってしまいます。`novel=none` と同じく `activeDocs=none` を出すべきです。
- **N3 作業ツリーが型検査で赤い**: `render_gl/test/TestShaderDump.flix:224` で `Missing label: 'bumpField'` が出ます。このため render_gl のテストも refactor の型付き索引も止まっています。1-3 の最初の段にこの修正を置きます。
- **N4 bump の確かめ方が成り立たない**: `SoftRaster3d` は `bumpField` を一切読みません。CPU の描き出しで比べると差は常に 0 になり、何も確かめたことになりません。GL か WebGPU の撮影で比べます。また `fge_bumpStrength` はゲームの Param 名と重なりうるので、予約の頭を決めます。
- **N5 `World#isSmall` を外す道が無い**: `App.withPostStackParams` の `stackOf` は World しか受け取らないので、`Main.flix:604` の raceMobile / racePost の選び分けを View 側へ移せません。次のどちらかを決める必要があります。
  - (a) 違いを `Quality.Auto` で表す。`buildReusing` は既に SizeClass を骨組みの鍵にしています。
  - (b) `stackOf` に SizeClass を渡す口を足す（エンジンの拡張なので要相談）。

  あわせて、ヘッドレスで SizeClass を切り替える引数は今は無いので、名前と既定値を設計に書きます。
- **N6 霧カリングで奥行きの絵も変わる**: カリングで消した物は、奥行きの Pass（`ps_depth`・`ps_depth_far`）からも消えうるので、HeightFog・DoF・SSAO・SceneDepth を読む自作の Pass の結果が変わりえます。次を条件に加えます。
  - 奥行きの Pass にもカリングを掛けるか、奥行きを読む後がけがある時はカリングを切るか、どちらかに決める。
  - 判定の球に、withWind / withWaves で頂点が動いた分を含める。
  - 発光が霧の後から足されないかを確かめる。
- **N7 export-web の前提が違う**:
  - `fge-telemetry.js:13-34` は、telemetry 無しでも iframe の中なら常に rd の窓口を開いています（同じ origin だけ）。v2 の「`--demo-bridge` を足して有効にする」は今の挙動と食い違います。
  - telemetry 有りの経路（`:351-364`）は origin を確かめず、返事を `"*"` へ送っています。既にある穴として、直す対象に明記すべきです。
- **N8 エンジンの JS にゲーム専用の仮実装がある**: 未コミットの `fge-telemetry.js` に、モード名と日本語ラベルの表がそのまま入っています。v2 の「既存の変更を確定してから」に従うと、これがエンジンにコミットされます。確定させずに戻して、4-2 で置き換えます。プリセットは「同じ action でラベルだけ替える」形と、スティックの有無の切り替え（軸を 0 にして指を離す）も表せる必要があります。
- **N9 音のヒステリシスは今の設計では書けない**: 状態を持たない純粋関数では、前のコマに鳴っていた層が分かりません。「層は常に全部出し、音量 0 も許す」に決めます。置き場所は WAV を読む低い層の `AudioUtil` ではなく engine_world にします。そうすれば `App.Sustain` を直に返せます。
- **N10 `ok <ms>` では重い所が測れない**: `remoteDoc` で測れるのは `applyDoc`（JSON を読んで World を差し替えるまで）だけです。重い作り直しは次のコマの update と View で起きるので、警告がほぼ出ません。次の 1 コマの updateMs / buildMs を返すべきです。応答の形も今の `ok doc=<path>` に合わせて `ok doc=<path> ms=<n>` にします。

## [MINOR]
- **m1**: uParam の本数は、Spec が参照する Param の名前の数で決まります。PostStack の Map の件数を検査しても意味が無いので外します。
- **m2**: editor の id は glob の単位なので、1 つの id に複数のパスが付くことがあります。同じ id の中でどのパスを選ぶかを決めます。切り替えを止めていた間に集合が変わった時の扱いも決めます。また `parseStatusLine` があるのは `bridge.ts` ではなく `model.ts:213` です。
- **m3**: `addOutput` の `write` は鍵が変わった時しか呼ばれません。「毎コマ 2 回計算している」は v1 からの誤りで、「1 回にまとめる」テストは要りません。
- **m4**: GL と CPU で scene3dCounts がずれる件が、検証の段から抜けています。
- **m5**: 絵が変わる Phase の番号が、冒頭と 7 章で食い違っています。ライト予算（2-1）も絵が変わるので両方に入れます。dungeonStyle の値の名前（cavern・fortress）もラベル（氷洞・溶岩砦）と合わせます。
- **m6**: `labels` を読む所（`Schema.flix`・Studio・docshape の lint・エディタ）と、置き場所を決めます（`type` の中に置くか、既にある `widget` を使うか）。

## 着手順の提案
1. N3（型検査の赤）を直し、N8 の仮実装を戻す。
2. 1-1 に着手する（m1 の検査は外す）。
3. N2 と m2 を直してから 1-2。
4. N4 を直してから 1-3。
5. N1 と N5 を設計し直して 2-1。
6. N6 を決めて 2-2。
7. N7・N9・N10 を直して P1 / P2。
