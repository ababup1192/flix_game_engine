# テープを engine の基礎機能に（計画 第 3 版・2026-12-06・review3 84 点の must 3 つを親が直して GO）

状態: 計画のみ（コンパイル・実行は試していない。Flix の例は全部「未確認」）。下調べは plans/novel-tape-plugins.notes.md、レビューは plans/novel-tape-plugins.review1.md（68 点）・review2.md（79 点・末尾の「削る案」が土台）。
ファイル名は第 1 版のまま（ノベルの Plugin 化を送ったので、取り込みの時に `plans/tape-core.md` へ替える案）。

## 第 3 版・review2 への対応表

| 指摘 | 直し | 場所 |
|---|---|---|
| must 1 頁が動画・公開を知る | 人の決め: 付箋を付ける頁（template.html）は芯でなく**外部連携の側**。芯は記録（tape.json とコマ）の書き出しまで。頁は動画があれば流す（外側が知ってよい） | §1・§4 |
| must 2 静止画の置き場が層と合わない | 静止画の別の道を作らない。今の FlowVideo のコマの書き出しを engine_tools の入口 1 つへ**移すだけ**。入口は pub 1 として §3 に数える | §1・§3・S2 |
| must 3 agent-eval の線 | ノベルがスターターのままなので 1.1 倍の線は要らない。S2 の後に「`fge new` で作った 2D にテープを足す手数」を 1 回だけ見る | §7 |
| should 1・2 Tape の表を Flow.Table に | **入れない**。表は入口の引数だけに渡す（`Flow.Table`・`App` の形は変えない） | §2・§3 |
| should 3・4・7 deps・Cmd・plugin-check | Plugin 化ごと「次の計画へ送る物」へ | §8 |
| should 5 `Played` の名前 | 新しい型を作らず `Flow.Outcome` を受ける `toJson(table, outcome)` | §2 |
| should 6 effect の守りの穴 | S1 の確かめに `unchecked_cast`・Java の import の lint 1 行と、api-digest の `Tape` の節に effect が無い事を見る go テスト 1 本 | §5 S1 |
| should 8 `lines` | 表を組む時に 1 回の `List[Line]`。コマごとに変わるのは `cursor`・`choices` だけ | §2 |
| should 9 tape-check の選び方 | S7 で gates.json の他の input を持つ門と同じ書き方にそろえる | §6 |
| should 10 見積 | 約 18 h（推測・§5 末）。段 G・H は本計画に入れない | §5 |
| should 11 置き場の言い方 | 1 つにそろえた: 芯 = engine_world の `Tape`、入口 = engine_tools、頁・束ね・公開 = go | §1 |

## 0. 結論

人の決め（12-06）: ① 最初の版は**テープの芯だけ**。ノベルの Plugin 化・requires・deps・Plugin 間の Cmd・mixer の切り出し・2D 骨組みへの載せ替え・段 G/H・3D の選びは次の計画へ送る（§8）。ノベルはスターターのまま、テープの糸だけを抜く。② 頁（template.html）は外部連携の側。③ 静止画の別の道は作らない。

- 芯＝engine_world の `Tape`（型・純粋な `toJson`）。流して書く入口＝engine_tools の 1 つ（今の FlowVideo の汎用部分を移す）。表は入口の引数に渡すだけで、`App`・`Flow.Table` の形は変えない。
- 芯は ffmpeg・Pages・Chrome・頁を知らない。tape.json は「芯の欄」と、外が足す欄に分け、芯の検査は知らない欄を通す。
- 順（動く物が出る順）: S0 調べ → S1 型と toJson → S2 入口（ノベル抜きの 2D ゲームで tape.json とコマが書ける）→ S3 go を「あれば」に → S4 物の選び（2D）→ S5 ノベルを口へ乗せ替え → S6 go の package を割る → S7 門と文書。
- 見積は約 18 h（推測・実績の無い数）。他セッションが編集中の 6 ファイル（§9）に触るのは S5 だけで、落ち着いてから。
- 守る 2 つ: **テープを使わないゲームの配る版の wasm は増えない**（§7）。**テープの芯の関数の型に外の effect（IO・プロセス・ネット）が出ない**（S1）。

## 1. 置き場（層の名前）

