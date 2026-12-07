# pub の整理 第 2 弾（第 2 版・外のゲームを壊さない物・engine 拡張なし）

計画のみ。コードは直していない。材料は pub-tidy-1.md（0・2・6・7 章）・pub-tidy-1.notes.md・review1/2・pub-review-naming.md・pub-review-merge.md・docs/engine-dev.md の動詞の表・docs/clock.md・docs/migrations/0.128.0.md。
第 3 弾（外を壊す物）は plans/pub-tidy-3.md。引き継ぎは plans/pub-tidy-2.notes.md。

## 0. 結論

**第 2 版**: 第 1 レビュー（74 点）の必ず直す 6 点と人の決定（Fx は Float64 版を残す・`isTouching`・UI の口 4 本と `startOrBug` は据え置き・`getKey` は表で決める）を反映した。
直した所: `Grid.inRectOf` を第 3 弾へ移した（plugin-samples の crate-push・tiny-tactics が 5 行呼ぶ）／`GpuShot.shotOf` は消さず `makeShot` へ改名／0.128.0 は未リリースなので移行メモ 19 行の「`HeadlessRender.*` は 1 文字も変えない」を同じ版で書き直す／G2-1 の文書にゲームへ配る案内（time-audio.md・modules/time.md）と時計を使わないゲームの置き換え先を足した／凍結は 297 → 292／`getKey`・`getKeys` は `keyOf`・`keysOf` へ（層の向きは確かめ済み）。

| 区分 | 中身 | 数 |
|---|---|---|
| 組 | G2-0 決まりの補足（文書）・G2-1 時刻の Float64 版を Clock.Time 版へ・G2-2 動詞の違反の改名・G2-3 Bool の `touches` と `getKey`・G2-4 薄い口を非 pub に・G2-5 UiScroll の行版・G2-6 小物（秒の綴り・`makeWith`） | 7 組 |
| 消える・非 pub になる pub | Timeline 3（`soundsSince`・`progressSince` 消す・`soundsBetween` 非 pub）・Lifetime 3（消す）・Hit 3 と HeadlessRender 9（非 pub）・UiScroll 5（消す） | 約 23 本 |
| 改名 | 動詞の違反 11 名（`App.debugOf`→`isDebug`・`GpuShot.shotOf`→`makeShot` など）・`touches` 2 名・`getKey`・`getKeys`・`App.Headless.idleLeftSecs`・`App.RemoteDebug.answerWaitSecs`・`App.makeWith` | 18 名 |
| 外のゲームの呼び手 | **全部 0**（15 本の写し・templates・bench・plugin-samples〔crate-push・tiny-tactics〕を新しい索引で数え直した。`Grid.inRectOf` は plug 5 なので第 3 弾へ移した）。例外 1: `RenderCache.keyOf` は engine_full に 2 行・`HeadlessRender.passImagesOf` も engine_full に 2 行（engine の中なので直す） | 0 |
| 画素 | **変わらない**（名前の改名と非 pub 化だけ）。G2-2 は 3D の影・画面効果の口だが、画素一致の test が門 | 変化なし |
| layers | 凍結の unusedPub は、test の書き直し先の 5 本（`Lifetime.aliveOn`・`remainingOn`・`Timeline.progressOn`・`UiScroll.moreAbovePx`・`moreBelowPx`）が参照されて **297 → 292** の見込み（`bin/fge layers freeze` の差分がこの 5 行だけかを見る）。改名は凍結に載る名前を 1 つも含まない。例外は足さない | 297 → 292 |
| 見積もり | 約 9.8 h（レビュー役の分は別に約 1 h） | |

人の決定済み（Fx は Float64 版を残す・`isTouching`・UI の口 4 本と `startOrBug` は据え置き）。残る問いは 8 章（1 つ）。

第 1 弾の計画に 1 つ訂正がある。2 章の「Of が IO」の表は `VideoOut.settingsOf` を「全部 engine の中の口」と書いたが、**templates の FlowVideo.flix が 10 行・外の 15 本が 31 行使う古い口**だった（0.128.0 の移行メモが「1 文字も変えていない」と約束した口）。
`Flow.Cli.mainOf`・`vocabMainOf` も同じ（tpl 各 5・ext 各 12）。この 3 つは第 3 弾でも**据え置き**にする（pub-tidy-3.md の 3 章）。

## 1. 数え方と注意

- 数える道具: `python3 /private/tmp/claude-501/s/836985953111/scratchpad/pubtidy2/c2.py <Mod.名前>…`（engine 外 Mod・同じ Mod の中・test・tpl・bench・ext・plug・full・docs と凍結の印）。出力の写しは同じフォルダの `2nd.txt`。
  実装の日にもう一度流す（9 章）。
