# 知らせ口を型で包む（WarnSink。案の名前は Notice）

目的: `String -> Unit` の純粋な型の知らせ口（`ViewCtx#warnOnce`）を、取り出せない型に包む。
今は `List.forEach(口, 行)` のように値を捨てる書き方が型を通り、Flix が呼び出しごと消す（`let _ =` は `bin/fge value-discard` が止めているので、開いているのは forEach・foldLeft・match の受け方）。
型にすると、口を関数として回す書き方は型が通らなくなる。**ただし `warnThen(w, 行, ())` を forEach に入れる形は型が通る**ので、lint を 2 規則足して閉じる（§7）。
人の方針（12-04 了承）: unsafe IO は「安全を確かめて局所化」している時だけ。漏れる形は直す。
**順序（済んだ事実）**: notice-fix1（面の知らせ 3 つが実機で黙っていた直し）は main に入った（8fb27a571）。この計画はその上で `Paint.notedAll`（新設・`warnedSlowGroups` は廃止済み）を `warnAllThen` へ置き換える。

## 0. 名前（決めること 1）

Notice は業界で通じない。Bevy は `warn_once!`（マクロ）、Godot は `push_warning`、Unity は `Debug.LogWarning`、
ログ基盤（spdlog・Serilog・log4j）では出し先を **sink** と呼ぶ。**`WarnSink`** を推す（出し先の型・業界の語）。
以降は WarnSink で書く。口の名前は `Log.warnThen` / `Log.warnAllThen` に合わせる。構築子は `printing()`・`deduplicating(inner)`（中の出し先を包み、同じ文は 1 回にする。spdlog の `dup_filter_sink` と同じ形。`onceEach` は英語として読めないので改名）・`collecting(buffer)`・`quiet()`。

## 1. 現状（調べ ② = plans/notice-type.notes.md）

同じ物（`String -> Unit` の純粋な型・`unsafe IO` で隠した知らせ。この計画の対象）:

- `App.ViewCtx#warnOnce`（欄）。作る所は 3 つ: `App.viewCtxOfFonts`（`Log.warn`・黙らず毎回）・`App.pickCtx`（`_ -> ()`・黙る）・
  `Paint.baseCtxWith`（engine_world/src/App/Internal/Paint.flix:39。`warnOnce: String -> Unit` を受けて ViewCtx を作る。実機・Runner の `App.warnOnceWith(Ref)` で「同じ文を 1 回」）。
- 読む所: `SortingLayer.compose`（`laidOut`・`capped`・`claimed`・`gather`・`warned` の 5 つが `note: String -> Unit`）・`Paint`（22 か所の型）・
  `Hitch.perfRun/perfPaint`・`Halt.pausedStep`・`DevTools` の入力 record・`Runner` の LoopState の欄と受け渡し（約 12）・
  `Output.applyAudio` と `warnedAll`（音の知らせ。同じ純粋な型で、これも対象）。
- pub の口で `\ ef` 付き: `Paint.submitGpuItems`・`Paint.drawPassPlan`（中の `renderPasses`・`drawLetterbox`・`noteSurfaceZ` 系・`notePassIssues` も `\ ef`）。

別物（触らない。IO の型で漏れない）:

| 名前 | 型 | 理由 |
|---|---|---|
| `Render3d.ScenePlan.warnOnce(planner, key, msg)`・`warnOnceIn`・`warnShadowOnce` | `\ IO` | 描き手の中・Ref で覚える・IO の型なので消えない |
| `Render3d.WebGpuMaterials.warnOnce` | `\ ef + IO` | 同上 |
| `RenderCache.warnOnce` | `\ IO` | JVM のプロパティで 1 回・IO |
| `PhysicsWorld2d.Internal.Data.warnOnce(line, d): Data` | 純粋 | 値（Data）を返して使わせる形で、すでに安全（`Log.warnThen`） |
| `VideoOut.warnOnceIn`・`WebLayer` の局所 `warnOnce` | `\ IO` | IO の型 |
| `SortingLayer.warned`・`Output.warnedAll`・`Paint.notedAll`（notice-fix1 で新設。`noteSurfaceZ`・`noteMissingParams`・`noteWorld3dOnSurface`・群れの `slowGroupLine` が使う） | 純粋な型の口を match で受ける迂回 | **この計画で WarnSink の口へ置き換えて消す**（迂回が 3 種類あるのが穴の証拠。`warnedSlowGroups` は notice-fix1 で廃止済み） |

