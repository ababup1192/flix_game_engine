# このゲーム固有の設計原則

## 変更時の確認

World・Doc・入力の型を変更したら関連テストも更新し、`bin/fge check` を実行する。

## 状態の置き場

- 場面の値は場面の enum（`World.Screen` の case の payload）の中に・Doc と描く元は `Res` に。World の一番上の欄に足していかない。

## Doc の欄（値は直書きせず Doc へ。1 つの Doc = src/doc/XxxDoc.flix）

- 形は `GameDoc.flix` と同じ: `Rec = { 欄 = 型 }` を `enum Doc(Rec)` で包み、`spec()` で欄を宣言する（`file`・`defaults` も同じファイル）。
- 欄 1 つ: `DocField.float("heroSpeed", r -> r#heroSpeed, (v, r) -> { heroSpeed = v | r }) |> DocField.range(0.0, 600.0) |> DocField.label("主人公の速さ") |> DocField.group("tuning")`。
  種類は `float`・`int`・`text`・`textList`・`bool`・`hex`（Color）・`choice`。並べるのは `DocSpec.make("名前", List#{ 欄… })`。色は `DocSpec.colorOf(spec, rec, key): Option[Color]`。
- Doc を足す手順: `bin/fge doc new <名前> 'key:型[=既定][[min,max]][@ラベル]'…`（src/doc/<Name>Doc.flix と src/Res.flix の 3 行を書く）→ `bin/fge task doc-schema`（JSON と schema）。choice・record は書かれた Doc に手で足す。

## 3D の場面を作り替えるとき

