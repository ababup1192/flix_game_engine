# doc-record-list 計画 第 1 版のレビュー（review1）

読んだ物: 計画・引き継ぎメモ・`DocField`/`DocField.Internal`/`DocSpec`/`Schema`/`CatalogContainer` の本文（`bin/fge refactor show/outline/search --cached`）・
refactor の refs 索引（`build/refactor/spans-resolved.refs.tsv`。TSV なので grep）・`docs/doc-conventions.md`・`docs/modules/data.md`・`bin/lint-rules/forbid.json`・
雛形 2 本の `AGENTS.local.md`・手書きの list schema（decor・scenes）・ベンチ実物 e1/f1/d2/c2（と e2/f2）の `src/doc/`。java・go・make は回していない。

## 点数: 78 / 100

| 観点 | 点 | 一言 |
|---|---|---|
| 汎用性・名前 | 17/20 | 口の形・名前は良い。「行をコードから引く」作法が無く、RPG 以外でも同じ所で詰まる |
| 仕様漏れ（段ごと） | 15/20 | Access の match の洗い出しは正しい（下で確かめた）。入れ子の向き・混在 Doc・テストの置き物が抜け |
| 読めない行の一貫性 | 17/20 | record と揃っていて良い。添字の 0/1 が計画内で揺れている |
| テスト・雛形 | 14/20 | 8 本の骨は良い。fixture と choice-in-row が無い |
| 見込みの数え方 | 15/20 | e1・f1 は数え方が合う。c2 の記述は d2 の物で、d2・c2 の monsters の扱いが実物と違う |

## 確かめた事（計画どおりで良い所）

- `DocField.Internal.Access` を pattern で触る所は索引で 5 関数だけ: `decodeAt`・`encodeAt`（全 case・網羅）、`sectionAt`・`notesAt`（`Nested` だけ・`_` 持ち）、`DocSpec.hexAt`（`Hex` だけ・`_` 持ち）。他パッケージは 0。計画 §2 の数は合っている（未決 8 は閉じてよい）。
- `encodeAt` の呼び手は `sectionAt`（schema の default）と `encodeRows` だけで、Doc の JSON を書き出す道は無い。「書き」は schema の default だけ、で正しい。
- `DocSpec.readValue` の失敗行は `Log.fellBackLine("doc", row#key, "既定値", why)` なので、`why` に `[i] 欄: 理由` を入れれば計画の文言になる。
- 方言の `list`（`Schema.kindOf` が `"list"` → `SectionKind.RecordList`）・decor/scenes の手書き schema と同じ形になる。名前 `recordList` は engine の語と一致する。
- 読み直し（保存即反映・F1）は `DocSpec.loadOr` → `readAt` の同じ道を通るので、追加の手は要らない。

## 必ず直す所（5 件）

### M1. §1・§9 のベンチの実物の記述が違う（見込みの土台）

- **d2・c2 の `monsters` は JSON では配列**（d2 は `listOf("monsters", monsterOf, root)` の後に `id` で `toMap`、c2 も `objects("monsters", top)`）。recordList で読めて、Map はコードで作るだけ。§9 の「monsters は並びではないので手読みのまま残る」は誤り → recordList の対象に入れる。
- **c2 は「5 表 + text」ではない**（それは d2）。c2 の `RpgDoc` は `maps: Map[String, MapDef]`（`cells: Vector[Tile]` の格子）・`doors`・`npcs`・`event`・`monsters`・`weapons`・`items`・`spells`・`levels.exp: List[Int32]`・`start.items: Map[String, Int32]`・`texts.ending: List[String]`。recordList で移せるのは doors・npcs・monsters・weapons・items・spells の 6 表で、maps・levels.exp・start.items は移せない。
- **混ぜた Doc は今の DocSpec では通らない**: 手読みで残す鍵（d2 の `text`、c2 の `maps` など）を同じファイルに置くと、`readObject` が「知らない鍵 text を読まなかった」を言い、`checkFiles` も赤。計画は「手読みのまま残る」とだけ書いているので、**「並びだけ別 Doc（別ファイル）に割る」か「残りも口を足す」か**を書く。見込みの bytes もこれを入れて数え直す。
- e2（`RpgDoc` 20,867B・DocField 106 本・`heroFields()` などで欄の宣言を関数にくくって record で使い回し）と f2（JsonCodec 手読み・`enemies/weapons/items/spells: List` + `texts: Map`）が §1 に無い。e2 は「欄を関数にくくる」だけで e1 の重複の大半は消せる、という比べの相手になる。recordList の利点は bytes より「行を足すのにコードが要らない」ことだと §1 に書き直す。

