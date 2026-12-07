# JSON の値の取り出しを engine/core の 1 か所へ（code-audit 表 8 番 = dup.md の 3 番）【第 2 版・第 1 レビュー 66 点を反映】

索引 2026-12-07 08:59（`--cached`・spans-resolved.{decl,refs}.tsv を awk で数えた）。java・make・flix は回していない。
.flix への grep は 1 回だけ打ち（hook に止められて索引へ切替）、以降は search / show / outline / awk のみ。

## 0. 先に直す読み違い

dup.md の「56 本・244 行」は名前だけで拾った数で、**中に別物が混ざる**。実際に寄せる物は、局所に残す物（§2.3）を引くと **約 20 本・約 90 行**（正味は −30〜−45 行・§6）。

| 別物（寄せない） | 理由 |
|---|---|
| `Render3d.MeshTable.numberOf`・`TextureTable3d.numberOf` | GPU の番号を振る関数（JSON ではない） |
| `YarnRunner.numberOf` | `Yarn.Value` から数を出す |
| `YarnCommands.numberOf` | 数の字の厳密な検査（go と同じ形） |
| `Tape.objectOf` | Map を合わせるだけ |
| `PxTerrain.intOf` | Float64 の floor |
| `YarnCommands.fieldOf`・`DocField.fieldOf`・`Schema` 側の `fieldOf` | 名前だけ同じ |
| `expect*`（ExprParser・Flow・Record の `expectSym` `expectEnd` `expectWhy` など） | 構文・記録の検査 |
| `DocField.Internal.objectOf` | 知らない鍵を数える検査つき。`Result[String]` で DocSpec の行の形。別物 |
| `Scene3d.Internal.Baked.objectOf` | BakedObject を組む。JSON の取り出しではない |
| test 内の `objectOf`・`numAt`・`fieldOf`（TestScene3dBakedShadows・TestShadowCasters・TestFoliageSample・TestSchema） | テストの手元の道具。今回は触らない |

## 1. 今の一覧（呼び手 = def-use の数）

### 1a. `Json -> Option` と `(key, Map) -> Option`（lenient。無い・型違いは None）

| 場所 | 名前 | 行 | 呼び手 | 挙動 |
|---|---|---|---|---|
| engine_world/JsonCodec | `expectObject` `expectString` `expectInt` `expectFloat` `expectBool` | 6〜8 ×5 | 67・44・30・23・8（23 ファイル） | Int は `BigDecimal→Float64→Int32`。**外のゲームが約 900 回使う元データ** |
| 同 | `floatOr` `intOr` `stringOr` `boolOr` | 3 ×4 | 18・15・39・7 | 型違いは fallback。strict ではない |
| engine/ShaderJson/Internal/ExprJson | `objectOf` `arrayOf` `stringOf` `numberOf`（`Json -> Option`） | 4 ×4 | 8・4・5・8 | **JsonCodec.expect* と同じ**（`pub` だが Internal の中） |
| engine/Gltf/Internal/Parse | `numberOf(j)`・`stringOf(key,o)`・`intOf(key,o)`・`objectOf(key,o)` | 4 ×4 | 2・11・41・18 | 同じ形。**差**: intOf は `BigDecimal.tryToInt32`（Float64 を通らない）。objectOf は無いと空 Map |
| engine/Scene3d/Internal/Baked | `numberOf(key,m)`・`intOf(key,m)` | 4・1 | 8・12 | **差**: intOf は `round` してから Int32（0.6 を 1 とみなす） |
| engine_world/YarnCommands・render_gl/ShaderLibrary | `arrayOf` | 4・4 | 1・2 | 無い・配列でないと Nil。`List[Json]` を返す |

### 1b. `Result[JsonError, _]`（strict。無い・型違いは Err）

