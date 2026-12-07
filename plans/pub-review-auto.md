# pub レビュー: 性能の使い分けを engine が自動で決められる口

調べ物のみ（コードは直していない）。材料は `docs/performance.md` §12 と「3D の View を書く前の表」・`docs/scene3d.md`「物の置き方を選ぶ」・`docs/startup.md`・`docs/api-digest/engine_world.md`。
呼び手の数は字で数えた概数（templates + bench / 外のゲーム 15 本。lib・build は除く）。
**engine は今すでに「条件を見て 1 回だけ知らせる」所まで来ている物が多い**（`@same-shape-hint`・`@static-group-hint`・`@material-rebuild-hint`・`@static-group-rebuild-hint`）。
知らせる条件を engine が持っている = 自動にできる材料が既に届いている、という意味で上位に置いた。

## 表（効く順・上位 12）

| # | 候補（使い分けを強いている口の組） | 今の使い分けの条件 | 自動で決められるか（判断の情報は届いているか） | 自動にした時の口の形 | 自動にすると困る場合 | 呼び手 | 手間 | 効き目 |
|---|---|---|---|---|---|---|---|---|
| 1 | `Scene3dCmd#instances`（1 体ずつ）と `MultiMesh3d.build` | 「同じ形と材質の動く物が 2,000 体以上なら MultiMesh3d」（scene3d.md） | 届いている。`ScenePlan.noteSameShapeHint` が「同じ形と材質の候補が N 体」を既に数えている（`Render3d.ScenePlan`） | 口は 1 つ（`instances`）。描き手が、同じ形・同じ材質・不透明・骨なし・名前や lightmap の無い物の並びを内部で MultiMesh 相当の「並びを直に上げる 1 回の instanced draw」へ回す。`MultiMesh3d.build` は残す（行列を関数で作りたい時） | 半透明は順序が崩れる（対象外にする）。F8 の名前・当たり（1 体ずつ選ぶ）は instances 側の記録を残す必要。閾値（2,000）を外から変えたい場面は少ない | 場面 3 本の templates/bench・外 2（MultiMesh 利用が少ない = 使い分けが伝わっていない） | 中（描き手 2 つ GL/WebGPU・CPU は不変） | 大（動く群れの CPU が 1 コマ 20→5 ms の桁。ブラウザ・スマホ） |
| 2 | `Scene3d.material`/`withAlphaBlend`/`withParams` を毎コマ作る と 読み込みで 1 回作って持つ | 「材質は読み込みで 1 回作って Resources に持つ」（performance.md 表）・`@material-rebuild-hint` | 届いている。hint は「前に組んだ材質と同じ木を新しく作った木で 30 コマ続けて受けた」を既に見分けている | 口は同じ。材質の木を中身（構造）の鍵で intern して、参照が違っても同じ木ならプログラムの表を引き直さない。`withParams` は残す（値だけ変える最短の口） | 木の構造ハッシュ自体のコスト（毎コマ N 材質 × 木の大きさ）。大きな木で逆に遅くなるなら参照が同じ時は鍵計算を飛ばす | `Scene3d.material` は templates/bench 39・外 14（毎コマ呼ぶ数は未確認） | 小〜中 | 中（毎コマの表引きが消える。ゲームが毎コマ作る癖を直さなくてよい） |
| 3 | `instances` に置く動かない物 と `Scene3d.staticGroup` | 「動かない物 2,000 超は staticGroup」・`@static-group-hint` | 半分届いている。置いた物の数は数えている。**動かないか**は、前のコマと同じ参照・同じ値の並びかで取れる（1 コマ前の並びの先頭から参照で比べる） | 口は `instances` のまま。同じ並び（参照か先頭からの構造）が続いたら、描き手が内部で名前なしの集まりとして持ち越す。`staticGroup`（名前つき・先読み・`withoutItems`・影の控え）は残す | 参照が毎コマ違うゲームは効かない（その時は今の hint のまま）。毎コマの比較が O(n)。影の控えに入ると影の更新の時期が変わり得る（画素が変わる恐れ・小）。集まりの中の物は 影の束から外れる（scene3d.md） | `staticGroup` は templates/bench 50・外 42（外は読み込みで作っていて使い分けは概ね正しい。誤用の確証は無し） | 中〜大 | 中（使い分けを知らない新規ゲームで大。既に使っているゲームは変わらない） |
| 4 | `App.withPostStack`（毎コマ Stack を返す）と `App.withPostStackParams` | 「Stack は読み込みで 1 回・毎コマ変える数は Params だけ」・forbid `post-stack-per-frame-stack`（知らせ） | 届いている。`withPostStack` の戻りの Stack を構造で比べられる（Params 以外の骨組みの違い = 作り直し） | 口は `withPostStack` 1 つで足りる。engine が Stack を骨組みの鍵で intern し、Params に当たる欄の違いだけなら骨組みを組み直さない（`withPostStackParams` は互換で残す） | `noiseSize`・`mask` はプログラムを作り直す欄（今も作り直し）。構造比較のコスト | `withPostStack` templates/bench 19・外 16（毎コマ組み直しているのは bench/hd2d_town・demo-repro-lab・voxel_delivery の `w ->` 形の約 5 本）・`withPostStackParams` 8・外 0 | 小〜中 | 中（毎コマの骨組みの組み直しが消える。外のゲームは Params の口を 0 本が使っている = 使い分けが伝わっていない強い根拠） |
| 5 | `App.withStaticLayer(s)`（key を自分で付ける）と 2D の多角形の毎コマ列 | 「動かない絵の一部だけ変わるたびにコマが止まる → `withStaticLayers` で区画に分け、key に世代番号」（performance.md「静的層を区画に分ける」・約 8,000 個で 1 コマ 43 ms） | 部分的。多角形の列の中身は engine に届く。**どれが前のコマと同じか**は構造で比べられる。区画の大きさ（16〜32 マス）は engine は知らない（位置から割る手はある） | 口は列 1 つ。engine が連続した多角形の run を位置か件数で内部の区画に割り、run ごとの構造ハッシュが前と同じなら GPU バッファを持ち越す。key を書く口は残す | 同じ z の中の前後が区画をまたぐと変わり得る（画素が変わる恐れ）。毎コマ全件のハッシュ（8,000 個）が CPU を食う。headless の `noteStaticItems` の申告も要る | `withStaticLayer` templates/bench 7・外 8、`withStaticLayers` 外 4 | 大 | 中〜大（2D の大きな地形・掘れる地図のゲームに限る） |
| 6 | `App.withPreload3d`（textures・variants・groups を宣言） | 「初めて出る物のコマだけ跳ねる → `withPreload3d` で先に宣言」・staticGroup は既に engine が自動で暗転して先作り（scene3d.md「engine が自動で暗転する」） | 一部だけ届いている。`staticGroup` と `scenes` は engine が View の答えから集めている。**textures と variants（点光源の影・Physical の変種）** は場面が初めて出るまで分からない | 口は無くせないが、起動時に Doc・glb から参照している絵の名前を engine が集めて先に上げる（宣言の `textures` は不要になる）。`variants` は `Scene3d.preloadVariantOf(場面)` を宣言から外す | 先に上げるとメモリと起動が増える。参照が動的（名前を組み立てる）な絵は拾えない | `withPreload3d` templates/bench 8・外 10 | 中 | 中（初出コマの跳ねだけ。起動前の 1 回払い） |
| 7 | `App.withDecodeBudget`（`Idle(ms)` / `Covered(ms)` を World から返す） | 「タップ待ち・タイトルは `Idle`・暗転中は `Covered`。既定は `Idle(4)`」（startup.md） | 半分届いている。engine は自動の黒（`autoPreload3d` の Cover）を出している時を知っている。コマの余り時間も測れる（コマの実時間 − 仕事） | 既定を「余った ms を使う」に（Cover 中は `Covered`・それ以外はコマの余りから出す）。`withDecodeBudget` は上書きとして残す | 解く時期が実機の速さで変わる（headless では固定にする）。遊んでいる最中の止まりを避けたいゲームが Paused を返す必要は残る | `withDecodeBudget` 外 9・templates/bench 3（外はどれも自前の `Controls.decodeBudget` に同じ形の分岐を書いている） | 中 | 中（外のゲームが毎回同じ分岐を書いている重複が消える・効き目は読み込み中の止まり） |
| 8 | `MultiMesh3d` を区画ごとに分ける（点光源の影があるとき） | 「点光源の影があり群れが数百体を超えるなら区画（点光源 range の 1.1〜1.3 倍）ごとの `MultiMesh3d` に分ける」・灯り 1 本・500 人以下は分けない（performance.md） | 届いている。場面に点光源の影の灯りの range と群れの境界が来ている。分けない方が良い条件（灯り 1 本・500 人以下）も数字で書かれている | 口は `MultiMesh3d` 1 つ。描き手が、点光源の影の pass だけ群れを区画に割って面ごとに視錐台で振り分ける | **画素が変わる恐れ**: 描く順が変わり、重なる縁の画素が数十〜数百（921,600 中 40〜260・最大 ±80）変わると performance.md が測っている。区画の割りが draw 数を増やす（細かすぎると逆効果）ので閾値は外から変えたい | `MultiMesh3d.build` templates/bench 4・外 2 | 大（影の pass の描き手） | 大（1,999 人・灯り 4 本で 2.87→2.06 ms・1 灯り 4 本以上で効く）が、効くゲームが少ない |
| 9 | `withoutItems` の組が毎コマ替わる staticGroup と、外した物を `instances` へ足す形 | 「動かす物・色を変える物は `withoutItems` で外して instances へ」・`@static-group-rebuild-hint`（30 回/300 コマ） | 届いている。hint は作り直しの回数を既に数えている | 口は同じ。外す組が替わる時、集まりの持ち越しを作り直さず差分で更新する（外した物を内部で別の並びに移す） | 差分更新の仕組みが描き手 2 つ分要る。全部作り直しより遅くなる境（外す物が過半）は今まで通り作り直す | `withoutItems` 外 5・engine 内 9 | 大 | 中（出入りの多い町・扉・拾う物） |
| 10 | `MultiMesh2d` と `Sprite` の列（2D の同じ絵が多い時） | 「2,000 個以上・当たりに使わない・足元順で入り組まない → MultiMesh2d」（performance.md の 5 問の木）・速い道に乗らない群れは `[render] 群れ …` で 1 回知らせる | 半分。engine は連続した同じ絵の Sprite を batch に束ねて draw call は減らしている（`draw2dCounts#batchBreaks#texture`）。**item を 1 個ずつ確保する分はゲームの側の出費**で、engine の中では消せない | 口は増やさない。engine の中でできるのは「速い道に乗らない群れ」（同じ z の後ろに Sprite・Box・字・面がある）を乗せる広げ方で、それは使い分けでなく実装の穴埋め | 当たり・選択・足元順の入り組みは engine は知らない。Sprite を 1 個ずつ作る確保はゲームのコード | `MultiMesh2d.build` templates/bench 3・外 0 | 小（速い道を広げるだけ） | 小〜中（群れを使うゲームだけ・絵は変わらない） |
| 11 | `scene#billboards` の並び（同じ絵を続けて並べる） | 「同じ絵の板を続けて並べる。来た順は描き手が崩さない」（performance.md 表・scene3d.md「ビルボードの draw の数」） | 届いている。engine は並びと絵の種類数（`billboardRuns`・`billboardImages`）を数えている。重なりの前後が来た順で決まるため並べ替えは勝手にできない | 口は同じ。重ならない板（外接球が離れている・不透明の cutout）に限り、描き手が絵ごとに入れ替えて 1 回の instanced draw に束ねる | **画素が変わる恐れ**: 半透明・重なる板は前後が変わる。不透明 cutout なら深度で同じになるはずだが要検証。境目の判定の CPU コスト | `billboards` templates/bench 29・外 5 | 大 | 中（draw call が数百のビルボード町） |
| 12 | `App.withPipelinedRendering`（規則と描くを重ねる） | 「規則と描くのが直列で 60 fps を割る → 付ける」（performance.md §11・§12） | 届いている（フレーム時間・コマの内訳は診断が持つ）が、**付けると入力から画面までが 1 コマ遅れ、決定性の取り方が変わる**ので、条件で自動は危うい | 勧められるのは「割っている時に 1 回だけ知らせる hint」まで（今は無い）。自動の切り替えは勧めない | 入力の遅れ・headless の描き出しとの食い違い・リプレイ | 全リポで 0（誰も使っていない = 使い分けが伝わっていない） | 小（hint のみ） | 小〜中（気づいてもらうだけ） |

