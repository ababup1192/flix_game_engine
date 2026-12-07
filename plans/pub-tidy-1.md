# pub の整理 第 1 弾（外のゲームを壊さない物だけ）

計画のみ。コードは直していない。材料は pub-review-merge.md・pub-review-naming.md・pub-review.notes.md・unused-pub-triage.md。
auto は参考で、第 1 弾には入れない。

## 0. 結論（第 2 版）

第 2 版で入れた物: 人の決定 3 つ（Clock.Time 版を本線・G5 を入れる・G6 は決まりに合う群だけ・SaveManager.read/write を残す）と、第 1 レビュー（72 点）の必ず直す 8 点。
直した所は 2〜9 章に入れてある（G2 は書き直し・G6e は `key` だけ・G6h は 9 名・G6c の `touches` は据え置き・G4 は画素の比べ方と型の相談・G5 は引数の順・S7 は手書きの移行メモ）。

| 区分 | 中身 | 数 |
|---|---|---|
| 第 1 弾に残った組 | G0 動詞の決まり（文書）・G1 Timeline の薄い 3 本・G2 SaveManager の 2 本を publicApi へ移す（消さない）・G3 Grid のタプル版・G4 SoftRaster・G5 CollisionShape2D の組ごとの口・G6 改名 8 群（G6e は `key` のみ） | 7 組 |
| 消える pub | Timeline 3・Grid 4・SoftRaster 8 = 15 本。足す物 2（RasterExtras・noExtras）なので正味 −13 | 15 本消す |
| pub を外す（非 pub 化） | CollisionShape2D の check*・resolve* | 20 本 |
| 改名 | Query 4・Curve 4・Fx 3・ShaderEval 4（非 pub 1 本も）・ViewProjection 1・Journey/Calendar/Persp 4・Camera/Transform 2・ContentHash 5・StateHash 4（数は変わらない） | 31 名 |
| 行 | 消える本文と doc コメント 約 95 行・足す行 約 20（RasterExtras 周り）・正味 約 −75 行。直す呼び手は engine 内 約 70 行・test 約 205 行（G5 の 49 行を含む）・bench 2 行・文書 約 12 行＋手書きの移行メモ 1 本 | |
| layers | 凍結の unusedPub 299 → 297（`SaveManager.read/write` が publicApi 側へ移る）・publicApi 11 → 13。例外は足さない | |
| 外のゲームの呼び手 | **全部 0**（15 本の写し・templates・bench を取り込みの形まで確かめ直した） | 0 |
| 見積もり | 約 11.8 h（G6h を外すと 10.8 h・G5 も外すと 9.3 h）。決まり（G0）だけなら 0.6 h | |

第 2 弾へ回す物は 6 章。人への問いは 7 章（2 つ・推し付き）。

## 1. 外のゲームの呼び手の確かめ直し

### 方法

- 外の 15 本は今 /Users/abab/Desktop に無い。**前の担当が今朝 07:15 に写した物**（`/private/tmp/claude-501/s/836985953111/scratchpad/ext-repos`・.flix 707 本・lib/ と build/ は除く）を使った。
  15 本以外のゲームは見えない。写しは 15 本とも origin の clone で、**見えているのは既定の枝の先頭だけ**（手元の未 push・別の枝は見えない）。
  15 本の選び方は `fge-repos.txt` の一覧に従った（出どころは実装の前に確かめる）。
  コミットの直前に、写しを `git fetch` で全部の枝の先頭まで取り直して同じ数え方をもう一度流す（9 章に口）。
  見えない利用者のために、改名と削除は手書きの移行メモを書く（S7）。
- `use` の取り込みを全部拾った（15 本・templates・bench・engine_full/src/full・engine_web の全 .flix）。
  fge の**関数**を素の名前で取り込む形（`use fge::Mod.名前`・`use fge::Mod.{名前}`）は **0 件**。
  あるのは型の取り込み（`use fge::ShaderDoc.{Field, Out, …}`・`use fge::GameEngine.Key`）と、ゲーム自前の Mod、
  bench の `Render3d.WebGpuRenderer.Internal.Encode.encodeScene` だけだった。
  `use fge::{Timeline, Grid, …}` は **Mod を取り込む形**で、呼びは `Timeline.名前` と書くしかない。
  だから `Mod.名前` の字の一致で漏れない（前の担当の数え方で足りていた）。取り込みの形の呼びが 0 件だったことを、この章で確かめた。
- engine 内は `build/refactor/spans-resolved.refs.tsv` の def-use を awk と python で数えた（同じ Mod の中の呼びは「内」・ほかの Mod は「外」）。
  `.md`・`.json`（docs・agents-pack・bin/lint-rules）の言及も数えた（docs/migrations と docs/api-digest は履歴・生成物なので除く）。

