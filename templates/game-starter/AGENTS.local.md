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

- 出来た画面は `bin/fge render <場面名>` の PNG を Read で見る。画面を操作する道具（computer-use）は読み込まない。
- 絵は台本（`art/*.px.star` など）→ `bin/fge px build <台本>` → `bin/fge px check <sprite.json>`（色の門は `art/game.colorgate.json`・色はテーマの 4 色）。sprite.json の形は `assets/` の物の先頭を見る。
- 絵を担当（サブエージェント）へ渡す時は、自分で `/pixel-art` を読まず、依頼文に「先に /pixel-art を読む」と書く。

## このゲームの画風

- **仮置き**（雛形の 4 色・液晶の濃緑のドット絵）。絵を描く前に自分のゲームの画風へ書き換える（`/style-interview`）。書き換えるまでの縛りは雛形の物: 色は ThemeDoc の 4 色だけ・グロー・アルファ・ふち光は使わない。

## 骨組みの形

- 表紙（`World.Screen.Title`）から Enter かクリックで遊び（`Play`）へ進む。主人公は `Play` の中にだけいる。
- 終了の確認（`World.Quit`・`Press`・`askQuit`・`e2e/quit.flow`）と、窓の文言は骨組みの一部。

## 動画を撮る

- 撮りたい状況を flow の `start <名前> key=value`（登録は `App.withStarts`）か `start shot:<場面>` で組み、撮る区間を `mark in_<名前>` ～ `mark out_<名前>` で囲んで `bin/fge video e2e/<名前>.flow`（→ `debug/video/`）。表紙から `wait` で歩いて行かない。見本は `e2e/tape.flow`。
- 始まりから先でどうしても待つ所だけ `until <問い> max <秒>`（問いが無ければ `src/dev/E2e.flix` に足す）。`in_<名前>@4` は時間の流れそのものを縮めて見せたい区間だけ。
- 撮る前に `bin/fge flow check e2e/<名前>.flow`（JVM なし）、通る確認は `bin/fge flow run`。
