# Flix コンパイルエラーの調べ（2026-12-05・記録から）

## 範囲
- 記録 1,957 ファイル（~/.claude/projects の jsonl 1,950 + trial の stream 7）。プロジェクト 15 フォルダ（本体 repo が 4,717/4,897 件で大半）。jsonl の形が合わず飛ばした物: 0。
- エラー（`>> ` の行、同じ記録の同じ文面の重複を除く）: 4,897 件。見出しの `[E....]` 番号は文面の種類ごとに決まっている。
- 注意: 同じエラーが直るまで何度も表示されるので「回数」は直す手数の目安。trial / worktree の記録も混ざる。

## 上位（文面を X に置換・distinct）
| # | 種類（番号） | 回数 | プロジェクト | 今の key（番号は prescriptions の上から） | compile-fix | 足す候補 |
|---|---|---|---|---|---|---|
| 1 | Undefined name X (E2136) | 962 | 8 | #10 E2136 が 781 件に当たる。tip は「engine の名前なら engine-uses」 | 9 / 落とし穴の導入 0 | **する**: 標準に無い名前（下の表）に tip が的外れ |
| 2 | Unexpected argument: expected X, got X (E7685) | 346 | 3 | 無し | 3 に近い | する（record 欄に生値・Region・Int32/64） |
| 3 | Expected X before X (E6629) | 264 | 5 | 'Expected '...' / 'catch' のみ | 1 | **する**: before 'from' ほか予約語（下） |
| 4 | Unable to unify the types (E6794) | 244 | 4 | #15 E6794 が 205 件全部に当たる（Doc と record の取り違えの tip）。47 は JvmToType | 7 | **する**: tip が的外れ（Java 呼び出しの型推論） |
| 5 | Unused definition X (E7956) | 191 | 3 | 無し | 無し | 軽い（警告。_ を付けるか消す） |
| 6 | Undefined type X (E2916) | 171 | 4 | #4 E2916 OK（Rect2.Rect2 は use fge::{Rect2} の例） | 9 | 済み |
| 7 | Missing label: X of type X (E7463) | 171 | 2 | 無し | 無し | する |
| 8 | Expected <declaration> before X (E6629) | 140 | 5 | 無し | 1 | 3 と同じ key で足りる |
| 9 | Unable to unify the function type X with the non-function type X (E6925) | 125 | 3 | #21 Unable to unify（汎用） | 7 | 足りる（関数を呼ばず値を渡した） |
| 10 | Expected <expression> before X (E6629) | 94 | 3 | 無し | 1 | 3 と同じ |
| 11 | Mismatched types for label X (E7491) | 92 | 4 | 無し | 無し | Missing / Extra label と同じ tip にまとめる |
| 12 | Extra label X of type X (E7574) | 88 | 1 | 無し | 無し | 同上 |
| 13 | Undefined use X (E3138) | 79 | 3 | #17 E3138 OK | 11 | 済み |
| 14 | Definition X is not accessible (E0237) | 69 | 2 | #8 は Int32.clamp だけ。Res.loadDocs 等は無し | 無し | 一般形を足す |
| 15 | Unexpected type: expected X, found X (E7796) | 53 | 7 | #22 / #23 OK | 13 | 済み |
| 16 | Expected <parameter>/<pattern>/<match-rule> before X | 53/48/48 | 2〜3 | 無し | 1 | 3 と同じ（from が主） |
| 17 | Unused formal parameter / local variable (E8405 / E8736) | 50 / 36 | 1〜2 | 無し | 無し | 5 と同じ |
| 18 | Effect formulas / Mismatched effect / Unexpected effect (E6469 / E6218 / E6216 / E8752) | 45 / 43 / 37 / 33 | 1〜2 | 無し | 5 | **する**: 全件が汎用 key に落ちない（#21 は Unable to unify だけ） |
| 19 | ToString is not defined on tN (E7249) | 65 | 1 | 無し | 無し（本文 1 行の言及） | する |
| 20 | Non-exhaustive match (E5952) | 43 | 1 | #19 OK | 6 | 済み |
- 予約語の誤用（`Expected ... before '<予約語>'`、distinct 242 件）: from 96・run 47・instance 21・into 12・region 11・spawn 6・mod 6・use 5・project 5・eff 5・where/query/forall/choose 各 4。from が最多（パラメータ名・ラベル・変数名）。run の多くは別メッセージ（`Expected <name>, <math name> ... before 'run'` 17）で #2 の key（'catch' or 'with'）に当たらない。
- 標準に無い名前を呼んだ Undefined name（上位）: Option.isSome 32・Option.orElse 27・Float64.sqrt 20・Float64.sin 15・Float64.cos 8・Float64.pi 7・Float64.log 4・Math.* 22・'fge' 21（use fge::{..} の書き損じ）・'_' 14・Assert.assertNotEq 10・Color.rgb 8・Sort.sortStableBy 7・List.dropRight 7・Vec2.zero 6・List.singleton 6・Result.swap 5・Map.partition 5・`**` 5。Float64.sqrt/sin/cos/pi/log だけで 59 件、Option.isSome/orElse で 59 件。