### 結果（engine外 / engine内 / test / templates / bench / 外の 15 本 / 文書）

| 組 | 名前 | engine外 | 内 | test | tpl | bench | 外 | 文書 |
|---|---|---|---|---|---|---|---|---|
| G1 | Timeline.playheadOf | 0 | 0 | 6 | 0 | 0 | 0 | 0 |
| G1 | Timeline.isWaiting | 0 | 1（resume） | 1 | 0 | 0 | 0 | 0 |
| G1 | Timeline.resume | 0 | 0 | 3 | 0 | 0 | 0 | 0 |
| G2 | SaveManager.write / read（残す・publicApi へ移す） | 0 | 0 | 0 | 0 | 0 | 0 | layers.json（凍結）のみ |
| G3 | Grid.cellCenter / cellOf / neighbor / inRect | 0 / 0 / 1 / 0（GridSearch） | 1 / 1 / 1 / 1 | 2 / 1 / 3 / 6 | 0 | 0 | 0 | 0 |
| G4 | SoftRaster.renderWithSurfaces | 1 | 0 | 0 | 0 | 0 | 0 | 0 |
| G4 | SoftRaster.renderFull | 0 | 0 | 1 | 0 | 0 | 0 | 2 |
| G4 | SoftRaster.renderToImageWith / Fonts / Logged | 0 | 1 / 1 / 1 | 0 | 0 | 0 | 0 | 1（loop-gif.md） |
| G4 | SoftRaster.renderToImageFull | 0 | 1 | 18 | 0 | 1（webgpu_v2/BakedCases） | 0 | 0 |
| G4 | SoftRaster.renderToImageCached | 2（HeadlessRender）+ engine_full 1（VideoOut） | 0 | 5 | 0 | 0 | 0 | 3 |
| G4 | SoftRaster.renderToImageCachedAntialias | 4（HeadlessRender 2・RenderCache 2） | 0 | 0 | 0 | 0 | 0 | 0 |
| G5 | CollisionShape2D の check 10 本・resolve 10 本 | 0 | 自分の中だけ | check 33・resolve 16 | 0 | 0 | 0 | 0 |
| G6 | 31 名（表は 4 章） | 4 章 | | | 0 | ShaderEval.evalMaterial3Mip の 1（コメント 1 行） | 0 | 4 章 |

- **前の担当の数と違う所**: merge #5 の「`soundsOnClock`・`progressOn` などを消す」は呼び手 0 は合っているが、**向きが逆**（6 章）。
  人の決定で Clock.Time 版を本線にするので、Float64 版は第 2 弾で旧名扱いにする。
- ひとつも外の呼びが見つからなかったので、第 2 弾へ回す物は「呼びが見つかった物」ではなく、**判断が要る物・向きが合わない物・改名が layers に止められる物**。

## 2. 決まり（G0）: 動詞の表へ接尾辞を 5 行足す

docs/engine-dev.md の「名前の付け方」2 の表へ足す（既存の `to*`/`as*` の行の下）。pub def 2635 本（docs/api-digest）の名前を、戻りの型と effect で数えて多数派を決まりにした。

| 接尾辞 | 意味（多数派・今の使われ方） | 数 |
|---|---|---|
| `xOf(元…)` | 渡した元から x を取り出す・求める（引数から導く純関数）。副作用なしで安い。取り出せない時は `Option`。`get*` は欄や Map を引くだけの物で、導く計算があるなら `xOf`。Bool は `is*`・外から読むのは `load*`・作るのは `make*` | 309 名のうち 294 が合う（Bool 2・IO 13 が外れる） |
| `xAt(…, 点)` | 時刻・位置・添字 1 つの点での値（`pointAt`）か、その点へ置いた物（`RawDraw.boxAt`）。ファイルを読むのは `load*` | 70 名のうち 67 が合う |
| `xOn(…, 時計か記録)` | 渡した時計（`Clock.Time`）か記録（`PlaybackLog`）の上で、同じ計算をする版。例 `Timeline.soundsOnClock`・`Lifetime.fireOn`・`Timeline.playheadOn`（記録の上で）。Clock.Time 版が本線 | 16 名のうち 11 が合う |
| `xWith(…, 追加)` | 追加の引数（palette・resolver・cache・比べ方）を足した版。無印は既定を使う。前置の `with*`（元を変えず新しい値を返す）とは別 | 40 名はほぼ合う |
| `xFor(…, 区分)` | 渡した区分（SizeClass・variant）向けに選ぶ版 | 11 名のうち 9 が合う |