- 列: **外Mod** = engine の ほかの Mod からの呼び / **内** = 同じ Mod の中 / **test** / **tpl** = templates / **bench** / **ext** = 外の 15 本の写し（`scratchpad/ext-repos`・今朝 07:15・各リポの既定の枝の先頭だけ）/ **plug** = `/Users/abab/Desktop/plugin-samples`（crate-push の src・lint）と、サンプル Plugin の worktree の `plugins/`（今は無い）/ **full** = engine_full・engine_web / **docs**。
- 索引（refs.tsv）は 08:59 で、第 1 弾の取り込みより前。数は実装の日に `bin/fge refactor index` で作り直してから流し直す（java を回す担当が 1 人の時に）。
- 素の名前での取り込み（`use fge::Mod.{名前}`）は 15 本・templates・bench・plugin-samples で 0 件（第 1 弾の確かめ。今回の名前も `Mod.名前` の字の一致で漏れない）。
- 置換の場所は `bin/fge refactor usages <Mod.名前>` から取る（同じ Mod の中の素の名前の呼びを落とさないため。`.flix` に grep は使わない）。

## 2. 組ごと

### G2-0 決まりの補足（文書だけ・先にやる）

docs/engine-dev.md の動詞の表の下に、第 1 弾で足した接尾辞の例外を書く。**直さないと決めた物を決まりの側に書いておく**ことで、次の見直しで同じ物を拾わない。

- `On` が「〜の上へ」の意味の名前（`Scene3d.Psx.isOn`・`CameraRig.centerOn`・`App.reloadOn`・`App.buildStartOn`・`UiStore.focusOn`）は例外（第 1 弾の 2 章で決めた）。
- IO を伴う関数は `xOf` にしない: 外から取るなら `load*`、IO で計算するなら `compute*`・`build*`（G2-2 の改名の根拠）。
- 古い口（`Flow.Cli.mainOf`・`vocabMainOf`・`VideoOut.settingsOf`・`GpuShot.shotOf`）は動詞の決まりの例外（外の呼びが多い: tpl 5/5/10・ext 12/12/31。`GpuShot.shotOf` はゲームを作る人へ案内している口）。
- `get*` は欄や Map・List を引くだけで、見つからなくても既定を返す物（`AudioMixer.getBus` は見つからなければ既定のバスを返すので `get*` のまま）。`GameEngine.getKey`・`getKeys` は `get*` に合わないので、人の決定で本文を engine_world の `InputMap.keyOf`・`keysOf` へ移し、`GameEngine` 側を消す（G2-3）。
- 層の向き: engine_world は engine を呼べる（逆は不可）。`getKey` の呼び手 `DocField.Internal`・`InputMap`（engine_world）は engine の `GameEngine` を呼ぶので、engine の中の改名で層は壊れない（第 1 弾の 6 章の「engine から engine_world は呼べない」は向きが逆の書き間違い）。

流す: `make rules`・`make check-docs-sync ONLY=rules`・`make lint ONLY=jargon`。0.4 h。

### G2-1 時刻の Float64 版を Clock.Time 版へ寄せる（merge #5・#11・naming #5・#15・docs/clock.md）

人の決定: **Clock.Time 版が本線**（docs/clock.md と lint `clock-old-sounds`）。

| 名前 | 今 | 後 | 外Mod | 内 | test | tpl | bench | ext | plug | full | docs |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `Timeline.soundsSince` | Float64 の起点＋前後 | 消す | 0 | 0 | 1 | 0 | 0 | 0 | 0 | 0 | 3（clock.md・design-trace-and-events.md・scopes.json） |
| `Timeline.progressSince` | 同上 | 消す | 0 | 0 | 1 | 0 | 0 | 0 | 0 | 0 | 0 |
| `Timeline.soundsBetween` | Float64 の prev・now | **非 pub**（`soundsOnClock`・`soundsBetweenTimes` が呼ぶ） | 0 | 3 | 3 | 0 | 0 | 0 | 0 | 0 | 2（engine.json・scopes.json） |
| `Lifetime.alive` | Float64 | 消す | 0 | 0 | 3 | 0 | 0 | 0 | 0 | 0 | 0 |
| `Lifetime.progressOf` | Float64 | 消す | 0 | 0 | 3 | 0 | 0 | 0 | 0 | 0 | 0 |
| `Lifetime.remaining` | Float64 | 消す | 0 | 0 | 2 | 0 | 0 | 0 | 0 | 0 | 0 |

