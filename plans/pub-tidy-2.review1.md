# pub-tidy-2 第 1 レビュー（第 2 弾）

読むだけ（コードは直していない・java / make / go は回していない）。見た物: pub-tidy-2.md・pub-tidy-3.md・pub-tidy-2.notes.md・pub-tidy-1.md と review1/2・pub-tidy-1.notes.md・docs/engine-dev.md の動詞の表・docs/clock.md・docs/migrations/0.128.0.md・bin/lint-rules/layers.json と forbid.json。
数えは c2.py を 10:47 の索引（T1 の取り込みの後）で 2 回流し、plugin-samples は python の文字の一致で src・test・lint・web を数え直した。

## 点数: 74 / 100

| 物差し | 点 | 一言 |
|---|---|---|
| 数えの正しさ | 14 / 20 | 抜き取った 27 名の外Mod・内・tpl・bench・ext は計画と合う。plugin-samples に新しい `tiny-tactics` が増えていて、`Grid.inRectOf` が 4 行当たる（計画は 0）。`GpuShot.shotOf` の「呼び手 0」は数えとしては合うが、ゲームに置く口だった |
| 名前と動詞の表 | 15 / 20 | `is*`・`build*`・`compute*` の大半は表に合う。G2-0 に足す `getKey` の 1 行が表の `get*`（失敗しない）と食い違う。`runFromEnv` は何をするか読めない |
| 第 2 弾と第 3 弾の分け方 | 13 / 20 | 「外を壊さない」の約束に `Grid.inRectOf`（plugin-samples 4 行）が混ざっている。HeadlessRender の 10 本は、まだ出していない 0.128.0 の移行メモの「`HeadlessRender.*` は 1 文字も変えていない」と同じ版で食い違う |
| 門と文書 | 14 / 20 | 組ごとの門・コミットの切り方・3D の `render-all` の `cmp` は良い。G2-1 の文書に、ゲームに配る案内（agents-pack/guide/time-audio.md・docs/modules/time.md）が漏れている。layers の凍結が縮む見込みの数が違う |
| 人への問い | 8 / 10 | 問い 1・2 は選択肢と推しが妥当。問い 3 の `getKey` は表で決められる物 |
| 見積もり・順番 | 10 / 10 | 8.7 h は組の大きさに合う。順番の依存（T1 の待ち）は解けた（下） |

## 計画の後で変わった事実の反映

- T1 は main に入った（86133cac3）。計画の 4 章「T1 の取り込みを待たずに進めてよい」はそのままで良いが、「ぶつけないもの ①」は消してよい。
- `RenderCache.writePlainPng` は消えた（呼び手 0）。第 2 弾の名前とは重ならない。
- 索引は 10:47 に作り直された。数え直すと `Grid.inRectOf` の test は 3 → 7（TestGridSearch・TestAllocGrowth が足された）。ほかの抜き取りは計画の数と同じ。
- plugin-samples に `tiny-tactics` が増えた（crate-push と同じ形・engine 0.127.0 に固定）。plug 列は全部数え直しが要る。

## 必ず直す

1. **`Grid.inRectOf`→`isInRect` は外を壊す**。plugin-samples の `crate-push/src/World.flix:105`・`tiny-tactics/src/Plugin/GridPick.flix:14,19`・`tiny-tactics/test/TestPluginGridPick.flix:43` の 4 行が呼ぶ。さらに 0.128.0 の移行メモ（57 行）が「`inRect` → `inRectOf` へ移れ」と書いている。
   第 3 弾へ移すか、第 2 弾に残すなら ① 0.128.0.md の 57 行の移り先を `isInRect` へ書き換える（同じ版なので 0.127 から上げる人は 1 回で済む）② 0 章の「外のゲームの呼び手 全部 0」を直す ③ plugin-samples の直しを誰がいつやるか書く（0.127.0 に固定なので、上げる時でよい）。推しは第 3 弾へ移す（第 2 弾の約束を守る方が単純）。
2. **`GpuShot.shotOf` を消さない**。ファイルの頭の注記が「ゲームに置く形（src/E2e.flix の窓なしの入口）」として `GpuShot.shotOf(...)` を書き、agents-pack/guide/check.md（16 行・会話のプレビューを GPU で塗る）と agents-pack/agent-eval/engine.json の `gpu-shot` がゲームを作る人に案内している口。外の 15 本・templates が今使っていないだけで、呼び手 0 は「要らない」ではない。
   扱いは 2 つのどちらかを計画に書く: (a) 改名（`IO` で撮り方の関数を作るので `buildShot` か `makeShot`）して docs 4 件と agent-eval の expect を同じコミットで直す、(b) 動詞の決まりの例外として G2-0 に書いて据え置く。推しは (a)（外 0 なので壊さない）。
3. **0.128.0 の移行メモ 19 行と食い違う**。「`HeadlessRender.*` は 1 文字も変えていない」と書いた版は**まだ出していない**（最新の tag は v0.127.0）。第 2 弾が同じ版に入るなら、G2-2 の `passImagesOf` の改名と G2-4 の 9 本の非 pub 化でこの文が嘘になる。
   S5 に「0.128.0.md の 19 行を『描き出しの入口（`renderPng*`・`renderGif`・`renderImage*`）は変えていない』へ狭める」を足し、移行メモの置き場を `<次の版>` ではなく **0.128.0.md の第 1 弾の節の後**と書く（出していない版なので節を足す）。
