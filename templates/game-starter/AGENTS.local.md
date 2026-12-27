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

## 絵の道

- 起動見本は `View.sceneParts` の中身を作品の部品の列（`(NamedItems.named(名前), 描く物)`）に替えて `src/StarterPreview.flix` を削除する。消えた部品は `ScreenPart` と `ScreenCatalog` からも消す。移動範囲は `World.place` で決める。
- `sprite.json` の `legend` はテーマ色と直接指定を混ぜられる（例 `{"a":"accent","b":"#244080"}`）。

- 出来た画面は `bin/fge render <場面名>` の PNG を Read で見る。画面を操作する道具（computer-use）は読み込まない。
- 新しい主役やカードの絵には作品固有のスプライトを描く。作画例は `bin/fge guide 潮灯り` から必要な技法だけ参照する。px.write_spec を使う台本なら `bin/fge px build <台本>` → `bin/fge px check <sprite.json>`（色の門は `art/game.colorgate.json`・作品に合わせて色を追加できる）。sprite.json の形は `assets/` の物の先頭を見る。
- 絵を担当（サブエージェント）へ渡す時は、自分で `/pixel-art` を読まず、依頼文に「先に /pixel-art を読む」と書く。

- 完成前に `bin/fge visual-check <主要操作のrole>`。main を操作可能な場面にし、操作直後の動画と静止画を見てから visual-quality.json をコミットする。未検証では render --all と precommit が止まる。途中確認は `bin/fge render main`。

## このゲームの画風

- 起動見本の色、絵、配置は作品の仕様に含めない。最初に主役のシルエット、材質、光源、奥行き、操作への反応を決めてここへ記録する。主役と背景を描き込み、説明はアイコンとゲージで減らす。待機と主要操作には別々の動きを作る。

## このゲームのカタログ

- 入口は `src/dev/catalog/CatalogBook.flix`（全体の説明・セクション・画面）。部品の名前は `src/ScreenPart.flix`（題と始めるボタン・主人公・終了の確認）、ルールは `RuleCatalog.flix`、動く説明は `CatalogClips.flix`。敵・武器・道具を足したら、その enum に `GameCatalog.Entry` を付けて `sections` に足す。
- HUD・ボタン・一覧は `MenuView` に `Ui` の部品で足し、`NamedItems.withUiName` で名前を付ける。場面に描く物は `View.sceneParts` に足す（どちらも画面とカタログの両方に出る）。`View.layers` に層を足した時だけ `View.groups` にも足す。
- 説明の「スターターの見本」は仮の文。このゲームの説明に書き直す（残っているとコミットが止まる）。

## このゲームの BGM

- スターターに曲は入っていない。場面ごとの曲のイメージ（場所・気分・速さ・楽器・動機）を決めてここへ記録し、このゲームのために作る。手順は `bin/fge guide BGM`。

## 骨組みの形

- 表紙（`World.Screen.Title`）の Start で遊び（`Play`）へ進む。主人公は `Play` の中にだけいる。
- 終了の確認（`World.Quit`・`Press`・`askQuit`・`e2e/quit.flow`）と、窓の文言は骨組みの一部。

## 動画を撮る

- 撮りたい状況を flow の `start <名前> key=value`（登録は `App.withStarts`）か `start shot:<場面>` で組み、撮る区間を `mark in_<名前>` ～ `mark out_<名前>` で囲んで `bin/fge video e2e/<名前>.flow`（→ `debug/video/`）。表紙から `wait` で歩いて行かない。見本は `e2e/tape.flow`。
- 始まりから先でどうしても待つ所だけ `until <問い> max <秒>`（問いが無ければ `src/dev/E2e.flix` に足す）。`in_<名前>@4` は時間の流れそのものを縮めて見せたい区間だけ。
- 撮る前に `bin/fge flow check e2e/<名前>.flow`（JVM なし）、通る確認は `bin/fge flow run`。
