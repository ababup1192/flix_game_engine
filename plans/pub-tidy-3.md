# pub の整理 第 3 弾（v2・外のゲームを壊す物・移行メモが前提）

計画のみ。コードは直していない。材料は pub-tidy-1.md・pub-tidy-2.md（第 2 弾は main に入った）・pub-review-naming.md・pub-review-merge.md・docs/migrations/0.128.0.md。
引き継ぎは plans/pub-tidy-3.notes.md（第 2 弾の plans/pub-tidy-2.notes.md は読むだけ）。数え方・列の意味は pub-tidy-2.md の 1 章と同じ（`plug` 列＝plugin-samples の crate-push・tiny-tactics）。
第 2 弾で済んだ物・外した物（`GpuShot.shotOf` の据え置き・凍結 297→291・`getKey` の InputMap への寄せ）はここへ混ぜない。

## v2 の直し（pub-tidy-3.review1.md の 7 つの対応）

| # | review1 の指摘 | v2 での直し |
|---|---|---|
| 1 | 0.128.0 の「1 文字も変えない」を先の版を縛る約束と読んだ | 縛る約束ではない（その版の変更の説明で、版は未リリース）。3 章・M1・問い 3 の根拠を**外の呼びの多さ**（ext 12/12/31）へ書き直した。据え置く結論は同じ |
| 2 | H8 の前→後の型が違う | 本文の正しい置き換えを書き（4 章）、**H8 を 3a から外して問い 2 にした**。推しは「残す」（1 層のゲームには長くなり、減るのは pub 1 本だけ） |
| 3 | H3 の理由が `xAt`（添字）の行と食い違う | 名前を `Hash01.valueAt` に直し、理由を `xAt`（添字 1 つの点での値）の行に合わせた。ext 74・tpl 16 を壊す組なので**テンプレに当たる組として問い 1 と一緒に出す** |
| 4 | H5 の「`At` = 中心を動詞の表へ」が `Journey.sampleAt` と食い違う | 表へは書かない。`Render.at`→`atTopLeft`（`atCenter` と対・改名 1 本）にし、「RawDraw の `*At` は中心」は RawDraw の doc に書く |
| 5 | 問い 1 に D（テンプレに当たる組を外す）が無い | D を足して**推し**にした。3a を「テンプレに当たらない芯（H1・H2・H9）」と「テンプレに当たる組（H3・H4・H5・H7）」に割り、後者は問い 1 の答えまで着手しない。B が実際には赤になる根拠も書いた |
| 6 | plugin-samples を直す時期が 2 か所で食い違う | 1 か所にそろえた（7 章）: plugin-samples は engine 0.127.0 固定なので、**engine の版を上げる時に plugin-samples 側で直す**。直す名前と行数を表にした |
| 7 | H6 と問い 3 A の食い違い（第 2 弾に組が無い） | H6 は第 3 弾に入れない。`rotatedAroundAll` を「第 2 弾に回す」は消し、据え置きの表に「`turnedAll` と同じ働きの重複・外 0・test 3」と書いて問いにまとめた |

そのほか（直すと良い）: `Grid.inRectOf`→`isInRect` を第 2 弾から受けて H9 に置いた／`fromX` の行を動詞の表へ足す案（H4）／M2 の plugin-samples 2 行を表へ／M1 の凍結の確かめを `check.go` の `isPublicAPI` で確かめた／H4 の文書のファイル名／0 章の ext を問い 1 の答えごとに書き分け／T1 は main に入った（M4 の待ちは解けた）。

## 0. 結論

第 3 弾は 3 つに割る。

| 区分 | 組 | 名前 | 呼び手 | 見積もり | 着手 |
|---|---|---|---|---|---|
| 3a-芯 | H1 `sinF` 系・H9 `Grid.inRectOf`（すぐ）／H2 `PortableMath.pi`（問い 4 が A の時だけ） | 消す 3（`sinF`・`cosF`・`sqrtF`）＋H2 の `PortableMath.pi` 1・改名 1（`inRectOf`→`isInRect`） | **templates 0**・ext 41 行（H1: `sinF` 24・`cosF` 17）＋H2 の 13 行・plug 5（`inRectOf`） | H1・H9 のみ約 2.7 h／H2 込み約 3.3 h（S0・仕上げ込み） | H1・H9 はすぐ（問い 1 に関わらない）。H2 は問い 4 の答え次第 |
| 3a-テンプレ | H3 `Hash01.at`・H4 `Color.hex`・H5 `Render.at`・H7 `withCastShadows` | 改名 4 | ext 約 145 行（74＋41＋29＋1）・tpl 約 40 行（rpg・sound-novel・tidepool・retro3d・hd2d） | 約 3.2 h＋テンプレの置換 0.5 h | **問い 1 の答え次第**（推し D は入れない） |
| 3b | M1〜M4（engine 拡張） | pub 約 68 → 約 36 | ext 約 40・tpl 約 40・bench 約 25 | M1 約 4 h・M2 約 3 h（相談の後） | **人へ相談が通るまで着手しない・実装の段から切り離す** |

