# json-read 第 1 レビュー（plans/json-read.md）

読んだ物: 計画・notes・dup.md 13 行目・AGENTS.md / engine-dev.md・bin/lint-rules/layers.json・go/internal/layers（index.go・edges.go・check.go）・
Flix の std（flix.jar から取り出した Float64・BigDecimal・Util/Json/JsonError の本文）。java・make・flix・go は回していない。
索引は 2026-12-07 08:59 の `--cached`。呼び手の数は `spans-resolved.refs.tsv` を awk で数え直し、計画の §1 の数と全部一致した。

## 点数: 66 / 100

骨（engine 層は engine_world を呼べないので core に置き場が要る・外のゲームの呼びを変えない・別物を除く）は正しい。
ただし (1) 置き場の案 A の前提が崩れている上に、もっと簡単な案 C が見落とされている、(2) 足す口の表に `reqKey`（49 回）の行き先が無い、
(3) 整数の変換の読み違いで人への問い 3 が要らない問いになっている、の 3 点で 80 点に届かない。

## 観点ごとの所見

### 1. 置き場（案 A・案 B）— 案 C を推す

- **案 A の「前例あり」は誤り。** `engine_web/src/ShaderJson/Internal/ExprStage.flix` は mod を 2 パッケージへ分けた物ではなく、
  `make sync-engine-full-web` が engine の**同じ道のファイルを消して差し替える**ブラウザ版（Makefile 1254 行）。両方が同時に型検査に載ることは無い。
  索引で数えると、**1 つの mod の def が 2 つ以上のファイルにまたがる例は engine 全体で 0**（decl.tsv を awk・test を除く）。A は前例の無い形。
- A で壊れそうな所:
  - layers の検査は `Mod.名前 → ファイル`（index.go の `DeclFile`）で引くので、def 名が重ならなければ辺の向きは正しく出る。ここは大丈夫。
    ただし `publicApi` は mod 名で引く（check.go `isPublicAPI`）ので、JsonCodec を載せると 2 つの役の両方に効く。
  - `docs/api-digest/` はパッケージごとに `## JsonCodec — <ファイル>` の節を作る。A だと engine.md と engine_world.md に**半分ずつ**の JsonCodec が出て、
    片方を開いた人は `expectFloat` を見つけられない。読む人が迷う一番の所はここ。
  - `docs/modules/data.md` の「JsonCodec — 値 ⇄ JSON の純変換ヘルパ」も、どちらのファイルかを書けなくなる。
- **案 C（推し）: `engine_world/src/JsonCodec.flix` を丸ごと `engine/src/core/JsonCodec.flix` へ移す。**
  outline で見ると 18 本すべて pure で、使う物は std の `Util.Json`・`BigDecimal` と core の `Vec2` だけ。engine_world に頼る物が無い。
  `floatToBd` / `intToBd` は本文の中の `unsafe IO` で、layers の L3 は**宣言の頭（`=` より前）だけ**を見る（check.go `hasIO`）ので base の ioForbidden に当たらない
  （段 0 で 1 回確かめる）。mod は 1 ファイルのままなので、索引・api-digest・guide・module-index の曖昧さは起きない。
  外のゲームの約 900 回の呼びは 1 字も変わらず（engine_full は道を保ったまま symlink で集めるので衝突も無い）、委譲も残らない。
- 案 B（`JsonRead` + 1 行の委譲）は C より劣る（名前が 2 つになり、同じ口が 2 か所に見える）。C が型検査で通らない時だけの控え。

### 2. 足す 11 本の名前

- **`reqKey`（ShaderJson 内 49 回・型を問わず鍵があること）の移し先が 11 本に無い。** §6 は ShaderJson の 38 行が消える前提だが、`reqKey` は残るしかない。
  `requireKey(key, Map): Result[JsonError, Json]` を足すか、`reqKey` を ShaderJson に残すと明記して行数を直す。
- `get*` が Option を返すのは verb 表（取り出すだけ・失敗しない）と std の `Map.get` に合う。lint-verb-names も get に純粋さしか求めない。
  ただし隣の `DocJson.getAtKey`・`getAtKeyOpt` は **Result** を返すので、「get = Option」とは言い切れない。
  `getString` は Gltf だけ（11 回）。`getFloat` も実の呼び手は Gltf 2・Baked 8。**3 本とも足さず**、Gltf と Baked は
  `Map.get(k, o) |> Option.flatMap(JsonCodec.expectInt)` の 1 行の局所にする方が口が少ない（既に `objectOf` と `Baked.intOf` は局所に残す決定をしている）。
