# json-read 第 2 レビュー（plans/json-read.md 第 2 版）

読んだ物: 計画（第 2 版）・第 1 レビュー・notes・AGENTS.md / docs/engine-dev.md / docs/flix-conventions.md（層を置く物差し）・
bin/lint-rules/layers.json・forbid.json・check-api-index.json・check-api-released.json・verb-names.json・
go/internal/layers（check.go の Measure・hasIO・Check・assign.go の Cover）・go/internal/apiindex・go/internal/apireleased・Makefile と mk/common.mk。
java・make・flix・go は回していない。索引は 2026-12-07 08:59 の `--cached`。呼び手は `spans-resolved.refs.tsv` の def-use を 5 列目で数え直し、
§1 の数（reqKey 49・numAt 27・intAt 8・strAt 15・numOr 28・DocJson 18/28/14・PostStack 45・parseVec2 1/3・ExprJson.objectOf 8・expectInt 30・expectObject 67）と全部一致した。

## 点数: 82 / 100

第 1 レビューの必ず直す 5 点はすべて直った。案 C は筋が良く、layers の検査（L1〜L7）は本当に 0 行で通る見込みをコードで確かめた。
残りは (1) 動かすと止まる門が 2 つ計画に無い（check-api-index は engine/src の mod を docs/modules/engine.md に要求する・api-digest は `make module` ではなく `make api-digest` で作り直す）、
(2) `requireVec2` が同じ JsonCodec の `decodeVec2`／`encodeVec2`（`{x, y}` の形）と形が食い違う、(3) symlink の張り直しの手順の名前が無い、の 3 つ。どれも直しは小さい。

## 第 1 レビューの必ず直す 5 点

| # | 指摘 | 第 2 版 | 判定 |
|---|---|---|---|
| 1 | 置き場を案 C に・A の「前例あり」を消す・B は控え | §2.1 が C。A は取り下げ理由つき。B は「C が通らない時だけ」 | 直った |
| 2 | `reqKey`（49）の行き先・§6 の行数 | `requireKey` を足す（表の 2 番）。§6 の ShaderJson 28 行に reqKey を含む | 直った |
| 3 | 整数の読み違い・問い 3 を外す | §5 で Gltf は値が変わらない・Baked は `expectInt` だと 0。`expectInt` の `///` を段 1 で直す。Gltf の問いは外れた | 直った（新しい問い 3 は下の「人への問い」で扱う） |
| 4 | 本数・行数を局所に残す物を引いた数へ・Schema の行を消す | §0「約 20 本・約 90 行」（数え直して 19 本）・§6 正味 −40 行・Schema は §2.3 で局所 | 直った |
| 5 | DocJson 系 4 Doc と `post.json:` の前置きを §5 へ・段 3 のテストを名指し | §5 の表の 1・2 行目・段 3 に TestHit ほか 6 本 | 直った |

## 観点ごとの所見

### 1. 案 C（JsonCodec を丸ごと engine/src/core へ）

**筋は良い。** mod 名・中身・外の約 900 回の呼びが変わらず、索引・api-digest・guide で mod が 1 ファイルのまま。engine の 4 層の作業場（`.layers/<層>/src/engine`）にも engine のソースが入るので、render_gl・engine_tools からも JsonCodec が見えるようになる（今は ShaderLibrary が自前の `arrayOf` を持つ理由の 1 つが消える）。

**「layers.json は 0 行」は検査の上では本当。** コードで確かめた:

- 役はファイルの道で決まる。`rules[0]` が `engine/src/core/` → base。`exceptions`・`publicApi`・`frozen` に JsonCodec の名前は無い。
- L2・L7（assign.go の `Cover`）が「効かない規則」で止めるのは**規則ごと**で、heads の 1 語ごとではない。engine_world/src の framework の規則は他の heads が当たるので、`Json` が空振りしても止まらない。`engine_world/src` に `Json` で始まるファイルは JsonCodec.flix だけ（ls で確かめた）。
- L1: JsonCodec が引くのは core の `Vec2` と std だけ。上向きの辺は出ない。story は deps に base を持たないが、辺の判定は閉包（`m.Closure()`）で見るので story → framework → base で通る。
- L3 (a): `hasIO` は宣言の頭から最初の `=` までの字だけを `\\[^=]*\bIO\b` で見る（check.go 189〜205 行）。`floatToBd`・`intToBd` の頭は `pub def floatToBd(value: Float64): BigDecimal =` で `\ IO` が無い。**当たらない。** `frozen.ioFiles` も増えない。
- L4: unusedPub は Sym で持つので場所が変わっても同じ。JsonCodec の pub は凍結の一覧に無い（全部呼び手あり）。
- L6: JsonCodec に Internal は無い。段 2 で ExprJson（Internal）を呼ぶ参照が減るだけ（減った物は note で、止めない）。
- 生成の表（`DocsPath`）は manifest から作るので、manifest を変えなければ食い違わない。