文章に直す時は、行頭は動詞の表と同じ「何をするか」を平易に 1 行・例は実在する名前（`Timeline.playheadOn`・`Scene3d.directionalShadowFor`）。
本文を直したら次を流す（`CLAUDE.md` は AGENTS.md と docs を import するだけなので手では触らない）。

1. `make rules`（`docs/` の規約から `.claude/rules/` と api-digest を作り直す）
2. `make check-docs-sync ONLY=rules`
3. `make lint ONLY=jargon`（新しく書いた行の言葉の検査。Mod 名・語は業界の語だけで書く）

### 少数派の違反（第 1 弾では直さない・一覧だけ作る）

| 接尾辞 | 違反 | どう直すか | どこで直すか |
|---|---|---|---|
| Of が Bool | `App.debugOf`・`Grid.inRectOf` | `is*` | `Grid.inRectOf` は G3 の後も残す（呼び手は tpl 0・test 3・ViewProjection の test 1）。直すなら第 2 弾 |
| Of が IO | `VideoOut.settingsOf`・`HeadlessRender.passImagesOf`・`ReferenceDiff.pairsOf`・`RenderCache.painterKeyOf`・`RenderCache.keyOf`・`SoftRaster3d.depthMapOf`・`ScreenEffects.maskOf`・`ShadowMaps.shadowOf`・`ShadowMaps.sunOf`・`Flow.Cli.mainOf`・`Flow.Cli.vocabMainOf`・`Flow.Cli.writeVocabOf`・`GpuShot.shotOf` | `load*`・`compute*` | 第 2 弾（全部 engine の中の口） |
| At が読み込み | `UiDoc.parseAt`・`UiSpec.parseAt`（ファイルを読む） | `loadFrom` | `UiSpec.parseAt` は凍結の unusedPub なので改名が layers に止められる（6 章） |
| On が時計・記録でない | `Scene3d.Psx.isOn`・`CameraRig.centerOn`・`App.reloadOn`・`App.buildStartOn`・`UiStore.focusOn` | 名前の意味が自然（「〜の上へ」）なので**直さず**、決まりの例外に 1 行書く | 文書だけ |
| For が IO | `SoftRaster3d.ScreenEffects.maskFor` | `compute*` | 第 2 弾 |

## 3. 組ごと（G1〜G5）

### G1 Timeline の薄い 3 本（merge #5 の一部）

- **今**: `playheadOf(wall, resumes, tl)`・`isWaiting(wall, resumes, tl)`・`resume(wall, resumes, tl)`。
  どれも `logOfResumes`（非 pub・1 行）で List[Float64] を PlaybackLog に包んで `playheadOn`・`isWaitingOn` を呼ぶだけ。
  呼び手は **test だけ**（TestTimeline 5+2・TestTimelinePlaybackLog 1+1+1 = 10 行）。templates・bench・外 0。文書 0。
- **後**: 3 本と `logOfResumes` を消す（Flix は使われない非 pub の def を型検査で止めるので、一緒に消す）。残るのは `playheadOn`・`isWaitingOn`・`resumeOn`（外のゲームが使う本線）。
  テストは `Timeline.playbackLog()` から `resumeOn` で組んだ PlaybackLog を渡す形へ書く。
  **期待値は変えない**ことを条件にする。`playheadOf` の WhyNot は、手で書いた列に入った早押しの時刻も数えないと言っている。`resumeOn` で組むと早押しは記録自体されないので、その場合を確かめていた test は意味が変わりうる。
  1 本ずつ期待値を変えずに通るかを見て、変える必要が出たら**止めて報告**する（その test の書き直しは人に聞く）。
- **消える**: pub 3 本・非 pub 1 本・約 15 行（doc コメント含む）。直す呼び手: test 10 行。
- **流す**: `make check` → `make test-engine_world`。
- **注意**: `soundsOnClock`・`soundsBetweenTimes`・`progressOn`・`soundsSince`・`progressSince` は**消さない**（6 章）。

### G2 SaveManager の 2 本を publicApi へ移す（人の決定: 消さない）

- **今**: `SaveManager.write/read` は `Persistence.save/load` を呼ぶだけで、engine・tests・templates・bench・外に呼び手 0（凍結の unusedPub 2 本）。
  triage は P（セーブ枠の基本）。人の決定で**消さない**。
- **後**: `Persistence`・`SaveManager.slotPath`・`write/read` は全部残す。`bin/lint-rules/layers.json` で `SaveManager.read`・`SaveManager.write` を `frozen.unusedPub` から `publicApi` へ移す（理由は「セーブ枠の公開 API。docs/save-compat.md が案内する slotPath と対」の 1 行）。
  `Persistence.save/load` と `slotPath` は `write/read` が呼ぶので参照は残る。**slotPath の test は足さない**。