| 場所 | 名前 | 行 | 呼び手 | エラー文 |
|---|---|---|---|---|
| engine/ShaderJson | `reqKey` `numAt` `intAt` `strAt` | 5・8・5・5 | 49・27・8・15 | `'k' is required` `'k' must be a number` `'k' is not a finite number` `'k' must be an integer` `'k' must be a string`（TypeMismatch） |
| 同 | `numOr` `intOr` `strOr` | 5 ×3 | 28・6・1 | 無ければ fallback、あれば strict |
| 同 | `parseVec2`（**{x,y} の形**）・`vec2Or` | 5 | 4 | `'k' must be {x, y}` |
| engine_world/DocJson | `numAt` `numOr`（std の `FromJson.decodeAtKey` へ委譲） | 3・4 | 18・28（4・3 ファイル） | std の MissingKey / TypeMismatch の文 |
| 同 | `asObject(label, json)` | 6 | 14（7 ファイル） | `${label} must be a JSON object` |
| engine_world/PostStack/Internal/Doc | `numOr` `boolOr` | 4・4 | 45・1 | **日本語**: `k は数で書く`・`k は true か false で書く` |
| engine_world/Schema | `asObject(what,json)` | 6 | 5 | **`Result[String]`**・`what は JSON object で書いてください` |
| engine_world/LightDoc・UiDoc | `parseVec2`（**[x,y] の形**・7 行で同一） | 7・7 | 1・3 | `k must be [x, y]`（`DocJson.getAtKey` 経由） |

### 1c. engine_world の「4 つの書き方」の中身

| 流儀 | 型 | 使われ方 |
|---|---|---|
| JsonCodec | `Option`（lenient） | 外のゲームの元データ。engine_world 内でも 42〜 |
| DocJson | `Result[JsonError]`（std `FromJson` の薄い包み `getAtKey` 24・`getAtKeyOpt` 72・`numAt` `numOr` `asObject`） | **外のゲームは `numAt`/`numOr`/`asObject`/`getAtKey*` を 1 回も使わない**（templates・bench を数えた。使うのは `loadOr` `decodeObject` `parse` `readJson` `describe`） |
| DocField.Internal / DocSpec | `Result[String]`（欄の理由の行） | JsonCodec.expect* の上に載る。これは**型が目的で違う**ので畳まない |
| ほか（PostStack.Doc・Schema の自前） | 上の複製 | 畳む対象 |

つまり「4 → 2」は **JsonCodec（Option）+ JsonError を返す require 系（core へ）** の 2 つ。DocField/DocSpec の `Result[String]` は 3 つ目として残る（行のため）。

## 2. engine/core に置く口の案

### 2.1 置き場: 案 C（推し）= JsonCodec.flix を丸ごと engine/src/core へ移す

`git mv engine_world/src/JsonCodec.flix engine/src/core/JsonCodec.flix`。mod の名前（`JsonCodec`）も中身も変えない。
outline で 18 本すべて pure で、使う物は std の `Util.Json`・`BigDecimal` と core の `Vec2` だけ。engine_world に頼る物が無い。

- 第 1 版の案 A（同名 mod を 2 パッケージへ分ける）は**取り下げ**。「ShaderJson に前例あり」は誤りで、engine_web の ExprStage は engine のファイルを `make sync-engine-full-web` が差し替える物（同時に型検査には載らない）。1 つの mod が 2 ファイルにまたがる例は engine 全体で 0。api-digest も engine.md と engine_world.md に半分ずつ出て読む人が迷う。
- 案 B（core に `JsonRead` + JsonCodec に 1 行の委譲）は C が通らない時だけの控え（名前が 2 つになる）。

#### C で変わる 3 つ（指示どおり）