| 物 | 置き場 | 既存で済まない理由 |
|---|---|---|
| 芯（型・純粋な toJson・emptyTable） | `engine_world/src/Tape.flix`（親 mod）と必要なら `Tape/` の下 | `Flow.Outcome`・`App.TraceStep`・`Annotate`・`Render` が engine_world にある。純粋な変換なので engine_tools でない。既存の mod へ混ぜると Flow が Tape を知ることになる |
| 流して書く入口（flow → コマ・音・tape.json） | `engine_tools` の入口 1 つ（名前は中身に合わせて `FlowCapture` など・§3 で相談） | コマを絵にする描き出し（HeadlessRender・SoftRaster）は engine_tools にあり、engine_world（下の層）から呼べない。今の FlowVideo は各ゲームの headless の入口から描き出しを呼んでおり、その汎用部分を上げるだけ |
| 頁（template.html）・束ね・strip・縮める・公開・確認 | go（外部連携の側） | 頁は動画・公開・遊ぶ URL を知ってよい側。芯は頁を知らない |

web 版には engine_tools は載らない。`Tape` は入口からだけ届く。

## 2. 芯の記録の形（tape.json）

今の欄（plans/tape/spec.md・TapeOut）を、**芯の欄**と**外が足す欄**に分ける。`"schema": 2` を足す（版なしは 1 と読む）。

| 区分 | 欄 | 書く人 |
|---|---|---|
| 芯（いつも） | schema・game・title・flow・fps・duration・scenes・sounds・objects・probes・probeNames・コマの置き場（`frames`: 間隔・大きさ・数） | `Tape.toJson`（engine）と入口 |
| 芯（セリフの口がある時だけ） | yarn・node・timeline・lines・speaker・speakers・choices・messageBox・play | 差し出すゲーム（ノベルのスターター）が `Tape.Dialogue` を通して |
| 外が足す | commit・video・videoBytes・strip・stripPerSec・views・playUrl・start | go（束ねる・動画・公開）。芯は名前を持たず、知らない欄は通す（並びは芯の欄の後ろ・辞書順） |

- コマの書き出しは今の FlowVideo と同じ（PNG の列と音）。新しい形を作らない。動画にまとめるのは外（mk/tape.mk の ffmpeg）。
- `playUrl` は Table から外し、go の引数にする。「ここから遊ぶ」の行ごとの引数（`play`）だけ芯の `Dialogue` に残す。
- 音は何も差し出さない: `App.TraceStep` の sounds・sustained をそのまま使う（`line` は `cursor` がある時だけの任意欄）。
- Flix の欄名は予約語を避ける（`startFrame`・`endFrame`。tape.json の鍵の `from`・`to` は JSON の文字列でだけ使う）。

### 口の形（未確認）

```flix
// 入口の引数に渡す表。App・Flow.Table には入れない。Tape.emptyTable() が既定（何も差し出さない）
pub type alias Table[w] = {
    title = String, sceneNames = Map[String, String], soundLabels = Map[String, String],
    hiddenSounds = Set[String], probes = List[String], probeNames = Map[String, String],
    objects = Option[w -> List[Tape.ScreenObject]],   // None なら Annotate の自動（S4）
    dialogue = Option[Tape.Dialogue[w]]
}
pub type alias Dialogue[w] = {
    yarn = String, node = String,
    lines = List[Tape.Line],                           // 表を組む時に 1 回（{ id, who, text, kind }）
    cursor = w -> Option[Int32],                       // コマごとに引くのはこの 2 つだけ
    choices = w -> List[Tape.Choice],
    speakers = List[Tape.Speaker], messageBox = Option[Tape.MessageBox],
    play = Int32 -> Map[String, String]
}
// 書き手（純粋）: pub def toJson(table: Table[w], outcome: Flow.Outcome[w]): Result[String, String]
```

mod `Tape.Dialogue` と型 alias `Dialogue` が重なって困れば、S1 の頭に mod 側を替える。

## 3. engine に足す pub の一覧（最新・人の相談が要る）