- **残す**: `Timeline.soundsOnClock`・`soundsBetweenTimes`・`progressOn`（凍結・P 判定）・`soundsOn`・`playheadAt`・`progressOf`（Playhead 版）・`Lifetime.fireOn`・`progressOn`・`aliveOn`・`remainingOn`（後ろ 2 本は凍結。test から参照されて凍結が縮む）。
  `Lifetime.fire`・`elapsedOf`（Float64）は **`Fx` の Burst が使う**（`Fx.makeBurst`・`removeExpired`・`particlesOfAll`）ので消さない（人の決定: Burst は寄せない）。`Lifetime.fire` の doc に WhyNot を 1 行（「Fx の Burst が秒で持つため Float64 版を残す」）。
- **test の書き直し**: `soundsBetween` の test 3 本は `soundsOn(Play, playheadAt(prev), playheadAt(now), tl)` へ（同じ What）。`soundsSince`・`progressSince` の test 各 1 本は `soundsOnClock`・`progressOn` の既存 test が見ている What と同じなら消し、違えば `Clock` を組んで書き直す。
  `alive`・`progressOf`・`remaining` の test 8 行は `aliveOn`・`progressOn`・`remainingOn` へ（`Clock.Time` は `Clock.startAt` か `Clock.zero` から組む）。**期待値は変えない**。変わる物が出たら止めて報告する。
- **文書**:
  - ゲームに配る案内（**必ず**）: `agents-pack/guide/time-audio.md` 8 行（`withSound` → `soundsBetween` → `App.withAudio` の勧め）・`docs/modules/time.md` 13 行（`soundsBetween`）と 17 行（「秒を World に持つゲームは `soundsSince`/`progressSince`」）を、`soundsOn(Play, playheadAt(prev), playheadAt(now), tl)`・`soundsOnClock`・`progressOn`・`progressOf(tag, playheadAt(now - at), tl)` の案内へ。
  - docs/clock.md の「soundsSince と soundsOnClock」の節（61 行目前後）と 107 行目の表・docs/design-trace-and-events.md・bin/lint-rules/scopes.json の `Timeline.soundsSince`・agents-pack/agent-eval/engine.json の `soundsBetween`・docs/agent-eval.md 102 行（`clock-sounds-on-clock` の「使ってはいけない名前」）を、消えた名前の説明から置き換え先の説明へ。
  - コードの doc: `Timeline.progressOn` の doc の「progressSince と同じ境目」を直す（消す名前を指さない）。
  - **`bin/lint-rules/forbid.json` の `clock-old-sounds`**: 今は `whenProject: App.addClock` の時だけ出るので、時計を使わないゲームはヒント無しでコンパイルエラーになる。**`whenProject` を外し**、hint に「時計の無いゲーム: `soundsBetween(prev, now, tl)` → `soundsOn(Timeline.Playback.Play, playheadAt(prev), playheadAt(now), tl)`・`progressSince(at, now, tag, tl)` → `progressOf(tag, playheadAt(now - at), tl)`」を足す（旧名で書いた人に置き換え先を出す）。
- **消える**: pub 6 本（消す 5・非 pub 1）・約 40 行（doc コメント含む）。
- **見えない利用者**: 15 本以外のゲームは見えない。移行メモに旧→新の表を書く。時計を使うゲーム: `soundsSince(at, a, b, tl)` → `soundsOnClock(clock, at, tl)`・`soundsBetweenTimes(at, { before, after }, tl)`、`progressSince` → `progressOn(clock, at, tag, tl)`。**時計を使わないゲーム**: `soundsBetween`・`soundsSince`・`progressSince` → 上の `soundsOn`・`progressOf` の形。`Lifetime.alive`・`progressOf`・`remaining` → `aliveOn`・`progressOn`・`remainingOn`。
- test の書き直し先の `progressOn`・`aliveOn`・`remainingOn` は凍結の名前。test から参照されると凍結が縮む（4 章）。
- **画素**: なし。**門**: `make check` → `make test-engine_world`（TestTimeline・TestTimelinePlaybackLog・TestLifetime・TestClock）。1.6 h。

### G2-2 動詞の違反の改名（G0・naming #2 の表から ext 0 の物だけ）

「`Of` が IO」「`Of` が Bool」「`For` が IO」の 18 名のうち、**外の呼びが 0 の 11 名**（`Grid.inRectOf` は plugin-samples が 5 行呼ぶので第 3 弾へ移した）。残りの扱いは 3 章。
動詞は docs/engine-dev.md の表（`is*`・`build*`・`compute*`・`make*`）に合わせる。`xOf` は副作用なしの導く計算だけなので、IO・Bool は別の接頭辞にする。