4. **G2-1 の文書の漏れと、時計を使わないゲームの置き換え先**。
   - ゲームに配る案内が `soundsBetween` を本線として勧めている: agents-pack/guide/time-audio.md 8 行（`withSound` → `soundsBetween` → `App.withAudio`）・docs/modules/time.md 13 行（`soundsBetween`）と 17 行（「秒を World に持つゲームは `soundsSince` / `progressSince`」）。非 pub・消去の後は存在しない名前を案内することになる。
   - docs/agent-eval.md 102 行（`clock-sounds-on-clock` の「使ってはいけない名前」）も名前の説明を直す。
   - コードの doc: `Timeline.progressOn` の doc が「progressSince と同じ境目」と書く。消す名前を指すので直す。
   - 時計を使わないゲーム（秒を World に持つ）の置き換え先を移行メモの表に書く: `soundsBetween(prev, now, tl)` → `soundsOn(Timeline.Playback.Play, playheadAt(prev), playheadAt(now), tl)`・`progressSince(at, now, tag, tl)` → `progressOf(tag, playheadAt(now - at), tl)`。今の表は `soundsSince` → `soundsOnClock` だけで、時計を持たないゲームには当たらない。
   - forbid.json の `clock-old-sounds` は `whenProject: App.addClock` の時だけ出る。時計を使わないゲームはヒント無しでコンパイルエラーになる。`whenProject` を外すか、残すなら「時計の無いゲームは移行メモを見る」と計画に書く。
5. **layers の凍結が縮む見込みの数を直す**。test を書き直す先のうち、`Lifetime.aliveOn`・`remainingOn` のほかに **`Timeline.progressOn`**（G2-1 の progressSince の test の行き先）と **`UiScroll.moreAbovePx`・`moreBelowPx`**（G2-5 の行き先）も凍結の unusedPub に載っている。全部が test から参照されると 297 → 292。S5 の「`layers freeze` の差分が想定の行だけか」の想定を 5 行にする。
6. **G2-0 の `getKey` の 1 行を書かない**。表の `get*` は「取り出すだけ（安い・失敗しない）」で、`xOf` の行が「取り出せない時は `Option`」と書く。`GameEngine.getKey(name): Option[Key]` は文字列を小文字にそろえて探す（失敗しうる）ので、表のままでは `get*` に合わない。
   `AudioMixer.getBus` は見つからなければ既定のバスを返す（失敗しない）ので `get*` に合う。決まりに書くなら「`getBus` は `get*`・`getKey` は例外」と分けるか、問い 3 の C（改名）にする（下の「問いへの意見」）。

## 直すと良い

- `ReferenceDiff.pairsOf`→`runFromEnv`: `run` は何をするかを言わない。中身は env の表から名前を引いて `pairOne` で並べた絵を書く `Unit \ IO`。`RenderCache.writePng` の前例に合わせて `writePairs` の方が読める（`debugFromEnv` と並べたいなら `writePairsFromEnv`。引数はもう env の表）。
- `SoftRaster3d.ShadowMaps.shadowOf`・`sunOf` の IO は `Array`（Static）を使うための物で、外から取ってくる物ではない。`build*` で良い。同じファイルと `SoftRaster3d.Sun` の `spotShadowOf`・`Sun.shadowOf`・`Sun.of` も IO なら同じ組で並べて見る（片方だけ直すと同じファイルで流儀が割れる）。
- `App.makeWith`→`makeFromDesign`: `App.make` の doc（「makeWith を使う」）も直す。`f` に渡るのは launch が読んだ画面の大きさなので、`design` が通じるかは docs の語（designWidth）に合わせて確かめる。
- G2-5 で行版の `moreBelow` を消すと、doc の WhyNot（「内容が縮んで古い offset が上限を超えても嘘の ▼ を出さない」）も消える。px 版の `moreBelowPx` へ移す。
- 新しい名前の衝突は、`isTouching`・`isInRect`・`isDebug` の 3 つは索引で 0 件を確かめた。残りの 8 名も計画の段で引いておけば実装の担当が止まらない。
- 移行メモの表に `Lifetime.alive`・`progressOf`・`remaining` → `aliveOn`・`progressOn`・`remainingOn` と `progressSince` の行を足す（今は `soundsSince` だけ）。
- 0 章の `Timeline` の数と 2 章の `Grid.inRectOf` の test（7）を新しい索引で引き直す。

## 問いへの意見

1. **Fx の Burst を Clock.Time へ寄せるか**: A（寄せない）に賛成。Burst は外 0 で、寄せる理由が「名前がそろう」だけ。WhyNot の 1 行は `Lifetime.fire` の doc に「Fx の Burst が秒で持つため」と書けば足りる。
2. **`touches` の新しい名前**: A（`isTouching`）に賛成。`Physics2D.isTouching(id, contacts)` は Unity の `Collider2D.IsTouching` とほぼ同じ読み。`Fx.isTouching(circle, particle)` も読める。
3. **UI の口 4 本・`getKey`・`*OrBug`**: 分けて答える。UI の口 4 本と `startOrBug` は A（据え置き）に賛成（凍結で改名できない）。**`getKey`・`getKeys` は C**（改名）。表で決まる物（`Option` を返す・失敗しうる）なので問いから外してよい。名前は `keyFromName`・`keysFromNames`（計画の案）か、Godot の `find_keycode_from_string` に寄せた `findKey`。外 0・外Mod 2・test 4 で安い。
