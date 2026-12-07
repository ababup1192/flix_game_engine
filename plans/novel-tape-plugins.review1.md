# plans/novel-tape-plugins.md 第 1 版 — レビュー 1 回目（2026-12-06）

読んだ物: 計画・notes・engine-skeleton-recipes §4・plugin-row-contract（§0〜§7）・plans/tape/spec.md・docs/api-digest（engine_world / engine_tools）・gates.json・Makefile の RELEASE_GATES・build/gates/release-report.txt・~/cmp/skel0/tools/fge-addon.py。
java・go・make・flix・refactor は打っていない（pub の確かめは api-digest で足りた。.flix に grep は使っていない）。

## 点数: 68 / 100

良い所: 人の決め 1〜6 の骨（芯 → Plugin → 外の順・テープはノベルを知らない・pub を相談の一覧にした・他セッションの 6 ファイルを避ける順・release は大きく減らないと正直に書いた）は守れている。段ごとに「動く物」がある。
減点の中心: (1) 芯が外の欄の名前を持つ・頁が動画を前提にしていて、決め 3 とずれる所が 2 つ (2) §3 の pub の数が実際より少なく書かれ、既存の口の拡張で済む物が混ざる (3) §9 の振り分けは今の門の仕組みでは書けない形が入っている (4) requires の最初の実例と peers の書き方に、型と向きの穴がある。

## must（直さないと実装へ進めない）

1. **芯が外の欄を知っている（決め 3 とずれる）**。§2 の `Tape.outerFields`（commit・video・strip・playUrl… の名前の表を芯に持つ）と、§4 の「fieldOrder を芯の欄と外の欄の 2 つの表に分けて芯の package に置く」は、芯が動画と公開の存在を知る形。
   直し: 芯の検査は「知らない欄は通す（並びは芯の欄の後ろ・名前の辞書順）」にし、外の欄の名前と並びは `tapevideo`・`tapepublish` が自分の package に持つ。Flix の側は外の欄を書かないので、`Tape.outerFields` 自体が要らない。

2. **動画なしの「芯だけの頁」で何を見るかが決まっていない**。付箋の rect・object は止めたコマの絵が無いと付けられないが、コマの絵（flow → PNG）は D1 で外側へ出す。D4 の「芯だけ（動画なし）で頁が開く」は、映像の帯・物を選ぶが空の頁になる。
   直し: どちらかを決めて §2・§7 に書く。(a) コマの絵の書き出し（PNG の列か、間引いた静止画）は芯（engine_tools の描き出し）に入れ、mp4 にまとめる・strip にするだけが外 (b) 芯だけの頁は台本・音・scene の注釈だけで、rect・object は外が絵を足した時だけ出る。決め 3 の「動画書き出しを知らない」に合うのは (a)（芯は静止画まで・動画は外）と読む。人へ上げる（下の 1）。

3. **§3 の pub の一覧が実際より少ない・重なりがある**。人が GO する一覧なので、数が合っていないと相談にならない。
   - 本文の他の所で pub が増えている: §6.3「`ScriptEdits` の型と fnv1a は `Tape` へ上げ」（Row・Applied など）、A8「annotations[]・scriptEdits[]・README の形を `Tape` の型に」、§1 の `Tape.Record`・`Tape.Script`・`Tape.Json` の下の mod。これらを §3 に全部並べる（Internal で済む物は Internal と書く）。
   - 6 番 `Tape.cursorProbe` は `Script.cursor` と同じ役。消す。
   - 4 番 `Annotate.hits3d`: 3D の場面は `Render.Item.Scene3d(Scene3dCmd)` として PlacedItem の列に入るので、今の `Annotate.hits` が Scene3d の物を `Camera3d.worldToScreen`（engine に既にある）で外形を投影して列挙する形に広げれば、新しい pub は要らない見込み。A0 で「既存の hits の拡張で済むか」を先に見る。A0 の未確認「3D の投影の既存関数」は `Camera3d.worldToScreen` があるので済み。
   - 5 番 `Tape.Run` と `TapeRun.write`（engine_tools）: flow を流してファイルを書く入口は engine_world の `Flow.Cli.mainOf`（`writeText` で既に `Fs.FileWrite` を持つ）にある。「ファイルを書くのは道具の側」は理由にならない。`Flow.Cli` に環境変数（例 `FLOW_TAPE=<path>`）で tape.json を書く道を足せば、pub は増えない。engine_tools に置く理由が「Annotate.hits の sizeOf（テクスチャの寸法）が描き出しの側にしか無い」なら、それを A0 で確かめて書く。
   - 1 番 `App.withTape` の代わりに、`Flow.Table` に `tape` の欄を足す案を「代わりの案」に並べる（テープは flow を流す時だけ働く。games は `{ … | Flow.emptyTable() }` で組むので欄の追加が波及しにくい）。どちらが少ない pub かを書いてから人へ。

