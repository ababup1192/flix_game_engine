# pub-tidy-1 第 2 レビュー

読むだけ（コードは直していない・java / make / flix / go は回していない）。見た物: 計画の第 2 版・第 1 レビュー・notes・layers.json と go/internal/layers/check.go（publicApi の当て方）・mk/game.mk と templates の Makefile・docs と agents-pack の言及（grep は .md・.json・Makefile だけ）。
.flix は `bin/fge refactor … --cached`（show 31・search 5・outline 5）と refs.tsv の awk で引いた。engine の .flix への grep は 0。

## 点数: 84 / 100（第 1 版 72）

| 物差し | 点 | 一言 |
|---|---|---|
| 8 点と人の決定の反映 | 18 / 20 | 8 点のうち 7 点は直った。5（画素）は sync の 2 回は入ったが、VideoOut と GIF の撮り方がまだ当たっていない |
| 決まり（G0）と改名の筋 | 15 / 20 | 31 名の大半は動詞の表に合う。`makeViewTransform` が G0 の自分の文と食い違う・`pingPong` が Curve の今の WhyNot と食い違う |
| 段・テスト・画素の具体さ | 15 / 20 | 段とコミットの切り方は 1 人で回せる。G1 は止まる所が前から分かっているのに「止めて聞く」にしている。G4 の覆う道が表になっていない |
| 文書の洗い出し | 7 / 10 | G4 の言及が 3 ファイル漏れ。G6c の perf2d.md は据え置きで直す物が無くなった |
| 人への問い | 9 / 10 | 問い 1 は人が決める物。問い 2 は人の決定 ② でレビューに任された物 |
| 外を壊さない確かめ | 20 / 20 | 1 章は第 1 レビューの指摘（既定の枝だけ・選び方・fetch し直し・手書きの移行メモ）が全部入った |

## 1. 必ず直す 8 点の確かめ

| # | 中身 | 判定 | 見た所 |
|---|---|---|---|
| 1 | G2 を人の決定 ③ に合わせる | 直った | G2 は layers.json の 2 行の移動だけ・slotPath の test なし・299→297・publicApi 11→13。publicApi は `sym == k` でも当たる（check.go `isPublicAPI`・check_test.go が `Scene3d.orphan` で通している）ので、`SaveManager.read` の def 単位の鍵で効く |
| 2 | G6e は `key`→`toKey` だけ | 直った | `key(m: Mode): String` は型を変えるので `to*` に合う |
| 3 | G6h を StateHash 4 本と physics.md まで | 直った | StateHash の pub は `start`・`mixInt64`・`mixInt32`・`mixBool`・`mixFloat64`・`toInt64` で、mix 4 本とも入った。physics.md 28 行目も入った。ContentHash の mix 系も 5 本で漏れなし |
| 4 | `touches` を Bool の決まりに合わせるか据え置く | 直った（据え置き） | ただし G6c の文書の欄に agents-pack の perf2d.md が残っている。perf2d.md が名指すのは `Fx.touches` と `Fx.particlesOfAll` だけで、どちらも変わらない。直すのは engine.json（`Fx.burst`・`Fx.drawAll`）だけ |
| 5 | G4 の画素の比べ方 | **一部** | sync-engine-full の前後 2 回と版の記録は入った。下の「必ず直す 1」 |
| 6 | G5 の入口の引数の順 | 直った | `checkOverlap`・`resolveOverlap` とも `(posA, shapeA, posB, shapeB)`。`Vec2.neg` の組の注意も入った |
| 7 | 手書きの移行メモ | 直った | S7 に旧→新の表を書く段がある |
| 8 | G4 の型を足す件を問いへ | 直った | 問い 1・S3 は相談が通ってから |

人の決定 3 つも 0 章・3 章・6 章・7 章に入っている。

## 2. 改名 31 名と動詞の表・G0

合う（そのままでよい）: `innerJoin2`・`innerJoin2List`・`updateJoined2`・`toIdSet`（List から Set を作り直す）・`triangleWave`・`repeat`・`piecewiseLinear`（中は線形補間）・`makeBurst`（部品から Burst を組む）・`removeExpired`・ShaderEval の `3d`（`ShaderGen.compile3d` とそろう）・`toKey`・`sampleAt`（At の行に合う）・`legSeconds`・`makeStamp`・`distance`・`angleTo`（Godot の `angle_to`）・`combine*` 9 本（Boost の `hash_combine`・.NET の `HashCode.Combine`）。flix-reserved.json に当たる名前は無い。

合わない 2 名:

- **`Camera.getViewTransform`→`makeViewTransform`**: G0 の `xOf` の行は「`get*` は欄や Map を引くだけの物で、導く計算があるなら `xOf`」と書く。`getViewTransform(camera, center, viewport)` は camera の zoom から変換を導く純関数なので、G0 の文どおりなら `viewTransformOf`。同じ弾で足す決まりと食い違う。
  元は G0 が `make*` と `xOf` の境を書いていないこと（「作るのは `make*`」だけ）。1 句足す: 「`make*` は渡した部品から新しい値を組み立てる（引数が材料）。`xOf` は渡した 1 つの元から値を読む・導く（引数が元）」。これで `makeBurst`・`makeStamp` は `make*`、`getViewTransform` は `viewTransformOf` に分かれる。
- **`Curve.tri`→`pingPong`**: `Curve.triWave` の doc に「Unity/Godot の PingPong（値域 0〜length）とは値域が違うので、混同を避けるため triWave という別名にしている」という WhyNot がある。`tri(period, t)` も値域 [0, 1]・1 つ目の引数は周期（PingPong の length は半周期）で、Unity の `PingPong(t, length)` とは引数の意味も順も違う。「Unity の語」を理由に付けると、その WhyNot が止めようとした取り違えを起こす。
  案: 同じ Mod の前例 `arch01` に合わせて `triangle01`（`triangleWave` と並ぶ）。`triWave` の doc の WhyNot も新しい名前に合わせて書き直す（計画に無い）。