**`floatToBd` の `unsafe IO` は base の決まりに当たらない。** layers の L3 は上のとおり。forbid の `engine-contract-import` は `import java.math.*` を許す（JsonCodec の import は `java.math.{BigDecimal => JBigDecimal}` だけ）。`engine-contract-jvm-call`・`engine-contract-system` の字にも当たらない。docs/flix-conventions.md の「engine（契約層）は型と純粋な関数だけ」にも合う（外から見て pure）。

**framework → base で困る lint が 2 つある（計画に無い）:**

- **check-api-index（`docs-sync` の api-index）**: `bin/lint-rules/check-api-index.json` は `engine/src` の mod を **`docs/modules/engine.md`** に、`engine_world/src` の mod を module-index.md + `docs/modules/*.md` に要求する（apiindex.go の 1 番の検査）。動かした瞬間に「モジュール JsonCodec（engine/src 配下）が載っていません」で止まる。計画 §2.1-2 の「data.md に 1 語足す」では通らない。**engine.md に 1 行足す**のが要る。
- **api-digest（`docs-sync` の api-digest = `bin/fge api-digest --check`）**: 節が engine_world.md から engine.md へ移る生成物。作り直しは **`make api-digest`**。計画の段 4 の「`make module` で再生成」は誤り（`make module Q=<語>` は mk/common.mk 45 行の**引く**口で、何も作らない）。

どちらも `git mv` と同じコミットでないと門が赤のまま残るので、段 4 ではなく**段 0** に置く。

ほかの lint は困らない: check-api-released は mod → 名前の表で package をまたいで比べるので移しても未リリース扱いにならない。verb-names は道を問わない。fallback・forbid の `JsonCodec.*Or(` は呼ぶ側の字を見る物で場所は関係ない。max-lines は 180 行 + 約 50 行で遠い。

**`bin/fge guide` で迷わないか**: guide・`bin/fge api` は `docs/api-digest/*.md` と `docs/modules` を全部読むので、引けなくなることは無い。迷いそうなのは 2 点:

- `docs/modules/engine.md` の頭は「ここに載るのは主に engine_world の各モジュールが内部で使う下請けの型・関数で、ゲームから直に触ることは少ない」。JsonCodec は外のゲームが約 900 回呼ぶ元データなので、engine.md だけに置くとゲームを作る人が「触らない物」と読む。**engine.md に行を足し、data.md の行も残して「（engine/src/core）」と書き足す**のがよい（check-api-index は重複を咎めない）。
- layers.json の役の summary: base は「ベクトル・行列・色・ノイズ・ハッシュ・…」、framework は「Doc/Schema/JSON」。`bin/fge layers` の表や guide で「JSON は framework」と読まれる。**検査の上では 0 行で済むが、base の summary に「JSON の値の取り出し（JsonCodec）」を足す 1 行と `bin/fge layers docs` の作り直し**は入れた方がよい（直すと良い点）。

**§3 の小さな誤り**: 「ProjectLoader が core で既に JsonError を使う前例」— ProjectLoader は `exceptions` で **platform** に振られている（base ではない）。JsonError は std の型なので前例は要らない。この 1 文は消す。

### 2. 足す 8 本の名前

