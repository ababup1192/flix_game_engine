# plugin-save 実装レビュー（commit 0b141b80c・opus・読むだけ）

対象: worktree agent-ac5a0fd7ddfa909f9 の 0b141b80c（plugins/save・JsonCodec.encode* 5 本・guide 2 本・save-compat.md・api-digest）。
java・go・make は回していない。.flix は `bin/fge refactor show/search --cached` で引いた（14 回）。
grep を .flix に使った所: `engine_web/src/WebFs.flix` の read の Err の種類 1 回（engine_web は索引に無い: `outline --cached` が「索引に無い」と返した）。
ほかに scratchpad/saveprobe の src を grep 1 回（試しのゲームのつなぎ方を見るため・engine の .flix ではない）。

## 点数: 78 / 100

| 軸 | 点 | 一言 |
|---|---|---|
| ① 計画の決まりが実装・テストで満たされるか | 32/40 | load 1 回の中の決まり 5・6 は正しい。ただ門を World の欄に置いたので、ゲームが `none` で作り直すと門が消える（下の H1） |
| ② 計画と違えた所 | 13/15 | 3 つとも妥当。② は Broken と Block が混ざって見分けにくい（M1） |
| ③ 仕様漏れ・リファクタ・guide | 23/35 | S2・S3（load を起動につなぐ・実機で 3 つ）が済んでいない。usage の 1 行が Flix として書けない形 |
| 書き方・テストの形 | 10/10 | 1 テスト 1 アサート・Map の handler・value-discard なし・WhyNot コメント |

## ① 計画の決まり

| 決まり | 実装 | テスト | 判定 |
|---|---|---|---|
| 控え → 本体の順・毎回 | `write` が Keep の間、控え → 本体（控えが失敗したら本体を書かない） | testOlderVersionWritesTheBackupBeforeTheMainFileEveryTime（2 回） | 満たす |
| 既にある控えを上書きしない | `keepUnlessThere` | testAnExistingVersionBackupIsNotWrittenAgain・testAnExistingBrokenCopyIsNotWrittenAgain | 満たす |
| 未来の版を上書きしない | Refused → Block・`request` が何も変えない | testARefusedLoadBlocksRequests・…KeepsTheKeyEmpty・testABlockedPendingWritesNothing | **load から持ち越した間だけ満たす**（H1） |
| 壊れた字の控え | `.broken` へ Keep | testABrokenTextIsKeptAsBroken | 満たす |
| 読めない時の分け方 | NotFound → Missing・ほかの IO エラー → Broken＋Block・JSON でない／形違い → Broken＋Keep | Missing・Found・Refused・Broken（形違い）の 4 本 | **IO エラー → Block の道にテストが無い**（計画との違い ② の分） |
| 書けない時の警告 | `Log.warn` 1 行・遊びは止めない | 無し | **テスト無し**（控えが書けない時に本体を書かない所も無テスト。決まり 5 の要の所） |
| addOutput の 1 行 | `output` が `App.Output[w]`・`onJump = Skip`・鍵は rev | keyOf のテスト 3 本・write のテスト | 満たす。`App.Internal.Output.dueOutputs` は「最後に書いた鍵と違えば書く」なので rev が 0 に戻っても間に "" が 1 回書かれ、次の "1" は書かれる（確認済み） |
| ブラウザ版 | `WebFs` の read は無い時 `NotFound`・`mkDirs` は Ok | — | 合う（Missing になる） |

### H1（いちばん重い）: 門が World の欄にあり、`none` で作り直すと決まり 5・6 が外れる

- `Gate`（Keep・Block）は `Pending` の中で、`Pending` は World の `pending` の欄。ゲームが「新しく始める」「ゲームオーバーからタイトルへ」で `World.initial()` を作り直すと、`pending = Plugin.Save.none(1)`（Open）に戻る。
  - Refused（未来の版）のまま新しく始めて宿で記録 → **未来の版のセーブを上書き**（決まり 6 違反）。
  - 古い版を読んだ起動で、まだ一度も書かずに作り直す → **控え無しで本体を上書き**（決まり 5 違反）。
- `none` の doc は「まだ何も頼んでいない欄（**新しく始める時**・load の前）」で、この道へ案内している。
- 試しのゲーム（scratchpad/saveprobe）の World.flix:84 も `World.initial()` に `pending = Plugin.Save.none(1)` を置き、load はつないでいない。計画 §2.4 の `World.withSave(Res.saveOf(loaded))` を通す形でも、`World.initial()` を呼び直す所が 1 つでもあれば外れる。
- 直し（どれか 1 つ。写した後は直せないので今決める）:
  1. `pub def restart(pending): Pending[a]`（slot・門を残し rev と last だけ消す）を足し、`none` の doc を「テストと load の前だけ。新しく始める時は今の pending を `restart` で持ち越す」にする。
  2. 門を World から出す: `output(codec, gateOf: w -> …)` ではなく、`load` の答えの門を Res 側に持ち、`Resources.liftOutput` の中で Res から引く（World には rev と last だけ）。こちらはゲームの作り直しで消えないが、口が 1 つ増える。
  - 1 の方が安い。テストを 1 本（Refused の pending を restart → request → write が Nil）。

## ② 計画と違えた所