- 外した物: H6（`turned` 系・名前が未決）・H8（`withStaticLayer`・問い 2）。据え置きは 3 章。
- 外のゲームの呼びは、推し D なら芯の **ext 約 54 行**だけ。テンプレに当たる組も入れる（A）なら ext 約 200 行。
- 画素: 3a は**なし**（名前だけ）。M1 は**あり**。
- layers: 凍結の unusedPub に載る名前は 1 つも改名しない。`layers.json` に例外を足さない。
- **T1（`Flow` の中）は main に入った**。M4 の待ちは解けた。それでも `Flow.Cli.*` は第 3 弾で触らない（3 章）。

## 1. 方針

- 旧名は**消す**（別名を足して旧名を残す案は採らない: pub が増え、Flix に deprecated の印が無いので旧名が誰にも警告されない）。
- 外のゲームは人の持ち物。**移行メモに旧→新の置換表**を手書きし、`sed` 1 行ずつで直せる形（引数と型は同じ）にする。3b は引数が変わるので前→後の例を 1 つずつ書く。
- 直す場所は `bin/fge refactor usages <Mod.名前>` から取る（同じ Mod の中の素の名前を落とさないため）。外のゲーム・templates の `.flix` は `Mod.名前` の字の置換でよい（素の名前での取り込みは 0 件を確かめ済み）。
- 実装の日に外の 15 本の写しを `git fetch` で全部の枝の先頭まで取り直して数え直す（見えているのは既定の枝の先頭だけ）。
- 移行メモは docs/migrations/0.128.0.md の「第 2 弾」の節の後へ「第 3 弾」の節を足す（版ごとに 1 つの移行メモ。0.128.0 は未リリースなので同じ版）。

## 2. 3a-芯（テンプレに当たらない・すぐ進める）

### H1 `RenderUtil.sinF`・`cosF`・`sqrtF` を消して `Num.sin`・`cos`・`sqrt` へ（merge #2）

本体が同一（どちらも `unchecked_cast(Math.sin(x) as _ \ {})`）の写し。`RenderUtil.f32`・`floatToInt32` は別物なので残す。

| 名前 | 外Mod | test | tpl | bench | ext | plug | docs |
|---|---|---|---|---|---|---|---|
| `RenderUtil.sinF` | 13 | 0 | 0 | 3 | 24 | 0 | 0 |
| `RenderUtil.cosF` | 11 | 0 | 0 | 3 | 17 | 0 | 0 |
| `RenderUtil.sqrtF` | 1 | 2 | 0 | 0 | 0 | 0 | 0 |

- 後: 3 本消す・呼びを `Num.sin`・`Num.cos`・`Num.sqrt` へ。直す呼び手: engine 25・test 2・bench 6・ext 41。
- **PortableMath は残す**（merge #2 の判断）。物理の決定性のために JVM と wasm で同じビットを返す別物。決まりを docs/physics.md に 1 行（`Num` = 普通・`PortableMath` = 決定性が要る時）。
- 門: `make check` → `make test-engine`・`make test-engine_world`・bench の型検査。0.7 h。

### H2（問い 4 が A の時だけ）`PortableMath.pi` を消して `Num.pi` へ（naming #20 の一部）

`pi` は同じ値の写し（`sin`・`cos`・`atan2`・`sqrt` は別実装なので残す）。外Mod 9・内 5・test 10・ext 13・tpl 0。置換は `PortableMath.pi` → `Num.pi`。
- 失うのは `PortableMath.sin(PortableMath.pi())` を同じ Mod で書ける便利さ。ext 13 行を壊す価値は小さいが、写しを 1 つ減らす筋は通る。**人が惜しいと言えば外す**（問い 4）。
- 門: `make check` → `make test-engine`。0.6 h。

