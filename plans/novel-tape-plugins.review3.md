# plans/novel-tape-plugins.md 第 3 版 — レビュー 3 回目（最後・2026-12-06）

読んだ物: 第 3 版の全文・review2（削る案）・docs/api-digest（engine_full の VideoOut・GpuShot、engine_world の Flow・Annotate）。refactor は `--cached`（search・outline）だけで、java・go・make・flix は打っていない。.flix に grep は 0 回。
refactor で見た物: `ScriptEdits.fnv1a` の在り処（search）、`render/FlowVideo.flix` の目次（outline: 520 行。migrate・restore・SceneRender・VideoOut と絡む）。

## 点数: 84 / 100（68 → 79 → 84）

本題（テープを engine の基礎機能にする・芯は外を知らない・呼ばないゲームの wasm を増やさない）だけに絞れた。各段に動く物と確かめがあり、S2 の後に人へ戻す区切りもある。
must は 3 つ。どれも文の直しで済み、設計は変わらない（親が直して GO してよい重さ）。

## review2 の must と削る案が反映されたか

| 指摘 | 第 3 版 | 判定 |
|---|---|---|
| must 1 頁が動画・公開を知る | 人の決め: 頁は外部連携の側。`tapepage` の package へ | 直った |
| must 2 静止画の置き場 | 別の道を作らず、FlowVideo のコマの書き出しを移すだけ | 直った（置き場の層は新 must 1） |
| must 3 agent-eval の線 | 合否の線をやめ、S2 の後に 1 回測って記録するだけ | 直った |
| should 1・2 Flow.Table | 表は入口の引数だけ。App・Flow.Table は変えない | 直った |
| should 3・4・7 | Plugin 化ごと §8 へ | 直った |
| should 5 `Played` | `toJson(table, outcome)` | 直った（入口が持つ型と合うかは新 must 1） |
| should 6 effect の穴 | lint 1 行＋go テスト 1 本 | 直った |
| should 8 `lines` | `List[Line]` を 1 回だけ | 直った |
| should 9〜11 | S7・§5・§1 | 直った |
| 削る案（ノベルの Plugin 化・requires・B0・段 G/H・3D・静止画の別の道・D4/D5） | §0・§8 へ全部送った | 直った |
| 削る案の「入口を 1 つに」「表は引数だけ」「go は 1 つの直し」 | §1〜§4 | 直った |

## must（実装に入る前に直す・どれも文の直しで済む）

1. **入口の置き場は engine_tools ではなく、engine_full の既存の `VideoOut` を広げる形**。flow を流してコマを書く汎用の部分は、既に `VideoOut.writeFlow`・`flowTake`・`writeFrames`（engine_full・pub）にある。FlowVideo（520 行）の大半は、テンプレ固有の配線（SceneRender・環境変数・migrate・restore）。だから「FlowVideo の汎用部分を engine_tools へ移す」は層の名前を取り違えていて、新しい mod も要らない見込み。
   直し: §1・§3 の 3 を「`VideoOut` に tape.json も書く def を 1 つ足す（例 `VideoOut.writeFlowTape(settings, video, app, flowPath, table)`）」に替える。新しい mod・新しい名前（`FlowCapture`）の相談は消える。
   あわせて型を合わせる。`flowTake` が返す `FlowTake`（played・painted・segments）は marks を持たず、`Tape.toJson(table, outcome: Flow.Outcome)` へ渡せない。S0 で次のどちらかに決める: (a) `FlowTake` に marks を足す (b) 入口は `Flow.play` の `Outcome` を持ってから、コマを間引いて書く。
   決め 3 との線: VideoOut は GPU の回で ffmpeg の Encoder を持つが、テープの入口は Soft の PNG だけを書き、Encoder を渡さない。これを 1 行書く。