| # | 名前（案） | なぜ engine か | 代わりの案 |
|---|---|---|---|
| 1 | `Tape` の型: `Table`・`Dialogue`・`Line`・`Speaker`・`Choice`・`MessageBox`・`ScreenObject`・`emptyTable`・`toJson` | 部品の入口の表と純粋な書き手。ゲームが組んで渡す | Internal にするとゲームから組めない |
| 2 | engine_full の既存 `VideoOut` に tape.json も書く def を 1 つ（新しい mod は作らない。`writeFlow`・`flowTake` の隣） | flow → コマ・音は `VideoOut` に既にある。各ゲームの headless の入口から呼ぶ | テンプレごとに複製（今の形・どのゲームにも付かない） |
pub は実質 2 行。`Tape.fnv1a` はこの版ではノベルの ScriptEdits しか使わないのでノベルに残す。物の id は `Annotate.Hit` に欄を足さず Tape の Internal で付ける（F8 の注釈の JSON の形を変えない）。`Annotate.hits` の拡張・id の採番・版の読み替えは Internal。**`App.withTape`・`Flow.Table` の欄・`Flow.Cli` の変更は足さない**（review2 の should 1・2 と pub 1 つ減）。
**人が GO するまで S1 以降の実装に入らない。**

## 4. go の分け方

芯は記録、頁は外。ファイルを動かすだけの機械的な作業で、1 段（S6）にまとめる。

| 今のファイル | 行き先 | 備考 |
|---|---|---|
| schema.go・tape.go の読み・nameScenes・group.go・thumb.go | `tape`（記録の package） | required を「あれば」に。知らない欄は通す（S3）。ffmpeg・publish を import しない |
| template.html・頁を作る部分・addScript（yarn.ForTape） | `tapepage`（外部連携） | 動画・strip・playUrl があれば出し、無ければ出さない |
| strip.go・shrink.go | `tapevideo`（ffmpeg） | |
| publish.go・index.go・prune.go | `tapepublish` | |
| tapecheck | 外のまま | 記録の欄の検査は `tape` の go テストが持つ |

「記録の package が os/exec・publish・頁を import しない」を go のテスト 1 つで見る（S6 で入れる）。`bin/fge tape` の使い方は変えない。

## 5. 段（動く物と確かめ・見積）

見積は実績の無い推測（Flix の型検査が赤で止まる回数で倍になりうる）。java・go・make を回す担当は同時に 1 人。

| 段 | 何を | 動く物（確かめ） | 見積 |
|---|---|---|---|
| S0 調べ | ① 今の FlowVideo・TapeOut の汎用部分とノベル固有部分の線を引く（refactor の outline・usages・show。移す関数の一覧を notes へ）② flow の画面で `Annotate.hits` の `sizeOf` が引けるか ③ `VideoOut.writeFlow`・`flowTake` と `Flow.Outcome` の型の合わせ方（marks を誰が持つか） ④ migrate が欄無しで通るか | 移す関数の一覧・4 つの答え。§3 を確定して人へ | 0.5〜1 h |
| S1 芯の型と toJson | `Tape`（型・toJson・emptyTable）。TapeOut の汎用部分とセリフ部分を移す。確かめ: スターターに新しいテスト 1 ファイル（編集中の 6 ファイルには触らない）を足し、同じ Outcome を今の TapeOut と `Tape.toJson` の両方に通して字まで一致を見る（engine のテストではノベルの Outcome を組めないため）。**`Tape` の pub の型に effect が無い事**（api-digest の `Tape` の節に `\ ` が無い事を見る go テスト 1 本）と、lint 1 行（`engine_world/src/Tape*` で `unchecked_cast`・Java の import を止める） | golden 一致・effect の確かめ | 3 h |
| S2 入口を VideoOut へ | FlowVideo の汎用部分を `VideoOut` の def 1 つへ（`FlowTake` は marks を持たないので、`toJson(table, outcome)` へ渡す型の合わせ方を S0 で決める）。game-starter（2D）に `e2e/tape.flow` と 10〜20 行ほどの入口（review3 の should）、Makefile に mk/tape.mk の include | **ノベル抜きの 2D ゲームで tape.json とコマが書け、`make tape` で頁が開く**。§7 の wasm の確かめと手数の測り 1 回 | 3 h（＋§7 の 1.5 h） |
| S3 go を「あれば」に | required を任意に・知らない欄は通す・`schema: 2` と版 1 の読み替え・頁の帯の出し分け（dialogue・video の有無） | 芯の欄だけの fixture で頁が開く・今のテープも通る・tape check 1 回 | 3 h |
| S4 物の選び（2D） | Tape の Internal で自動 id（`<kind>:<name>#<n>`・n は zIndex 順・位置順）・`objects` の上書き | 2D の付箋で物が id で出る | 2 h |
| S5 ノベルを口に乗せ替える | sound-novel-starter の TapeOut・TapeJson を消し、`Tape.Dialogue` を組む小さい関数と入口の呼び出しへ（**編集中の 6 ファイルが落ち着いてから**。それまでは A1 の golden 用にテストだけ足す） | 移行前の tape.json と字まで一致・`make tape` が通る | 3 h |
| S6 go の package を割る | §4 のとおりにファイルを動かす・import の検査 | go テスト緑・記録の package が os/exec を import しない | 2 h |
| S7 門と文書 | gates.json の input を新しい package 名へ（tape-check は他の input を持つ門と同じ書き方に）・tape の欄の表を docs（plans/tape/spec.md を docs へ）に | gates の go テスト緑・check-refs 緑 | 1.5 h |