## 照らした結果（当たる key が的外れな所）
1. **E2136（Undefined name）の tip は 781 件に出ているが、大半は engine の名前でなく標準ライブラリに無い名前**。#5〜#9 は Math. / Float64.atan2 / Array.fill / clamp だけ。Float64.sqrt・sin・cos・pi・log、Option.isSome・orElse などは #10 の「use を足せ」が出て迷わせる。
2. **E6794 の tip（Doc と record の取り違え）が全ての「Unable to unify the types」に出る**（205 件中 47 は `'t0' and 'JvmToType(j0)'`）。
3. before 'from' ほかの予約語エラーに専用 key が無い（#1 は `Expected ',' before '='`、#2 は `'catch' or 'with'` のみ）。
4. Missing / Extra / Mismatched label（record 欄）、Unexpected effect、ToString、Unused 系に key が無い。

## 担当が実際にどう直したか（直後の Edit）
- Option.isSome → `Option.nonEmpty(groundPath)`。Option.orElse は無くなり `if (..) .. else ..` に書き直し。
- Float64.sqrt(rawX → `Num.sqrt(rawX`（use に Num を足す）。
- パラメータ名 `from` → `mark` / `start`（`(acc, from, to) ->` → `(acc, mark, shown) ->`・`ray = (angle, from, ..)` → `start`）。
- JvmToType: Java の連鎖呼び出し `layoutDesc.buffer(..).texture(..)` を `discard x.buffer(..);` と文ごとに分ける。Java へ渡す関数値を `i -> argbAt(gl, i)` に包んで引数の型を確定させる。
- Missing label lensShift: 欠けた欄の record を `Camera3d.camera(...)` で作り、`{ near = .., far = .. | Camera3d.camera(..) }` の形に直す。
- Extra label: 引数の record を作る関数の引数を増やす（`allocator` を引数に足す）か、record を作る所を直す。
- Unexpected effect 'IO' in {} function: 関数の宣言に `\ IO` を足す。
- ToString not defined on tN: 型が決まらない引数を持つ関数（`mkTempDir(prefix, k)`）に具体の型を与える。

## 足す候補（親が決める）
| key 案 | tip 案 | 置く位置 |
|---|---|---|
| `Undefined name 'Float64.` | 標準の Float64 に sqrt/sin/cos/pi/log は無い。engine の Num を使う（Num.sqrt・sin・cos・log・pi()・atan2(y, x)）。use fge::{Num} が要る | #5 の近く（#10 より上） |
| `Undefined name 'Option.` | 標準に Option.isSome / orElse は無い。有無は Option.nonEmpty / Option.isEmpty、既定値は Option.getWithDefault。bin/fge api で引く | #10 より上 |
| `E2136` の文言直し | 「engine の名前なら use fge::{..}。標準ライブラリの名前なら bin/fge api / Flix の List・Option・Map の関数名を引く（存在しない名前が多い）」 | #10 |
| `JvmToType` | Java メソッドの型が決まらない。連鎖呼び出しを `discard`/`let` で 1 文ずつに分ける・Java に渡す関数値は引数の型を書く | #15（E6794）より上 |
| `E6794` の文言直し | 全ての unify 型エラーに出すのをやめ、「Doc 由来の時だけ」と書く（または `Unable to unify the types` + `Doc` の語で絞る） | #15 |
| `before 'from'` | `from` は予約語。引数・欄・変数の名前を別名（start・source・mark）にする。run/into/instance/region も同じ（bin/lint-rules/flix-reserved.json） | #1 の次 |
| `Missing label` / `Extra label` / `Mismatched types for label` | record の欄の過不足。呼び出す関数の引数 record を bin/fge refactor show で見て、欄を揃える | 新規 |
| `Unexpected argument: expected '{` | record を取る引数に生の値を渡している。`{ base = x }` のように欄名つきで渡す | 新規 |
| `Unexpected effect` / `Mismatched effect` | 関数の宣言の effect が足りない。`\ IO` などを足す（呼ぶ側にも伝わる） | 新規（#21 の上） |
| `ToString is not defined` | 型が決まらない値を文字列補間している。引数に型を書くか、ToString を derive する | 新規 |
| `Unused ` | 未使用は警告扱いで止まる。使うか消す・使わない引数は `_` を頭に付ける | 軽い（足さなくてよい） |
- compile-fix スキル側: 落とし穴 14 として「標準に無い名前（Float64.sqrt・Option.isSome 等）」と 15 として「予約語 from（引数名）」「Java の連鎖呼び出しの JvmToType」を足す候補。現行の 1（予約語）の表に from/into/instance を明示するだけでも 96 件に効く。