数: 純粋な型の口を受ける def・欄は約 45、置き換える呼び出し（`口(行)`・`forEach(口)`）は約 25。
テンプレート・bench の `warnOnce`: 0（bench の webgpu_v1/v2・gl_parity が `Paint.submitGpuItems/drawPassPlan` に `_ -> ()` を渡す所が 4 か所（Main.flix）・
`VideoOut` が 4 か所・`RemoteDebug` が 1 か所。これは書き換えが要る。RemoteDebug は **engine_world**（`engine_world/src/App/RemoteDebug.flix`。engine_full には symlink があるだけ）なので段 B の中）。

## 2. 型の形

置き場: `engine/src/core/WarnSink.flix`（Log の隣。engine_world・engine_tools・VideoOut が使う。Log が `unsafe IO` を持つのと同じ層）。

```
pub mod WarnSink {
    enum Sink {
        case Print                                  // 毎回 Log.warn（viewCtxOfFonts）
        case Dedup(##java.util.Set, Sink)           // 同じ文は 1 回にして中の Sink へ渡す。並行安全な set（ConcurrentHashMap.newKeySet）
        case Collect(Ref[List[String], Static])     // テスト・描き出しが集める（先頭へ足す）
        case Quiet                                  // 黙る（pickCtx・ベンチ）
    }
    pub type alias WarnSink = Sink
    pub def printing(): WarnSink
    pub def deduplicating(inner: WarnSink): WarnSink \ IO   // set を作る（起動時 1 回）。実機は deduplicating(printing())
    pub def collecting(buffer: Ref[List[String], Static]): WarnSink
    pub def collected(buffer: Ref[List[String], Static]): List[String] \ IO   // 出た順で返す（reverse して）
    pub def quiet(): WarnSink
    pub def warnThen(w: WarnSink, line: String, value: a): a
    pub def warnAllThen(w: WarnSink, lines: List[String], value: a): a   // 空なら w を見ずに value
}
```

- 口は 2 つだけ（`warnThen`・`warnAllThen`）。`String -> Unit` へ戻す口を作らない（作ると穴が戻る）。
- unsafe IO は WarnSink の中だけ（`Log.warnThen` と同じ「値が unsafe IO の中を通る」形で、消えない）。`App.warnOnceWith` は消す。
- **並行**: `Dedup` は最初から `ConcurrentHashMap.newKeySet()`（`add` が真の時だけ出す）。VideoOut は 4 本の糸で同じ口を同時に呼ぶので、Ref の読み書きでは同じ文が複数回出る。
  知らせる時にしか通らないので値段は問わない。case は 1 つの `Dedup`（内側の Sink を持つ）で、VideoOut の `warnOnceIn(seen)` は `deduplicating(printing())` 1 つに置き換わる。
  VideoOut の知らせの順は保証しない（4 本の糸のどれが先でも同じ文）。書き出しのログを比べる門があれば順で比べない（WhyNot に 1 行）。