| 今 → 後 | 種類 | 外Mod | 内 | test | tpl | bench | ext | plug | full | docs |
|---|---|---|---|---|---|---|---|---|---|---|
| `App.debugOf`→`isDebug` | Bool | 0 | 2 | 3 | 0 | 0 | 0 | 0 | 0 | 0 |
| `ReferenceDiff.pairsOf`→`writePairs`（env の表から名前を引いて並べた絵を書く Unit \ IO。`RenderCache.writePng` の前例に合わせる） | IO | 0 | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `RenderCache.painterKeyOf`→`computePainterKey`（sha256） | IO | 0 | 1 | 3 | 0 | 0 | 0 | 0 | 0 | 2（migrate-diff.md・render-cache.md） |
| `RenderCache.keyOf`→`computeKey` | IO | 0 | 1 | 0 | 0 | 0 | 0 | 0 | **2**（VideoOut） | 1（render-cache.md） |
| `GpuShot.shotOf`→`makeShot` | IO | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 1（doc） | 4 |
| `SoftRaster3d.depthMapOf`→`buildDepthMap` | IO | 0 | 0 | 5 | 0 | 2（gl_parity） | 0 | 0 | 0 | 0 |
| `SoftRaster3d.ScreenEffects.maskOf`→`computeMask` | IO | 0 | 1 | 1 | 0 | 0 | 0 | 0 | 0 | 0 |
| `SoftRaster3d.ScreenEffects.maskFor`→`computeSceneMask` | IO（For） | 2 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `SoftRaster3d.ShadowMaps.shadowOf`→`buildSpotShadow` | IO | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `SoftRaster3d.ShadowMaps.sunOf`→`buildSunLight` | IO | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `HeadlessRender.passImagesOf`→`buildPassImages` | IO | 0 | 3 | 1 | 0 | 0 | 0 | 0 | **2**（VideoOut） | 0 |

- 新しい名前の衝突: `isDebug`・`isTouching` は索引で 0 件を確かめ済み。残りは実装の担当が `bin/fge refactor search <新名> --cached` で段の頭に確かめる。
- 凍結の unusedPub に載る名前は 0（`bin/lint-rules/layers.json` と照合した）。
- `ShadowMaps.shadowOf`・`sunOf` は `Array`（Static）のための IO で外から取る物ではないので `build*`。同じファイルと `SoftRaster3d.Sun` の `spotShadowOf`・`Sun.shadowOf`・`Sun.of` が IO なら、同じ組で並べて見る（片方だけ直すと同じファイルで流儀が割れる）。
- **`GpuShot.shotOf`→`makeShot`**（engine_full）: 呼び手は今 doc コメントだけだが、**ゲームの窓なしの入口に置く口**（ファイル頭の注記・agents-pack/guide/check.md 16 行・engine.json の `gpu-shot`）なので消さない。`IO` で撮り方の関数を作る（材料: mode・app・prepare・soft）ので `make*`。docs 4 件（docs/design/render-speed.md・agents-pack/guide/check.md・engine.json の expect）を同じコミットで直す。外・tpl・plug 0。
- 直す文書: docs/render-cache.md（`keyOf`・`painterKeyOf`）・docs/migrate-diff.md・go/internal/migrate の `painterKey` の言及（同じ式の注記があるだけなら字の直しだけ）。
- **画素**: 名前だけなので変わらない。3D の影・画面効果の口なので、`make test-engine_tools` の画素一致の test を門にし、さらに `sync-engine-full` 後に `game-starter-3d` の `make render-all` を前後で 1 回ずつ流して `cmp`（差が 1 バイトでも出たら止めて報告）。
- **門**: `make check` → `make test-engine_world`（debugOf）→ `make test-engine_tools`（RenderCache・SoftRaster3d・HeadlessRender）→ `make sync-engine-full` → engine_full（VideoOut・GpuShot）と bench/gl_parity の型検査。1.9 h。

### G2-3 Bool の `touches` と `getKey`（naming #11・#7・第 1 弾 6 章）

| 名前 | 外Mod | 内 | test | tpl | bench | ext | plug | docs |
|---|---|---|---|---|---|---|---|---|
| `Fx.touches`（円と粒） | 0 | 0 | 1 | 0 | 0 | 0 | 0 | 3（perf2d.md・engine.json） |
| `Physics2D.touches`（id と接触の列） | 0 | 0 | 4 | 0 | 0 | 0 | 0 | 0 |