- 動詞の表（engine-dev.md「名前の付け方」2）に `expect` も `require` も無い。表に無い動詞は「英語で読んで意味が通るか」で決める決まりで、`requireX` = 「X が無いと断る（Result で Err）」は Java の `Objects.requireNonNull` などと同じ読みで通る。verb-names の lint は is/has/can/get しか見ないので止まらない。
- **`expect*`（ゆるい Option）と `require*`（きびしい Result）が並ぶ形はよい。** 外の 900 回のため `expect*` を改名できない中で、頭のコメントの 3 行の表で取り違えを防ぐのが一番安い。`get*` を足さない判断も、隣の `DocJson.getAtKey`（Result）との食い違いを避けていて良い。
- 既にある `require` の意味との重なり: `FxDoc.require`・`LightDoc.require`・`PhysicsDoc2d.require`（条件が偽なら JsonError で断る）・`Gltf.Internal.Parse.require`（同じく Result[String]）・`ShaderDoc.Internal.requireNoRectSize`（`bug!` で止める）。どれも局所の def で、JsonCodec の物は `JsonCodec.` を付けて呼ぶので取り違えは起きない。「Result で断る」の読みは今の 4 本と同じ向き。頭の表に「`require*` は鍵を取り出して、無い・形違いなら Err」と 1 語書けば足りる。
- **`requireVec2`（`[x, y]` の形）は同じ mod の `decodeVec2`・`encodeVec2`（`{x, y}` の形）と食い違う。** 同じ JsonCodec の中で「Vec2」が 2 つの形を指すと、`requireVec2` に `{x: 1, y: 2}` を渡して断られる人が出る（DocField は「vec2 は {x, y} で書き [x, y] も読む」と決めているのでなおさら）。どちらかにする:
  - (a) 呼び手は LightDoc 1・UiDoc 3 で**全部 engine_world**。engine 層に呼び手が無いので core へ足さず、`DocJson` に `parseVec2Pair`（仮）として 1 本にまとめる（7 行の写しは消える・core の口は 7 本）。**推し。**
  - (b) core に置くなら名前で形を言う（`requireVec2Array` など）か、DocField と同じく両方の形を読む。
- `requireInt` は名前が「きびしい」のに `1.5 → Ok(1)`。今の挙動を守る判断はよいが、`///` に「小数は 0 へ切り捨て（整数かどうかは見ない）」を書き、頭の表にも 1 語入れる。`must be an integer` の文が範囲外でだけ出ることも `///` に書く。
- `requireObject(label, Json)` は鍵ではなく値を取る形で、他の 6 本（`key, Map`）と引数の形が違う。名前は通るので変えなくてよいが、`///` で引数の違いを言う。

### 3. 人への 3 問

- 問い 1（案 C・engine 拡張）: 人が決める物。engine-dev.md の「engine/ 配下を拡張するときは実施前に必ず相談」に当たる。そのまま出す。添えると良いのは「core に足す口の数（8 本 or 7 本）」と「engine.md・data.md の両方に行を置く」こと。
- 問い 2（ゲームを作る人が見る文の英語化）: 人が決める物。before／after の例（`missing key 'r'` → `at hit.player[0]: 'r' is required`、`k は数で書く` → `post.json: 'k' must be a number`）を 1 行ずつ添えると答えやすい。
- **問い 3（`requireInt` の切り捨て）は外せる。** 計画の推しは「今の挙動を守る」で、寄せる作業は振る舞いを変えないのが既定。守るなら事実（`///` を直す）で済み、人に聞くことが無い。断る案は ShaderJson の挙動変化で、この計画の外（別の件）として「後で決めること」に 1 行置けば足りる。→ 問いは 2 つにする。

### 4. 段の分け方と流すテスト

- 段の切り方（0 置き場・1 口とテスト・2 engine 層・3 engine_world・4 仕上げ）とコミットの切り方は良い。段 1 の境目のテスト（`1.5 → 1`・`-1.5 → -1`・`2147483648 → None`・`at hit.player[0]: 'r' is required`）も足りている。
- **段 0 に足す物:**
  - symlink の張り直しを名前で書く。Makefile 1152 行の決まり「.flix を追加/削除/改名したら再実行」に当たる。`make check` が `sync-root-src-missing` を、`make test` が `sync-layers` を流すので root と `.layers/` は自然に直るが、**engine_full は `make sync-engine-full` を打たないと古いまま**。段 4 の「各テンプレで `bin/fge check`」は engine_full の束を読むので、その前に `make sync-engine-full`（か `make sync`）を 1 回流すと書く。
  - `docs/modules/engine.md` に JsonCodec の行・`make api-digest`・`make check-docs-sync ONLY=api-index,api-digest`（上の 1 の門）。
  - 索引の作り直しは `bin/fge refactor index --decls`（layers の L1・L3・L4・L6 は索引が古いと飛ばすか注意を出す）。