- `Collect` は今のテストの `text -> unsafe IO { Ref.put(..) }`（TestZStack・TestMultiMeshPartition）を型の中へ移す（テスト側の unsafe IO が 0 になる）。読む口は `collected(buffer)`。`Collect` は 1 本の糸だけで使う（Ref は競る）と WhyNot に 1 行。
- `Eq`・`ToString` は付けない（比べる所が無い）。
- WhyNot に書く 2 点: ① `let x = warnThen(..)` の x が通らない分岐でしか使われなければ出ない ② 純粋な let が closure の中へ動かされると呼ばれる回数が増えうる（SpecFacts の記録）。
  だから回数を数えるテストは全部 `deduplicating(collecting(buffer))` で書く（`Dedup` が同じ文を 1 回にするので、純粋な let が動かされて呼びが増えても件数が揺れない。`Dedup` の効きも外から見える）。
  順に頼るテスト（`collected` の並び）は段 A の 1 本だけ。段 B 以降は「種類ごとに含まれるか・件数」で見る（最適化で純粋な式が動くと順が揺れうる）。

## 3. `\ ef`（IO の warn を渡せる）の扱い（決めること 2）

穴が緑のままだった原因は、テストが IO の warn を渡して通っていたこと。**WarnSink にしたら効果は純粋に固定する**（`\ ef` を知らせ口のためには持たない）。
- **外せるかは確かめ済み**: `submitGpuItemsWith` の面の描き（`drawShadersFrom`）の `programOf` は `Platform.GpuResources.buildProgram` の具体の効果で、`ef` を使うのは知らせ口だけ。
  スパイクで warn を `\ IO` に替えた時、`renderPasses` の `ef` が **Unused effect: 'ef'**（E6217）で出たのが証拠。`submitGpuItems`・`drawPassPlan`・`submitGpuItemsWith`・`renderPasses`・`notePassIssues` の `\ ef` は全部外れる。
  （`buildPainted` などの `ef` は `App[w, ef]` の効果で別物。残す。）
- IO の口を渡したい所（VideoOut の `warnOnceIn(seen)`）は `deduplicating(printing())` を 1 つ作って渡す（並行は §2）。
- 「IO 版との違い」: IO の口は `ScenePlan.warnOnce` などのまま（型が IO なので消えない）。2 つの世界を残すが、混ぜない。
- 推し: 純粋に固定。

## 4. 性能

- 知らせが無いコマは呼び出し 0 回: 今も `noteSurfaceZ` などは「行の列が空なら呼ばない」。`warnAllThen(w, Nil, v)` を先頭の match で `v` を返し、w を見ない形にして保つ。
- 毎要素で欄を読まない: `ctx#warnOnce` は `compose` の入口で 1 回読む（今と同じ）。WarnSink は enum の参照 1 つで、closure を作らない
  （今の `warnOnceWith` は closure 1 つ・起動時 1 回。WarnSink は enum 値 1 つ・起動時 1 回で同じ）。
- 包みのコスト: 知らせを出す 1 回ごとに match が 1 回（enum の tag 比べ）。出さないコマは 0 回。測る価値なし（知らせは稀で、列が空なら通らない）。
- **黙る口で列を作る計算ごと飛ばせるか（親の追加）**:
  - 黙る口は 2 種類。(a) `pickCtx` は `compose`/`SortingLayer` の知らせで、行は問題があった時だけ作るので飛ばす計算が無い。得なし。
  (b) `_ -> ()` を渡す `submitGpuItems`/`drawPassPlan`（VideoOut の SoftRaster 道・RemoteDebug・bench 4 本）。ここは面か 3D の場面がある時
  `Render.surfaceZShared`（items を 1 巡）・`missingShaderParams`・`shadersReadingWorld3d`（面ごとに SpecFacts を引く）を**毎コマ**計算して、行を捨てる。
  - 効く量の見積もり: 実機（`deduplicating(printing())`）は行を毎コマ作ってから 1 回にまとめるので、**飛ばせるのは Quiet の時だけ**。Quiet が毎コマ通るのは
    VideoOut の書き出し（コマ数ぶん・面のあるゲームだけ）とベンチ。実機のコマは飛ばない。1 コマあたり items の 1 巡＋面の数ぶんの引きで、
    推定は 100 µs 未満（**未測**。VideoOut のコマは 1 コマ数十 ms の描きの横）。
  - 形の候補: `warnAllThen` に列でなく列を作る関数 `() -> List[String]` を渡す → 実機の毎コマで closure を作るので**得より損**。
    もう 1 つは `WarnSink.isQuiet(w): Bool` を足し、`noteSurfaceZ` の入口 1 か所だけ `if (isQuiet(w)) shaderCmds else …`（closure 無し）。
  - 判定: **見送りを推す**。主目的でなく、飛ぶ量は小さい見込み。やるなら段 C の後に、`bench` の `sprite_stress`（面あり）で `Quiet` の前後の `--top` を 1 回測り、
    1 コマあたり 50 µs 以上の差が出たら `isQuiet` を足す（口を 1 つ増やすので、測る前に足さない）。