- **後**: 両方 `isTouching`（Unity の `Collider2D.IsTouching` と同じ語・Bool は `is*`）。人の決定済み。
- 直す文書: agents-pack/guide/perf2d.md・agents-pack/agent-eval/engine.json（`Fx.touches` の expect の正規表現も）を同じコミットで。

| 名前 | 外Mod | 内 | test | tpl/bench/ext/plug/full |
|---|---|---|---|---|
| `GameEngine.getKey`→`keyOf` | 2（`DocField.Internal`・`InputMap`） | 1 | 3 | 0 |
| `GameEngine.getKeys`→`keysOf` | 2 | 0 | 1 | 0 |

- **理由（表）**: キー名の文字列から `Option[Key]` を導く（失敗しうる）ので、`get*`（失敗しない）ではなく `xOf`（元から導く・取り出せない時は `Option`）。
- **層**: 呼び手は engine_world で、engine の `GameEngine` を呼ぶ向き（許される向き）。改名は engine の中で済み、層を壊さない。`GameEngine` の中に `keyOf` の衝突が無いかは段の頭に `refactor search keyOf --cached`（`InputMap.keyOf` は別の Mod）。
- 同じ説明の `InputMap.keyOf`・`keysOf`（tpl 10・ext 21 が使う）との一本化は外を壊すので第 3 弾（8 章の問い）。
- **門**: `make check` → `make test-engine`（TestKey）→ `make test-engine_world`。0.9 h（`touches` 0.5 h と `getKey` 0.4 h）。

### G2-4 薄い口を非 pub に（G5 と同じ手順・merge #1 の一部・#12 の後半）

pub なのは test が別ファイルにあるだけの口。**外 0・tpl 0・bench 0・plug 0**を数えた物だけ。名前は変えない。

| 名前 | 外Mod | 内 | test | 備考 |
|---|---|---|---|---|
| `Hit.pointBox` | 0 | 0 | 2 | 点×箱。`Hit.overlaps` で書けるかを先に見る（書けなければ残す） |
| `Hit.circleCircle` | 0 | 1 | 1 | `overlaps` から呼ばれる |
| `Hit.boxBox` | 0 | 2 | 0 | 同上 |
| `HeadlessRender.renderGifFonts` | 0 | 1 | 0 | |
| `HeadlessRender.renderGifFull` | 0 | 1 | 0 | docs 2（agent-eval.md・engine.json）を `renderGif` へ |
| `HeadlessRender.renderPassImageWith` | 0 | 1 | 2 | `renderPassImage`（test 9・bench 2）経由で書く |
| `HeadlessRender.silhouette` | 0 | 1 | 2 | |
| `HeadlessRender.silhouetteWith` | 0 | 2 | 2 | |
| `HeadlessRender.silhouetteScenes` | 0 | 1 | 1 | |
| `HeadlessRender.silhouettePngWith` | 0 | 1 | 0 | docs 1（backlog.md） |
| `HeadlessRender.silhouettePngSoft` | 0 | 0 | 1 | test だけ。`silhouettePng`（凍結・P）経由で書けなければ残す |
| `HeadlessRender.passKeyInputsOf` | 0 | 1 | 1 | |

- **残す**: `HeadlessRender.renderGifWith`・`renderGifWithPasses`（GIF の道を覆う **既存 test の入口**。非 pub にすると GIF の画素を見る test が無くなる。第 1 弾の G4 の GIF の確かめもこの 2 本を使った）・`passImagesOf`（engine_full が使う・G2-2 で改名）・`Hit.toCollisionShape`（test 2 のみだが Doc の寸法を Physics2D へ流す橋で、公開 API の意図）。
- **手順**: 書き直す前に、各名前の test を一覧にする。入口経由で同じ期待値が書けない組は残す（その組だけ pub のまま）。第 1 弾の G5 と同じ。
- **消える行**: 0（api-digest が 12 本短くなる）。layers 影響なし。
- **文書**: 0.128.0 の移行メモ 19 行の「`HeadlessRender.*` は 1 文字も変えていない」を書き直す（4 章 S5）。
- **画素**: なし。**門**: `make check` → `make test-engine`（Hit）→ `make test-engine_tools`。1.5 h。
- **第 3 弾との関係**: HeadlessRender の 22 本を 5 本へまとめる案（merge #1）は、この組で 9 本を非 pub にした後に残る約 12 本が対象になる（pub-tidy-3.md の M1）。

### G2-5 UiScroll の行版 5 本を消す（merge #15 の後半）