### M2. 行をコードから引く作法が無い（汎用性）

- e1 のゲームコードは `r#slime`・`r#boss`・`r#herb` のように**役で引いている**。並びにすると「どの行がボスか」「やくそうは HP を戻す」が分からなくなる。d2・c2 は実物ですでに `id` 欄 + `kind`（enum）で解いている。
- 計画に足す: 「行を名前で引くなら `id` の text 欄を置き、コードは `List.find(e -> e#id == "boss", rows)`。無い時は newRow か seed の行へ倒す（`Option` を握りつぶさない）」「行ごとに動きが違うなら `choice` の `kind` 欄」。雛形の 1 行にもこの 2 つを入れる（入れないと AI は添字 `List.nth(3)` で引き、Doc の並べ替えで壊れる）。
- §9 の e1 の見込みは Doc のファイルだけを数えている。**使う側（`r#slime` の所）の書き替えと、items/spells に足す `kind` 欄・enum の分**も入れて測る（§10 段 4 の測り方に書く）。−35% は甘い見込み、と書いておく。

### M3. 入れ子の止め方が片側だけ

- 計画は「行の中に record・recordList を置くと `bug!`」だけ。**逆向き（`record` の中に `recordList`）も 3 階層目**になるのに止まらない。`record` の中の `Rows` も `bug!` にする（新しい case なので既存の利用を壊さない）。
- 参考: 今の `record` の中に `record` を置くと、`fields` の中に `kind:"record"`（`type` 無し）が出て `Schema.decodeField` が読めない形になる。既存の穴なので今回は直さず、計画の「やらない事」に 1 行残す（直すなら別の題で）。
- `bug!` は `DocSpec.make` の鍵の重なりと同じ「spec を作った時」に出るので、ゲームでは TestDocRow で必ず踏む。doc コメントにその旨。

### M4. `docs/doc-conventions.md` の「増えるデータは一覧（catalog）にする」と食い違う

- 同じ文書が「名前で引く一覧は catalog（名前 → 値の Map）」を勧めている。recordList を足したら、**list と catalog の使い分け**（順番に意味がある・名前で引かない → list / 名前で引く・名前を後から足す → 今は list + `id` 欄、catalog の口は無い）を同じ節に書く。§2 の 5 の直す所に doc-conventions のこの節（と「一覧を持つ Doc の目安 16 個・20KB」が list に効くこと）を足す。
- `CatalogContainer`（engine_world・使う所はテストだけ）が「id → 値の一覧」を別に持っている。recordList はそれを置き換えない、と 1 行書いておく（次に catalog の口を作る時に DocSpec 側へ寄せるか決める）。

### M5. テストの置き物と抜け

- テスト 7 は既存の `testCheckFilesReportsTheMisspelledKeyAndTheStaleSchema` と同じく `engine_world/test/assets/docspec/*.json` の fixture（行ありの Doc・正しい schema・欄を 1 つ増やした古い schema）が要る。§2 の表に足す。正しい schema の fixture は手で書かず、`DocSpec.toSchema` の出力（`writeSchemas`）から作る、と書く（pretty の 1 字違いで赤になる）。
- **行の中の `choice`** を読むテストが無い。d2・c2 は `ItemKind`・`SpellKind`・`Dir4`・`NpcKind` を行に持つので、これが効くかが移行の要。テスト 1 の行型に `choice` の欄を 1 つ入れるか、1 本足す。
- テスト 3 の「`[1]` を含む」と §5 の例「`[2] hp`」で添字の始まりが揃っていない。未決 12 の答え（下）に合わせて期待値を書く。

## 軽い所