直すと良い（決め手は弱い）:

- `Fx.drawAll`→`itemsOfAll`: 1 本版が `sampleAt`・粒が `particlesAt`/`particlesOfAll` なので、`sampleAllAt` か `placedItemsOfAll` の方が何を返すか読める（`items` だけだと型が見えない）。
- `Calendar.at`→`makeStamp` は `make*` に合うが、G0 の At の行（「その点へ置いた物」）の `stampAt` でも通る。どちらでもよい。

## 3. 段・テスト・画素

- **G1 の test**: 止まる所が前から分かる。TestTimelinePlaybackLog の 2 本は list の形そのものの test で、`resumeOn` では書けない。
  - `testAResumeTimeBeforeTheWaitIsNotCounted` は `List#{1.0}` を手で書いて早押しを入れる。
  - `testTheResumeListContinuesFromTheWait` は `playheadOf`＋`resume` の組で、同じ振る舞いを PlaybackLog 側の `testResumeBeforeTheWaitIsNotCounted`（71 行）・`testResumeAfterASeekContinuesFromTheWait` が既に見ている。
  2 本は消す口と一緒に**消す**と計画で決めておく（What が消える口の約束なので）。書き直すのは TestTimeline の `playTalk`・`testTalkClockResumesFromPress`・`testClipAfterWaitStaysBeforeWhileWaiting` の 7 行だけ。`playTalk` は待ち以外の押しを `resume` も `resumeOn` も捨てるので、期待値は変わらないはず。test の行数（10）も直す。
- **G4 の画素**: 下の必ず直す 1。
- **G4 の文書**: 計画の一覧に無い言及が 3 つある（.md の grep）。
  - `docs/modules/base.md` 35 行目: 「SoftRaster.freshTextureCache + renderToImageCached」を勧めている。ゲームを作る人が引く案内なので、消える名前を残せない。
  - `docs/design/render-speed.md` 451 行目: `renderToImageCached` の名指し。
  - `docs/pxsprite-timeline-promotion.md` 144 行目: `renderWithSurfaces` の名指し。
  後ろの 2 本は設計の記録なので、直すか「履歴なので残す」かを計画に書く（`lint-doc-refs` が素の名前を拾わないなら、落ちないまま古くなる）。
- S2・S5 の組ごとのコミット・`refactor usages` から直す場所を取る話・`layers freeze` の差分を見る話は良い。

## 4. 人への問い

- 問い 1（`RasterExtras` を足す相談）は AGENTS の「engine を拡張するときは実施前に相談」に当たる。人が決める物。推しも付いている。
- 問い 2（G6h を入れるか）は人の決定 ②「G6 はレビューで合うと認められた群だけ」でレビューに任された物。第 1 レビューは「範囲を直せば可」、第 2 版で範囲は直った（4 本＋physics.md）ので、このレビューで**入れる**と判定する。問いから外して 1 つにする。

## 必ず直す点

1. **G4 の画素で覆う道を表にし、VideoOut と GIF の撮り方を当てる**。
   - sound-novel-starter の `make render-all` は `fge render --all`（HeadlessRender）で、FlowVideo・VideoOut を通らない。VideoOut を通すのは `make flow-video NAME=<flow>`（コマは `debug/video/<名前>/`）。短い flow を 1 本（例 `tape`）決め、その**コマの PNG を前後で `cmp`**（mp4 は比べない）。
   - GIF は「既存テストか手本を 1 本」では担当が選べない。GIF の道に呼び手があるのは test だけ（`TestHeadlessRenderImages.testRenderGifWithWritesGifAndFrames` が `renderGifWith`・`TestRenderPasses.testRenderGifWithPassesRendersPassPerFrame` が `renderGifWithPasses`→`renderGifFull`）。どちらを流し、書き出した GIF とコマの置き場をどこから写して比べるかを書く。`renderGifFonts`（`renderGif` から）を覆う物が無いなら、無いと書く。
   - 消える 8 本＋残る 2 本ごとに「どの撮りで覆うか」を 1 表にする。「game-starter の render-all は字の縁の表の道を通らない」は、`RenderCache.writePng`・`writePlainPngPassed`・`HeadlessRender.renderImageFull` が `renderToImageCachedAntialias` を呼ぶ（refs.tsv）ので確かでない。表を作る時に確かめ直す。
2. **G1 の list の形の test 2 本は消すと決める**（上の 3）。止めて聞く条件は、TestTimeline の 3 本で期待値が変わった時だけにする。
3. **`Camera.getViewTransform` の新しい名前を `viewTransformOf` にし、G0 に `make*` と `xOf` の境の 1 句を足す**。
4. **`Curve.tri` の新しい名前を `pingPong` から外す**（案 `triangle01`）。`triWave` の doc の WhyNot を新しい名前に合わせて直すことを G6b に書く。
5. **文書の一覧を直す**: G4 に `docs/modules/base.md`（必ず直す）・`docs/design/render-speed.md`・`docs/pxsprite-timeline-promotion.md`（直すか残すかを書く）を足す。G6c から perf2d.md を外す。

## 直すと良い点

- 問い 2 を外して問いを 1 つにする（このレビューで G6h は入れると判定）。
- 名前に旧名を持つ test（`testEvalCompiled3*`・`testEvalMaterial3*` など）を改名と同じコミットでそろえるかを決める。
- `Fx.drawAll` は `sampleAllAt` か `placedItemsOfAll`。
- 0 章の G1 の test 行（10）・見積もりを、2 本を消す形で引き直す。