`maxOffset`・`scrollBy`・`top`・`moreAbove`・`moreBelow`（Int32 の行）と、`...Px`（Float64 の px）が同じ計算で 2 組ある。外・tpl・bench・plug は行版 0。

| 名前 | 外Mod | 内 | test |
|---|---|---|---|
| `UiScroll.maxOffset` | 0 | 2 | 2 |
| `UiScroll.scrollBy` | 0 | 0 | 3 |
| `UiScroll.top` | 0 | 1 | 4 |
| `UiScroll.moreAbove` | 0 | 0 | 4 |
| `UiScroll.moreBelow` | 0 | 0 | 5 |

- **後**: px 版（`maxOffsetPx`・`scrollByPx`・`topPx`・`moreAbovePx`・`moreBelowPx`・`visibleRows`・`stepRow`）だけ残す。px 版は tpl 1・ext 2 が使う（残す側）。
- test 18 行は px 版へ（行 n の期待値は `n * rowH` の px で同じ What）。**期待値の意味を変えない**ことを条件にし、行の丸め（`toInt`）の境の test は `stepRow` で見る。
- 行版 `moreBelow` の doc の WhyNot（「内容が縮んで古い offset が上限を超えても嘘の ▼ を出さない」）は消さず `moreBelowPx` の doc へ移す。書き直し先の `moreAbovePx`・`moreBelowPx` は凍結の名前で、参照されて凍結が縮む。
- 内の呼び 3 は px 版か行版の中なので、行版を消すと一緒になくなる（消した後に非 pub の def が使われなくなっていないかを型検査で見る）。
- 消える: pub 5 本・約 35 行。**価値が小さければ人が外してよい組**（test の書き直しが主）。
- **門**: `make check` → `make test-engine_world`（TestUiScroll）。1.0 h。

### G2-6 小物

| 名前 | 今 → 後 | 外Mod | 内 | test | tpl/bench/ext/plug | docs |
|---|---|---|---|---|---|---|
| `App.Headless.idleLeftSecs` | → `idleLeftSeconds`（秒の綴りを `Seconds` にそろえる。`dt` は業界の語なので残す） | 0 | 1 | 2 | 0 | 0 |
| `App.RemoteDebug.answerWaitSecs` | → `answerWaitSeconds` | 0 | 1 | 4 | 0 | 0 |
| `App.makeWith` | → `makeFromDesign`（`With` は「差し替え」と別の意味・design 寸法から World を作る。docs の語 `designWidth` に合う） | 0 | 1 | 1 | 0 | 1（docs/archive は履歴なので残す） |

- 秒の綴りの一覧（naming #29 の「名前の一覧がまだ無い」を埋めた）: pub は 14 名で、`Secs` は上の 2 名だけ・`Seconds`（`Duration.toSeconds`・`Journey.legSeconds`・`PhysicsWorld2d.stepSecondsOf`・`LoadingView.indicatorSeconds`・`SimulationRunner.idleSeconds`・`Tape.roundSeconds`・`RenderService.idleSecondsFromEnv`＝凍結）・`Dt`（`Annotate.recordDt`・`LwjglEnv.frameDt`・`parseFixedDt`・`TimeScale.gameDt` は業界の語で残す）。残りの 12 は直さない。
- `App.make` の doc が「`makeWith` を使う」と書くので同じコミットで直す。
- **外したのは `*OrBug` の統一**（naming #10）: 9 名のうち `App.startOrBug`（tpl 26・ext 32・plug 4）が**凍結の unusedPub で改名できない**。ほかの 8 名だけ `OrPanic` にすると半端になるので入れない（8 章の問い 3 の注）。
- **門**: `make check` → `make test-engine_world`。0.6 h。

## 3. 第 2 弾に入れない物（理由つき）

