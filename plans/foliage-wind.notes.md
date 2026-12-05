# foliage-wind 引き継ぎメモ

## 段 ① 調べ（済・2026-12-05）
- 名前: Scene3d.withWind(373)・Scene3d.Wind(alias 302)・WorldPositionOffset(Wind|Waves)・Scene3d.Internal.Wind.valuesOf(8 値)・offsetOfValues・Render3dShaders.windOffset(wave/shape の vec4 2 つ)・windDeclarations(GLSL/WGSL の MeshVertex)・R3dUniform.WindWave/WindShape・DrawHash.putMaterial。
- ShaderDoc.Field.PositionOffset は量を読む側で、頂点を動かす口ではない（案 C が大工事な理由）。
- gradientSky は horizon と zenith と ground・DistanceFog.color は別欄・PostStack.withExposure あり → 口 C は engine を直さない。
- Wind の使い手は repo 内 9 か所（型の注記のみ）。

## 段 ② 書いた（済）plans/foliage-wind.md（初版・§6 は人の追加の希望）
- 次の担当: 段 0（psx 切り分け・口 C・影のちらつきの 2 コマ）と段 1（文書・見本）は並べてよい。段 2 の前にレビュー役。
- 未確認: 頂点シェーダーに instance の原点が来ているか（flutter の位相）・プリセットの置き場（agents-pack/workspace の manifest の決まり）。

## レビュー 1 回目（2026-12-05・plans/foliage-wind.review1.md）
- 72 点。must 6: M1 Wind の字で作る所の洗い出し（usages --label / --what pattern を engine・templates・外のゲームで）と windOffsetAt の形の変化／M2 風と波で値の並びを共有（uniformOf・isWaves）・DrawHash は既定の層なら今の 8 つだけ書く・WebGpuMaterials の大きさ／M3 byte 同じの確かめ方（pow を 1 で通さない・CPU・鍵・字・画素数 0 に分ける）／M4 影は vWorld - vOffset で足りる（varying 不要）が frag の鍵に +wind・shader-variants・CPU の影も・影の pass で揺らす案との比べ／M5 game-starter は 2D・プリセットの置き場は manifest に無い・風の guide は 3d-material.md／M6 段 4 と見積もりの食い違い・見本の Doc の欄の表・試作の写しを debug へ。
- 確かめた事実: 頂点の instancePrelude に model があり flutter の原点は model[3].xyz で取れる。
- usages はロック（~/cmp/heavy.lock）が塞がっていて流せなかった。M1 の件数は段 2 の頭で取る。

## 第 2 版（2026-12-05・レビュー 1 回目 72 点への直し）
- 初版は plans/foliage-wind.v1.md に退避。試作のコードの写し: debug/foliage-look/meadow_look_src/。
- M1: usages を engine の索引で 1 回（ロック取得→解放・java 残り無し）。Wind の組み立ては TestScene3dWind.windOf と defaultWind の 2 か所・欄を落としたパターン 0・windOffsetAt の呼び手 9 か所（全部 TestScene3dWind）。templates/* と外のゲームは未（段 2 の頭）。windOffsetAt は形を保つ X 案を推（相談の印）。
- M2: 層は別の uniform（vec4×3）・uniformOf の 8 つ（風・波・なし）は変えない・DrawHash は層が既定の時は今の 8 つだけ。
- M3 の 4 つ（CPU 値・鍵・字・画素 0）・M4（vWorld−vOffset・frag の鍵 +wind・業界の作りを退ける理由）・M5（見本は game-starter に入れない・3d-material.md を広げる・プリセットは guide の節のコードブロック）・M6（WindDoc を表から外し合計 16 h・§6-D に Doc の欄の表）を反映。
- 次の担当: 置き場（§6-C）と口の形・影・windOffsetAt の相談待ち。段 0・1 は文書だけ先に進めてよい（check は段 0 の後）。

## レビュー 2 回目（2026-12-05・plans/foliage-wind.review2.md）
- 85 点（1 回目 72）。M1〜M6 は全部直った。
- 洗い出しの扱い（engine は済・templates と外のゲームは段 2 の頭）は足りる。条件: §7.1 に「engine の中では」と書く・debug/foliage-look/meadow_look_src/ も洗う・段 1 の guide の片は最初から `| defaultWind()` の形。
- 残る must 2: N1 guide のコード片・プリセットが型検査に乗らない（engine のテストに置き check-docs-sync で片と同じ字を見る、か guide からテストを指す）・段 1 の「試作の絵と byte 同じ」を替える／N2 tipDrop の「揺れの強さの割合」を 1 行の式に（全部の層の後の横の量 ÷ strength など）。
- あると良い 5: windOffsetAt は Y 案も安い・WindLayers 1 case で vec4×3 が出せるか・層は amount の後に足す（画素 0 を通りやすく）・flutter が PositionOffset の色に乗る・段 0 (c) は影を受けさせて撮る。

## 第 3 版（2026-12-05・レビュー 2 回目 85 点への直し）
- 第 2 版は plans/foliage-wind.v2.md。N1: §6-E（プリセットは docs/presets/foliage/・engine/test/TestFoliageSample.flix に片と同じコード・check-docs-sync に字の一致を 1 本）・段 1 の確かめを替えた。N2: tipDrop = −tipDrop × min(2, |横の量|/max(strength,1e-6))²（層を足し gust を掛けた後）。
- 条件 3 つ（「engine の中では」・meadow_look_src も洗う・片は最初から | defaultWind()）・T1〜T5 を反映。合計 16.5 h。
- §9 木の節: plans/tree-gen.md はまだ無い（名前だけ）。置き場 docs/presets/tree/・欄の束 shape/look/wind・段 5 は保留。

## 段 1（foliage-1・2026-12-05）
- 置いた物: docs/presets/foliage/{unity,toon,psx}.json（束 scale・shape・wind・color・sky・finish・screen。色は草の stops と quantizeSteps も）・docs/presets/tree/{realistic,anime,psx_conifer}.json（束 shape・look・wind。葉は tree_lab の今の値 leafSize 0.55/1.3/0.85・leafCards 12/14/7）。
- guide: agents-pack/guide/3d-material.md に「草原・揺れる物」の行 4 つ（`bin/fge guide 草原` が当たる）と末尾の「草原の片」。3d.md から 1 行で指す。片は `{ .. | Scene3d.defaultWind() }` の形。
- テスト: engine/test/TestFoliageSample.flix（片 + 草 3 プリセット × 読める・Wind の欄・区画の数・総数・風 1 つ）。check-docs-sync に foliage-snippet（gates.json の docs-sync も 22 本に）。
- 木のテストは §9 段 5 (c) へ回した（段 1 は木の JSON を置くところまで）。
