# Doc に「同じ形の行の並び」の欄（`DocField.recordList`）を足す計画

状態: 計画 第 1 版（コード未着手）。引き継ぎメモは `plans/doc-record-list.notes.md`。次はレビュー役の壁打ち → 人への相談 → 実装。
判断軸: 汎用性（ウェーブ・ステージ・カード・店の品ぞろえ・敵・呪文。RPG の語を口に入れない）。

## 1. なぜ（ベンチで毎回回り道している）

| 実物 | 回り道 | 大きさ |
|---|---|---|
| f1 `BalanceDoc` | 並びの口が無く `e1Hp`・`e2Hp`… と番号付きの平らな欄 59 本。さらに Python の台本で .flix を書き出し、誤りを直す往復 3 手 | 16,265B |
| e1 `BalanceDoc` | 敵ごとに `DocField.record("slime", …)` を同じ中身で 4 回（record ブロック 12 個で 7,335B） | 13,077B |
| d2・c2 `RpgDoc` | Doc をやめ `JsonCodec.decodeList` で手読み。range・label・Studio のフォーム・schema の照らしを失う | 10,147B・13,670B |

行の追加（敵を 5 種にする）が「コードの書き足し」になっている。並びの欄があれば JSON に 1 行足すだけ（Studio からも足せる）。

## 2. 今の仕組みと触る所（段 1 の洗い出し）

流れ: `DocField.*`（欄の宣言 → `Row = {key, access, meta}`）→ `DocSpec.make` → 読み `DocSpec.readObject` → `Internal.decodeAt`（`Access` で分岐）→ 失敗は `Log.fellBackLine` の 1 行で seed のまま
／書き `Internal.encodeAt` → schema `DocSpec.toSchema` → `Internal.sectionAt`（Nested は `recordSectionOf`、他は `fieldSectionOf`）→ `writeSchemas`（`bin/fge task doc-schema`）→ `checkFiles`（TestDocs / `DocRow.fileChecks`）が Doc と schema を spec と照らす。

| # | 場所 | 直すか | 中身 |
|---|---|---|---|
| 1 | `engine_world/src/DocField.flix` | 足す | `recordList` 1 本（約 12 行） |
| 2 | `engine_world/src/DocField/Internal.flix` | 直す | `Access.Rows` 1 case・`decodeAt`/`encodeAt` に 1 arm ずつ（この 2 つが網羅 match）・`sectionAt`/`notesAt` に 1 arm・小さな補助 2〜3 本（`rowsOf` ほか） |
| 3 | `engine_world/src/DocSpec.flix` | **直さない** | readObject・toSchema・schemaDiff は Access の中身を見ない。`hexAt` は `_` 持ち |
| 4 | `engine_world/test/TestDocSpec.flix` | 足す | 7〜8 本（§7） |
| 5 | `docs/modules/data.md`（16・29 行目）・`docs/doc-conventions.md`（一覧の節）・`bin/lint-rules/forbid.json`（`doc-by-hand-or-codec` の hint）・`docs/api-digest/engine_world.md`（生成） | 直す | 口の 1 行・hint の「行の表は recordList」 |
| 6 | `templates/game-starter/AGENTS.local.md`・`templates/game-starter-3d/AGENTS.local.md`（2 本は別の中身なので 1 本ずつ） | 1 行足す | §8 |
| 7 | go（`docshape`・`doclookup` ほか） | **直さない** | docshape は schema の `fields` の値の label を既に要求する。他は Doc・schema の形を見ていない |
| 8 | Studio（別リポ） | **直さない見込み** | `kind:"list"` は方言にすでにある（§4）。確認は未決 4 |
| 9 | 任意: `go/internal/doclookup/testdata/recall/dev.json` | 足す | 「敵の表を Doc に」→ `DocField.recordList` の recall 1 件 |

数: engine の src 2 ファイル・test 1・docs/lint 4・雛形 2。go は 0。Mod 名・layers.json の例外・`AGENTS.core.md` は触らない。

## 3. 口の形（engine に入れる物）

```flix
/// 同じ形の行の並び（JSON の object の配列）。fields は 1 行の中の欄の宣言、newRow は新しい行の値（書いていない欄はこの値のまま）。
pub def recordList(key: String, get: r -> List[s], set: (List[s], r) -> r, newRow: s, fields: List[DocField[s]]): DocField[r]
```