## 5. unsafe IO の洗い出し（engine/src・engine_world/src・engine_tools/src。約 48 か所）

「純粋な型の値が外へ漏れ、書き方しだいで消える・使い回される」所:

| 場所 | 漏れる型 | 要否 |
|---|---|---|
| `Log.warn`（`Unit`）・`App.warnOnceWith` | 純粋な `Unit` / `String -> Unit` | **この計画**。`Log.warn` は「`\ IO` の中で末尾に置く」決まりで、純粋な関数で `let _ =` すると消える。lint か docs で止まっているのみ。WarnSink とは別に `Log.warn` の公開を絞るかは決めること 5 |
| `Render.Internal.SpecFacts.fresh()`・`tableFrom(carried)` | 純粋な型の可変の表（IdentityHashMap・Ref） | **別計画で直す（中。毎コマ・面ごとに表が空になる性能の穴）**。純粋な let が closure へ畳まれ、面ごとに空の表になる（Render.flix・SpecFacts・PassReads の WhyNot に症状の記録あり。答えは変わらず遅くなるだけ）。直す形は `fresh()` を `\ IO` だけにして純粋な口を無くす |
| `Baked.missingOf` の `unsafe IO { Ref.get(d#missing) }` | 純粋な関数が可変の Ref の今の値を読む | **低（別計画）**。前の入力（名前の列と集まりの参照）と比べてから前の答えを返す作りなので、使い回されても答えは正しい |
| `Baked` の `IdentityCache.lookup/put`（4 か所） | 純粋な `bakedMeshOf` などが IO の控えを読み書き | 低（別計画）。控えの答えは「同じ参照なら同じ値」で正しい側へ倒れる作り（IdentityCache の説明）。漏れは小さいが、`d#meshes` を作る所が純粋なら SpecFacts と同じ畳まれ方をしうる |
| `ContentHash.isSameVector` / `SpecKey.isSameSpec/isSameEmission` / `AutoPreload.isSameRef` / `PostStack.Passes.isSameRef` | `Bool`（WeakReference の参照比べ） | 直さない。引数だけで決まる（同じ参照なら真）。使い回されても同じ答え |
| `DrawHash.keyWith`・`Texture3d.hashOf/keyHashOf/halvesHashOf`・`Mesh3d` のハッシュ・`WorldHash`・`Flow` の base64・`JsonCodec` の数値変換 | `String` / `(String, List)`（引数だけで決まる） | 直さない。決定的で外へ状態を出さない |
| `Render.shadersReadingWorld3d`・`missingShaderParams`・`assetNames`・`PassReads.resolve`・`SpecFacts.factsOnce/factsOf` | 引数だけで決まる List・record | 直さない。中の表は塊の中で作る（`freshIO`） |
| `HashCollisionTest` | テスト用 | 対象外 |

直すのは: 段 A〜D はこの計画（WarnSink）だけ。SpecFacts の `fresh()`・Baked の Ref 読みは**別の計画**（性能の穴として扱い、決めること 4 で人に聞く）。

## 6. 波及