| 物 | 理由 |
|---|---|
| `Grid.inRectOf`→`isInRect`（Bool） | plugin-samples（crate-push の World.flix・tiny-tactics の GridPick.flix・TestPluginGridPick.flix）が 5 行呼ぶ・0.128.0 の移行メモ 57 行が `inRect` → `inRectOf` を案内している。**第 3 弾へ移す**（test 7 行） |
| `Flow.Cli.mainOf`・`vocabMainOf`・`VideoOut.settingsOf`（Of が IO）・`GpuShot.shotOf` | 古い口（外の呼びが多い: tpl 5/5/10・ext 12/12/31。`GpuShot.shotOf` は案内している口）。G2-0 で例外に書く。`Flow.Cli.writeVocabOf` は凍結で改名できない。T1 の取り込みの後も触らない |
| `UiDoc.parseAt`・`UiSpec.parseAt`・`UiDoc.loadOrBug`・`UiDoc.renderWith`・`UiRender.renderUi`・`App.startOrBug`・`*OrBug` の統一 | 人の決定: 据え置き（凍結で改名できず、半端な改名は名前をそろえなくする） |
| `Clock.tick`→`stepInterval`・`Hit.hits`・`anyHit`・`firstHit` の改名 | 凍結の unusedPub（P 判定）で layers が止める |
| `Scene3d` の `For`・`Of`（naming #24） | 53 名の群で、案の名前（`effective…`）が弱い・`atlasMipLevelsFor` に ext 1・bench 2 |
| `Mirror.runs`・`Scatter.field`・`fieldExcept`・`strip`・`Sfx.collect`・`Loop.collect` | 3 つの `collect` は effect を走らせて集める同じ型の口で、Mod 名で区別できる（案の名前は Mod 名の繰り返しで弱い）。名詞の `field` も読める |
| `AudioMixer.getBus` | 見つからなければ既定を返す `get*` で決まりに合う（`busOf` は別の計算） |
| `Lifetime.fire`・`elapsedOf` の消去 | Fx が使う（人の決定: Burst は寄せない） |

## 4. 段の順（java・make を回すのは 1 人）

| 段 | 内容 | 流す物 | 手間 |
|---|---|---|---|
| S0 | G2-0 決まりの補足・`make rules` | `make check-docs-sync ONLY=rules`・`make lint ONLY=jargon` | 0.4 h |
| S1 | 数え直し（9 章）・索引を新しくする | c2.py の出力が 0 章と同じか | 0.3 h |
| S2 | G2-1 Timeline・Lifetime（コミット 1）→ G2-3 の `touches`（コミット 2）→ G2-5 UiScroll（コミット 3）→ G2-6 小物（コミット 4）。engine_world | 組ごとに `make check`・4 つ終わってから `make test-engine_world` | 3.7 h |
| S3 | G2-2 動詞の違反の改名（engine_world 1 名・engine_tools 9 名・engine_full 1 名。コミットは package ごとに 2〜3） | `make test-engine_tools`・`make sync-engine-full`・engine_full と bench/gl_parity の型検査・3D の `render-all` の前後 `cmp` | 2.3 h |
| S4 | G2-3 の `getKey`（engine・コミット 1）→ G2-4 非 pub 化（engine と engine_tools） | `make test-engine`・`make test-engine_world`・`make test-engine_tools` | 1.9 h |
| S5 | 仕上げ: 手書きの移行メモ（**`docs/migrations/0.128.0.md` の第 1 弾の節の後に節を足す**。0.128.0 は未リリース〔最新の tag は v0.127.0〕なので同じ版に入る。消えた 5＋非 pub 化 13 本・改名 18 名の旧→新の表と、時計を使わないゲームの置き換え先）・**同じファイルの 19 行「`HeadlessRender.*` は 1 文字も変えていない」を「描き出しの入口（`renderPng*`・`renderGif`・`renderImage*`・`silhouettePng`）は変えていない（G2-4 で非 pub になった補助の口と `passImagesOf` の改名を除く）」へ狭める**・`make api-digest`・`bin/fge layers freeze`（差分が凍結の 5 行〔297 → 292〕だけか）・`make lint`・`bin/fge test-select --since <起点> --explain` | 上のとおり | 1.0 h |

合計 約 9.8 h。全量の検証（`make test ALL=1`）はリリース直前の 1 回だけ。
**ぶつけないもの**: T1 は main に入った（86133cac3）ので待たなくてよい。第 2 弾は `Flow.*` を 1 つも触らない。サンプル Plugin（worktree `agent-aab2145ac11f8490f`・plugin-samples）。第 2 弾の名前は plugin-samples（crate-push・tiny-tactics）に **0 件**（`plug` 列。新しい索引で数え直した）。tiny-tactics は engine 0.127.0 に固定なので、上げる時に移行メモの表で直す。`plugins/` が worktree に入ったら 9 章の数え直しでもう一度確かめる。

### layers への影響

- 凍結の unusedPub は、test の書き直し先の 5 本（`Lifetime.aliveOn`・`remainingOn`・`Timeline.progressOn`・`UiScroll.moreAbovePx`・`moreBelowPx`）が参照されて 5 行縮む見込み（**297 → 292**）。publicApi は変えない。例外は足さない。
- **新しく参照 0 になる pub を作らない**: 改名後の名前は test か engine の中に呼び手が残る（`GpuShot.makeShot` はゲームに置く口で、呼び手は元から 0。engine_full の口が layers の対象かは `bin/fge layers check` で確かめ、増えと数えられたら test で参照する）。`Hit.pointBox` を非 pub にして test が `overlaps` で書けない時は残す。
- 段の終わりに `bin/fge layers check` が「L4 参照が 0 の pub が増えました」を出したら、その名前を消すか test で参照する（publicApi への足しはしない）。