1. **layers.json の JsonCodec の扱い**: layers.json に JsonCodec の名前は**どこにも無い**（`publicApi`・`exceptions`・`frozen` を確かめた）。役は**ファイルの場所**で決まる（`engine/src/core/` → base）。だから JsonCodec は framework → base に変わるが、**layers.json は 0 行変更・例外は足さない**。
   - engine_world の rule の `heads` に `Json` が残るが、他に `Json` で始まる engine_world のファイルは無く害は無い（消すかは任意・消すなら 1 語。段 0 で見せる）。
   - base は `ioForbidden`。`floatToBd`・`intToBd` は本文の中に `unsafe IO` があるが、L3 は宣言の頭（`=` より前）だけを見る（go/internal/layers/check.go の `hasIO`）ので当たらない見込み。**段 0 で `bin/fge layers` を 1 回流して確かめる**。当たったら C は止めて B にする（例外は足さない）。
   - 向きは下へ（framework・audio・physics・drawing・ui・story・app・renderer・shading・scene すべてが base に依存できる）。engine_world → engine の辺が増えるだけで、逆向きは出ない。
2. **`bin/fge guide`・api-digest・module-index**:
   - `bin/fge guide JsonCodec` の見出しが `JsonCodec — engine_world/src/JsonCodec.flix` から `engine/src/core/JsonCodec.flix` に替わる（中身は同じ・足す 8 本が増える）。
   - `docs/api-digest/engine_world.md:1725` の `## JsonCodec` 節が **engine.md へ移る**（engine_world.md から消える）。`make module` で再生成（段 4）。
   - `docs/module-index.md`（逆引き `make module Q=<語>`）の JsonCodec の行は、パッケージ欄が engine になる。
   - `docs/modules/data.md:26` の「JsonCodec — 値 ⇄ JSON の純変換ヘルパ」は**手書き**。エンジン層の方に置く場所があるなら移し、無ければ「engine/core にある」と 1 語足す（段 4）。
   - JsonCodec の頭のコメントに「`expect*` = Option（ゆるい）／`*Or` = 既定値つき／`require*` = JsonError（きびしい）」の 3 行の表を置き、api-digest にも出す（`expect` は Rust などで「きびしい」意味なので取り違えを防ぐ）。
3. **engine_world 側の use の直し**: **要らない**。Flix の mod 名は全パッケージで 1 つの名前空間で、呼び手は `JsonCodec.expectX(...)` と書く。パッケージの境目は名前に出ない。`use JsonCodec.{...}` の行も同じ。
   - 直すのは: ① engine_world 側のファイルを消す（git mv）② `flix.toml` は engine が `src/` 全体を読むので変更なし（段 0 で確認）③ root の `src/` の symlink 集（engine_world/engine を指す物）が `engine/src/core/JsonCodec.flix` を拾うか・`engine_full` が道を保ったまま symlink で集めるので衝突しないか。
   - **テスト置き場**: `engine_world/test/TestJsonCodec.flix` は engine_world のまま残してよい（test の rule は `heads: Json` → framework で、framework は base を呼べる）。その場合 `make test PKGS=engine` は JsonCodec のテストを流さないので、段 1・2 は `PKGS=engine_world` も流す。engine/test へ移すなら `layers.json` の engine/test base の heads に `Json` を 1 語足す（変更は 1 行）。**推しは engine_world/test に残す**（layers.json を触らず済む）。

### 2.2 口（pure・std の `Util.Json` だけ）

移す 18 本は名前・型とも今のまま（外のゲームの約 900 回の呼びは 1 字も変わらない）。**足すのは 8 本**。