- **layers**: 凍結の unusedPub 299 → 297・publicApi 11 → 13。`bin/fge layers freeze` の差分がこの 2 行だけかを見る（並行の他の担当の変更が一緒に縮むことがある。数を目標にしない）。
- **消える**: pub 0・行 0。直す物: layers.json だけ。
- **第 2 弾で read/write を消す時の注意**: 参照を残すだけの test は良くない。ただ「スロット 1 の置き場は `saves/slot1.json`」は既にあるセーブを読めるかの互換の約束（docs/save-compat.md）なので、その What で書けば正しい test になる。
- **流す**: `bin/fge layers check`。

### G3 Grid のタプル版（merge #9・naming #8）

- **今**: タプル版 `cellCenter`・`cellOf`・`neighbor`・`inRect` と、Cell 版 `cellCenterOf`・`cellAt`・`neighborOf`・`inRectOf`。
  Cell 版が本線（templates は rpg-starter の `neighborOf` 10 行だけ）。タプル版の呼び手は GridSearch.neighbors の 1 行（`Grid.neighbor`）と test 12 行（TestGrid 10・TestAllocGrowth 1・TestGridSearch 1）。
- **後**: タプル版 4 本を消し、Cell 版は**名前を変えない**（`neighborOf` を rpg-starter が使っていて、触るテンプレは game-starter 2D・3D だけと決めてあるため）。
  Cell 版 4 本は `cellOf` などを呼ばない形（直に計算）にする。`GridSearch.neighbors` は `Dir4.delta` を使った 2 行へ。ファイルの先頭コメント（`cellAt / cellOf` の言及）と `Cell` の doc（「tuple 版と同じ値」）も直す。
- **消える**: pub 4 本・約 25 行。直す呼び手: engine 内 1・test 12。
- **流す**: `make check` → `make test-engine_world`（TestGrid・TestGridSearch・TestAllocGrowth・TestViewProjection）。

### G4 SoftRaster の描く口（merge #3）— 絵に触る

- **今**: `render`・`renderWithSurfaces`・`renderFull`（PNG を書く 3 本）と `renderToImage`・`renderToImageWith`・`renderToImageFonts`・`renderToImageFull`・`renderToImageLogged`・`renderToImageCached`・`renderToImageCachedAntialias`（BufferedImage を返す 7 本）。
  後ろの引数が 1 つずつ足されて別名になった形。外のゲーム 0・templates 0。
- **後**（pub 10 → 2 + 型 1 + 既定 1）:
  ```
  pub type alias RasterExtras = { surfaces = List[SurfaceCmd], fonts = Map[String, FontEntry], fontAntialias = FontAntialias,
                                  images = Map[String, PassImage], warnLog = Option[TexWarnLog], cache = Option[TextureCache] }
  pub def noExtras(): RasterExtras
  pub def renderToImage(req: RasterReq, extras: RasterExtras): BufferedImage \ IO
  pub def render(req: RasterReq, extras: RasterExtras): Unit \ IO
  ```
  呼ぶ側は `renderToImage(req, { surfaces = s, fonts = f | noExtras() })` と書く（record の更新。足りない欄は既定）。
  `render`（PNG を書く）は RenderCache を通る。`RenderCache.writePlainPngAntialias(req, surfaces, fonts, fontAntialias, images)` が既にあるので、`fontAntialias` も通す。無視する欄は `warnLog`・`cache` だけ（RenderCache が自分で持つ）で、doc に 1 行書く。
  警告の控え（今 `renderToImageFull` が毎回 `freshTexWarnLog()` を作る所）は `warnLog = None` で中で作る形にして同じ振る舞いにする。
  名前: `RasterExtras`・`noExtras`（前例は `TileLayer.noTint`）。業界の語なら `RasterOptions`・`defaultRasterOptions()` だが決め手は弱いので、前者で通す。
  **型を足すので engine 拡張の相談に当たる**（7 章の問い 1）。相談が通るまで S3 に入らない。
  `renderPass` は引数の形が違うので触らない。`freshTexWarnLog`・`freshTextureCache` は呼び手が残る（HeadlessRender・VideoOut）。