| 違い | 判定 | 一言 |
|---|---|---|
| JsonCodec のテストを engine_world/test に置いた | 妥当 | 既存の `TestJsonCodec.flix` も engine_world/test にある。新しいファイルにせず `TestJsonCodec.flix` に足す方が探しやすい（任意） |
| Gate.Block が版を持たない・IO エラーも Block | 妥当（安全側） | ただし state は `Broken(理由)` で、形違いの Broken（控えて書ける）と IO エラーの Broken（書けない）が同じ case。ゲームは `isBlocked` を見ないと分からない。`Loaded` の doc に「IO で読めない時は Broken で isBlocked が true」と 1 行書くか、`Unreadable(String)` を分ける（M1）。enum の case は写した後に足すと「元と違う」になるので今決める |
| Toy を組にした | 妥当 | record は Eq を持たない。計画の `bag`（List の欄）が抜け、`encodeList` との組み合わせは試していない（任意） |

## ③ 仕様漏れ・リファクタ・guide

### 仕様漏れ

- **S2・S3 が済んでいない**（notes の「未確認」）: load を起動（`Controls.loadDocs`）でつなぎ Res に `Opened` を持たせる形・Res に置くのが world-resource の決まりに当たるか・実機で「保存 → 再起動 → Found」「v1 → 版 2 → .v1.bak」「未来の版 → 元が変わらない」。どれも計画の段取りにあり、ゲームの担当がいちばん迷う所（load は `Fs.FileRead` で World からは呼べない）。採用の前に要る。
- **usage の 1 行が Flix として書けない**: `w#pending = Plugin.Save.request(値, w#pending)` は record の更新の形ではない。`{ pending = Plugin.Save.request(値, w#pending) | w }` に。`plugin add` の「次: 2」に出て担当がそのまま写す所。
- **usage に「load をどこで呼ぶか」が無い**: 「起動 Plugin.Save.load(codec, 1)」だけ。`Controls.loadDocs` で読み Res に持たせ、`World.initial() |> withSave(...)` で入れる、までを 1 行に（S2 で形を決めてから）。
- **M1**: 上の Broken の混ざり。
- **書けない時のテストが無い**: `Fs.FileWrite.write` が Err を返す handler で、① 控えが書けない → 本体を書かない（writes に本体が出ない）② 本体が書けない → 遊びは続く、の 2 本。①は決まり 5 の要。`writesOf` の handler を Map で「書けない道」を引く形にすれば test-branch に当たらない。
- **IO エラー → Block のテストが無い**（`loadOn` の handler で PermissionDenied を返す道を 1 つ）。
- **encodeFloat に NaN・無限を渡すと落ちる**: `floatToBd` は `JBigDecimal.valueOf` で、NaN・Infinity は例外。セーブは実機のフレームの後の `write` で走るので、値に NaN が混ざるとゲームが落ちる。encode の doc に「NaN・無限は渡さない」と書くか、`encodeFloat` で 0 へ寄せる（engine の口の決め。人へ）。
- 書きの途中で落ちると本体が壊れる（`write` が直に本体へ書く）。次の起動で Broken → `.broken` へ控えて新しく始まるので前の良いセーブは消える。一時の道へ書いて `moveWith`（WebFs も saves/ の中の move は通す）にするかは v1.1 でよいが、`write` の中だけの直しなので写しの 2 版目で「元と違う」になる点は覚えておく。

### リファクタの余地（任意）

- `Gate.Keep(String, String)` は道と字の取り違えが型で止まらない。`Keep({ path = …, text = … })` に。
- `writeFile` の `mkDirs("saves")` は `SaveManager.slotPath` の頭と同じ事を 2 か所で持つ。道から親のフォルダを取る形にすれば `withPath`（v1.1）を足す時に直す所が減る。
- `openText` の match が 3 段。`versionOf` で未来の版を先に返し、残りを `parse` の結果と版の組で 1 段にできる。

### guide の向け直し（ゲームを作る担当にとって正しい道か）

- 向きは正しい: test-flow.md の旧行（`SaveFormat.load` / `save` を指し `addOutput` から呼べない）を消し、「足す → plugin add save」「版を上げる → `withMigration` を `Plugin.Save.make` へ」に分けた。plugin.md の表 1 行・keywords も `guide セーブ` で当たる。
- 直す所:
  - plugin.md の行の「版の上げ方は `docs/save-compat.md`」→ ゲームのフォルダには無い。test-flow.md と同じく「engine の `docs/save-compat.md`」に。
  - test-flow.md の `saveRoundTrip` の行（13 行）に Plugin の部品（`save = w -> lastRequested(w#pending) |> Option.map(textOf(codec))`・`load = parse`）への 1 言が無い。summary で「読み直しの門の部品まで」と言っているので、ここか usage で引けるように。
  - keywords「記録」は「記録と再生」（リプレイ）の節にも当たる。`guide 記録` が両方を出すだけなので害は小さい。
- agents-pack/agent-eval/engine.json の save-migration の expect は `SaveFormat.save|…|控え` で、Plugin を採った答えも「控え」で通る。直す要は無い。

## ④ 採点の内訳と、入れる前に要る物

78 点。80〜90 点にするには:
1. H1（`restart` を足し `none` の doc を直す・テスト 1 本）。
2. usage の record 更新の形と load の置き場（S2 をやって形を決める）。plugin.md の「engine の」。
3. 書けない時の 2 本・IO エラー → Block の 1 本のテスト。M1 は doc 1 行で足りる。
S3（実機 3 つ）は採用の前に 1 回。NaN は人へ。
