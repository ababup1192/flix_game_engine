# お題 C 初稿の「書かなくて済んだ量」引き継ぎメモ（読むだけの調べ）

方法: ゲーム src/test と transcript の応答ごとの出力 tok（thinking 込み・Write 1 回 = 1 応答）。tok/秒 = 120。refactor 0 回・.flix に grep 1 回（engine の `///` 行を並べて API の要約を見るため。名前探しではない）。

## 段 1: 洗い出し（出力 tok の実測。thinking 込み）
Stats 5.6k・Board 3.6k・Battle 15.1k・Shapes 4.8k・Models 6.8k・World 6.8k・SceneView 4.2k・View 9.6k・TestRules 4.9k・
Doc 3 本（StageDoc 2.1k + LookDoc 5.1k + GameDoc 約 2.5k）・Game/Sound/Res/BoardCam/Controls の heredoc 各 1〜2k・Shots 3.1k・
project.json/scenes.json/Doc の JSON を python で書く 3 回 約 3k・snd.star 書き換え 1.2k・lint-rules の exempt json と pub 削り 約 1.5k。

## 段 2・3: 3 種
### 1 自動生成（約 10k tok = 85 秒）
- Doc の欄が 4 か所に重複: `Rec` 型・`defaultRec`・`spec` の getter/setter 1 行・assets の JSON（python で手書き）。GameDoc 76・LookDoc 57・StageDoc 95 行 + JSON 3 本（180 行）。約 6k tok。
  schema だけが生成済み。打ち手: Rec 1 つの宣言（欄・型・既定・範囲・ラベル）から Rec/defaults/spec/JSON を書く `bin/fge doc new`（engine 拡張。汎用性: どのジャンルでも Doc は要る）。
- 場面名が 3 か所（Shots.names・project.json shots・scenes.json）・sounds が 3 か所（snd.star・project.json sounds・Sound の Se/Bgm enum と name 対応）。約 3k tok。
  打ち手: `snd build` が project.json の sounds を書く・`shot add <名前>` が 3 か所を足す。
- lint の local.json（view-perf exempt・state-shape）と pub-no-caller 削りを python で 約 1.5k tok → 門の検査を書く時の hook へ（時間の notes 打ち手 2 と同じ）。
### 2 engine へ（約 10k tok = 85 秒）
- Shapes.flix（box・prism・spike・ring・frame・flat・facing の巻き向き合わせ）76 行 約 3k tok + 巻きの向きの手直し。engine に Mesh3d のプリミティブ生成が無い（search prism/cylinder/pyramid 0 件）。お題が「エンジンのコードの形」を指定。Godot BoxMesh/CylinderMesh・Unity 組み込み・Bevy Cuboid/Cylinder/Cone と同じ。汎用性が最も高い。
- 高さつき升の地形メッシュ（Models.terrainOf 30 行 約 1.2k）・3D 盤の升 ⇔ 世界（worldX/worldZ/topY/spotOf）と画面の点の下の升（BoardCam.spotUnder 32 行 + TestPick 22 行 約 1.7k）。`Ray3d.hitPlane` が無く自前。階段状の 3D 盤は SRPG・ローグライクにも要る。
- HUD の panel/bar/centered/left/button（View.flix 63〜97 行 約 1.2k）+ 座標の手計算（View 全体 9.6k のうち配置の数字が大半）。engine に UiWidget/Flex/UiMenu はあるが、「押せる箱 1 行」が無い（Unity は GUI.Button 1 行・Godot は Button ノード）。
- 波の出現表・敵が道を進む・追尾弾・飛び散る粒（Battle の parseWave/release/moveEnemy/flyShots/debrisOf 約 3k）。ゲーム固有が混じる。見込みは半分。
### 3 道具に気づかなかった（約 5k tok = 40 秒）
- Board の BFS（distances/spread/stepToward/pathFrom 45 行 約 1.5k）→ `FlowField.build/downhill`（4/8 方向・同着の順が固定）。parse の字の格子 → `Grid.cellsOfRows`/`dimsOfRows`。transcript に FlowField・GridSearch・Grid の語は 0 回。
  game の AGENTS.md の早見表は ZStack/withHudView/shape だけで、盤・経路の行が無い。`docs/modules/map.md` の 1 行目に「タイルのマス目と移動範囲 → Grid/GridSearch」「群れが同じ相手を追う → FlowField」があるが、読みに行く入口が無い。
- Stats.nextRandom/pickFrom/offer（LCG 18 行 約 0.8k）→ `Hash01.pickBy`/`indexOf`。
- Battle.Tally + Sound.cuesOf の前後差（約 1.4k）→ `Emit` + `Emit.since`（App.withAudio の例がある）。
- stepCam の smooth（0.3k）→ `Curve.Ease.SmoothStep`。debris/spark の age 管理（0.8k）→ `Fx.derive`/`Lifetime`。
- `.shape.json` + `bin/fge shape` は Blender が要るのでお題（モデリング道具禁止）では使えない。

## 段 3: 合計
全部入れて約 25k tok = 約 3.5 分。実際に採れる見込み（生成 70%・engine 60%・案内 70%）で 約 2.2〜2.5 分。
時間の notes の打ち手 4（盤・経路・波の部品）と重なる分を除くと上積みは約 2 分。重ならない物: Doc 生成・Shapes・案内の 1 行。