- **消える**: pub 8 本（renderWithSurfaces・renderFull・renderToImageWith・renderToImageFonts・renderToImageFull・renderToImageLogged・renderToImageCached・renderToImageCachedAntialias）・約 55 行。足す: alias と `noExtras` で約 20 行。正味 −35 行。
- **直す呼び手**: HeadlessRender 6（renderPng・renderPngWith・renderImageFull・renderGifFonts・renderGifWith・renderGifFull）・RenderCache 2・VideoOut（engine_full）1・test 28（renderToImageFull 18・Cached 5・renderToImage 4・renderFull 1）・bench 1（webgpu_v2/BakedCases）。
  文書: docs/render-cache.md（17・18・24・30・52 行目）・docs/art-ref/visual-dict/loop-gif.md（6 行目）・agents-pack/agent-eval/engine.json（`render-full-scene`・`render-cache` の 2 お題）・agents-pack/guide/check.md（`SoftRaster.renderToImage` は残るので直さない）。
- **画素の確かめ**（絵に触る担当には「差が出たら入れる前に止めて報告」と依頼文に書く）:
  1. templates は置き場（`build/fpkg-store`）の fpkg を読む。**「前」を撮る前に `make sync-engine-full`**、**「後」を撮る前にも `make sync-engine-full`** を流し、前後で fpkg の版（ハッシュ）が違うことを記録する（同じなら古い fpkg 同士の比べで緑になるので、やり直す）。
  2. 変更の前に、`templates/game-starter`・`game-starter-3d`・`sound-novel-starter` で `FGE_RENDER_CACHE=off make render-all` を流し、`build/shots/` を scratchpad へ写す（前）。
     sound-novel-starter を足すのは、FlowVideo が VideoOut（engine_full・`renderToImageCached`）を通り、game-starter の render-all は GIF・字の縁の表（`renderToImageCachedAntialias`）の道を通らないため。描き出すだけなので、触るテンプレは 2D・3D だけの決まりには当たらない（ファイルは直さない）。
  3. GIF は engine_tools の既存テスト（`renderGifFonts`・`renderGifWith`・`renderGifFull` を通る物）か loop-gif の手本を 1 本、前後で `cmp`。
  4. 変更の後に同じ物を流して `cmp -s` で 1 枚ずつ比べる。**差が 1 バイトでも出たら入れず止めて報告**（差の画素数を先に出す・目で見るのは最後）。
  5. engine_tools のテストにバイト一致の検査が既にある（TestHeadlessRenderFull の `renderFull` との一致・TestSoftRaster の texture cache・TestRenderCachePaintDigest）。
- **流す**: `make check` → `make test-engine_tools` → `make sync-engine-full` → VideoOut の型検査 → bench/webgpu_v2 の型検査 → 上の画素の確かめ。

### G5 CollisionShape2D の組ごとの口を非 pub に（merge #12 の前半）

- **今**: 入口は `checkOverlap`・`resolveOverlap`（外のゲームが `checkOverlap` を 1 行使う）。組ごとの `checkRectRect` など 10 本・`resolveRectRect` など 10 本が pub なのは、test が別ファイル（TestCollisionShape2D）にあるだけ。
  engine の中・templates・bench・外から見た呼びは 0。
- **後**: 20 本を非 pub に（`checkCapsuleSlope`・`checkCircleSlope`・`resolveCircleCircle`・`resolveCircleRect`・`resolveRectRect` は test 0 なので直すのは非 pub 化だけ）。
  test は `checkOverlap`・`resolveOverlap` 経由に書き直す（check 33 行・resolve 16 行・計 49 行）。入口の形は **`(posA, shapeA, posB, shapeB)`**（位置が先）。
  `resolveOverlap` は向きを入れ替える組（Rect と Circle など）で `Vec2.neg` を掛けるので、組ごとのテストを入口へ書く時は**組の順を元のテストと同じ**にする（逆にすると期待値の符号が変わる）。
  静的地形どうしは入口が `None` を返すので、その組に組ごとのテストがあれば入口では書けない。書き直す前に該当を一覧にして、あれば残す（その組だけ pub のまま）。
  `capsuleSegment`・`pointInPolygon` など別の用途で pub の物は触らない。
- **消える行**: 0（pub が 20 本減る・api-digest が短くなる）。layers 影響なし（参照は残る）。
- **流す**: `make check` → `make test-engine`。
- **価値が小さければ人が外してよい組**（消える行がなく、test の書き直しが主）。

## 4. 改名 G6（naming の呼び手 0 の物・決まり G0 に合う群だけ）

どれも外・templates 0（ShaderEval だけ bench にコメント 1 行）。**凍結の unusedPub に載っている名前は含めない**（6 章）。
新しい名前は同じ Mod の中に無いことを `bin/fge refactor search … --cached` で確かめた。第 1 レビューで決まりに合うと認められた群だけを残した。
置換は `Mod.名前` の字だけでは同じ Mod の中の素の名前（`Journey.legDur` を Journey の中で呼ぶ所など）を落とすので、直す場所は `bin/fge refactor usages <Mod.名前>`（または refs.tsv の行と列）から取る（engine の .flix に grep は使わない）。