### H9 `Grid.inRectOf` → `Grid.isInRect`（第 2 弾から移した・Bool は `is*`）

- **移行メモは決め切る**: `Grid.inRectOf` は **v0.127.0 に既にある**（engine_world/src/Grid.flix 95 行付近）。よって 0.128.0.md の**第 1 弾の行は `inRect`→`isInRect` に直し**、**第 3 弾の節に `inRectOf`→`isInRect` の行を必ず足す**（0.127.0 から上げる人は第 1 弾の行で、途中の版の人は第 3 弾の行で直せる）。

- 呼び手: plugin-samples 5 行（crate-push の World.flix・tiny-tactics の GridPick.flix・TestPluginGridPick.flix）・engine の test 7（TestGrid 4・TestAllocGrowth・TestGridSearch・TestViewProjection 各 1）・tpl 0・ext 0・src 0。0.128.0.md の第 1 弾の節が `inRect`→`inRectOf` を案内しているので、第 3 弾の節で `inRectOf`→`isInRect` を足し、案内の矛盾を書き添える（同じ版の中で 2 回改名する）。
- 門: `make check` → `make test-engine_world`。0.6 h。

## 3. 据え置き（第 3 弾に入れない物と理由）

| 物 | 数 | 理由 |
|---|---|---|
| `Flow.Cli.mainOf`・`vocabMainOf`・`writeVocabOf`・`VideoOut.settingsOf` | tpl 5/5/2/10・ext 12/12/0/31・plug 0/0/1/0 | 古い口。**外のゲームの呼びが多い**（ext 12/12/31）うえ、ゲームを作る人へ案内している口なので改名しない。`writeVocabOf` は凍結。動詞の決まりの例外に書き済み（第 2 弾 G2-0）。0.128.0 の「変えていない」はその版の変更の説明で、先の版を縛る約束ではない（据え置きの根拠にしない） |
| **H6** `Render.turned`・`turnedAll`・`rotated`・`rotatedAround`・`rotatedAroundAll` | ext 29（`turned` 23・`rotated` 6）・tpl 2 | 角度の単位が名前に無いが、**新しい名前が決まらない**（造語になりやすい）。単位の型 `Turns` を足すのは engine 拡張。`rotatedAroundAll` は `turnedAll` と同じ働きの重複（外 0・test 3）だが、第 2 弾に組が無いので**ここでも触らない**。問い 5 |
| **H8** `App.withStaticLayer` | tpl 7（game-starter 4・tidepool 3）・ext 4・plug 6・docs 2 | 問い 2。4 章に前→後を書いた |
| `Render.fade`・`fadeAll`・`rounded`・`tinted`・`blended`・`outlineA`→`with*`（naming #6） | ext 約 520 行・tpl 約 130 | 影響が最大。`outlineA` は凍結で改名できず半端になる。問い 5 |
| `Render.text`・`outline`（merge #7・naming #6） | `text` 外 0・test 6／`outline` ext 3・tpl 2・plug 1 | 向きが逆の 2 案。見送り（問い 5） |
| `Log.fellBack`・`fellBackThen`・`fellBackLine` | `fellBackThen` ext 25・tpl 13 | 優先度「低」。`Then` は Flix のパイプで通じる |
| `Render.draw`・`drawWith`・`toDrawables`・`Fx.derive`・`Sway.wave`・`App.rec`・`DocJson.parse`/`fromJson` | ext 11/7・23・25・6・29 | 優先度「低」で ext が大きい |
| `AudioMixer.getBus`・`Scene3d` の `For`・`Of`・`*OrBug` | 第 2 弾の据え置き | `get*` の決まりに合う・凍結で半端になる |
| `Timeline.sounds*` の語尾 | docs 7 | Clock.Time 版が本線（docs/clock.md） |

## 4. 3a-テンプレ（テンプレに当たる組・問い 1 の答えまで着手しない）

問い 1 が **D（推し）** なら 4 章は丸ごと第 4 弾以降へ送る（計画の文だけ残す）。A（機械置換だけテンプレ全部へ入れる）の時だけ実装する。

**B（テンプレは触らない・赤のまま）は選べない**: Makefile の `SHOTS_CHECK`（rpg-starter・sound-novel-starter・tidepool-starter の render-all）と `WEB_LOAD_GAMES`（retro3d-horror-starter）がテンプレを流すので、置換しないと門が赤になる。