| # | 足す口 | 型 | 置き換える物（呼び手） |
|---|---|---|---|
| 1 | `expectArray` | `Json -> Option[Vector[Json]]` | ExprJson.arrayOf 4 |
| 2 | `requireKey(key, Map)` | `Result[JsonError, Json]`（`'k' is required`） | ShaderJson.reqKey 49 の本体（ShaderJson の局所の `reqKey` は消し、`JsonCodec.requireKey` へ付け替え） |
| 3 | `requireFloat(key, Map)` | `Result[JsonError, Float64]` | ShaderJson.numAt 27・DocJson.numAt 18 |
| 4 | `requireInt(key, Map)` | `Result[JsonError, Int32]`（**小数は切り捨て**。`1.5 → 1`。範囲外だけ `must be an integer`） | ShaderJson.intAt 8 |
| 5 | `requireString(key, Map)` | `Result[JsonError, String]` | ShaderJson.strAt 15 |
| 6 | `requireObject(label, Json)` | `Result[JsonError, Map]`（`${label} must be a JSON object`） | DocJson.asObject 14（test の TestHit を含む） |
| 7 | `requireFloatOr(key, fallback, Map)` | `Result[JsonError, Float64]`（無ければ fallback・あって型違いは Err。既存の `floatOr` と対） | ShaderJson.numOr 28・DocJson.numOr 28・PostStack.numOr 45 |
| 8 | `requireVec2(key, Map)`（`[x, y]` の形） | `Result[JsonError, Vec2.Vec2]` | LightDoc.parseVec2 1・UiDoc.parseVec2 3（同じ 7 行の写し） |

### 2.3 足さずに局所の 1 行に残す物（レビュー: 口を減らす）

- `getFloat`・`getInt`・`getString`（呼び手は Gltf と Baked の中だけ）: 足さない。Gltf・Baked は `Map.get(k, o) |> Option.flatMap(JsonCodec.expectInt)` の 1 行の局所にする（`Gltf.numberOf`・`stringOf`・`intOf` の 4 行 → 1 行）。
- `Gltf.objectOf`（無いと空 Map）・`Baked.intOf`（round してから Int32）・`Baked.numberOf` は 1 行の局所（Baked の round は挙動を守る）。
- `optionalInt`: ShaderJson.intOr（6 回）の局所。`ShaderJson.strOr`・`vec2Or`・`parseVec2`（{x,y} の形）も ShaderJson の局所（中身は `requireFloat` ×2 になり短くなる）。
- `YarnCommands.arrayOf`・`ShaderLibrary.arrayOf`（`List[Json]` を返す・Nil が既定）: 局所のまま（`expectArray` を呼ぶ 1 行になる）。
- `Schema.asObject`（`Result[String]`・日本語の文）: 局所のまま。`requireObject` は JsonError を返すので使えない。
- PostStack.Internal.Doc の `numOr`: `requireFloatOr` を呼び、`post.json: ` の前置きを `Result.mapErr` で足す 1 行の局所を残す（前置きが消えないように）。`boolOr`（1 回）は局所のまま。

### 2.4 エラー文（名前の付け方との整合）

- `expect*` = Option・ゆるい（外の 900 回があるので改名しない）／`require*` = Result・きびしい。取り違えは頭のコメントの表で防ぐ。`get*`（Option）は足さないので、隣の `DocJson.getAtKey`（Result）との食い違いも起きない。
- 文は ShaderJson の今の英語を元データにする: `'k' is required`・`'k' must be a number`・`'k' must be a string`・`'k' must be an integer`（範囲外だけ）・`'k' is not a finite number`・`${label} must be a JSON object`。型は std の `JsonError`（`Decode(JsonPath.empty(), TypeMismatch(文))`）。新しい型は足さない。
- `expectInt` の `///`「小数は None」は**誤り**。実際は小数部を切り捨てる（`1.5 → Some(1)`）。段 1 で `///` を直す。

## 3. 層の確かめ（C）

- 置き先 `engine/src/core/` は base（deps なし・`ioForbidden`）。口は pure で、`Vec2`（core）と std の `Util.Json` だけ。ProjectLoader が core で既に JsonError を使う前例がある。
- 呼ぶ側はすべて base を持つ（shading・scene・framework ほか・renderer）。向きは下へだけ。**例外は足さない**。
- 段 0 で確かめる 1 点: `floatToBd`/`intToBd` の本文の `unsafe IO` が base の L3 に当たらないこと（宣言の頭だけを見る規則の読み）。

## 4. 段の分け方

型検査は `bin/fge check`。java を回す担当は同時に 1 人。全量は release 直前の 1 回だけ。