- 名前: 既存の `textList`・`keyList` と並べ、engine の schema 方言（`Schema.SectionKind.RecordList`・Studio の `kind:"list"`）と同じ語。他エンジンの呼び方は Bevy `Vec<T>`・Godot の型付き `Array[Resource]`・Unity の `List<T>` で、どれも「T の List」。**未決 11**。
- `newRow` を取る理由: 行を読むには出発点の値が要る（`record` は `get(r)` が出発点だが、行は無い）。同じ値を Studio の「行を足す」の既定（schema の各欄の `default`）にも使うので、1 つの値が 2 つの役を持つ。
- 型は `List`（`textList` と同じ。ベンチの d2 は `Vector` だが、Flix の標準は List）。行の型 `s` は record の type alias（`Wave = { … }`）。
- `range`・`label`・`group`: 内側の欄は `record` と同じで各欄に付ける（`DocField.range(0.0, 99999.0)` が行の中で効く）。recordList 自身の `label` は節の見出し。`group` は書くが一覧は束ねない（docs/doc-conventions.md「一覧は束ねない」。Studio の扱いは未決 7）。recordList 自身の `range`（行数の上下限）は v1 では持たない（未決 5）。
- 入れ子: 行の中に `record`・`recordList` を置くのは宣言の誤りとして `bug!`（`DocSpec.make` の鍵の重なりと同じ止め方。docs/doc-conventions.md の「入れ子は 2 階層まで」）。型では止められない（Flix に行多相の制約が無い）ので実行時。
- 値の例（`choice` で enum も行に置ける）:

```flix
DocField.recordList("enemies", r -> r#enemies, (v, r) -> { enemies = v | r }, { name = "", hp = 1, atk = 0, exp = 0 }, List#{
    DocField.text("name", e -> e#name, (v, e) -> { name = v | e }) |> DocField.label("名前"),
    DocField.int("hp", e -> e#hp, (v, e) -> { hp = v | e }) |> DocField.range(1.0, 99999.0) |> DocField.label("HP"),
    …
}) |> DocField.label("敵")
```

## 4. JSON と schema の形

Doc（Studio の既存の `list` と同じ。節の鍵 → 行の配列）:

```json
{ "version": 1, "enemies": [ { "name": "slime", "hp": 8, "atk": 7, "exp": 2 }, { "name": "bat", "hp": 13 } ] }
```

schema（`sectionAt` の新しい arm。中の欄は `fieldsSchemaOf(rows, newRow)` をそのまま使う = `default` は newRow から・`min`/`max` は `range` から・`order` は宣言順）:

```json
"enemies": { "kind": "list", "label": "敵", "order": 3,
  "fields": { "name": { "type": "text", "order": 1, "default": "", "label": "名前" },
              "hp":   { "type": "int",  "order": 2, "default": 1, "min": 1, "max": 99999, "label": "HP" } } }
```

- 手書きの `scenes.schema.json`・`decor.schema.json` の `list` と同じ形なので、Studio は表（追加・削除・並べ替え）を既に出せる。節に `default` は書かない（方言に無い。既定の並びはコードの seed と出荷する Doc が持つ）。
- `docshape`（lint）は `fields` の値に label か description を要求する。→ 行の中の欄にも `DocField.label` を付ける、または未決 3 の「label 無しは鍵を label に書く」。

## 5. 読めない行の扱い

`record` と同じ「ぜんぶ seed のまま・1 行」に揃える（`Internal.recordOf` の決まりをそのまま行ごとに回す）。
- 値が配列でない・行が object でない・行の中の欄が読めない／範囲の外・行に知らない鍵 → **その欄（並び全体）を seed のまま、1 行**。行の番号を入れる:
  `doc fail-open: enemies を既定値に替えました — [2] hp: 範囲の外`（行ごとの理由は `Result.traverse` + `zipWithIndex` で `[i]` を前置）。