計 約 18 h（推測・review3 は段の中身から 20〜26 h と見る）。S0〜S4 は編集中の 6 ファイルに触らないので今から始められる。S1・S2・S4・S5 は Flix の担当 1 人、S3・S6・S7 は go の担当 1 人で、同時には流さない。**S2 の後に人へ戻す**（動く物を見せ、実時間から S3 以降を見積り直す）。

## 6. 門

今の仕組みのまま（gates.json の runs は precommit・hook・manual・release。release は `runs: release` の門を全部流す）。変えるのは input の名前だけ。
- test-release・go-test-full・tape-check・web-load-check は release に残す。tape の go テストは今も偽の ffmpeg で流れるので、package を割っても go-test-full はほぼ縮まない。軽くなるのは、作業中に頁・go を触った時だけ tape-check が引かれる所だけ（release の短縮はほぼ無い）。
- 新しい門は作らない。`Tape` の単体テストは engine の test-release に入る。
- 「差で選ぶ release」は本計画に入れない（§8）。

## 7. 守りの 2 つ

**wasm（人の言）**: TeaVM は届かないコードを入れない。効くのは使わなくても届く物（App の既定の配線・実行時の旗の分岐。docs/flix-conventions.md の `devTools()` の WhyNot が例）なので、Tape をその形にしない。
- 作り: `Tape` を呼ぶのは engine_tools の入口だけ（web 版に載らない）。`App`・`Flow.Table`・`Annotate` などの既定から `Tape` に届く参照を作らない。実行時の旗で選ぶ分岐を作らない。
- **作業（1 行）**: S1 の後に、`App` の既定・`Flow` の既定・`Render` から `Tape` に届く参照が無いかを `refactor usages` で洗い出す。
- **確かめ（S2 の後・1.5 h）**: `web-load-check`（3D・既定のテンプレート）と `web-load-check-2d` を 1 回流し、`classes.wasm.br` が testdata/web-size.tsv の記録の 3% 以内（増分 0 が目標）なのを見る。さらに既存の「関数が wasm に 0 本」の検査（シェーダーの字を作るコード・telemetry の組と同じ形）に **`Tape.*` が 0 本**を足す。web-size.tsv は更新しない。

**手数（人の言）**: 切り出しがほぼ無いので、測るのは 1 点だけ。S2 の後に、agent-eval で「`fge new` で作った 2D ゲームにテープを足す」お題を 1 回流し、返答数と手数を notes へ置く（基準は無いので合否でなく記録。次の計画の基準にする）。増やした口は「入口 3 行と Makefile の include 1 行」だけ、を保つ。

## 8. 次の計画へ送る物（本文から外した・1 行ずつ）

- ノベルの Plugin 化（`novel` 1 部品・芯と舞台）と、2D 骨組み（templates/game-starter）の乗っ取りの口（`exclusive`・`view`・`input`・`timeScale`・`save` ほか）への載せ替え。reference の 35 枚の画素差 0 と門の役の移し先（gates.json の 7 か所・goReads・wiring）が完了の条件。
- Plugin の仕組みの取り込み（`bin/fge plugin`・Python → go の書き直し・`plugin.json`・`Plugins.flix`）と requires（宣言・足す順・循環・`deps`）。依存の要る 2 つ目の部品が出た時（skeleton 計画の 12-05 夜の決め）。
- Plugin 間の書き込み（Cmd の値を返す案・閉じた `Plugins.Msg` の enum）と mixer の切り出し（B1a の読み）。「部品は命令を足さない」の決めを覆す件は人の相談。
- Bevy との比べの表（Plugin・Events・Resource・SystemSet の順）と、`deps` を型で守る形（requires の相手だけを詰めた record を `step` の引数に渡す）。
- 段 G（差で選ぶ release・5〜8 h）と段 H（`fge new --with`・ジャンル指定）。
- 3D の物の選び（`Annotate.hits` を Scene3d に広げる・`Camera3d.worldToScreen` で外形を投影）。2D の id・矩形が固まってから。
- `plugin-check`・`bench/novel_plugin` の門・agent-eval の合否の線（基準は §7 で取る 1 回と、次の計画の C0 で取り直す）。
- 付箋の頁を芯と外に 2 層へ割る件（今は外の側に 1 枚のまま）。