4. **§9 は今の門の仕組みでは書けない**。
   - `runs: ["manual", "select"]` の `select` は gates.json の runs の名前に無い（precommit・hook・manual・release の 4 つ）。test-select に乗るかは `select` の属性で決まる。
   - release は `runs: release` の門を input に関係なく全部流す（ledger は木全体の一致で飛ばすだけで、input を見ない）。「頁を触った版は必ず流れる（gates.json の input）」は、release が「前に通した版からの差」で門を選ぶ新しい仕組みを要する。今は precommit・test-select を流したかを release が確かめないので、頁を触っても tape-check が一度も流れずに出せる。新しい仕組みを作る段と見積を足すか、tape-check は release に残す。
   - web-load-check を「`App.withTape` を触った版だけ」にするのは穴が大きい。TeaVM に載らない Java 呼び出しと wasm の 3% の増えは engine/・engine_world/ のどこを触っても起きる。web-load-check は必須に残す（外すなら input は `engine/src/`・`engine_world/src/` 全部）。

5. **peers の書き方が Flix の record の更新になっている**。§6.1 の `{ peers = <全部の State の record> | ctx }` は、`peers` が既に ctx にある時の更新の書き方で、欄を足す（extension）は `{ +peers = … | ctx }`。plugin-row-contract §4 で `+x` は 0.80 で通るか未確認のまま。直し: (a) 骨組みの Ctx に最初から `peers` の欄を持たせる（生成器が型を組む）か、(b) requires を持つ Plugin にだけ生成器が引数を 1 つ足す（`step(ctx, res, s, peers)`）か、(c) B1 の頭で `+peers` を 1 行試す。どれにするかを書く。加えて、peers が「このコマの前の State」か「先に呼んだ Plugin が step した後の State」かを決める（足す順が結果を変えるので、Bevy の system の順と同じく決めが要る）。

6. **novel → mixer の実例の向きと、mixer の口が確かめられていない**。
   - mixer は `App.withMixer`（`w -> AudioMixer.Mixer`）へ値を出す口が要るが、§6.2 の口の表にも skeleton §4.1 にも無い。2 つの Plugin が Mixer を出した時の合わせ方も無い。
   - ノベルは設定画面の音量・演出コマンドで mixer の値を**変える**。peers は読むだけなので、novel が mixer を読む向きでは足りない見込み。音量の設定がノベルの Saves にあるなら、mixer が novel を読む（逆向き・mixer が汎用でなくなる）ことになる。B1 の前に「音量・ダッキングの値を誰が持ち、誰が書くか」を MixerDoc・SoundLength・WorldSettings・Commands で読んで notes へ。成り立たなければ §12 の 5 の代わり（fixture の 2 部品）を既定にする。

7. **予約語**: §3 の `toJson(table, run)` の引数名 `run` は予約語（下の表）。tape.json の objects の欄 `from`・`to` を Flix の record の欄にすると `from` が予約語。例と型の欄名を替える（`played`・`startFrame` など）。

## should