- 広場が不要なら src/Stage.flix の ground の右辺を Ground.Floor(床の色) にする。広場の装飾と障害物が消え、場所の高さは 0。歩行とカメラは残る。主人公のモデルが不要なら showHero を false にする。
- 開始時に見上げるなら assets/*.walk.json の pitchMinDeg と pitchStartDeg に負の角度を設定する（最小 -20 度）。表紙の向きは Stage.titleYaw（ラジアン）、空の太陽を消すなら Stage.sunDiscIntensity を 0.0 にする。
- 複数の Plugin を併用するときは use Plugin.Population と use Plugin.ProfileMesh のように別々の行で読み込む。
- 回転体は Plugin.ProfileMesh.revolve、曲がった形は loft。頂点は初期化時に作る。
- 材質は Surface.make(色, 仕上げ, 発光強度)。仕上げは Surface.Finish.Matte、Surface.Finish.Metal(粗さ)、Surface.Finish.Translucent(不透明度)。個体色を使うときはメッシュと材質を Surface.neutral() にする。
- 最初にお題の数・動き・視点を確認し、完成時に起動画面と照合する。タイトルは project.json と assets/*.game.json、空・光・霧・後処理は assets/*.look.json が優先。Doc の defaults だけを変えても既存の JSON は変わらない。
- 動きが主役なら、まず1種類を動かしてから背景や固定物を足す。Level.props にまとめるのは固定物だけ。材質は Scene3d.solidMaterial(色) から始められる。
- 開始位置は assets/*.places.json の start。yawStartDeg が 0 なら +Z が正面。最初に見せる物を数個置いて、前進後も視野に残る中・遠景を加える。空と霧は assets/*.look.json でお題に合わせる。
- 仕上げに主役の輪郭と動き、周辺の地形、空と光（assets/*.look.json）、開始視点がお題に合うか確認。スターターの風景がそのまま残っていないか見直す。
- 動く物や光は src/Scenery.flix の build に足せる。初期化時に一度作り、返した関数を毎フレーム順に適用する。複数なら light :: swarm :: Nil。既存のレイヤーを残す。
- 箱や円柱が多い時は単位メッシュと材質を共有し、行列と色だけを個別に渡す。README.md の「動く箱でメッシュを共有する」に例と物理の補間方法がある。
- src/*Example.flix はゲーム側で編集できる。Scenery.build から呼び、形・色・配置・速度はお題から決める。水面と波は bin/fge guide Water3d。
- 完成を報告する前に、依頼された個数と動きがゲームで実際に使われているか確認する。テストが通っても未実装の要件があれば作業を続ける。

## 絵の道

- 出来た画面は `bin/fge render <場面名>` の PNG を Read で見る。画面を操作する道具（computer-use）は読み込まない。
- この雛形の主役は 3D のモデル（`assets/flix_kun.bbmodel` → `flix_kun.glb`）。ドット絵（px の道具・色の門）は 3D の場面には使わない。UI やビルボードにドット絵が要る時だけ 2D 雛形の `bin/fge px build` → `bin/fge px check <sprite.json>` を使う。
- 絵を担当（サブエージェント）へ渡す時は、自分で `/pixel-art` を読まず、依頼文に「先に /pixel-art を読む（ドット絵の時だけ）」と書く。

## このゲームの画風

- **仮置き**（昼の低ポリ・色は LookDoc）。絵を描く前に自分のゲームの画風へ書き換える（`/style-interview`）。書き換えるまでの縛りは雛形の物: 形はコードの多角形 `Shapes`・ベタ 1 色の面を作らない。

## このゲームのカタログ

- 入口は `src/dev/catalog/CatalogBook.flix`（全体の説明・セクション・画面）。部品の名前は `src/ScreenPart.flix`（題と案内・操作の案内・終了の確認）、ルールは `RuleCatalog.flix`、動く説明は `CatalogClips.flix`。敵・武器・道具を足したら、その enum に `GameCatalog.Entry` を付けて `sections` に足す。
- HUD に描く物は `View.hudParts` に足す（画面とカタログの両方に出る）。`View.hudLayers` に層を足した時だけ `View.groups` にも足す。3D の世界の中の物は、敵や道具の enum で名前を付ける。
- 説明の「スターターの見本」は仮の文。このゲームの説明に書き直す（残っているとコミットが止まる）。

## このゲームの BGM

- スターターに曲は入っていない。場面ごとの曲のイメージ（場所・気分・速さ・楽器・動機）を決めてここへ記録し、このゲームのために作る。手順は `bin/fge guide BGM`。

## 骨組みの形

- 表紙（`World.Screen.Title`）から Enter かクリックで遊び（`Play`）へ進む。主人公は `Play` の中にだけいる。
- 三人称。カメラは主人公の後ろを回る（`Plugin.FollowCamera`）。移動は `Plugin.ThirdPerson`、Space でジャンプ。クリックでマウスを取り込んで見回し、Esc で放す。壁があればカメラは手前へ寄る。
- 歩きは engine の体（`CharacterBody3d.moveAndSlide`）。当たりは `Level` の箱（坂は傾けた箱）。見える形と当たりの箱は同じ表（`Level`）から作り、場所の名前と点は Doc（`mygame.places.json`）。
- 終了の確認（`World.Quit`・`Press`・`askQuit`・`e2e/quit.flow`）と、窓の文言は骨組みの一部。

## 動画を撮る

- 撮りたい状況を flow の `start <名前> key=value`（登録は `App.withStarts`）か `start shot:<場面>` で組み、撮る区間を `mark in_<名前>` ～ `mark out_<名前>` で囲んで `bin/fge video e2e/<名前>.flow`（→ `debug/video/`）。表紙から `wait` で歩いて行かない。見本は `e2e/tape.flow`。
- 始まりから先でどうしても待つ所だけ `until <問い> max <秒>`（問いが無ければ `src/dev/E2e.flix` に足す）。`in_<名前>@4` は時間の流れそのものを縮めて見せたい区間だけ。
- 撮る前に `bin/fge flow check e2e/<名前>.flow`（JVM なし）、通る確認は `bin/fge flow run`。

### 三人称カメラの遮蔽

Level の objects には物ごとに分けたメッシュを `Occlusion.auto` で登録する。
walls には地形の壁だけを渡す。木や柱の移動用コライダーは world に登録し、walls からは外す。
フェードさせたくない物は `Occlusion.keepOpaque`、判定不要なら `Occlusion.withMode(Occlusion.Mode.Ignore, item)`。
