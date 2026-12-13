### 3D の重さ（引いて使う）
summary: 3D の重さ（staticGroup・draw call・GPU・ブラウザ版の 3D の起動）
keywords: placeMany, 一括配置, 自動配置, 自動バッチ, 固定物, looseBatchable, groupedPerFrame, lod, LOD, Cross-fade, 木の段, 点光源の影, 区画, 群れ, staticGroup, 建物, 柱, 動かない物, 3D の群れ, 人 500 体, instances, draw call, MultiMesh3d, animated, 影の地図, rebuild-hint, glb, 256 MB
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 毎コマの View で staticGroup・形・絵・材質を作っていないか調べる | `bin/fge view-perf`（コミット時は足した行だけ・`--all` で全部）・直し方: 読み込みで 1 回作り Resources に置く（軽い所は view-perf.local.json の exempt に理由つき） |
| 背景と動く物を同じ 3D シーンに置く | 読み込み時に作った背景を `{ instances = List.append(actors, street) \| scene }` へ。GL・WebGPU のインスタンシングが有効なら、リストの同じ位置で内容が 3 フレーム変わらない対象が計 64 個以上あれば自動でまとめる。途中に動く物があっても、別に `groups` があってもよい |
| 3D の固定物（建物・柱・格子・照明）を大量に一括配置する | 読み込み時に `let addStreet = Scene3d.placeMany(prototype, rows)` を 1 回だけ作り、View で `scene \|> addStreet`。rows は `{ kind, at }` の List、prototype は種類から `{ mesh, material }` を返す関数。個別・staticGroup・MultiMesh は自動選択。個別の回転や名前は `Scene3d.meshInstance` に行列を渡し、`Scene3d.withName` で名前を付けて `instances` へ |
| 固定物を ID で外す・グループ全体の色を変える | 読み込み時に `Scene3d.staticGroup` を作り、View で `groups` に載せる。外す ID が変わったときだけ `Scene3d.withoutItems`。全体の色は `Scene3d.withGroupTint` で毎フレーム変更できる |
| 車体の動きに子のドアや座席を追従させる | `child \|> Scene3d.withParent(parentMatrix)`。材質や影の指定はそのまま |
| 3D の群れ（群れ 3D）・3D で数が多い物の置き方を選ぶ（人 500 体・弾・草・町・敵） | 通常は `Scene3d.meshInstance` を `instances` へ。骨や個別の材質も使える。同じ形が大量に動く場合（目安 2,000 体）は、初期値と時刻で決まる装飾なら `MultiMesh3d.animated`、物理などで行列を持つなら `MultiMesh3d.build(形, n, i -> 行列)` を `multiMeshes` へ（engine の `docs/scene3d.md`「物の置き方を選ぶ」） |
| 初期値と時刻で 3D の粒・群れを動かす（GPU アニメーション） | 起動時に `MultiMesh3d.animated(rc, setup, motion)` でモードごとの動きを作る。`motion` は `item(s -> s#speed)` などの個体値と `frame(f -> f#time)` などの共通値を選び、モードから `position`・`rotation`・`scale` の式を返す関数を作る。View では共通値だけ渡す。例は engine の `docs/scene3d.md` と `bench/astral/src/Crystal.flix` |
| MultiMesh3d の移動・回転・拡縮だけ変える | 色と材質は初回に設定し、`群れ |> MultiMesh3d.withTransforms(i -> Mat4.trs(位置, 回転, 倍率))`。回転はラジアンの Vec3。一部だけなら `群れ |> MultiMesh3d.withTransformsIn({start = 10, end = 20}, worldOf)` で元の添字 10〜19 だけ計算する。静止中は同じ群れを再利用。 |
| 3D の木・岩を遠くほど粗い段へ替える（lod・LOD）・段が替わる所が急に見える・ちらつく | 区画ごとに段の数だけ `Scene3d.staticGroup`（"lod:区画:段"）を読み込みで 1 回作り、毎コマは今の段の集まりだけ `groups` へ。段は画面での高さの割合 `frac = 高さ ÷ (2 × 距離 × tan(fovY/2))` と降順のしきい値で決め、**ヒステリシス**（粗い側へは しきい値 × 0.9 を割った時・細かい側へは × 1.1 を超えた時だけ）と **tick**（0.4 秒ごとにだけ評価。tick の間は何もしない）で行き来を止める。段が替わった区画だけ次の tick までの 0.4 秒、集まりから外して個別の物 2 段を重ねる（前の段 `Scene3d.withDitherOpacity(o)`・次の段 `Scene3d.withDitherComplement(o)` と `withInstanceCastShadows(false)`。**同じ o**（= 1 − 進み）を渡すと画素が重ならず欠けない）。同時に fade する木の本数に上限を置き、超えた区画は fade 無しで即替える。**木ごとに段を決めない**: (区画, 段) の集まりが 16 → 約 30 に増え、tick のたびに `withoutItems` の作り直しが山になる（p99 3.1 → 10.7 ms）・区画ごとの fade は +0.00 ms。`ditherOpacityOf(i) < 1.0` で透かし中かを読まない（補いは 1〜2）・fade 中の個別の物は `staticGroup` へ入れない（engine の `docs/scene3d.md` の dither の節） |
| 点光源の影（たいまつ・街灯の `pointShadows`）がある場面で 3D の群れ（MultiMesh3d・人・弾）が数百体を超える・影の区画分け | 群れを最初から地面の格子（区画）ごとの `MultiMesh3d` に分けて `multiMeshes` に並べる（1 本の群れだと灯り 1 本 × 面 6 つごとに全員を描く・区画の 1 辺は点光源 range の約 1.1 倍・8×8 など細かすぎると draw が増えて逆効果・人 500 では分けなくてよい・engine の `docs/performance.md`「点光源の影と群れの区画分け」） |
| 3D の絵が「場面の絵が 256 MB を超えて使われている」 | `"gltf": { "maxNormalSide": 1024 }`（絵は `maxTextureSide`）・`Texture3d.limitSize(1024)` → 足りなければ `scene3dTextureBudgetMB`・枚数は `scene3dTextureBudgetCount` |
| 3D のビルボード（木・人の板が数百枚）で draw が多い | 同じ絵の板を `scene#billboards` に続けて並べる（板を staticGroup にしない・前後の順を崩さない・engine の `docs/scene3d.md`「ビルボードの draw の数」） |
| 3D の GPU の重さが影の地図か色の pass かを分ける | `FLIX_GE_FRAME_STATS=1 FLIX_GE_GPU_TIMER=1 make run`・積まない `FLIX_GE_SKIP_3D_DRAWS=shadow\|color`・画素を減らす `FLIX_GE_WINDOW_SIZE=960x540`（自前で timestamp を打たない・engine の `docs/performance.md` の §11） |
| 外から毎秒の FPS を標準出力で読む | `FLIX_GE_FPS_EVERY_SECOND=1 make run`（自前でカウンタを書かない） |
| 見える窓の fps が engine の重さか画面待ちかを分ける | `FLIX_GE_FRAME_STATS=1` の `画面待ち`・present なしは `FLIX_GE_HIDDEN=1 FLIX_GE_WINDOW_SIZE=<幅>x<高さ>`（画面ロック中の fps は使えない・HiDPI は画素が倍） |
| draw call がまとまらなかった理由を見る | `App.withDiagnostics` → `draw2dCounts#batchBreaks`・`scene3dCounts#batchBreaks`・コードなしは `FLIX_GE_FRAME_STATS=1 make run`（自前で GL のログを数えない・engine の `docs/performance.md`「draw call がまとまらない時の読み方」） |
| 3D で初めて出る物のコマが跳ねる | `App.withPreload3d({ textures = .., variants = .. \| App.preload3d(key, instances) })`（点光源の影・Physical は `Scene3d.preloadVariantOf(場面)`・engine の `docs/scene3d.md`「初めて出る物を先に上げる」） |
| 動かない物の集まりを初めて見せるコマが止まる・暗転を明けたくない | 何も書かない（engine が先に作り黒で覆う）・起動の 1 回にまとめる時だけ `App.withPreload3d({ groups = .., scenes = .. \| App.preload3d(key, _ -> Nil) })`（`Scene3d.isPreloaded` で暗転を手で書かない） |
| 区画を順に載せる場面で新しい区画のたびに画面が黒くなる | `App.withAutoPreload3d(App.AutoPreload3d.PopIn)`（黒を出さず外すだけ・`Off` は描いたコマで作る） |
| `@static-group-rebuild-hint` が出る（F3 の `remade groups`） | `withoutItems` は外す組が替わった時だけ新しい値にする・毎コマ出入りする物は instances へ（`withGroupTint` の色は毎コマ変えてよい） |
| `@material-rebuild-hint` が出る（F3 の `remade materials`） | 材質は読み込みで 1 回作り Resources に・毎コマの数は `Scene3d.withParams`・1 体ごとは `withTint`・`withDitherOpacity`（View で `Scene3d.material` と ShaderDoc の木を組まない） |
| 太陽の影でカメラを動かすたびに `@shadow-cache-miss-hint` | `{ snapCells = 4 \| Scene3d.directionalShadow() }`・固定物の配置順や材質が毎フレーム変わっていないか確認（影の distance を自前で丸めない） |
| ブラウザ版で物が描かれず `web/shader-variants.json に無い` | `make run` でその 3D の場面を一度通し `web/shader-variants.json` を git に入れて書き出し直す・遊ばずに出る場面は `test/TestShaderVariants.flix`（`ShaderVariants.missingFrom`）を写す |
| 押してから最初のコマが重い・最初の数秒が黒い | `App.withPreload3d` に groups・scenes・instances・variants・textures を宣言（ゲームは待ちを書かない・engine の `docs/startup.md`「最初のコマの前に先に作る」） |
| ブラウザ版で後から届く glb でコマが止まる | 何もしなくてよい（`web.deferred` の glb は Web Worker で解く・コードは変えない） |
| 後回しの 3D の部屋をタイトルの後に区切って読む | `BackgroundLoad.start` + `App.withBackgroundLoad` + `App.withDecodeBudget`（暗転の `Covered` で解く・engine の `docs/startup.md`「ループの中で区切って読む」） |
| 置いた物の内訳と止まったコマを読む | `wasm.diag.scene3d.instances` の `looseBatchable` は動く物も数える。固定物ならリスト順・材質の変化・自動バッチの条件を確認。`groupedPerFrame` はグループ内でも毎コマ処理される（engine の `docs/live-device.md`）・最後のコマは `GET /diag`（PC は `curl localhost:<DEBUG_HTTP_PORT>/diag`・頁は `{"op":"rd","raw":"GET /diag"}`） |