- pub の型が変わる: `ViewCtx#warnOnce`（`String -> Unit` → `WarnSink`）・`Paint.submitGpuItems/drawPassPlan/sceneItems/loadingOverlayOf` の引数・`App.warnOnceWith`（消える）。
  ゲームが `{ warnOnce = 集める口 | ctx }` と書いている所（docs/z-bands.md・migrations/0.35.15）は `{ warnOnce = WarnSink.collecting(buffer) | ctx }` へ。
  テンプレート 0・bench 4 か所・VideoOut 4・RemoteDebug 1（engine_world）・engine_world のテスト 4 ファイル（TestZStack・TestMultiMeshPartition・TestRenderScene3d・TestRenderMultiMesh2d）。
- 移行メモ: **`docs/migrations/0.127.0.md` へ足す**（最新タグは v0.126.0・0.127.0 は未リリースの書きかけ。0.128.0 は作らない）。
  前後の表で、`warnOnce = _ -> ()` → `WarnSink.quiet()`・`Log.warn` → `WarnSink.printing()`・集める口 → `collecting`。
- **段 D で必ず直す案内（通らなくなる書き方を勧めている。短くする相談を待たない）**:
  `bin/lint-rules/value-discard.json` の hint（`match ctx#warnOnce(行) { case () => 続き }`）・`docs/error-handling.md:81` の表の同じ行
  （→ `WarnSink.warnThen(ctx#warnOnce, 行, 続き)`）・`docs/z-bands.md:59`（`{ warnOnce = 集める口 | ctx }`。「描き出しはこの口に集まった文面で止める」も、
  engine_tools に差し替える所が見当たらないので記述が古ければ直す）・`docs/flix-conventions.md:39`（`ViewCtx#warnOnce` の例）。`.claude/rules` は `make rules` で作り直す。
- docs（**短くするのは人に聞いてから**。決めること 6）: `Log.flix` の WhyNot（`*Then` の理由・`forEach` が消える話）は WarnSink の mod へ移せる・
  `SortingLayer.warned`・`Output.warnedAll`・`Paint.notedAll` の WhyNot 長文は迂回ごと消える。
- api-digest: 今 `warnOnce` の行は無いので、`WarnSink` の行を足すだけ。

## 7. 段・テスト・門

どの段も 1 担当が 1 度に 1 パッケージ（型検査が他人の赤で止まるので、段は直列）。段は **A → B（engine_world 全部）→ C（engine_full・bench）→ D**。

**「直す前に赤」を当てる所（役割を分ける）**:
- ① **赤から始めるのは lint の Go テスト**（`go/internal/forbid/forbid_test.go`。規則ごとのテストを置く前例: `TestFrameDiagnosticsRuleStopsFrameButNotViewCtx`）。下の表の「当たる見本・当たらない見本」を並べ、規則を足す前に赤・足して緑。
- ② **回帰テスト（SortingLayer の 3 種・音・群れ・面の 3 種）は今の口（`String -> Unit`）のまま先に書いて緑**を確かめる（穴は notice-fix1 で直っているので赤にならない。振る舞いを固定するテスト）。
  それから WarnSink へ移して緑のまま。移す途中で知らせが消えたら赤になる。

