# templates-out 段 3（3D 骨組み game-starter-3d）の引き継ぎメモ

## 段 3a（2026-12-06・調べる → 作る → 確かめる）

### 作った物
templates/game-starter-3d（2D の game-starter の Makefile・flix.toml・devbox・project.schema を写し、retro3d の歩き・マウス取り込み・後がけ・場所の Doc を向けた）。
src: Shapes（多角形の道具）・Hero（flix くん）・Level（広場と当たりの箱）・OrbitCamera・World・Res・Controls・View・SceneView・Game・Main・Starts・Shots・E2e・DocSchemas・ZOrder・
GameDoc・WalkDoc・LookDoc・KeysDoc・PlacesDoc・render/SceneRender。test: TestDocs・TestRules・TestStarts・TestLevel。lint/rules.flix は 2D の写し（このゲームの表だけ直した）。

### 画風 A（昼の低ポリ）
太陽の影（Scene3d.directionalShadow）・グラデの空＋空の太陽・霞（fog）・PostStack（AgX・露出・色の掛け目・ブルーム・ビネット・FXAA）。値は LookDoc。psx 欄は true で Resolution.Design＋Scene3d.withPsx(psxPreset) を掛けるだけ（画面の粗さの切り替え）。

### 形（glb なし）
Level と Hero は Mesh3d.Polygon の列から作り、Res が 1 度だけ組む（毎コマ作り直さない）。広場 = 高さ 0.6 m の台・南 3 段（0.2 m ずつ）・東の坂（傾けた Box3d）・噴水・木 3 本（本数・高さ・向き違い）・樽 3・木箱 3・石 3・街灯。
当たりは CollisionShape3d.box3d（坂だけ ax・ay・az を傾けた箱）→ CollisionWorld3d.build(2.0, boxes)。外の縁に見えない壁の箱 4 枚（地面の端から落ちない）。
flix くんは部品 9 つ（体・頭・帽子・目 2・腕 2・脚 2。2D の sprite の配色: 帽子と手足は生成り・顔と体は緑・脚は濃い青緑）。歩き・瞬きは「部品ごとの行列（関節の位置で回す・目は縮める）」だけ毎コマ替える（Hero.instances）。

### 歩きの手触り（測った根拠）
- 2D の GameDoc.heroSpeed = 120 px/秒・主人公の絵 24 セル × spriteScale 2 = 48 px・歩きの clip（3 コマ・PingPong・8 fps）= 周期 0.5 秒 = 毎秒 4 歩（1 歩 30 px = 0.62 身長）。
- 3D の主人公は身長 1 m に写す → speed = 120 / 48 = 2.5 身長/秒 = 2.5 m/秒・stride = 0.6 m（4.2 歩/秒で絵の毎秒 4 歩に近い）。
- retro3d の WalkDoc: speed 1.3（怖い場面なので遅い・目の高さ 1.5 m で 0.87 身長/秒）・dashSpeed 2.4・turnDegPerSec 80・mouseDegPerPx 0.15。向きの速さとマウスの感度は retro3d の値をそのまま採った（歩く速さは 2D に合わせた）。
- カメラ: 距離 3.6 m・見る点 足元 +0.8 m・見下ろし 22°（4°〜70°）・縦 50°（hd2d の見下ろし 15〜50° の中・主人公が画面の約 3 割）。

### 三人称カメラの壁寄せ（書けた）
OrbitCamera.reach: 見る点から目の向きへ 0.15 m ずつ進み、半径 0.25 m の球が箱（Level.boxes・坂の傾いた箱も同じ問い）に食い込む最初の手前で止める（下限 0.4 m）。
地面の箱も入るので、見上げすぎて地面の下へ潜らない。TestLevel.testCameraStopsInFrontOfAWall で見ている。engine には何も足していない。

### 行数（コードのみ・コメントと空行を除く）
src 863（上限 900 の内）。上位: World 119・Level 86・SceneRender 71・LookDoc 65・Hero 50・Shapes 46・View 45・WalkDoc 44・Controls 44。test 126・lint/rules 136（上限の外）。
**音（足音・風の合成）は 3a に入れていない**（残り 37 行では SfxRender ≈ 60 行が収まらない）。3b へ回す: 案 ① 合成を縮めて足す（行数は 900 を超える見込み → 上限を決め直す）② wav をコミットして Sounds（約 25 行）だけ足す。

### 入れていない物（3b 以降）
音・web（WebMain・project.json の web・TestShaderVariants・shader-variants.json）・tape（FlowVideo）・title.png は 2D の物の仮置き（画風 A の title を撮り直す）・reference の SHA256SUMS・withPreload3d。

### 計画とのずれ・引っかかり
- Flix の予約語: `instance`（関数名）・`mod`（Float64.mod は無い。Float64.modulo も無いので floor で書いた）。
- engine の名前の索引は engine 直下で引く（テンプレの中で引くと engine の名前が出ない）。
- 描き出し（CPU・FGE_GPU=off）は 1 枚あたり約 3.5 分かかる（3D の影つき）。render-all（5 枚）は約 17 分。

### 3a の門の結果（12-06）
- game-starter-3d: make check OK・make test 21 件緑・make lint-flixlint 緑・e2e walk/quit/title 緑（walk: 台の南まで 1.21 m・坂の上まで 6.88 m）。
- 描き出し 5 枚（title main walk ramp quit）は debug/starter3d/ へ。walk と main で主人公の形（帽子・顔・手足の振り）が読める。
- Makefile の new-game-check に 3D（build/new-game-check-3d・TEMPLATE=game-starter-3d）を足した。3D の産声は描き出しが CPU で約 17 分かかる。