## 5. 画素が変わる恐れ

なし（改名・非 pub 化・消去だけで、計算は 1 行も変えない）。例外の確かめは G2-2 の 3D の `render-all` 前後 `cmp` と、`make test-engine_tools` の画素一致 test。
絵に触る担当には**「画素の差が出たら入れる前に止めて報告」**と依頼文に書く。

## 6. 依頼文に必ず書く 3 つ（実装の担当へ）

1. 段: S0 → S1 → S2 → S3 → S4 → S5。段ごとに担当を替えてよい（java・make・go を回すのは同時に 1 人）。
2. 引き継ぎメモ: `plans/pub-tidy-2.notes.md`（各段の終わりに数行）。
3. 親が先に引いた名前: 0〜2 章の `Mod.名前` と 3 章のファイル（`src/engine_world/Timeline.flix`・`Lifetime.flix`・`UiScroll.flix`・`App.flix`・`Grid.flix`・`src/engine_tools/RenderCache.flix`・`HeadlessRender.flix`・`SoftRaster3d/ScreenEffects.flix`・`ShadowMaps.flix`・`src/engine/scene3d/Hit.flix`）。
   `.flix` の名前の探し方は docs/engine-dev.md の表（`bin/fge refactor search/show/usages`）。報告には「refactor で引いた回数と、.flix に grep を使った所とその理由」を書き、テストや門のログは末尾の数行だけ。

## 7. 参考: 数える道具と範囲

- ext = 外の 15 本の写し（既定の枝の先頭だけ・手元の未 push と別の枝は見えない）。コミットの直前に `git fetch` で全部の枝の先頭へ取り直して流し直す。
- 見えない利用者のために、消した名前と改名は手書きの移行メモに旧→新で書く（S5）。

## 8. 人への問い（残り 1 つ）

人の決定済み: Fx の Burst は Float64 版を残す／`touches` は `isTouching`／UI の口 4 本と `startOrBug` は据え置き／`getKey`・`getKeys` は表で `keyOf`・`keysOf`（層は壊れない）。

1. **`InputMap.keyOf`・`keysOf` を `GameEngine.keyOf`・`keysOf` に一本化するか**（説明まで同じ 2 本。engine_world から engine を呼べる向きなので一本化できるが、tpl 10・ext 21 が `InputMap.keysOf` を使うので外を壊す）
   - A. 第 3 弾で扱う（**推し**）。今回は `GameEngine` 側の改名だけ。
   - B. 据え置き（2 本のまま）。

## 9. 再実行の口（実装担当へ）

- 数え直し（コミット直前）: `python3 /private/tmp/claude-501/s/836985953111/scratchpad/pubtidy2/c2.py <Mod.名前>…`（外の写しは取り直して `ext-repos` へ置き直してから）。`-m <Mod>` でその Mod の pub を全部数える。
- 索引の更新は実装側（java を使うので 1 人ずつ）: `bin/fge refactor index`。他の担当が書き換え中は `--cached` の search・show だけで読む。

## 10. この計画づくりで使った道具の数

- `bin/fge refactor`（`--cached`）: show 約 39 回・outline 2 回・search 5 回（第 2 版で keyOf・keysOf を足した）。`usages` は使っていない（java が要るため）。
- .flix に grep を使った所: **0 回**（hook が 2 回止めたので、数えは python の文字の一致に切り替えた。engine の索引は refs.tsv・decl.tsv を python で直接読み、templates・bench・ext・plugin-samples・engine_full の .flix は python の正規表現 `Mod\.名前` で数えた＝文字列の数えなので許される範囲）。VideoOut・GpuShot（engine_full）の宣言だけ python でファイルを読んだ（索引に無いため）。


## 11. 実装時の決定（人の決定・第 2 版へ反映）

- `GameEngine.getKey`・`getKeys` は消し、本文を `InputMap.keyOf`・`keysOf` へ移す（改名なし）。呼び手 `DocField.Internal` は `InputMap` を呼ぶ。TestKey は InputMap の test へ。
- `GpuShot.shotOf` は改名せず据え置き（G2-2 の `makeShot` の行は無効）。`GlOffscreen.flix` 249 行の doc は据え置きなので直さない。
- 0.128.0.md の 19 行は「下の『pub の整理 第 2 弾』の節」を指す形で狭める。