- 空の配列 `[]` は空の並びとして読む（`textList` と同じ。`keyList` は空だと seed へ倒すが、行の並びは「全部消した」が正当な状態。Studio で最後の行を消した Doc が既定へ戻っては困る。未決 2）。
- 行の中の `keyList` の知らない名前を落とす注意の行（`notesAt`）は行番号つきで言う（`nestedNotes` を行ごとに回す）。
- 行だけ捨てて続ける案（行ごとに倒す）は、ゲームの一覧が黙って欠ける（店の品が 1 つ消える）ので採らない。理由は「1 行直せば全部戻る」ほうが、人にも AI にも原因が追える。**未決 1**。

## 6. Studio（表の編集が要るか）

まず「読むだけ」でよい: schema を `kind:"list"` で書けば、Studio 側の既存の list フォームが追加・削除・並べ替えを出す（scenes・decor が実例）。engine がやるのは schema の出力だけ。
Studio 側で確かめる物（この担当は別リポを読めない）: ① 行の中の欄で `choice`（`{"enum":[…]}`）・`vec2`・`color`・`textList` が出るか（decor は text・int・float・bool・`{list:int}` を使っている）② `kind:"list"` に `group` が付いていても無視するか ③ 「行を足す」で各欄の `default` が入るか。確認は実装の前に人へ（未決 4・7・14）。

## 7. テスト（`engine_world/test/TestDocSpec.flix` に足す）

`DocSpec.make("waves", …)` のような小さな行型（`{ name, count, delay }`）で（RPG の語は使わない）:
1. `testRecordListReadsEveryRowAndKeepsUnwrittenInnerFields` — 2 行読む・1 行の欠けた欄は newRow の値。
2. `testRecordListOfAnEmptyArrayReadsAsEmpty`。
3. `testRecordListWithABadInnerValueFallsBackAsAWholeAndNamesTheRow` — 範囲外 1 行 → seed のまま・言う行は 1 本・`[1]` を含む。
4. `testRecordListWithATypoKeyInARowFallsBackAsAWhole`（知らない鍵）。
5. `testRecordListThatIsNotAnArrayKeepsTheSeedAndSaysOneLine`。
6. `testRecordListSchemaIsAListSectionWithNewRowAsDefaults` — kind=="list"・各欄の default・min/max・order（`toSchema` の Json を見る）。
7. `testCheckFilesCoversAListDoc` — 出した Doc（行あり）と schema が通り、行の欄を 1 つ増やすと「schema が spec と違う」（既存 `testCheckFilesReportsTheMisspelledKeyAndTheStaleSchema` の型）。
8. `testKeyListInsideARowSaysTheDroppedNameWithTheRowNumber`（行の中の keyList の注意の行）。
入れ子禁止の `bug!` はテストで踏めない（落ちる）ので、見本の宣言を 1 つ置かず、doc コメントに書く。
`unusedPub`（layers.json の frozen）に載らないよう、テストが `recordList` を使うことを `usages --unused` で実装時に確かめる（例外は作らない。未決 10）。

## 8. 雛形（2D・3D）への入れ方（雛形に入れる物）

- 雛形の Doc（`GameDoc`・`KeysDoc`・`ThemeDoc`）は**並びへ替えない**。見本の宣言も雛形のコードには置かない（`Res`・`docRows`・TestDocRow を増やすだけで、使わない口の見本になる）。
- `AGENTS.local.md` の「Doc の欄」の節（39 行目の「種類は …」）へ 1 行足す: 「同じ形の行の並び（ウェーブ・敵・店の品）は `DocField.recordList(key, get, set, newRow, List#{ 行の欄… })`。行の型は `type alias Wave = { … }`。行の追加は Doc の JSON へ 1 行・Studio の表から。値の例は `bin/fge api DocField`」。2D と 3D は別の中身なので 2 ファイルとも。
- 順序: engine を先に入れてリリース（雛形はその版を指すので、口が無い版に書かない）→ 同じリリースで雛形の 1 行。
- `agents-pack/AGENTS.core.md` には足さない。`bin/fge guide` の早見表は、必要なら `fge guide Doc` の行（doclookup の索引元）へ 1 行（recall の fixture で確かめる。§2 の 9）。

## 9. 見込み（ベンチ実物からの見積もり）

