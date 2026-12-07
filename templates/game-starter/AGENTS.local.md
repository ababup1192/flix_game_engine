# このゲーム固有の設計原則

（ここに、このゲームだけの原則を書く。共通の作法はエンジン側の AGENTS.core.md が
sync で AGENTS.md に入るので、重複して書かない。書いたらこのゲームのフォルダで
`make sync-agents` を打って AGENTS.md に反映する。）

例:
- 画面に文字を出さない。すべて絵と音で伝える。
- プレイヤーは死なない。失敗は時間の損だけで表す。

## 書き方の決まり（check の回し方）

- 1 つのモジュールは 1 回の Write で最後まで書き切る。モジュールを書き終えるまで `bin/fge check` しない（書きかけの間の赤は、まだ直していない他のファイルの赤が混ざるだけ）。
- World・Doc の欄・入力の欄を作り替えるなら、最初の check の前に雛形の test（`TestHero`・`TestRules`・`TestGame`・`TestDocRow`・`TestShippedDocRow`・`TestStarts`）を `git rm` する。雛形の World を前提にしているので直すと 1 本ずつの往復になり、緑になる直前まで赤が残る。新しい test は check が緑になってから自分の World に合わせて書く。`src/dev/render/*.flix` は消さず、World の名前を変えたら一緒に直す。
- check が落ちたら `.test-logs/check.log` の全部のエラーを見て、まとめて 1 回で直す（1 つのエラーに 1 手を使わない）。
- 書く前に避ける Flix の落とし穴:
  - 予約語は欄・変数・関数の名前に使えない: `def` `from` `run` `type` `mod` `enum` `fix` `as` `into` `spawn` `region` `project` `solve` `inject` `handler` `query` `select` `where`
  - `Option.isSome`・`orElse` は無い → `Option.nonEmpty`・`Option.isEmpty`・`Option.getWithDefault(既定, o)`
  - `Math.*`・`Float64.sqrt/sin/cos/pi/clamp` は無い → engine の `Num`（`use fge::{Num}`）: `Num.sqrt`・`Num.sin`・`Num.pi()`・`Num.clamp(lo, hi, x)`・`Num.clampInt(lo, hi, x)`
  - `Array.fill` は無い → `Array.repeat(rc, n, x)`。engine の型は mod の頭に `use fge::{名前}`（`bin/fge engine-uses` で足せる）
  - record の更新は `{ 欄 = 値 | r }`（元の record が右）。record は Eq を持てない（比べるなら 1 欄の enum で包む）

## 状態の置き場

- 場面の値は場面の enum（`World.Screen` の case の payload）の中に・Doc と描く元は `Res` に。World の一番上の欄に足していかない。

## このゲームの画風

- 画風 B: 4 色のドット絵（携帯ゲーム機の液晶のような濃緑から淡緑の 4 階調）。色は ThemeDoc の 4 色だけ（bg=輪郭と影・accentDark・accent・accentLight）。
- やらない: グロー・アルファ・ふち光（中間色が混ざるため）。階調は市松のディザと絵に直接打った 4 色で作る。カメラ（スクロール）は持たず、画面 1 枚の中で主人公が動く。
- 層: 空（シェーダー）・遠い丘と木・地面・主人公・手前の草。時間は雲・草と花の揺れ・歩きのコマで流す。

## 骨組みの形

- 表紙（`World.Screen.Title`）から Enter かクリックで遊び（`Play`）へ進む。主人公は `Play` の中にだけいる。
- 終了の確認（`World.Quit`・`Press`・`askQuit`・`e2e/quit.flow`）と、窓の文言は骨組みの一部。