| 群 | 今 → 後 | engine外 / 内 | test | 文書 |
|---|---|---|---|---|
| G6a Query | `with2`→`innerJoin2`・`with2List`→`innerJoin2List`・`updateWith2`→`updateJoined2`・`tagOf`→`toIdSet`（`tagOf` は List から Set を作り直すので `to*`） | 3 / 0 | 4 | 0 |
| G6b Curve | `tri`→`pingPong`・`triWave`→`triangleWave`・`loop`→`repeat`・`pieces`→`piecewiseLinear`（Unity の語） | 1 / 0 | 24 | 0 |
| G6c Fx | `burst`→`makeBurst`・`expire`→`removeExpired`・`drawAll`→`itemsOfAll`（`particlesOfAll` と並ぶ）。**`touches` は据え置き**（Bool なのに `is*` でないが、新しい名前が決まりに合う案が無い。`isTouching` などは第 2 弾の問い） | 0 / 0 | 19 | agents-pack（perf2d.md・engine.json の expect の正規表現も）を同じコミットで |
| G6d ShaderEval | `evalCompiled3`・`evalMaterial3`・`evalMaterial3Mip`・`evalMaterial3MipCopy` → 末尾を `3d` に。非 pub の `evalMaterial3MipWith`（中で 2 回）も `3d` にそろえる | 3 / 2 | 17 | bench のコメント 1 |
| G6e ViewProjection | **`key`→`toKey` のみ**（`quarterOf`・`firstPersonOf`・`inverseOf` は G0 の `xOf` に合うので改名しない） | 2 / 0 | 0 | 0 |
| G6f Journey ほか | `Journey.at`→`sampleAt`・`Journey.legDur`→`legSeconds`・`Calendar.at`→`makeStamp`・`Persp.dist`→`distance` | 1 / 3 | 21 | 0 |
| G6g get* | `Camera.getViewTransform`→`makeViewTransform`・`Transform.getAngleTo`→`angleTo` | 0 / 1 | 5 | 0 |
| G6h ハッシュ（最後・任意） | `ContentHash.mix`・`mixString`・`mixInt16s`・`mixInt32s`・`mixFloat64s`（5 本）と `StateHash.mixFloat64`・`mixInt64`・`mixBool`・`mixInt32`（4 本）→ 全部 `combine*`（同じ Mod で綴りが分かれないよう 9 本そろえる）。`Color.mix` の補間とは別物にする | ContentHash 外 20 内 5・StateHash 外 14 内 3 | 16 | docs/physics.md 28 行目の表（`StateHash.start`・`mixFloat64`・… の並び）を直す |

合計: 31 名（＋非 pub 1）・engine 約 70 行・test 約 106 行・bench 0・文書 約 8 行。
各群は 1 コミット。置換のあとの確かめは G6 共通で `make check` と、その群の package の `make test-<名前>`。

## 5. 段の順（java・make を回すのは 1 人）

文書だけの段を先に。実装は package ごとにまとめ、**組ごとに 1 コミット**（赤の時にどの組か分かるように）。

| 段 | 内容 | 流す物 | 手間 |
|---|---|---|---|
| S0 | G0: 動詞の表へ 5 行・`make rules`・違反一覧を plans へ（コードなし・java 不要） | `make check-docs-sync ONLY=rules`・`make lint ONLY=jargon` | 0.6 h |
| S1 | 確かめ直し（9 章）・`bin/fge refactor index` で索引を新しくする | 数が 1 章と同じか | 0.2 h |
| S2 | G1 Timeline（コミット 1）→ G2 publicApi 移動（コミット 2）→ G3 Grid（コミット 3）。engine_world。**G1 の test は期待値を変えない条件**で、変わるなら止める | 組ごとに `make check`・3 つ終わってから `make test-engine_world`・`bin/fge layers check` | 1.5 h |
| S3 | G4 SoftRaster（engine_tools・engine_full・bench・文書）。**相談が通ってから**。`make sync-engine-full` →「前」を撮る → 実装 → `make sync-engine-full` →「後」を撮る | `make test-engine_tools`・engine_full・bench の型検査・render-all と GIF の `cmp` | 3.5 h（待ち 1.2 h） |
| S4 | G5 CollisionShape2D（engine） | `make check` → `make test-engine` | 1.5 h |
| S5 | G6a〜g（engine_world 群と engine 群で 2 コミット・G6d は engine と bench/gl_parity） | `make check` → `make test-engine_world`・`make test-engine`・bench/gl_parity の型検査 | 2.5 h |
| S6 | G6h（任意） | `make test-engine`・`make test-engine_world` | 1.0 h |
| S7 | 仕上げ: **手書きの移行メモ**（`docs/migrations/<次の版>.md` の手書き側に、消した 15 本と改名 31 名の旧 → 新の表。自動の `.auto.md` は「消えた・増えた」しか出さないので、15 本以外の利用者と未 push の枝を追えるのはこれだけ）・`make api-digest`・`bin/fge layers freeze`（差分が想定の 2 行だけか）・`make lint`（doc-refs・forbid・render-lint）・`bin/fge test-select --since <起点> --explain` で流し残しの確認 | 上のとおり | 1.0 h |