e1（実測: record ブロック 12 個 = 7,335B。敵 4×≈820・呪文 2×578・道具 3×≈480・武器 3×≈490）。同じ内側の欄の recordList は「1 ブロック + 見出し ≈150B」:
敵 ≈970・呪文 ≈730・道具 ≈630・武器 ≈640 = ≈2,970B。減り ≈4,350B。`Rec` の `slime = Enemy` 12 行 → `enemies = List[Enemy]` 4 行で ≈200B 減。既定値の並び（≈1,000B）はほぼそのまま（鍵名が消えて少し減る）。
→ **e1: 13,077B → ≈8,400B（約 −35%）**。assets の JSON も 1 行ずつ書く形のまま。

f1: 平らな 59 本（16,265B・各欄にコメント 1 行 + 宣言 1 行 + 既定値 1 行）→ e1 と同じ形（行 4 つ・敵 4・武器 3・道具 3 = 1 行ずつ）→ ≈8,400B（約 −48%）。Python の台本と往復 3 手が要らない。
d2・c2（JsonCodec の手読み 5 表）: 5 つの recordList の宣言（欄 29 本 ≈3,800B + 見出し 5×≈190B）が、手読みの decoder 群（RpgDoc の 1/3〜1/2 と見る。実測していない）と置き換わる。大きさは ≈−25〜30% の見込みだが、効くのは **range・label・schema・Studio のフォーム・TestDocs の照らしが戻る**こと。`monsters = Map[String, Monster]`・`text = Map[String, String]` は並びではないので手読みのまま残る（未決 6・13）。
実測は実装の段で e1 の BalanceDoc を実際に書き替えて測る（§10 段 4）。

## 10. 段に分けた実装の順

0. **レビュー役の壁打ち**（opus・設計だけ）→ 人へ相談 → 未決 1〜14 に答えをもらう。ここまでコード無し。
1. engine: `Access.Rows` + `decodeAt`/`encodeAt`/`sectionAt`/`notesAt` + `DocField.recordList` + TestDocSpec の 8 本。`make test-engine_world` を 1 人で（java・go・make は同時に 1 担当）。絵の画素は触らない。
2. 文書: data.md・doc-conventions.md・forbid.json の hint・api-digest（`bin/fge api` の生成）・（任意）doclookup の recall。`make lint` 相当を絞って。
3. リリース（`/release`・engine 先）→ 雛形 2 本の `AGENTS.local.md` の 1 行 → `make lint ONLY=…`。
4. 測る: スクラッチで e1 の `BalanceDoc` を recordList へ書き替え（`~/Desktop/engine-bench` の実物は触らず写して）、バイト数と `bin/fge check` を確かめる。
5. 実装の後のレビュー役（仕様漏れ・リファクタ）。

## 11. 未決（穴）

1. 読めない行: 並び全体を seed のまま（推奨）か、その行だけ捨てるか。
2. `[]` は空の並びで読む（推奨）か、`keyList` と同じく seed か。
3. 行の中の欄に label が無い時、schema の label に鍵を書くか（docshape の label 要求を満たす。recordList だけにするか `record` も同じにするか。`record` に広げると既存 schema が変わり再生成が要る）。
4. Studio の list フォームが行の中で扱える型（choice・vec2・color・keyList）。別リポで確認。
5. recordList 自身の `range`（行数の上下限）を持つか（v1 は無し）。
6. 名前 → 行の Map（`catalog`）版 `recordMap` は入れない（d2・c2 は `Map[String, Monster]`）。id 欄 + `List.find` で足りるか。
7. `group` を list に付けた時の Studio の挙動（書くが無視、のはず）。
8. `Access` を網羅 match する所が他に無いか（`decodeAt`・`encodeAt` 以外）を実装の最初に `usages DocField.Internal.Access --what pattern` で（java を起こすので計画では引いていない）。
9. 入れ子禁止を `bug!` にするか（推奨）、黙って内側の record を許すか。
10. `layers.json` の `frozen.unusedPub` の計算が test の使いを使いに数えるか。
11. 名前 `recordList`（他に `list`・`table`・`rows`）。人の確認。
12. 行の中の `keyList` の注意の行の文言と、行番号の書き方（`[2]` か `enemies[2]`）。
13. `Map[String, String]`（d2・c2 の `text`）のような「鍵 → 値」の欄（`textMap`）は別の要望。今回は入れない。
14. Studio の「行を足す」が各欄の `default` を使うか。使うなら `newRow` を「足してすぐ遊べる値」にする作法を雛形の 1 行に添える。