- `expect*`（Option・ゆるい）と `require*`（Result・きびしい）が並ぶのは紛らわしい。Rust などでは `expect` の方がきびしい意味。
  `expect*` は外の 900 回のため名前を変えられないので、JsonCodec の頭のコメントに「expect* = Option / *Or = 既定値 / require* = JsonError」の 3 行の表を置き、api-digest にも出す。
- `optionalFloat` は名前から Option を返すと読める。実際は「無ければ既定・あって型違いは Err」なので、既存の `floatOr` と対になる **`requireFloatOr`** の方が意味が通る。
- 本数の案: `expectArray`・`requireKey`・`requireFloat`・`requireInt`・`requireString`・`requireObject`・`requireFloatOr`・`requireVec2` の **8 本**。
  `optionalInt`（ShaderJson.intOr 6 回だけ）は ShaderJson の局所で足りる。`requireVec2`（[x, y]・呼び手 4）は LightDoc/UiDoc の 7 行の写しを消すので残してよい。

### 3. 数え直し

- 別物を除いた判断は正しい（Tape.objectOf・YarnRunner/YarnCommands.numberOf・MeshTable.numberOf を show で確かめた。どれも JSON の取り出しではない）。
- ただし §2.3 と §5 で局所に残すと決めた物（Gltf.objectOf・Baked.intOf・YarnCommands/ShaderLibrary.arrayOf・ShaderJson の reqKey/strOr/vec2Or・Schema.asObject の日本語文）を
  「寄せる 36 本」から引いていない。実際に消えるのは **約 20 本**、正味は **−30〜−45 行**くらい。§0 と §6 の数をそろえる。
- 確定表の「`requireObject` ← Schema 5」は §5 の「Schema は `Option.toOk("… で書いてください")` を残す」と食い違う（Schema は `Result[String]` なので requireObject を使えない）。
- `DocJson.asObject` の呼び手 14 のうち 1 つは **engine_world/test/TestHit.flix**。§7 の「外の呼びは 0」は正しいが、段 3 で直すファイルの一覧に test を入れる。

### 4. エラー文をそろえる影響

- **ゲームを作る人が見る文は変わる。** 計画は ShaderJson 以外の影響を小さく書いているが:
  - DocJson.numAt/numOr（FxDoc 29・HitDoc 5・PhysicsDoc2d 6・LightDoc 6）は今 std の文 `missing key 'r'` / `type mismatch: expected Float64`（path 付き）。
    std の MissingKey の文は `'k' is required` **ではない**（JsonError.flix の ToString）。寄せると `'r' is required`・`'r' must be a number` に変わる。
    HitDoc は publicApi で docs/error-handling.md が案内する口。TestHit は `parseMessage` で全文を比べるテストを持つ（今見た範囲で欠けた鍵の文を比べる物は無いが、段 3 で TestHit・TestFxDoc・TestPhysicsDoc2d・TestLightDoc を流す対象に名指しする）。
  - std の文は `Decode(path=[鍵], MissingKey)`、新しい文は `Decode(空, TypeMismatch("'k' …"))`。`DocJson.describe` は空白を含む TypeMismatch を剥がすので表示は読めるが、**path の 1 段が文の中へ移る**。
    外側の `prependStep` は効き続けるので `at hit.player[0]: 'r' is required` の形になるはず。この形を段 1 のテストで 1 本固定する。
  - PostStack の `err` は `"post.json: " + why` と**ファイル名を前に付けている**。`requireFloatOr` へ素直に寄せると `post.json:` が消える。
    PostStack 側で `Result.mapErr` で前置きを足す 1 行の局所を残すか、問い 2 にこの点を書く。
- 英語へそろえる方向自体は、HitDoc（`must be positive`）など他の Doc の文が既に英語なので筋が通る。docs・agents-pack に旧い文を引いている所は無い（文字列で grep して 0）。

### 5. Gltf の `intOf` を寄せる危うさ — 問いは要らない

- std の本文を読んだ: `BigDecimal.tryToInt32` は範囲検査の後 `x.intValue()`（**0 へ切り捨て**）、`Float64.tryToInt32` も範囲検査の後 `intValue()`（**0 へ切り捨て**）。
  Int32 の範囲の数は Float64 で正確に表せるので、2 つの道は**同じ値を返す**（違うのは 17 桁を超える小数の書き方だけで、glb には出ない）。
  → 人への問い 3 は事実で決まるので外す。画素差の段は「念のため 1 本」で足りる。