テンプレ別の呼び手（python で数えた文字列の数え・game-starter 2D・3D は 4 章の名前では 0〜1 のみ）:

| 名前 | game-starter | game-starter-3d | rpg | sound-novel | tidepool | retro3d | hd2d |
|---|---|---|---|---|---|---|---|
| `Hash01.at` | 0 | 0 | 1 | 0 | 0 | 15 | 0 |
| `Color.hex` | 1 | 0 | 0 | 10 | 1 | 0 | 0 |
| `Render.at` | 0 | 0 | 6 | 0 | 0 | 0 | 0 |
| `Scene3d.withCastShadows` | 0 | 0 | 0 | 0 | 0 | 0 | 1 |

### H3 `Hash01.at` → `Hash01.valueAt`（naming #3）

- 動詞の表の `xAt(…, 点)`（時刻・位置・**添字 1 つの点**での値）に合う。`Hash01.at(index, channel)` は添字での値。第 1 弾の前例（`Journey.at`→`sampleAt`: 素の `at` を `xAt` へ）と同じ流儀。`hash` にしない（値域 [0, 1) の小数を返すことを言わず、Mod 名の繰り返しになる）。
- 呼び手: 外Mod 9・内 1・test 26・tpl 16（retro3d 15・rpg 1）・ext **74**・plug 0。`indexOf`・`pickBy` は据え置き。
- 門: `make check` → `make test-engine_world`。1.0 h。

### H4 `Color.hex` → `Color.fromHex`（naming #4）

- `Option[Color]` を返す・`toHex` の対。業界の語（Godot の `Color.from_string` ほか）。動詞の表に `fromX` の行が無いので、`docs/engine-dev.md` の表へ「`fromX` = X から作る（`toX` の逆）」を 1 行足す。
- 呼び手: 外Mod 2・test 8・tpl 12（sound-novel 10・game-starter 1・tidepool 1）・ext 41・plug **2**・docs 1。
- 直す文書: docs の 1 行は `agents-pack/guide/3d.md`（grep で確かめた。docs/ 側に `Color.hex` の言及は無い）。
- 門: `make check` → `make test-engine`。0.8 h。

### H5 `Render.at` → `Render.atTopLeft`（naming #1・`atCenter` は据え置き）

- `at` は左上で置く。`RawDraw.boxAt`・`circleAt`・`Render.lightAt` は**中心**で置く。すでにある `Render.atCenter` と対にして `Render.at`→`atTopLeft` にすると、改名が 1 本で済み、何を基準に置くかが名前に出る（前版の `placed`・`placedCentered` は基準が名前から消える）。
- 「RawDraw の `*At` は中心で置く」は **RawDraw の doc コメントと docs/modules** に書く。動詞の表の `xAt` の行は変えない（`Journey.sampleAt`＝時刻・`Grid.cellAt`＝添字を含むので「中心」と書くと食い違う）。
- 呼び手: `Render.at` 外Mod 1・test 4・tpl 6（rpg）・bench 11・ext **29**・docs 3（visual-dict 系・agents-pack/guide）。`atCenter` は変えない。
- 門: `make check` → `make test-engine_world`・bench の型検査。0.8 h。画素: なし。

### H7 `Scene3d.withCastShadows` → `withBillboardCastShadows`（merge #13）

`withCastShadows` は汎用に見えて **Billboard3d 専用**（Instance 用は `withInstanceCastShadows`）。名前だけそろえる。
- 呼び手: test 20・tpl 1（hd2d）・bench 7・ext 1・docs 3（scene3d.md・agents-pack/guide/3d.md・engine.json）。`withInstanceCastShadows`・`Fields` 版は変えない。
- 門: `make check` → `make test-engine`・bench の型検査。0.6 h。画素: なし。

### （問い 2）H8 `App.withStaticLayer` の前→後（参考）

実際の型は `withStaticLayers: (w -> List[StaticLayerSpec]) -> App`、`StaticLayerSpec = { id, key, items }`。
```
// 前
App.withStaticLayer(w -> key(w), w -> build(w), app)
// 後（withStaticLayer の本文と同じ）
App.withStaticLayers(w -> { id = "", key = key(w), items = () -> build(w) } :: Nil, app)
```
1 層のゲーム（game-starter 2D が 4 行）では明らかに長くなり、減るのは pub 1 本。呼び手: tpl 7・ext 4・plug 6・docs 2。置換は機械置換でなく手。

