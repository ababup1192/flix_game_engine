# plugins

ゲームへ写して使う部品の置き場。engine の一部ではなく、**手で写す**（自動で入れる仕組みはまだ無い）。

## 入れ方

1. `plugins/<名前>/src/Plugin.flix` と `src/Plugin/*.flix` をゲームの `src/` へ、`test/*.flix` をゲームの `test/` へ写す。
   すでにゲームに `src/Plugin.flix` があれば、それは上書きしない（中身は `pub mod Plugin {}` だけ）。
2. `bin/fge check` と `make test` を流す。テストは 1 つずつ足しても緑になる形で書いてある（ゲームの Mod を引かない）。
3. 値（重力・体力など）は部品へ直に書かず、ゲームの Doc から引数で渡す。

## plugin.json の欄

`name`・`summary`・`code`（`copy` = 写して使う）・`uses`・`requires`・`engine`（動く engine の版。空は問わない）。

## 一覧

- `vitals` — 体力と無敵時間
- `grid-move` — 升目の移動と箱押し
- `grid-pick` — 升目のカーソル・範囲・経路
- `platformer-body` — 重力・ジャンプ・すり抜け床