1. **A7 は sound-novel-starter に書く**。「読むだけ・書かない」で口に乗せ替えた tape.json の一致は見られない（engine のテストはテンプレを読めない）。直し: A7 で書くのはテンプレの新しいテスト 1 ファイル（例 `test/TestTapeScript.flix`）と fixture だけで、6 ファイルには触らない、と明記。A1 の「今の TapeOut と同じ字」も、engine 側は今の TapeOut が出した JSON を golden として写して比べる、と書く。
2. **A5 の確かめ先**: retro3d は消す決め、game-starter-3d は B0 の後。A5 は bench/scene3d か engine のテストの 3D 場面で確かめる、に替える（B0 を待たない）。
3. **Plugin の口の型を他の口とそろえる**。`tape(res): Option[Tape.Script[…]]` は w への取り出しを持たない。probes と同じく `tape(get: w -> (Res, State)): Option[Tape.Script[w]]` に。`pace(res, s)`・`saveOut(res, s)` は決め 4 の `(ctx, res, s, x)` の順から外れている（外すなら audio と同じく理由を 1 行）。
4. **`Tape.Table` の `objects` は Option か既定の関数に**。「無ければ Annotate の自動」は今の型（`w -> List[Object]`）では書けない。`Flow.emptyTable()` と同じ形の `Tape.emptyTable()` を置き、要る欄だけ書かせる。
5. **mod と型の同じ名前**: §1 の mod `Tape.Script` と §2 の type alias `Tape.Script` が重なる。Flix で衝突しないか不明。片方を替える（mod は `Tape.Dialogue` など）。`Tape.Object` は Java の Object と読み違えやすいので `Tape.ScreenObject`（今の TapeOut の名前）に。
6. **名前を業界の語に**: `takesOver` → 画面を独占する Plugin は Godot の process_mode・Bevy の States に近い。`exclusive` か `isModal`。`pace` → `timeScale`（Unity・Godot の語）。`saveOut` → `save`。`peers` → 依存先だけを読む口なので `deps`（Bevy・npm の語）。`Window` → OS の窓と紛れるので `messageBox`。
7. **2D の口の表の漏れ**: notes §4 の quit・fullscreen・closeRequest・WorldSummaryMask・StatusLine・fingerprint、`withMixer`（must 6）、`withLoadWait`・`withMissingAssets`・`withDecodeBudget` が §6.2 に無い。C1 の試作で見る項目として表に入れる。
8. **B0 の取り込みは Python → go の書き直し**。門は python3 を使わない決めなので、fge-addon.py（284 行）を go の `bin/fge plugin` にする手間を見積に入れる（skeleton 計画の段 3 に入っているなら、そう書く）。`addon.json` → `plugin.json`・project.json の `"addons"` → `"plugins"` も B0 の名前替えに数える。
9. **「芯は外を知らない」の import の検査をどの段で入れるか**が無い（§4 の末）。D1・D2 で package を割った時に入れる、と段の表に書く。
10. **MigrateOut は「外側」ではなくノベル側**。World.Executed・ranLines を使い、ノベル抜きでは意味がない。§12 の 7 の勧めを「novel Plugin に残す（TapeJson の共有部分だけ芯）」に直すか、外側にする理由を書く。
11. **§9 の数の直し**: go-test-full は gates.json では 40s、release-report では 248s（並列 3）。tape の go テストは今も偽の ffmpeg で流れるので、tapevideo を割っても go-test-full はほぼ縮まない。test-release の 129 s → 60〜80 s も、ノベルのテストは 35s で 6 並列の中に隠れているので根拠が薄い（plugin-check が必須に増えれば、release 全体は延びることもある）。web-telemetry・webgpu-v1・smoke-devtools はテープとノベルの分け方と関係ないので、この計画から外して別の題にする（決め 5 の「軽くなる」は、ノベルのテストと tape-check の分だけと正直に書く）。
12. **C5 の門の移し先の漏れ**: gates.json の goReads（yarn の template_vocab が sound-novel-starter の語彙を読む・132 行目）と、wiring の会話のシナリオの行（122 行目の tests）も数える。
13. **Tape を engine_world に置くと全部のブラウザ版の wasm に入る**。tape.json を書くのは flow の時だけ。web-load-check の 3% に当たらないかを A1 の後に 1 回測るか、Tape の書き手を web 版の木から外す。
14. **新しいファイルより既存の拡張**: Tape.flix＋下の mod・TapeRun・tapevideo・tapepublish・bench/novel_plugin・plugin-check の新設ごとに「既存で済まない理由」を 1 行（must 3 の Flow.Cli・Annotate.hits の拡張がその例）。
15. **見積**: C2・C3（ノベルの 60 近いファイルを新しい骨組みへ移し、reference 35 枚の画素差 0）を各 8〜10 h は軽く見える。直近の実績（ノベル移行）で見積り直す。B0 の 6〜8 h が §10 の合計に入るかも書く。§7 の表の D6 が D5 の前・§10 に D6 が無い・§12 の番号が 9 → 8 の順、を直す。

## 人へ上げる判断

1. **芯の頁の絵**（must 2）: コマの静止画の書き出しを芯に入れるか（勧め: 入れる。mp4・strip・公開だけが外）。
2. **口の置き場**（must 3）: `App.withTape` を新設するか、`Flow.Table` の欄と `Flow.Cli` の環境変数で済ませるか（勧め: 後者を A0 で確かめ、足りなければ withTape）。
3. **「音の仕組みが音を差し出す」の読み**: 計画は「engine の TraceStep がそのまま出すので mixer は何も差し出さない」と読んでいる。人の決め 2 の言い方と違うので、この読みでよいか一言もらう。
4. **release に新しい「差で選ぶ」仕組みを作るか**（must 4）: 作らないなら tape-check と web-load-check は必須に残り、release の短縮はほぼ無い。
5. **mixer を Plugin にするか engine にするか**: 名前付き音量・ダッキングは 3D・2D どちらにも付く汎用の物で、engine の AudioMixer の上の薄い層。3 本以上で同じ形を書くなら engine（skeleton §4.3 の線引き）。Plugin にするなら must 6 の向きの確かめが先。

## 予約語の確かめ（select・project・eff・spawn・region・from・run・forall）

| 語 | 計画の中 | 判定 |
|---|---|---|
| run | §3 の `toJson(table, run)` の引数名 | **当たる**。`played` などへ |
| from | tape.json の objects の欄 from・to（record の欄にする時） | **当たる恐れ**。Flix の欄名は `startFrame`・`endFrame` などへ |
| project | 文中の project.json のみ | 当たらない |
| select・eff・spawn・region・forall | コード例に無い | 当たらない |
| （参考）`Object` | `Tape.Object` | 予約語ではないが should 5 |