## 5. 3b 口をまとめる（型を足す＝**engine 拡張・人へ相談が通るまで着手しない・実装の段から切り離す**）

「engine を拡張するときは実施前に必ず相談」に当たる。**計画の実装の段（6 章）には入れない**。人が問い 3 で入れる組を決めたら、その組だけを別の計画（plans/pub-tidy-3b.md）に切り出し、レビュー役の壁打ち（80〜90 点）を経てから実装する。

### M1 HeadlessRender の描き出し口（merge #1・naming #12）— 絵に触る

- 今: 第 2 弾の G2-4 の後、pub は `renderPng`・`renderPngWith`・`renderPngWithPasses`（凍結）・`renderPngFull`・`renderPngSoft`・`renderImageFull`・`renderImageSoft`（凍結）・`renderGif`（凍結）・`renderGifWith`・`renderGifWithPasses`・`renderGifFull`・`renderPassImage`・`silhouettePng`（凍結）の約 12 本（G2-4 の後の実数は実装の日に `outline` で数え直す）。入力の形 × 出力（png・image・gif）の掛け算。
- 案: 入力を 1 つの型（`Scene` か `SoftScene` を包む和型）にして `renderPng(cfg, input, name)`・`renderImage(cfg, input)`・`renderGif(…)`・`renderPassImage(…)` の 4〜5 本へ。第 1 弾の `RasterExtras` の流儀。
- 呼び手: `renderPngFull` 内 2・test 9・tpl 4・bench 7・ext 8／`renderPngSoft` tpl 2・bench 4・ext 3／`renderPng` ext 5／`renderPngWith` ext 4／`renderImageFull` bench 2・ext 1／`renderGif` ext 2（凍結）／`renderPngWithPasses` ext 1（凍結）。ext 計約 24・tpl 約 6・bench 約 15。
- **凍結 4 本**の扱い: 凍結の unusedPub は `go/internal/layers/check.go` の `ratchetSet(st.Unused, m.Frozen.UnusedPub)` が**名前の集まりだけ**を照らす（`isPublicAPI` も名前の一致）。同じ名前（`renderGif`）のまま引数の形を変えるだけなら増えも減りもせず止められない（`check.go` を読んで確かめた。実装の日に `layers check` で再確認する）。
- 根拠: 外のゲームの呼びが多い（ext 約 24）ので、まとめるなら**旧口を消すことを移行メモの最初に書く**。0.128.0 の「変えていない」は版の説明で縛りではない。
- 画素: **あり**。第 1 弾の G4 と同じ確かめ（前後とも `make sync-engine-full`・game-starter 2D 4 枚・3D 5 枚・flow-video tape の 424 コマ・GIF 2 本を `cmp`）。「先に差の画素数を出し、目で見るのは最後の少しだけ」「差が出たら入れる前に止めて報告」を依頼文に書く。約 4 h。

### M2 Doc の `X` / `XWith`（merge #4）

- 今: `UiDoc.parse/parseWith`・`build/buildWith`・`render/renderWith/renderWithRects`・`UiRender.renderUi/renderUiWith/itemsWith`・`UiFocus.layoutRects/layoutRectsWith`・`hitTestUi/hitTestUiWith`・`UiFocusNav.targetsOfUi/targetsOfUiWith`・`ShaderJson.parse/parseWith/load/loadWith/loadOr`・`LightDoc.toConfig/toConfigWithLights/toLightMapConfig/toLightMapConfigWithLights` の約 13 組・約 38 本。
- 外・tpl・plug に当たるのは **`ShaderJson.loadOr`（凍結・tpl 2・ext 3・plug 2）だけ**。
- 案: 追加の引数を record 1 つ（全欄に既定あり）にして各 Mod で `X` 1 本。pub 約 38 → 約 22。`loadOr` は名前を変えず引数を 1 つ足すだけ（layers に止められない）。plug 2 行は plugin-samples の側で手で直す（7 章）。凍結 `UiDoc.renderWith`・`UiRender.renderUi`・`UiSpec.parseAt` は触らない。
- 約 3 h（Mod ごとに独立。java は同時に 1 人）。

### M3 WAV を作る口（merge #8）・M4 YarnRunner の始める口（merge #10）