- 全量の検証（`make test ALL=1`）はリリース直前の 1 回だけ（決まりのとおり）。
- docs/clock.md・docs/design-trace-and-events.md・bin/lint-rules/forbid.json の `Timeline.soundsOnClock` などの言及は触らない（消さないため）。
- `make lint` の `lint-doc-refs` は docs 内の `Mod.名前` が実在するかを見る。G4（renderToImageWith など）・G6c（`Fx.burst`・`drawAll`）・G6h（physics.md）で、消えた・変わった名前の言及が残ると落ちるので、S3・S5・S6 の中で直す。

### layers への影響（`bin/lint-rules/layers.json`）

- 凍結の unusedPub は **299 → 297**（`SaveManager.read`・`SaveManager.write` が publicApi へ移る）。publicApi は **11 → 13**（この 2 行だけ。人の決定で消さない物の置き場）。
  数は目標にしない。`bin/fge layers freeze` の差分が想定した 2 行だけかを見る（並行の他の担当の変更が一緒に縮むことがある）。
- 例外（exceptions）は足さない。Mod 名・ファイルの置き場は変えない。
- **新しく参照 0 になる pub を作らない**: 消す物の呼び先に pub が残っていないかを段ごとに見る。確かめた物は `RasterExtras`・`noExtras`（呼び手がある）・`Grid.cellCenterOf` など Cell 版（test と templates の参照が残る）。
  段の終わりに `bin/fge layers check` が「L4 参照が 0 の pub が増えました」を出したら、その名前を消すか test で参照する（publicApi への足しはしない）。
- **改名の罠**: 名前が凍結の unusedPub にある pub を改名すると、新しい名前が「増えた」と数えられて止まる。第 1 弾の改名 31 名は全部、凍結に無いことを確かめた。

## 6. 第 2 弾へ回す物と理由

| 元 | 物 | 理由 |
|---|---|---|
| merge #5 の残り・#11・naming #5・#15 | Timeline の Float64 版 `soundsBetween`・`soundsSince`・`progressSince`・Lifetime の `fire`/`alive`/`progressOf`/`remaining`（旧名扱い） | **向きは決まった（人の決定: Clock.Time 版が本線）**。docs/clock.md と lint の `clock-old-sounds` のとおり、消す・旧名にするのは Float64 側。第 2 弾の計画で外の使用を確かめてから `Clock.Time` 版（`soundsOnClock`・`soundsBetweenTimes`・`progressOn`・`fireOn` など）へ寄せる。`Lifetime.aliveOn`・`remainingOn`・`Timeline.progressOn` は凍結の unusedPub なので、改名せず Float64 版の側を消す |
| G6e の外した 3 本・G6c の `touches` | `ViewProjection.quarterOf`・`firstPersonOf`・`inverseOf`・`Fx.touches` | 前 3 本は G0 の `xOf` に合うので改名しない。`touches` は決まりに合う名前を第 2 弾で決める |
| merge #14 | Rect・Sprite・Polygon・Arc のノード系（約 56 本） | unused-pub-triage の D (A) が「型を使う物と混ざる・人の判断が要る」。`Polygon` は publicApi 登録済み。呼び手は test 約 35 行で書き直しが大きい |
| merge #12 の後半 | `Hit.hits`・`anyHit`・`firstHit` の改名と `Hit.pointBox`・`toCollisionShape` | 3 本は凍結の unusedPub で改名が layers に止められる。docs/performance.md が 1 対 N の O(N) の例に載せている（triage は P）。残り 2 本は test 2 行ずつで効き目が小さい |
| naming #7 | `GameEngine.getKey`/`getKeys` を消して `InputMap.keyOf` へ | **層の向きで通らない**。engine の `DocField` が `getKey` を呼んでいて、engine から engine_world は呼べない。`InputMap.keyOf` は呼べない層のための包み。改名するなら engine 側の名前だけ（`keyNamed` など）で、案を人と決める |
| naming #7 | `AudioMixer.getBus` | 外 14 行 |
| naming #10 | `App.startOrBug` | 外 32 行・tpl 26 行。`UiDoc.loadOrBug` は凍結で呼び手 0（消すだけなら第 2 弾で先に） |
| naming #16 | `Clock.tick`→`stepInterval` | 凍結の unusedPub・docs 4 件 |
| naming #24 | Scene3d の `For`・`Of` の整理 | `atlasMipLevelsFor` に外 1・bench 2・docs 1 |
| naming #25 | `UiDoc.render`→`buildItems`・`parseAt`→`loadFrom` | `UiSpec.parseAt` が凍結で、片方だけ直すと名前がそろわない。`UiDoc.renderWith`・`UiRender.renderUi` も凍結で呼び手 0 |
| naming #28 | `Mirror.runs`・`Scatter.*`・`Sfx.collect`・`Loop.collect` | `Emit.collect` に外 22 行で、3 つの `collect` を一緒に直さないと半端になる。案の名前（`scatterVisible` は Mod 名の繰り返し）が弱い |
| naming #29 | 秒の綴り（Secs・Seconds・Sec・Dur・Dt） | 名前の一覧がまだ無い（調べてから） |
| merge #1・#2・#4・#7・#8・#10・#13・#15 と naming #1〜#4・#6・#12・#13・#14・#17 の `Fx.derive`・#18 の `Sway.wave`・#19・#20・#30 | HeadlessRender 22 本・sinF/cosF・Doc の X/XWith・Render.text/outline・WAV・YarnRunner・withCastShadows・withStaticLayer/UiScroll・Render.at・turned・Hash01.at・Color.hex・fade 系・Log.fellBack・Render.draw・App.rec・PortableMath・DocJson.parse | **外のゲームの呼びがある**（上の 8 組と naming の約 25 名）。第 1 弾の対象外 |
| 決まり G0 の違反 | 動詞の違反 18 名（2 章の表） | 直す対象の名前が多く、第 1 弾の確かめを増やさないため |