| 段 | 中身 | 流すテスト | 目安 |
|---|---|---|---|
| 0 | `git mv` で JsonCodec を core へ。`bin/fge check`（engine → engine_world）・`bin/fge layers`（`floatToBd` の IO・向き）・索引の作り直し・root の `src/` の symlink と engine_full の集め方（衝突なし）を確かめる。当たったら B | `bin/fge check`・`make lint ONLY=layers` | 0.5 h |
| 1 | 足す 8 本 + `expectInt` の `///` を直す + 頭の 3 行の表。TestJsonCodec（engine_world/test のまま）へテストを足す: `requireFloat`/`requireInt` の文・`requireInt` の `1.5 → 1`・`-1.5 → -1`・`2147483648 → None`・`requireFloatOr` の既定と型違い・`requireVec2` の個数違い・`expectArray`・**`at hit.player[0]: 'r' is required` の形（外側の path + 新しい文）を 1 本固定** | `make test PKGS=engine_world` | 1.5 h |
| 2 | engine 層: ExprJson の 4 本を消し呼び手 25 を `expect*` へ。Gltf の 3 本・Baked の 1 本を局所の 1 行へ。ShaderJson の `reqKey`・`numAt`・`intAt`・`strAt`・`numOr` を `require*` へ付け替えて消す。文は変わらない | `make test PKGS=engine`・`PKGS=engine_world`（JsonCodec のテストは engine_world にあるため）。名指し: TestShaderExprParse・TestShaderExprRoundTrip・TestShader*・ShaderJson の読み込み失敗文を比べる物（`ShaderJson.describeErr` を通す物）・Gltf を読むテスト。glb の `render` を 1 本だけ回して画素の差の数を出す（差が出たら入れる前に止めて報告） | 2 h |
| 3 | engine_world: DocJson の `numAt`/`numOr`/`asObject`（呼び手 60・7 ファイル・**test の TestHit を含む**）を付け替えて消す。PostStack.Doc の `numOr`（前置きの局所を残す）。LightDoc/UiDoc の `parseVec2`。`DocJson.getAtKey`/`getAtKeyOpt`（std FromJson の薄い包み・96 回）は**触らない** | `make test PKGS=engine_world`。名指し: **TestHit・TestFxDoc・TestPhysicsDoc2d・TestLightDoc・TestUiDoc・TestPostStack\***。render_gl の `ShaderLibrary` を直す場合は `PKGS=render_gl` | 2 h |
| 4 | 仕上げ: `bin/fge refactor usages --unused`・`make lint`・`make module`（api-digest の JsonCodec の節が engine.md へ・module-index）・`docs/modules/data.md:26` の 1 行・各テンプレで `bin/fge check` | `make lint` | 0.5 h |

段 0 の後・段 1 の後・段 2・3 で別コミット。

## 5. エラー文・挙動が変わる所と、流すテスト

| 変わる所 | どう変わる | 影響 |
|---|---|---|
| **DocJson 系の 4 Doc**（FxDoc 29・HitDoc 5・PhysicsDoc2d 6・LightDoc 6 が `numAt`/`numOr` を呼ぶ） | 今は std の文 `missing key 'r'`・`type mismatch: expected Float64`（`Decode(path=[鍵], MissingKey)`）。寄せると `'r' is required`・`'r' must be a number`（`Decode(空, TypeMismatch(文))`）。**path の 1 段が文の中へ移る**。外側の `prependStep` は効き続けるので `at hit.player[0]: 'r' is required` の形になる見込み（段 1 で固定） | **ゲームを作る人が見る文が変わる**。HitDoc は publicApi で `docs/error-handling.md` が案内する口。TestHit は `parseMessage` で全文を比べる（欠けた鍵の文を比べる物は今見た範囲に無い）。段 3 で TestHit・TestFxDoc・TestPhysicsDoc2d・TestLightDoc を流す。docs・agents-pack に旧い文を引いた所は 0（文字列の grep） |
| PostStack.Doc | `k は数で書く` → `'k' must be a number`。**`post.json: ` の前置きは局所の `mapErr` で残す** | テストで文を比べる所は見当たらない |
| Schema.asObject | 変えない（局所のまま・日本語のまま） | なし |
| Gltf.intOf | **値は変わらない**。std の本文を読んだ: `BigDecimal.tryToInt32` も `Float64.tryToInt32` も範囲検査の後に 0 へ切り捨て、Int32 の範囲の数は Float64 で正確。違うのは 17 桁を超える小数だけで glb には出ない | 画素差の確認は念のため 1 本（段 2） |
| Baked.intOf | 寄せない（`round` を守る。`expectInt` にすると 0.6 は 1 でなく 0 になる） | なし |
| ShaderJson | 文は変わらない（今の英語が元データ）。`requireInt` が小数を切り捨てる点も今のまま | TestShaderExprParse・TestShaderExprRoundTrip・読み込み失敗文の物 |