- **A 型と lint**（engine/src/core/WarnSink.flix・テスト `engine/test`・`bin/lint-rules/forbid.json` の 2 規則・`go/internal/forbid/forbid_test.go`）。
  テスト: `printing` が出す・`deduplicating(collecting(buffer))` が同じ文を 1 回にする（別の糸 4 本から同時に呼んでも 1 回）・`collecting` が順に集める（**順を見るのはこの 1 本だけ**）・
  `quiet` は何も出さない・**`warnAllThen(w, Nil, v)` は何も集めず v を返す**・純粋な関数を通した `List.map`/`foldLeft` の値として使っても集まる（消えない）。門: `make test-engine`・`make test-go` 相当（forbid のテストに絞る）。
  **lint 2 規則**（決めること 8。例外は要らない。続きが `()` なら知らせる意味が無く、forEach は値を使えない。`Log.*Then` も一緒に閉じる）:
  - **A「続きが `()`」** `then-with-unit`: `\b(?:warnThen|warnAllThen|fellBackThen)\([^()]*(?:\([^()]*\)[^()]*)*,\s*\(\)\s*\)`（warnThen 自身の閉じかっこの直前が `()` の時だけ）。
  - **B「forEach・fold の中で知らせる」** `warn-inside-foreach`: `\b(?:forEach|forEachWithIndex)\(.*\b(?:warnThen|warnAllThen|fellBackThen|Log\.warn|Log\.fellBack)\b` と、`\bfold(?:Left|Right)\(.*\b(?:warnThen|warnAllThen|fellBackThen)\(.*,\s*\(\)\s*,`（初期値が `()` の fold）。`Log.warn` を forEach に渡す形も止める。
  - hint は「続きに値を渡して使わせる。`\ IO` の関数の中なら `Log.warn(..); 続き` でよい（消えない）」。
  - **行をまたぐ書き方は正規表現で拾えない**ので、見つけたら engine_tools の Flixlint（AST）へ回す（この計画では足さない）。
  - **足す前に今の engine のコードで何か所当たるかを数える**（実装の時。今は数えない）: `bin/fge forbid` を 2 規則で流して件数を計画に書く。`\ IO` の関数の末尾で `Log.warnThen(.., ())` を返している正当な所があれば、書き直すか exempt を足す。「例外は要らない」は数えてから言う。

  **正規表現の確かめ**（perl 同等の `grep -P` を scratchpad の見本 13 行に当てた。拾った＝止まる）:

  | 見本 | 種類 | 規則 A | 規則 B | 結果 |
  |---|---|---|---|---|
  | `List.forEach(l -> WarnSink.warnThen(w, l, ()), xs)` | 抜け道 | 拾う | 拾う | 止まる |
  | `List.foldLeft((u, l) -> WarnSink.warnThen(w, l, u), (), xs)` | 抜け道 | - | 拾う（fold） | 止まる |
  | `List.forEach(Log.warn, xs)` | 抜け道 | - | 拾う | 止まる |
  | `List.forEach(l -> Log.warn(l), xs)` | 抜け道 | - | 拾う | 止まる |
  | `List.forEach(l -> warnThen(w, l, other(l)), xs)` | 抜け道 | - | 拾う | 止まる |
  | `Log.warnThen(l, ())` | 抜け道 | 拾う | - | 止まる |
  | `WarnSink.warnAllThen(w, lines, ())` | 抜け道 | 拾う | - | 止まる |
  | `warnThen(w, l, f(x, ()))` | 誤爆しやすい | - | - | 通る（誤爆 0） |
  | `warnThen(w, l, (a, ()))` | 誤爆しやすい | - | - | 通る（誤爆 0） |
  | `List.foldLeft((acc, l) -> WarnSink.warnThen(w, l, acc + 1), 0, xs)` | 誤爆しやすい | - | - | 通る（誤爆 0） |
  | `WarnSink.warnThen(w, line, items)` | 正しい | - | - | 通る |
  | `List.map(l -> WarnSink.warnThen(w, l, l), xs)` | 正しい | - | - | 通る |
  | `List.forEach(print, xs)` | 正しい | - | - | 通る |

  結果: 抜け道 7 形は 7 つとも止まる（拾い漏れ 0）・誤爆しやすい 3 形と正しい 3 形は 6 つとも通る（誤爆 0）。見本ファイルは同じ表で Go テストに写す（①）。
  未確かめで残る形: `let unit = (); … warnThen(w, l, unit)`・行をまたぐ書き方（Flixlint へ）。