- M3（`SfxSynth.wavBytes*`・`renderSet*`・`AudioMixdown.*`・`loadWav*`・凍結 4 本が絡む・ext 約 10・tpl 約 10）: **推し見送り**（音を作る側の口で、取り違えが少ない）。約 2.5 h。
- M4（`YarnRunner.start/startWith/startAt/startAtWith` → `start(…, opts)`・pub −3・tpl 6・ext 10）: **T1 は main に入ったので待ちは解けた**。それでも pub −3 で効きが小さい。**推し見送り**。約 1.5 h。

## 6. 段の順（java・make を回すのは 1 人）

3b は含めない（5 章）。問い 1 が A の時だけ S2〜S3 を流す。

| 段 | 内容 | 流す物 | 手間 |
|---|---|---|---|
| S0 | 数え直し・外の 15 本を `git fetch` で取り直し・索引を新しくする | c2.py の出力が 0 章と同じか | 0.4 h |
| S1 | H1（engine・bench）。コミットは組ごと | `make check` → `make test-engine`・`make test-engine_world`・bench の型検査 | 0.7 h |
| S1b（問い 4 が A の時だけ） | H2 `PortableMath.pi` | `make check` → `make test-engine` | 0.6 h |
| S2 | H9 `inRectOf`→`isInRect`（engine_world・test） | `make test-engine_world` | 0.6 h |
| S3（A のみ） | H3・H4・H5・H7（engine・engine_world・templates の置換）。テンプレごとに `make check` | `make test-engine_world`・`make test-engine`・templates の `make check`・bench | 約 3.7 h |
| S4 | 仕上げ: **手書きの移行メモ**（旧→新の置換表）・docs/physics.md 1 行・`bin/fge layers freeze`（`make api-digest` は生成物なので手で直す数に入れず、流して差分を取り込むだけ）・`make lint`・`bin/fge test-select --since <起点> --explain` | 上のとおり | 1.0 h |

- 推し D なら S0＋S1＋S2＋S4 で**約 2.7 h**（問い 4 が A なら S1b を足して約 3.3 h）。問い 1 が A なら約 7.0 h。各組は 1 コミット。全量の検証はリリース直前の 1 回だけ。
- plugin-samples は S4 では**直さない**（7 章）。

### layers への影響

- 凍結の unusedPub には 1 つも触らない。改名・消去の名前は凍結に載らない（実装の日に `layers check` で確かめる）。例外は足さない。
- `bin/fge layers check` が「L4 参照が 0 の pub が増えました」を出したら、その名前を消すか test で参照する。

## 7. plugin-samples（0.127.0 固定の別リポジトリ）

plugin-samples は engine 0.127.0 に固定してある。engine の第 3 弾の**前**に直すと 0.127.0 で型が通らなくなるので、**engine の版を上げる時に plugin-samples 側で直す**（移行メモの置換表のとおり）。engine の段（6 章）では触らない。

| 名前 | plug の行 | どの組 |
|---|---|---|
| `Grid.inRectOf`→`isInRect` | 5（crate-push 2・tiny-tactics 3） | H9（芯・必ず足す） |
| `Color.hex`→`fromHex` | 2 | H4（A のみ） |
| `App.withStaticLayer` | 6 | H8（問い 2 で「消す」を選んだ時だけ） |
| `ShaderJson.loadOr`（引数を足す） | 2 | M2（3b） |

直す時は plugin-samples の担当へ置換表を渡す。移行メモの前提（直す人が見る場所）は docs/migrations/0.128.0.md。

## 8. 画素が変わる恐れ

- 3a: **なし**（名前の置換だけ）。
- 3b: M1 はあり（描き出しの口）。M2 は Doc を読む口で画素に触らない。M3 は音。M4 は台本の始め方。
- 絵に触る担当（M1）には「画素の差が出たら入れる前に止めて報告」「先に差の画素数を出し、目で見るのは最後の少しだけ」を依頼文に書く。

## 9. 依頼文に必ず書く 3 つ

1. 段: 6 章の S0〜S4（3b は別の計画・相談の後）。段ごとに担当を替えてよい。
2. 引き継ぎメモ: `plans/pub-tidy-3.notes.md`（各段の終わりに数行）。
3. 親が先に引いた名前: 2〜4 章の `Mod.名前` と、`src/engine/core/RenderUtil.flix`・`PortableMath.flix`・`src/engine_world/Grid.flix`・（A の時）`Color.flix`・`Hash01.flix`・`Render.flix`・`src/engine/scene3d/Scene3d.flix`。
   `.flix` の探し方の表（`bin/fge refactor search/show/usages`）を依頼文に貼り、報告に「refactor で引いた回数と .flix に grep を使った所とその理由」を書かせる。