## 9. 他のセッションとの順（sound-novel-starter の編集中）

編集中: Layout・StoryDoc・View・ViewText・render/FlowVideo・assets/novel.story.json・assets/story.schema.json・test の fixture の story.json。
- S0〜S4・S6・S7 は触らない。S1 の golden は今の TapeOut が出す JSON を engine のテストの fixture に写す（スターターは読むだけ）。
- S5 は render/FlowVideo を触るので、`git status` で M が消えてから（確かめは親が）。それまでの確かめは、スターターに新しいテスト 1 ファイルを足すだけにする。

## 10. やらない事

- 芯に ffmpeg・Pages・Chrome・頁の呼び出しを入れる。`App.withTape`・`Flow.Table` の欄を足す。静止画の別の道を作る。
- `PlacedItem` に id の欄を足す。ノベルの Plugin 化と Plugin の仕組みを本計画に入れる（§8）。
- 独自の比喩の名前。

## 11. 人に決めてほしい事（勧めを先に）

人の決め 12-06（本計画の前提）: 最初はテープの芯だけ・頁は外部連携の側・静止画の別の道は作らない。残る判断:
1. **§3 の pub 4 行**（勧め: GO。S0 の後に入口の名前と描き出しの置き場を確定して再提示）。
2. **各ゲームの headless の入口に 3 行ほどの配線と Makefile の include 1 行を足す**（勧め: 足す。「どのゲームにも付く」の手数。S2 の後に測る）。
3. **`playUrl` を Table から外し go の引数にする**（勧め: 外す）。
4. **S5（ノベルの乗せ替え）の時期**（勧め: 編集中の 6 ファイルが落ち着いてから。それまでは golden のテストだけ）。
5. **S2 の後に人へ戻して S3 以降の見積を直す**（勧め: 戻す）。

## 12. レビューで見てほしい所

- 入口を engine_tools に 1 つ置き、表を引数だけで渡す形で、wasm に届かず「どのゲームにも付く」が成り立つか（§3・§7）。
- 芯と頁の線（§2・§4）が決め 3 と人の決め 2 に合うか。S0〜S7 の順と見積。

## GO（2026-12-06・親が確かめ）
review3 84 点。must 3 つ（入口は既存の engine_full `VideoOut` へ def 1 つ・pub は実質 2 行で fnv1a と Hit.id を外す・S1 の一致はスターターのテスト 1 ファイルで見る）を親が本文へ直した。`VideoOut.writeFlow`・`flowTake` が engine_full/src/full/VideoOut.flix にあるのは親が確かめた。GO。ただし engine の pub（§3）は人の了承を待ってから S1 に入る。S0（調べ）は了承の前に流してよい。

## 人の決め（2026-12-06・GO の後）
- §11 の 1: pub 2 行（engine_world の `Tape`・engine_full `VideoOut` の def 1 つ）を了承。
- §11 の 2: 各ゲームの headless の入口に配線（10〜20 行と include 1 行）を足す。まず 2D の game-starter。
- §11 の 3〜5 は勧めで進める（playUrl は go の引数・S5 は編集中のファイルが落ち着いてから・S2 の後に人へ戻す）。

## §3 の確定（S0 の後・親）
- pub 1: `Tape`（型の束・`emptyTable`・`toJson(table, run)`）。`run` は予約語なので引数名は `played` などにする。S0 の答えのとおり Dialogue の口を直す（cursor は「ファイル:行」の字・yarn と node は Outcome から・choices は Played のリスト・問いの行を渡す口を足す）。
- pub 2: `VideoOut.writeTape(...)` 1 つ。`takeOfScript` の `Flow.play` までを VideoOut の中の非 pub の関数に出して共有する。marks は入口が script から作る。全コマを間引かず書く。
- 2D の game-starter の配線は `src/render/FlowVideo.flix`（25〜35 行）・include 1 行・`e2e/tape.flow`。mk/tape.mk の `FlowVideo.play` の決め打ちは S2 で変数にする。