- recordList に `DocField.range` を付けても黙って無視される（record も同じ）。doc コメントに「range は行の中の欄に付ける」と書く。
- `group`: `recordSectionOf` は `baseOf` 経由で record にも group を書いている。list も同じに書く（record と揃える）で良い。
- `encodeAt` の `Rows` の arm は入れ子を止めるので通らないが、網羅のために要る。`JArray(行ごとの encodeRows)` で書けば足り、`bug!` にしない。
- 行の中の欄の鍵の重なりは record と同じく止めない。止めるなら `knownKeysOf` を行にも回すだけで安い（任意）。
- 失敗の行に行の `id`/`name` の値を添えると人にも読みやすいが、欄名を engine が知る作法になるので v1 は添字だけで良い。
- 雛形の 1 行は長くなる（口・行の型・id で引く・kind・追加は JSON/Studio）。2 行に割るか、例を `bin/fge api DocField` に寄せる。
- `docshape` は schema の `fields` の値に label を求める。e1 の行の中の欄は label 無しだった。雛形の例に `|> DocField.label(…)` を必ず入れる。ゲームの生成 schema にこの検査が効くか（門で止まるか）を段 1 の後に 1 回確かめる。
- `List[Int32]`（経験値の表）が c2・e2・f2 に、`Map[String, String]`（文言）が d2・f2 に繰り返し出る（e2 は Int の列を text で読む回り道）。今回入れないなら、§9 に「次の口の候補」として数と一緒に残す。

## 未決への答え（おすすめ）

1. 並び全体を seed のまま・1 行（record と同じ）。推奨どおりで良い。
2. `[]` は空の並びで読む（`textList` と同じ）。推奨どおり。
3. 鍵を label に自動で書かない（record と揃え、既存 schema の作り直しを起こさない）。雛形の例に label を入れて足りる。
4. **人へ**: Studio の list フォームが行の中で choice（enum）・vec2・color・`{list: …}` を出せるか。
5. v1 は持たない。doc コメントに「range は行の中の欄へ」。
6. `recordMap` は入れない。d2・c2 の monsters は JSON では配列なので `id` 欄 + コードで `toMap` で足りる（M1・M2）。doc-conventions の catalog の節は書き分ける（M4）。
7. record と同じく group を書く。Studio が list の group を無視するかは **人へ**（4 と一緒に）。
8. 閉じてよい: 索引で 5 関数（上の「確かめた事」）。実装の最初に `usages DocField.Internal.Access --what pattern` を 1 回だけ流して突き合わせる。
9. `bug!`（推奨どおり）。ただし `record` の中の `recordList` も止める（M3）。
10. refs 索引は test/ を含む（`engine/test/*.flix` の行がある）ので、TestDocSpec の使いで数えられる。例外は要らない。
11. **人へ**（名前の最終確認）。おすすめは `recordList`（engine の `SectionKind.RecordList`・方言の `list`・既存の `textList`/`keyList` と並ぶ）。`table`・`rows` は Godot/Unity/Bevy に同じ物の名前として無い。
12. 0 始まりの `[i]`（JSON・jq の添字と同じ）。行は「enemies を既定値に替えました — [2] hp: 範囲 … の外」。行の中の keyList の注意の行も `enemies[2].keys の キー名 …` のように鍵 + 添字で。Studio の表が 1 始まりで見せるなら合わせるか、4 と一緒に **人へ**。
13. 今回は入れない。ただし `Map[String, String]` と `List[Int32]` が実物 4 本に出ているので、次の口の順番を **人へ**。
14. **人へ**（Studio）: 「行を足す」が各欄の `default` を入れるか。入れるなら雛形の 1 行に「newRow は足してすぐ遊べる値に」。

## 実装へ進んでよいか

**条件つきで可。** M1〜M5 は計画の文の直し（M3 は `record` に 1 つ `bug!` を足す設計の追加）で、コードの前に直せる。
直した後、段 1（engine の口 + テスト）は Studio の答え（未決 4・7・14）を待たずに進めてよい（schema の形は手書きの decor・scenes と同じで決まっている）。
段 3（雛形の 1 行・リリース）は Studio の答えと M2 の作法を入れてから。人へ聞くのは 4・7・11・12（Studio の添字の見せ方）・13・14。