- **B engine_world 全部**（App.flix・SortingLayer.flix・ZStack・`Paint.baseCtxWith`・Paint 22 型・Hitch・Halt・DevTools・Runner・Output・RemoteDebug・テスト 4 ファイル）を **1 担当・1 段**。
  `ViewCtx#warnOnce` の型を変えると `Paint.baseCtxWith` と Runner の `App.warnOnceWith` 呼びが赤になるので（`String -> Unit` へ戻す橋は §2 で禁止）、B と C1 に分けない。
  `warned`・`notedAll` と `noteSurfaceZ` 系の連なりは `warnThen`/`warnAllThen` へ畳んで短くなる。`pickCtx` は `quiet()`。`\ ef` を外す（§3）。`printing()` の使い所（`viewCtxOfFonts`）は段 B の最初に確かめる。
  回帰テスト（種類ごとに**含まれるか・件数**で見る。順は見ない）: SortingLayer の知らせ 3 種（同じ層を 2 回渡す・天井を越える・奥の層への topLayer。5 つの def を通る）・
  面の 3 種（notice-fix1 の `testSurfaceNoticesWarnThroughAPureTypedWarnOnce` を `deduplicating(collecting(buffer))` で受ける形へ移し、同じ z・Param 未渡し・World 読み）・Output の音・群れ（`slowGroupLine`）を 1 本ずつ。
  推奨の合わせ技（任意）: SortingLayer の中の 5 つの def は行を集めて返し、`compose` の出口 1 か所で `warnAllThen` を呼ぶと `warnThen` の呼び所が 5 → 1 に減る（抜け道の面積が減る）。型は変わらない。段 B の担当が試して良ければ採る。
  門: `make test-engine_world`（SortingLayer・ZStack・Paint・Output 系に絞る）。
- **C engine_full と周辺**（VideoOut・bench 4 の Main.flix）。VideoOut は `deduplicating(printing())` 1 つを 4 本の糸で共有。
  門: `make test-engine_full`・bench と templates は `flix check` だけ。実機の確かめ: 面の z 重なりを意図して作った 1 場面（sprite_stress か shader の bench）を起動して知らせが 1 回出る。
- **D docs**（上の「案内」4 か所は必ず・migrations 0.127.0・api-digest・短くするのは人の返事の後）。
- **型で止まる確かめ（2 点を notes に 1 行ずつ書く）**: ① `~/cmp/` に捨てファイルを 1 回だけ作り、抜け道の形
  `List.forEach(l -> WarnSink.warnThen(w, l, ()), xs)`・`List.foldLeft((u, l) -> WarnSink.warnThen(w, l, u), (), xs)`・`Log.warnThen(l, ())` が **`flix check` を通る**ことを確かめる（型は止めない）。
  ② 足した 2 規則（`bin/fge forbid`）がその 3 形を止める（上の表で 3 形とも止まることは確かめ済み）。`List.forEach(ctx#warnOnce, ..)`・`let _ = ctx#warnOnce("x")` が型エラーになるのは欄が関数でなくなるだけで自明なので、確かめに数えない。
- 絵は変わらない想定。画素の差が出たら止めて報告。リリース直前の全量門までは回さない。

## 8. 別案の比べ（30 分スパイク済み・WhyNot に残す）

(a) 戻り値で行を返す（知らせを関数で出さず、`(結果, List[String])` を返して IO の端で出す）を worktree に試しに書いて `make check` を回した（コミットなし・片付け済み）。