## 集計

- 候補 12 件。engine の中で自動にできる（情報が既に届いている）のは 1・2・3・4・8・9 の 6 件。残りは一部の情報が足りない（5・6・7・10・11）か、勧めない（12）。
- **画素が変わる恐れのある物は 4 件**: 8（点光源の影の区画割り・数十〜数百画素と測定済み）・11（ビルボードの並べ替え）・5（区画をまたぐ同じ z の前後）・3（影の控えが入ると影の更新の時期が変わり得る・小）。
- 1・2・4・9・10 は絵を変えない作りにできる（1 は半透明・骨つき・名前つきを対象から外す前提）。

## 自動にしない方が良い（人の判断が要る）

- `SpatialGrid.buildBy`・`FlowField.build`・`GridSearch`: 計算量の違うアルゴリズムの選び方で、半径・歩数・並びの意味がゲームの規則。engine は N（人数）と意味を知らない（performance.md「N を決めるのはゲームで、エンジンは N を知らない」）。
- `Clock.tick` の間引き・`Scene3d.withCastShadows(false)`・`MultiMesh3d.withCastShadows(false)`: 飛ばすと見た目か `justPressed` が変わる、ゲームの絵作りの判断。
- 描き手の画質の既定を勝手に切る（MSAA を切る・影の地図の大きさ・LOD）: 絵が変わる。scene3d.md も「自動では切らない（見た目が揺れる）」と書いている。
- `withPipelinedRendering` の自動切り替え（12）・`withDecodeBudget` の `Paused`（文字送り中など）: 入力の遅れと決定性・遊びの意図に関わる。
- 1 体ずつ選ぶ・光らせる物を `instances` に残すか MultiMesh に寄せるかの判断（当たりの有無はゲームの意味）。

## 外のゲームから見えた使い分けの誤り（強い根拠）

- `withPostStackParams` を外のゲーム 15 本のどれも使っていない（`withPostStack` は 16 回）。毎コマ `w ->` で Stack を作る形は bench/hd2d_town・demo-repro-lab・voxel_delivery。4 の自動が効く。
- `withPipelinedRendering` は全リポで 0。12 の hint が要る。
- `MultiMesh3d.build` は外で 2 回・`MultiMesh2d.build` は 0。群れの多いゲームは外に無いため、1・10 の誤用の実例は未確認（根拠が弱い）。
- `staticGroup` は外 42 回すべて読み込み側で作っており、誤用の確証は見つからなかった（3 の効き目は新規ゲーム向け）。