ゴールデン（render-all の基準 PNG・docs/*.schema.json）は動かない見込み。

## 6. 消える行数・手間

| 項目 | 行 |
|---|---|
| 消える | ExprJson 16・Gltf 12・Baked 3・ShaderJson（`reqKey`・`numAt`・`intAt`・`strAt`・`numOr`）28・DocJson 13・PostStack 3・LightDoc/UiDoc 14 = **約 89** |
| 足す | 8 本の本体 + `///` + 頭の 3 行の表 = **約 50** |
| **正味** | **約 −40 行**（−30〜−45）。dup.md の「−120」は総量で、局所に残す物と足す口を引いていなかった |

行数より、ShaderJson 49 回の `reqKey` 系・PostStack 45 回の `numOr`・DocJson 4 Doc の文が 1 か所の文にそろうこと、外のゲームが 1 字も変わらないことが効き目。
手間: 段 0〜4 で **6 h 前後**（段 0 の C は `git mv` だけなので A の spike より軽い。付け替えの呼び手は約 200 か所）。

## 7. 外のゲームへの影響

- pub の名前・型の変更は **0**。`JsonCodec.*`（`expect*`・`floatOr`・`intOr`・`stringOr`・`boolOr`・`decodeList`・`decodeStringMap`・`encodeList`・`floatToBd`・`intToBd`）は、templates・bench で約 900 回呼ばれているが、場所だけが変わり名前は同じ。engine_full は道を保ったまま symlink で集めるので衝突しない（段 0 で確認）。
- 消える pub（外のゲームの呼びは templates・bench で 0）と移り先:

| 消える | 移り先 |
|---|---|
| `DocJson.numAt(k, m)` | `JsonCodec.requireFloat(k, m)` |
| `DocJson.numOr(k, d, m)` | `JsonCodec.requireFloatOr(k, d, m)` |
| `DocJson.asObject(label, j)` | `JsonCodec.requireObject(label, j)` |
| `ExprJson.objectOf` `arrayOf` `stringOf` `numberOf`（Internal の pub） | `JsonCodec.expectObject` `expectArray` `expectString` `expectFloat` |

## 8. 人へ聞く問い（3 つ以下）

1. **JsonCodec を丸ごと engine/core へ移す案 C でよいか**（engine 拡張・役が framework から base に替わる。layers.json は 0 行・名前と外の呼びは不変）。C が段 0 で通らなければ B（`JsonRead` + 委譲）にする。A（同名 mod の分割）は出さない。
2. **ゲームを作る人が見る文を、ShaderJson の英語（`'r' is required` / `must be a number`）にそろえてよいか。** FxDoc・HitDoc・PhysicsDoc2d・LightDoc の文が std の `missing key` から変わり、PostStack の日本語は `post.json:` の前置きを残して英語になる。
3. **`requireInt` は小数を切り捨てたままでよいか**（今の ShaderJson・JsonCodec と同じ挙動を守る案が推し。断るなら ShaderJson の挙動変化として §5 に足す）。