- 計画の読み違いを 3 つ直す:
  - `JsonCodec.expectInt` の `///`「小数は None」は**誤り**（1.5 → Some(1)）。ShaderJson.intAt の `must be an integer` も小数では出ない（範囲外だけ）。
  - §5 の「Baked.intOf: 0.6 が 1 → None」は誤り。`expectInt` なら **0**。round を残す判断は正しい。
  - `requireInt` に「小数を断る」意味を持たせるかを決める。今の挙動（切り捨て）を守るなら `///` を直すだけ。断るなら ShaderJson の挙動変化として §5 に載せる。
  段 1 のテストの「`getInt` の境界」は `1.5 → 1`・`-1.5 → -1`・`2147483648 → None` を入れる。

### 6. 段の分け方とテスト

- 段 0 の確かめは C なら軽い（ファイル 1 つを `git mv`・`bin/fge check` を engine → engine_world・`bin/fge layers`・索引の作り直し）。A の spike は要らなくなる。
- 段 1 のテスト置き場: C なら JsonCodec は engine の base になるので、TestJsonCodec を engine/test へ移すかを決める（engine/test の base の heads に `Json` を足すのは 1 語。layers.json の変更になるので段 0 で人へ見せる）。
  engine_world/test に残すなら、engine 層だけを直す段 2 で `make test PKGS=engine` が JsonCodec のテストを流さない点を書く。
- 段 2 は ShaderJson の挙動を変えない前提だが、`ShaderJson.intAt` を `requireInt` に替えると文の出所が変わる。TestShaderExprParse・TestShaderExprRoundTrip に加え、
  ShaderJson の **読み込みの失敗文を比べるテスト**（ShaderJson.describeErr を通す物）を名指しで流す。
- 段 3 の流す物に engine_world の Doc テスト（TestHit・TestFxDoc・TestPhysicsDoc2d・TestLightDoc・TestUiDoc・TestPostStack*）を名指しで書く。
- 段 4 に「`docs/api-digest` の JsonCodec の節の道が engine/src/core に替わったこと」「docs/modules/data.md の 1 行」を足す。
- 段ごとのコミットの切り方は良い。

### 7. 人への 3 問

- 問い 1（置き場）は人が決める物（engine 拡張・layers の役が変わる）。ただし選択肢を **C（丸ごと core へ）/ B** に替えて出す。A は前例が無く、api-digest が 2 つに割れるので出さない。
- 問い 2（文を英語へ）は人が決める物。`post.json:` の前置きを残すか、DocJson 系 4 Doc の文も変わる点を足して出す。
- 問い 3（Gltf.intOf）は std の本文で決まる（値は変わらない）。外す。代わりに「`requireInt` が小数を断るか（今は切り捨て）」を出すなら人が決める物になる。

## 必ず直す点

1. 置き場を **案 C（JsonCodec.flix を丸ごと engine/src/core へ移す）** に書き替える。A の「ShaderJson に前例あり」は誤り（engine_web は差し替えのファイル）なので消す。B は控えとして残す。
2. `reqKey`（49 回）の行き先を決める（`requireKey` を足すか、ShaderJson に残すと書く）。§6 の行数を直す。
3. §5 の整数の読み違いを直す（Float64・BigDecimal の tryToInt32 はどちらも切り捨て。Gltf は値が変わらない・Baked は 0 になる・expectInt の `///` が誤り）。人への問い 3 を外す。
4. 寄せる本数と正味の行数を、§2.3・§5 で局所に残すと決めた物を引いた数に直す（約 20 本・−30〜−45 行）。確定表の Schema の行を消す。
5. §5 のエラー文の表に、DocJson 系 4 Doc（FxDoc・HitDoc・PhysicsDoc2d・LightDoc）の文が std の `missing key` / `type mismatch` から変わること・PostStack の `post.json:` の前置きを書き、段 3 の流すテストを名指しする。

## 直すと良い点

- `getFloat`・`getInt`・`getString`・`optionalInt` は足さず局所の 1 行にする（足す口 8 本）。
- `optionalFloat` → `requireFloatOr`（既存の `floatOr` と対・Option を返すと読まれない）。
- JsonCodec の頭のコメントに expect* / *Or / require* の 3 行の表を置く（expect と require の取り違えを防ぐ）。
- TestJsonCodec の置き場（engine/test へ移すか）を段 0 で決める。
- 段 1 のテストに `at hit.player[0]: 'r' is required` の形（外側の path + 新しい文）を 1 本固定する。