- 段 2 の Gltf: `numberOf`・`stringOf`・`intOf` の 4 行を 1 行の局所に替えても消えるのは約 9 行で、glb の parse（ブラウザでは Web Worker の wasm）を触り、画素差の確かめ（java を回す担当）が 1 本要る。得が小さいので、**段 2 から外すか最後に回す**のがよい（直すと良い点）。
- 段 3 の TestHit は `DocJson.asObject` の呼び手（test 内）なので、直すファイルの一覧にも入っている。良い。
- 段 2 で `make test PKGS=engine_world` も流す理由（TestJsonCodec が engine_world/test にある）が書かれていて良い。将来 test-select が engine の変更から engine_world のテストを選ばない時に落ちるので、TestJsonCodec を engine/test へ移す（base の heads に `Json` を 1 語）かは段 0 で一度だけ決めて notes に残す。

### 5. その他

- 消える pub（`DocJson.numAt`・`numOr`・`asObject`・ExprJson の 4 本）は templates・bench に追随の例が無いので、`fge migration-notes` の自動の文書には「どう直すか」が出ない。§7 の移り先の表を次の版の `docs/migrations/<版>.md`（手書き）へ写す手順を段 4 に足す。
- §0 の「約 20 本」は数えると 19 本（ExprJson 4・Gltf 3・Baked 1・ShaderJson 5・DocJson 3・PostStack 1・parseVec2 2）。Gltf・Baked は消えるのではなく短くなる物なので、「消える」と「短くなる」を分けて書くと読み違えない。

## 必ず直す点

1. **check-api-index**: JsonCodec を `docs/modules/engine.md` に 1 行足す（engine/src の mod はここに要る。無いと `git mv` の直後から門が止まる）。data.md の行は残して「engine/src/core」と書き足す。**段 0** に置く。
2. **api-digest の作り直しは `make api-digest`**（`make module` は引く口で作らない）。`make check-docs-sync ONLY=api-index,api-digest` を段 0 の流す物に足す。
3. **`requireVec2`（`[x, y]`）を同じ mod の `decodeVec2`／`encodeVec2`（`{x, y}`）と食い違わせない。** 呼び手は全部 engine_world なので DocJson に置く（推し・core の口は 7 本）か、core に置くなら名前で形を言う／両方の形を読む。
4. **symlink の張り直しを名前で書く**: 段 0 で `make sync`（少なくとも `sync-engine-full`）を流し、段 4 のテンプレの `bin/fge check` が新しい engine_full を読むようにする。
5. 人への問い 3（`requireInt` の切り捨て）を外し、`///` と頭の表に「小数は 0 へ切り捨て・`must be an integer` は範囲外だけ」を書く。断る案は計画の外の「後で決めること」へ。

## 直すと良い点

- layers.json の base の summary に「JSON の値の取り出し（JsonCodec）」を足し、`bin/fge layers docs` で表を作り直す（検査は 0 行で通るが、guide・表で「JSON は framework」と読まれる）。計画の「0 行」は「検査の上では 0 行・summary の 1 行は任意」と書き分ける。
- §3 の「ProjectLoader が core で JsonError を使う前例」を消す（ProjectLoader は exceptions で platform）。
- Gltf の 3 本の置き換えは得が小さい（約 9 行）のに画素差の確かめが要る。段 2 から外すか最後に回す。
- 頭の 3 行の表に `require*` の意味（鍵を取り出し、無い・形違いは Err）を書き、`requireObject` が値を取る形であることを `///` に書く。
- 消える pub の移り先の表を `docs/migrations/<次の版>.md` へ写す手順を段 4 に足す。
- 問い 2 に before／after の文の例を 1 行ずつ添える。
- §0 の本数を「消える 15 本・短くなる 4 本」のように分けて書く。
