# このゲーム固有の設計原則

（ここに、このゲームだけの原則を書く。共通の作法はエンジン側の AGENTS.core.md が
sync で AGENTS.md に入るので、重複して書かない。書いたらこのゲームのフォルダで
`make sync-agents` を打って AGENTS.md に反映する。）

例:
- 画面に文字を出さない。すべて絵と音で伝える。
- プレイヤーは死なない。失敗は時間の損だけで表す。

## 書き方の決まり（check の回し方）

- 雛形の src は全部を cat しない。`bin/fge refactor outline <ファイル>` で目次を見て、要る宣言だけ `bin/fge refactor show <Mod.名前>` で読む。
- 自作する前に `bin/fge guide <やりたいこと>` で engine の部品を引く（盤・経路・乱数・なめらかな変化・形など）。
- 1 つのモジュールは 1 回の Write で最後まで書き切る。モジュールを書き終えるまで `bin/fge check` しない（書きかけの間の赤は、まだ直していない他のファイルの赤が混ざるだけ）。
- World・Doc の欄・入力の欄を作り替えるなら、最初の check の前に雛形の test（`TestLevel`・`TestRules`・`TestShippedHero`・`TestShippedLevel`・`TestStarts`）を `git rm` する。雛形の World を前提にしているので直すと 1 本ずつの往復になり、緑になる直前まで赤が残る。新しい test は check が緑になってから自分の World に合わせて書く。`src/dev/render/*.flix` は消さず、World の名前を変えたら一緒に直す。
- check が落ちたら `.test-logs/check.log` の全部のエラーを見て、まとめて 1 回で直す（1 つのエラーに 1 手を使わない）。
- 書く前に避ける Flix の落とし穴:
  - 予約語は欄・変数・関数の名前に使えない: `def` `case` `from` `run` `type` `mod` `enum` `fix` `as` `into` `spawn` `region` `project` `solve` `inject` `handler` `query` `select` `where`
  - `Option.isSome`・`orElse` は無い → `Option.nonEmpty`・`Option.isEmpty`・`Option.getWithDefault(既定, o)`
  - `Math.*`・`Float64.sqrt/sin/cos/pi/clamp` は無い → engine の `Num`（`use fge::{Num}`）: `Num.sqrt`・`Num.sin`・`Num.pi()`・`Num.clamp(lo, hi, x)`・`Num.clampInt(lo, hi, x)`
  - `Either` は無い → `Result[e, a]`（`Ok`・`Err`）か自分の enum。`Int64.fromInt32` は無い → `Int32.toInt64(x)`。`Float64.compare` は無い → `a <=> b`。`Int32.clamp` は使えない → `Num.clampInt`
  - `Array.fill` は無い → `Array.repeat(rc, n, x)`。engine の型は mod の頭に `use fge::{名前}`（`bin/fge engine-uses` で足せる）
  - record の更新は `{ 欄 = 値 | r }`（元の record が右）。record は Eq を持てない（比べるなら 1 欄の enum で包む）
  - `///` は宣言（`def`・`type`・`enum`・`mod`）の前にだけ書く。record の欄の前・式の中のコメントは `//`
  - Python などの台本で .flix を書き出す時、文字列の値は `json.dumps(s, ensure_ascii=False)` で囲む（`"`・`\`・改行がそのまま Flix の文字列として通る）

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
- src/*Example.flix はゲーム側で編集できる。Scenery.build から呼び、形・色・配置・速度はお題から決める。水面と波は bin/fge guide Water3d。
- 完成を報告する前に、依頼された個数と動きがゲームで実際に使われているか確認する。テストが通っても未実装の要件があれば作業を続ける。

## 絵の道

- 出来た画面は `bin/fge render <場面名>` の PNG を Read で見る。画面を操作する道具（computer-use）は読み込まない。
- この雛形の主役は 3D のモデル（`assets/flix_kun.bbmodel` → `flix_kun.glb`）。ドット絵（px の道具・色の門）は 3D の場面には使わない。UI やビルボードにドット絵が要る時だけ 2D 雛形の `bin/fge px build` → `bin/fge px check <sprite.json>` を使う。
- 絵を担当（サブエージェント）へ渡す時は、自分で `/pixel-art` を読まず、依頼文に「先に /pixel-art を読む（ドット絵の時だけ）」と書く。

## 仕事の配り方

- 最初の `[check] OK` の後は、新しいファイルを丸ごと書く仕事（1 ファイル 1 担当）と絵（モデル・見た目の確認）をサブエージェントへ渡す。依頼文には作るファイル名・使う型と関数の名前・終わりの条件（`bin/fge check` が通る）を書く。
- 報告は 5 行までで、書いた本文やログを貼らせない。受け取ったら全文は読まず `bin/fge refactor outline <ファイル>` で確かめる。.flix を書く担当は同時に 1 人まで（型検査が相手の書きかけで止まる）。絵の担当は並べてよい。

## このゲームの画風

- **仮置き**（昼の低ポリ・色は LookDoc）。絵を描く前に自分のゲームの画風へ書き換える（`/style-interview`）。書き換えるまでの縛りは雛形の物: 形はコードの多角形 `Shapes`・ベタ 1 色の面を作らない。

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