| 物差し | WarnSink（本線） | (a) 戻り値で行を返す |
|---|---|---|
| unsafe IO | WarnSink の中の 1 か所 | 0 |
| 抜け道 | forEach・fold で `warnThen` を回す形 → lint 2 規則で閉じる（何も書かずに消える分、見えにくい） | 列を捨てるには `let (items, _) =` と**わざわざ `_` を書く**必要がある（Flix は使わない変数をエラーにする。読めば分かる捨て方）。`let \(.*,\s*_\s*\)\s*=\s*(?:SortingLayer\.)?(?:compose|stack)\(` のように口の名前で lint を当てることもできる |
| ゲームから見える型 | `ViewCtx#warnOnce` の型だけ変わる（View の型は同じ） | **`SortingLayer.compose`・`stack` が `(List[PlacedItem], List[String])` を返す**＝呼ぶ View ぜんぶの戻り値が変わり、行を View の返り値で上へ運ぶ必要がある（View の型が広がる） |
| 変える関数 | 約 45 の def・欄の型（`String -> Unit` → `WarnSink`）・本文はほぼ同じ | 同じ約 45 に加え、本文が全部「行を足して持ち回る」形に変わる。SortingLayer だけで 5 つの def が tuple 引き回し（実測: 68 行が変わった） |
| Paint | `warnAllThen` に畳んで短くなる | `buildPainted` は純粋なコマの組み立てで、知らせは `Built` の欄に持たせて `submitPainted`（IO）で出す。Flix は純粋な関数を `\ IO` の引数へ渡せない（E6218）ので 22 か所とも IO か行の戻しに書き換え |
| 毎コマの確保 | 知らせ無しのコマは 0（列が空なら口を見ない） | 知らせ無しでも `capped` の tuple 1・層ごとの 4 要素 tuple・`laidOut` の欄 1 が増える（面の知らせは Nil だけ）。要素ごとでなく層・コマごとなので小さい |
| 読みやすさ | 呼び側は `warnThen(w, 行, 続き)` の 1 行 | 行を持ち回る tuple が本文に混ざる |

**推し: WarnSink**。(a) を退ける主な理由は「View の型が広がる・変える量」（`compose`・`stack` の戻り値が変わり、呼ぶ View ぜんぶと 22 か所の Paint を書き換える）。
(a) は unsafe IO が 0 になる点だけが勝つ。抜け道はどちらにも残る（WarnSink は lint で止まり、(a) は `_` を書く手間で止まる）ので、決め手にしない。
WarnSink は unsafe IO が 1 か所に局所化され、型が変わるのは `ViewCtx#warnOnce` だけ。
**IO の端だけは (a) 風が既にある**: 実機の `Paint.submitGpuItems` は `\ IO` の口でも書けるが、純粋な `buildPainted` が口を持つので WarnSink 1 本に揃える方が型が増えない。
(b) `eff Warn`: Paint は効果を持つが、ゲームの View（純粋）の型に効果が付くので不可。

## 9. 決めること（人に聞く。各項目におすすめ）

1. 名前: `WarnSink`（推し）。構築子は `deduplicating(inner)`（`onceEach` を改名。中の出し先を包む形）。テストの数えは `deduplicating(collecting(buffer))`。
2. `\ ef` は純粋に固定して外す（推し。外せることは §3 で確かめ済み）。VideoOut の並行は `Dedup` を最初から並行安全な set で持つ（決め済み）。
3. 段: 一度に全部（A→B（engine_world 全部・RemoteDebug 込み）→C（engine_full・bench）→D を 1 つの枝・段ごとに型検査）。notice-fix1 は main 入り済み。
4. SpecFacts の `fresh()` は別計画で直す（推し・中）。Baked・IdentityCache は低。この計画では触らない。
5. `Log.warn`（純粋な `Unit`）の公開を絞るか: **見送り**（推し）。§7 の規則 A が `Log.*Then(.., ())` を、規則 B が `Log.warn` を forEach に渡す形を止める（見本で確かめ済み）。
6. docs の長い注意書き（Log.flix の WhyNot・Paint の WhyNot）を短くしてよいか: 段 C の後に案を見せてから（推し）。誤りになる案内 4 か所は待たずに直す。
7. 黙る口で列を作る計算を飛ばす（`isQuiet`）: 見送り（推し）。測って 50 µs/コマ以上なら足す。
8. lint 2 規則（`then-with-unit`・`warn-inside-foreach`）を足すか: **足す**（推し。型だけでは抜け道が残るため。§7 段 A。足す前に今のコードの当たりを数える。行をまたぐ形は Flixlint へ）。
9. 別案 (a)（戻り値で行を返す）: スパイク済み（§8）。**WarnSink を推す**（退ける主因は View の型が広がる量）。人が (a) を選ぶなら、本線を替えて計画を書き直す。

**12-04 人の決め**: 9 つともおすすめで了承（「おまかせね」）。レビュー 70 → 82・必須はレビュー 2 の 4 つまで直し済み。