2. **§3 の pub はまだ削れる（4 行 → 実質 2 行）**。
   - `Tape.fnv1a`: 第 3 版では ScriptEdits がノベルに残り、`toJson` も fnv1a を使わない（search で在り処は `ScriptEdits.fnv1a` だけ）。頁の計算は JS 側なので、engine に置いても「1 つだけ」にはならない。最初の版では足さない（§8 へ）。
   - `Annotate.Hit` の欄 `id`: 自動 id は `Tape` の Internal で Hit の列から `ScreenObject` を組めば付く。Hit に欄を足すと F8 の注釈の JSON の形まで変わる。足さない。
   - 残るのは「`Tape` の型の束＋ `toJson`・`emptyTable`」と「`VideoOut` の def 1 つ」。§11 の 1 もこの数で人へ出す。

3. **S1 の「golden 一致」は engine だけでは確かめられない**。ノベルの World と Res から作った `Flow.Outcome` を、engine のテストでは組めない。直し: S1 の engine 側は、合成した小さい Outcome での単体テストにする。今の TapeOut と字まで同じかは、スターターに新しいテスト 1 ファイルを足して見る（同じ Outcome を `TapeOut` と `Tape.toJson` の両方に通して比べる。編集中の 6 ファイルに触らないので S1 の中でできる。§9 の「テストだけ足す」をここに使う）。

## should

1. **入口の配線は「3 行」では済まない見込み**。`VideoOut.Video` は SoftRaster の設定・字・絵・scene の関数を要るので、ゲーム側の headless の入口は 10〜20 行になる。game-starter は自分の `render/SceneRender.flix` を持つので組めるが、§11 の 2 の「3 行ほど」は直す。agent-eval の 1 回で実数を記録。
2. **mk/tape.mk の決め打ち**: `$(HEADLESS_RUN) FlowVideo.play` と、WhyNot「FlowVideo を持つのはサウンドノベルの系統だけ」を S2 で直す（入口の mod の名前を変数にするか、決まった名前にそろえる）。
3. **S4 の確かめを具体に**: tape.json の objects に `<kind>:<name>#<n>` の id が並ぶ単体テスト（同じ絵 2 つで番号が分かれる・並びが安定）と、頁で 1 回目で見る。
4. **見積 18 h は楽観**: S3 は 1634 行の template.html の出し分けを含む（3 h はきつい）。S1 は TapeOut 310 行の汎用部分とセリフ部分の分け（3 h で妥当）。型検査の赤で延びる分を入れると 20〜26 h と見る。S2 の後に人へ戻して実時間から見積り直す決めがあるので、本文は「18 h（推測・幅 18〜26 h）」と幅を書けば足りる。
5. **`messageBox`・`play`・`speakers` の色は頁が使う物**だが、ゲームの事実（窓の位置・始まりの引数・話し手の色）なので芯に置いてよい。その理由を §2 に 1 行書く（芯が頁を知っている、と読まれないように）。
6. **S0 ③ は済み**: 描き出し（SceneRender）は各テンプレの `render/` にあり、engine 側は `VideoOut`・`HeadlessRender`。S0 は ① ② ④ と must 1 の (a)/(b) に絞る。
7. **new-game-check**: game-starter に `e2e/tape.flow` を足すと、new-game-check の flow に入って秒が延びる。tape.flow が flow の門で流れてよいか（短くする・門から外す）を S2 で決める。

## 特に見てほしいと言われた所

- **§3 の pub は最小か**: まだ最小ではない（must 2）。fnv1a と Hit.id を外し、入口は既存の VideoOut の def 1 つにすれば最小。
- **芯が外を知らないか**: 芯の `Tape` は純粋な型と toJson だけで、ffmpeg・Pages・Chrome・頁を知らない。頁は `tapepage` へ出した。入口（VideoOut）の Encoder の件だけ must 1 の 1 行で閉じる。
- **S0〜S7 に動く物と確かめがあるか**: ある。S1 の確かめ方（must 3）と S4 の具体（should 3）だけ直す。
- **18 h は実績に照らして妥当か**: 実績の数は無い。段の中身から見て 20〜26 h（should 4）。半分以下という目標の中に入っており、S2 で見積り直す区切りがあるので進めてよい。

## 予約語（select・project・eff・spawn・region・from・run・forall）

第 3 版のコード例と欄名（`outcome`・`dialogue`・`cursor`・`choices`・`messageBox`・`play`・`startFrame`・`endFrame`）に当たる語は無い。