## 7. 見積もりと人への問い

見積もり: S0 0.6・S1 0.2・S2 1.5・S3 3.5・S4 1.5・S5 2.5・S6 1.0・S7 1.0 = **約 11.8 h**（G6h を外すと 10.8 h・G5 も外すと 9.3 h・G0 だけなら 0.6 h）。レビュー役の分は別に約 1 h。

人の決定（反映済み）: Clock.Time 版が本線・G5 を入れる・G6 は決まりに合う群だけ・`SaveManager.read/write` を残す。

問い（2 つ）:
1. **G4 で型 `RasterExtras` と `noExtras()` を足してよいか**（engine 拡張の相談）。推し: **足す**。できることは増えず、今ある 10 本の引数を 1 つの record にまとめるだけで、pub が 10 → 2 + 型 1 + 既定 1 になる。名前は `RasterExtras`（前例 `TileLayer.noTint`）で通す。
2. **G6h（ハッシュの `mix*` → `combine*` 9 本・約 55 行）を入れるか**。推し: **入れる**。`Color.mix`（2 色をなめらかにつなぐ）と同じ語で別の意味になっている所を解ける。外 0・文書は physics.md の 1 行だけで、嫌なら S6 を丸ごと外せる（10.8 h）。

## 8. この計画づくりで使った道具の数

- `bin/fge refactor`（`--cached`）: search 6 回・show 約 55 回・outline 2 回。`usages` は 1 回流しかけて禁止と指摘され、使っていない（結果は取れていない）。
- .flix に grep を使った所: **外のゲーム 15 本の写し・templates・bench**（許可された範囲）だけを python と grep で数えた。engine の .flix への grep は、`SoftRaster.renderToImageCached` の engine_full 側の呼びを探す 1 回だけ（hook が止めて索引の答えを出した。その答えを使った）。
- 索引（`spans-resolved.refs.tsv`・`decl.tsv`）は python と awk で直接読んだ（java は起こしていない）。

## 9. 再実行の口（実装担当へ）

- 数え直し（コミット直前）: `python3 /private/tmp/claude-501/s/836985953111/scratchpad/pubtidy1/batch.py <Mod.名前>…`（engine外・内・test・tpl・bench・ext・docs と凍結の印）・同じフォルダの `cnt.py -v`（呼び手の行まで出す）。
  外の 15 本は写しなので、実装の日に取り直した物を `ext-repos` へ置き直してから流す。
- 索引の更新は実装側（java を使うので 1 人ずつ）: `bin/fge refactor index`（ほか担当が書き換え中は `--cached` の search・show だけで読む）。