## 10. 見えない利用者への手当て

- 外の 15 本は取り込み後に人が機械置換で直す。置換表は `sed` に貼れる形（`s/RenderUtil\.sinF/Num.sin/g` のように）で移行メモに書く。
- 見えているのは各リポの既定の枝の先頭だけ（手元の未 push・別の枝・15 本以外は見えない）。コミット前に取り直して数え直す。

## 11. 人への問い（選択肢・推しが先頭）

1. **テンプレ（game-starter 2D・3D 以外: rpg・sound-novel・tidepool・retro3d・hd2d）に当たる組（H3・H4・H5・H7）をどうするか**
   - **D（推し）**: 当たる組を第 3 弾から外し、テンプレに当たらない H1・H9（と、問い 4 が A なら H2）だけ進める。決まり（触るのは game-starter 2D・3D だけ）を破らず、外の ext も約 41 行（H2 を入れても約 54 行）で済む。3a は約 2.7 h（H2 込みで約 3.3 h）。
   - A. 機械置換だけは全テンプレへ入れる（設計・絵に触らず置換表のとおりに直すだけ）。外の ext 約 200 行・tpl 約 40 行。約 7.0 h。人が「機械置換ならテンプレも触ってよい」と言った時だけ。
   - B（選べない）: 置換しないと `SHOTS_CHECK`（rpg・sound-novel・tidepool）と `WEB_LOAD_GAMES`（retro3d）が赤になる。
   - 補足（A の時）: H3 の `Hash01.at`（ext 74・tpl 16）は壊す量が大きい。`valueAt` に直す価値があるかも同時に決める。
2. **H8 `App.withStaticLayer` を消すか**
   - **A（推し）**: 残す。1 層だけの便利な口は Unity・Godot とも普通で、消すと game-starter 2D の 4 行が長くなり、減るのは pub 1 本。
   - B. 消す（前→後は 4 章。tpl 7・ext 4・plug 6 を手で直す・約 0.7 h）。
3. **3b（型を足す＝engine 拡張）の相談: どれを別計画に切り出すか**
   - **A（推し）**: M1（HeadlessRender 約 12 本→約 5 本・絵に触る）と M2（Doc の `X`/`XWith`・約 38→約 22 本）を切り出し、M3・M4 は見送る。M1・M2 は pub が大きく減り外の呼びが少ない（ext 約 27 行。M1 の約 24 と M2 の `loadOr` 3 の合計。4 組全部だと ext 約 47）。
   - B. 4 組とも切り出す（約 +4 h）。
   - C. 3b は全部見送る。
   - 根拠は pub の減り方と外の呼びの数。0.128.0 の「変えていない」は先の版を縛らない。
4. **H2 `PortableMath.pi` を消すか**（外 13 行を壊して写しを 1 つ減らす）
   - **A（推し）**: 消す（`Num.pi` へ）。
   - B. 残す（`PortableMath` の中で完結する便利さを優先）。
5. **据え置きの確認（H6 `turned` 系・Render の飾り約 520 行・`text`/`outline`）**
   - **A（推し）**: 全部見送る。H6 は名前が決まらず（造語になりやすい）、飾りは `outlineA` が凍結で半端になる。`rotatedAroundAll` の重複もここでは触らない。
   - B. H6 を入れる（レビュー役に名前を決めさせる。型 `Turns` は別の相談）。
   - C. 飾りを入れる（別の弾にして ext 約 520 行を置換表で配る。凍結 `outlineA` を先に test で参照して凍結から外す手順も要る）。

版の配り方（`Hash01.at`・`Color.hex`・`Render.at` の置換を同じ版でまとめるか）は決まり（版ごとに 1 つの移行メモ）で決まるので問いにしない。

## 12. この計画づくりで使った道具の数

v2 の追記分: `refactor` の show 1・search 1・usages 1・.flix への grep 0。`layers` は go/internal/layers/check.go（Go）と Makefile を読んだ。ほかの数は v1（pub-tidy-2.md の 10 章と共用）のまま。
