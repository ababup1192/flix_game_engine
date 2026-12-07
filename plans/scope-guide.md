# bin/fge guide の API の当たりを scope（ゲームの分野）で絞る計画（第 3 版・計画だけ・コードは直していない・第 1 レビュー 70 点の指摘と人の決定を反映）

ゴール: AI が `bin/fge guide <語> --kind api` で、そのゲームに関係する当たりだけを上に受け取り、手数を減らす。

## 1. 今の仕組み（読んだ所）

- 入口: `go/cmd_doclookup.go` の `cmdGuide` → `doclookup.Guide`（`go/internal/doclookup/guide.go`）。cwd が engine の根でなければ `opt.Game = cwd`（ゲームの src の宣言を足すためだけ。topics はまだ見ていない）。
- 引き方: 節の id・見出しに完全一致ならその節を丸ごと（`agentdocs` が AGENTS.core.md と guide/*.md から節を読む）。次に `route`（`Mod`・`Mod.名前`・正規表現らしい字の道）。残りの語の問いは BM25 で全部から引く。
- 索引の元は `bin/lint-rules/docsearch.json` の `sources`: guide(boost 2.0)・skill(1.5)・module(1.5・`docs/modules/*.md` の 1 行 1 件)・doc(1.2)・**api(1.0・`docs/api-digest/*.md`)**・src(0.8・ゲームの src)・stdlib(0.0)。api は digest の「説明 1 行＋ pub の宣言行」で 1 件（`apiItems`）。Item は File・Line・Kind・Boost 等で、**Mod の分野の印は持たない**。
- 出力: 上位 maxHits=8・maxLines=20（`--all` で 60 行）。api は 2 行なので 241 件のうち数件しか見えず、残りは「ほか N 件」の 1 行になる。件数の多い api が埋めないよう boost で下げてあるが、api の中の並べ替えは BM25 だけ。
- 節と topics: `agentdocs.Sections`（core・ui・look2d・…・3d・web・novel・2d-pixel・3d-perf/web-publish/tools は OnRequest）。分野名は `agentdocs.Names`（3d・3d-perf・2d-pixel・2d-smooth・novel・web・web-publish・tools）。ゲームの分野は `project.json` の `agentDocs.topics`（`ProjectTopics`）か `Detect`（素材の目印）で決まり、`make sync-agents` が AGENTS.md の見出しに `topics=` を刻む。agent-eval は同じ刻みを `gameTopics` で読み、お題の `topics` と重ならない物を飛ばす。**つまり「分野」は早見表の行にしか効いておらず、api と module の当たりは分かれていない。**
- 数: digest 4 ファイル 708 KB。宣言行は約 3,400（engine 1,365 / engine_world 1,926 / engine_tools 247 / engine_full 23 の pub def と型）。`guide sprite --kind api` は 241 件。
- 注意: テンプレの `project.json` は `"topics": ["all"]`。ゲームが all を宣言していれば、topics だけでは絞れない。

## 0. 人の決定（12-07・問いではない）と第 3 版の変更点

決定済み: ① scope は Mod 単位・置き場から決め、出どころ（origin）の欄を足場として今回入れる ② 2d-pixel は engine の scope・test-flow は check 側・topics が `["all"]` のゲームは**絞らない**・RichText は talk へ ③ 古い口は沈めて印だけ・隠すのは外のゲームの使い手が 0 になってから。加えて: novel は scope にしない・talk はプラグイン・novel と rpg は talk の子（§10）。

第 3 版で直した点（第 1 レビュー）: (1) scope を絞りに効く 4 つ＋常に開く `core` に減らし、名前を topics にそろえた（§2.1）(2) 常に開く scope を表 1 つで決めた（§2.1・§3・§7 の数をそろえた）(3) 置き場の規則の誤りを索引で引いた実物で直した（§2.2）(4) go の測りを S0 直後の go/no-go の門にした（§5・§6）(5) 足場の検査を 1 つにそろえ、`plannedOrigin` の凍結を足した（§2.4・§10.2）(6) legacy は宣言単位も書ける形にし、「Mod ごとにまとめて出す」案を測りで比べる（§3・§4）(7) 問いを 2 つに減らした（§8）。

## 2. 柱: scope をプラグインと共存させる切り方

前提: プラグイン機構の計画・文書はまだ無い（plugin|プラグインの grep は onboarding.md の Claude Code のプラグインと webgpu 分析の Bevy で別件）。足場だけ作る。

### 2.1 軸と scope の一覧（効く物だけ・名前は topics と同じ）
- **scope = engine 本体の「できること」で切る横の区切り**。ジャンル名は使わない。novel は scope にしない。
- **絞りに効くのは 4 つだけ**。第 1 レビューの指摘どおり、ui・audio-time・input-window・check・2d は常に開くのでラベルを付けても何も減らず、手で振る量だけが増える。そこで 1 つにまとめた。

| scope | 開く条件 | 入る物（置き場） | 名前の根拠 |
|---|---|---|---|
| `core` | **常に開く** | 下の 4 つ以外のすべて（2D 描画・UI・音と時刻・入力と窓・確かめ・物理 2D・土台・Yarn も今は core） | topics に無い（常時） |
| `3d` | topics に `3d` がある時 | engine/src/scene3d・shader（下の例外を除く）と engine_world の 3D 専用 Mod | topics `3d` |
| `2d-pixel` | topics に `2d-pixel` がある時 | PxSprite・PxSpriteDoc・PxSpriteAtlas・PxShade・PxTerrain など Px 系 | topics `2d-pixel` |
| `web` | topics に `web` がある時 | engine_web・engine_full（組み立ての役） | topics `web` |
| `tools` | topics に `tools` がある時 | engine_tools の devtools・backend_cpu | topics `tools` |

- scope 名は topics の名前と同じ物が多いが 1 対 1 ではない。**topics → 開く scope の対応表（scopes.json の `topicScopes`）**: `3d`→3d・`3d-perf`→3d・`2d-pixel`→2d-pixel・`web`→web・`web-publish`→web・`tools`→tools・`2d-smooth`→何も開かない・`novel`→何も開かない。プラグインの `uses` は scope 名だけを書く（scope 名を変えても topics は壊れない）。`uses` が `core` を指しても何も変わらない。
- **出どころ（origin）= `engine` か `plugin:<名前>`**。Mod の持ち主は 1 つ。engine の Mod がプラグインの Mod を呼ぶ向きは禁止（§10.2）。
- ジャンル・遊び方の縦の束（talk・novel・rpg）はプラグイン。scope には入れない。

### 2.2 付け方: 置き場から（索引で引いた実物で直した）
| 案 | 付け方 | 手書き | プラグインとの重なり | 付け忘れ |
|---|---|---|---|---|
| P（推し） | path で決め、engine_world は layers.json と同じ「path＋頭の語」の規則。**既定は core** で、3d・2d-pixel・web・tools を指す規則と例外だけを書く | 規則 約 20 行＋例外 25〜35 本 | 無い（origin は path の頭） | lint: digest の全 Mod が origin と scope を持つか・効かない規則・消せる例外 |
| A. layers の役から丸ごと | 役→scope の表 | 5 行 | 無い | layers の cover。ただし役は層の区切りで 2D と 3D が混ざる |
| B. docs/modules/*.md から | 14 分野 | 0 | 機能別で別軸 | 58 Mod が載っていない |

**置き場だけでは決まらない物（索引 `spans-resolved.decl.tsv` で宣言数を引いた）** — 2D の物が path 規則だと 3d や 2d になってしまう所:
- engine/src/render2d の 7 ファイル（InputEvent 1・AudioStreamPlayer 9・Splash 17・BootFont 13・Transform 13・Visual 8・CanvasLayer 1＝計 62 宣言）は 2D 専用でない（入力・音・起動）。render2d は 2d の scope を作らず core なので**誤りにならない**（3d でも px でもないため）。むしろ誤りが出るのは次。
- engine/src/scene3d の **Hit 15・Vec3 12・Mat4 23・Quat 6＝計 4 ファイル 56 宣言**は、Hit が 2D の当たりの形（px 単位）で Shadow の 2D の影が使い、Vec3・Mat4・Quat は 2D 側からも参照されうる。path 規則（scene3d→3d）だと誤って 3d に入る。**例外として `core` へ書く**（4 本）。
- engine_world は平らで（src 直下 136 ファイル）、頭の語でも決まらない 3D 寄り・2D 寄りの混ざりが **14 Mod・224 宣言**: Light 25・Material 40・Shadow 29・Mirror 3・Daylight 18・Terrain 11・Physics 9・CameraRig 19・Viewport 4・Persp 18・Depth 1・WallFaces 6・Scatter 6・Water3d 29（PostStack の 354 は Internal の子ファイルが大半で別に数える）。これを 1 つずつ決める。
- 合わせて**例外は 25〜35 本**（engine の 4 ＋ engine_world の 14 ＋ 取りこぼしの 24 Mod のうち scope が効く物）。前の「10 本前後」は誤りだった。`Render.flix` のように 1 つの Mod に 2D と 3D が同居する物は宣言名の例外（`Render.scene3d`・`Render.mesh3d` など）で 20 本以内。**宣言単位の例外は Render だけ**（人の決定「Mod 単位」の補足。ほかは全部 Mod 単位で、増やす時は人へ相談する）。超えたら Mod の分割を人へ相談する。
- 手書きの量が増える分、scope を 4＋core に減らして語の数と振り分けの迷いを減らした。

`bin/fge scope draft` が役と path から下書きを出し、人が上の 18 Mod と例外を決める。story の役は novel に当てない: Timeline（57）・Calendar（19）・Worldline（15）は core、Yarn（77）・Journey（5）も今は core（プラグインへ出す時は置き場ごと動かす。scope では触らない）。

### 2.3 今の早見表の 19 節の振り
| 区分 | 節（行数） | 扱い |
|---|---|---|
| engine の scope になる物 | 3d(47)・3d-material(30)・3d-walk(8)・3d-shape(21)・3d-perf(22)→`3d`／2d-pixel(4)→`2d-pixel`／web(12)・web-publish(24)→`web`／（tools 節は topics `tools`） | topics が開く。名前が同じなので対応表は無い |
| 共通（常に開く） | core(13)・ui(9)・look2d(21)・time-audio(13)・input-platform(15)・perf2d(15)・check(18)・test-flow(18) | scope `core`（早見表の節の出し分けは今のまま） |
| 将来プラグインへ出す候補（**今回は何も変えない**） | talk(7)（親）・novel(17)（子）。rpg は節が無い（rpg-starter だけ） | 早見表の節・topics の `novel`・agent-eval の novel・talk のお題は今のまま。scope では触らない |

### 2.4 プラグインとの境目と足場
- **scope が持つ物**: engine 本体の Mod の範囲を絞ること。**プラグインが持つ物**: 分野ごとの部品・文書（guide の行）・お題・テンプレを足したり外したりできるようにすること。プラグインは「自分が使う engine の scope」と「親のプラグイン」を宣言する。
- **邪魔しない形**: 当たりは `(origin, scope)` の 2 欄で同じ形。絞りは origin=engine の当たりにだけかけ、プラグインの当たりは絞らない。プラグインが guide の行や API を持ち込んでも scopes.json の書き足しは要らない（origin は置き場から・scope は宣言から）。
- **今回入れる足場（検査はこの 1 つにそろえた）**: ① Item に Origin 欄・scopes.json に `origins`（path の頭→origin・今は engine だけ）② 宣言の型（`uses`・`requires`・将来の `engine` 版の欄を空けておく）と、開く scope の計算関数と、循環・未知の scope 名の検査 ③ **`plannedOrigin`（「このうちプラグインへ出す予定の Mod」の印。今は talk 候補）と、engine の他の Mod からその印の Mod への参照数の凍結**（layers の `frozen` と同じ形）。今ある 1 件（Flow→Yarn）より増えたら止める。プラグインが 0 個の間は、向きの一般検査（§10.2）は何も止めないが、③ は今日から効く。
- 作らない物: プラグインの読み込み・project.json の `plugins` 欄・配る仕組み。足場は +0.35 日。
- テストの書き方: 「`uses` が開く scope が実際に絞りへ効く」例（3d を `uses` する架空のプラグイン）で書く。常に開く scope を `uses` に書いた例だけでは何も確かめられない。

## 3. guide の引き方

1. **自動で絞る**: ゲームの分野は **`agentdocs.Choose(game, engine)` の `Choice`（All・Topics）をそのまま使う**（早見表と同じ規則。project.json に topics が無い時は `Detect` の「自動の判定」、描き方の目印が無ければ「目印が無いので全部」で絞らない。guide だけ別の規則を持たない）。`Choice.All` でなければ、api の当たりのうち scope が `core` でも topics の名前でもない物を「範囲外」へ移す（開く scope ＝ `core` ∪ topics ∪ 入れたプラグインの `uses`）。出力の末尾に 1 行: `[guide] 範囲外 62 件（3d 55・tools 7・--scope all か --scope 3d で見る）`。当たりが 0 件になったら範囲外を先頭 3 件だけ見せる（見落としの方が高い）。
2. **明示**: `--scope <名前[,名前]|all>`。自動より優先。`--scope 3d` は 3d と core。
3. **件数だけ**: 範囲外は本文を出さず scope ごとの件数だけ（上の 1 行）。
4. **engine の根（topics が無い）**: 自動では絞らない（engine を直す人は全部見る）。`--scope` だけ効く。`opt.Game` が空の時は何もしない。
5. **topics が ["all"]**: 決定どおり絞らない（古い口の沈めだけ効く）。**ただしテンプレの既定が all なので、新しいゲームでは scope の絞りが 0 件**になる。これは人の問い 1（§8）。効き目の測りは「絞りが効く設定のゲーム」で流す（§5）。
5b. **topics が無い・AGENTS.md の見出しにも無い**: 絞らない。3 つの場合（無い・all・engine の根）を go のテストに書く。
6. 対象の種類: api と module（module は 1 行の先頭の Mod 名から scope を引く）の origin=engine だけ。plugin の当たり・guide・skill・doc は絞らない。`bin/fge api <Mod.名前>` と `route`（Mod.名前の完全一致）は絞らない（名指しは通す）。
7. **出し方の代案（測りで比べる）**: api の当たりを **Mod ごとにまとめる**（1 Mod 1 行＋当たった宣言の数。例 `Sprite（14 件・古い口）`）。上位 8 件・20 行の枠に入る Mod の数が増え、241 件が数十行に縮むので、範囲外の件数より手数に直接効く可能性がある。scope の絞りと並べて §5 の go の測りで比べ、効く方（または両方）を S1 以降へ入れる。

実装の置き場: `Item` に `Origin string` と `Scope string` を足し、`apiItems`（digest の `## Mod — path` の path から）と `moduleItems`（行の先頭の Mod から）で付ける。絞りは `searcher.search` の後段（BM25 の点は変えない）。

## 4. 古い口・使われない口

- **古い口（legacy）**: scopes.json に `legacy: {"Sprite": "PxSprite / Render.sprite", "Timeline.soundsBetween": "Timeline.soundsOnClock", ...}`。**`Mod` と `Mod.名前` の両方**を書ける（迷いのお題の半分は `soundsBetween`・`withPostStack` のような宣言単位の古い口）。候補は pub-review-merge #14 の「ノード系の描き方」（Rect・Sprite・Polygon・Arc・Text・TileLayer…）。guide の api の当たりでは **隠さず沈める**: 同じ点なら新しい口の後ろへ並べ、行に `（古い口 → PxSprite）` を付ける。隠さない理由: 古いゲームを直す AI が引けなくなると見落としの方が高く、`Mod.名前` の名指しでは必ず出す。隠すのは「次のリリースで移行メモ（migration）に載せ、外のゲームの使い手が 0 になった」後で、人の判断（第 3 問）。
- **layers.json との関わり**: `frozen.unusedPub`（299 本の凍結リスト）は「engine の中に呼び手が無い pub」で、ゲーム用の道具（`publicApi` に理由つきで残す 11 件）も混ざる。**legacy の元にはしない**（Sprite.make などは載っているが、Bezier のように使われる物もあり、使われない＝古いではない）。使い方は 2 つだけ: ① legacy の候補を挙げる時の材料（Sprite・Rect… の宣言が unusedPub にどれだけ載るか）② 検査: legacy に挙げた Mod が digest に無ければ止める。unusedPub・publicApi は変えない（`fge layers freeze` の持ち物）。
- **`plannedOrigin` との違い**: plannedOrigin は「別の持ち主へ出す予定」（凍結検査の対象）、legacy は「古いので沈める」。同じ Mod が両方に載ってよいが、混ぜない。
- 沈めの強さは docsearch.json に `legacyFactor`（例 0.5）として置き、recall の床（`testdata/recall/floor.json`）で下がらないことを確かめる。

## 5. 効き目の測り方（go の測りが門・claude -p は人の承認の後）

1. **go の測り（claude -p なし・無料・S0 の直後）= S1 以降の go/no-go の門**。**固定の問い 20 本を測る前に下の表で凍結した（12-07・結果を見て直さない）**。前（今の guide）と後（scope の絞り・legacy の沈め・Mod まとめの 3 通りと、全部）で引き、次を数える: ① **上位 8 件に入る範囲外の件数**（絞りが手数に効くかはここで決まる）② 期待の語の順位 ③ 出力の行数。
   - 出す条件（どれか）: 20 問のうち 6 問以上（3 割）で上位 8 件に範囲外が入る、または Mod まとめで行数の合計が半分以下。**かつ**期待の語の順位が下がった問いが 0 本。
   - **どれも満たさなければ S1 以降を止め**、legacy の沈めと Mod まとめだけを入れる。止まった時の見積もりは **約 1.75 日**（S0 0.75＋門 0.25＋S3 0.25＋Mod まとめの出し方 0.5。§6 と同じ数）。
   - 数える種類は guide の既定（全種類）と `--kind api` の 2 通り。範囲外は api と module の origin=engine だけが数に入る（guide・skill・doc は絞らない）。
   - 開く scope は設定ごとに固定: **P＝2d-pixel のゲーム（core＋2d-pixel）**・**D＝3d のゲーム（core＋3d）**。どちらも `topics` を具体にした設定（`2d-smooth`・`novel` を除き web・tools は開かない）。
   - 固定の 20 問（`q` は `bin/fge guide` に打つ語・期待は宣言の名前か Mod）:

| # | 設定 | q | 期待 | 元のお題 |
|---|---|---|---|---|
| 1 | P | `sprite 描く` | `PxSprite.draw` | px-sprite-draw |
| 2 | P | `中心 四角 置く` | `RawDraw.boxAt` | place-center-box |
| 3 | P | `傾ける 1周` | `Render.turned` | turn-item-fraction |
| 4 | P | `効果音 時計 時刻表` | `Timeline.soundsOnClock` | clock-sounds-on-clock |
| 5 | P | `後がけ ブルーム 毎コマ` | `App.withPostStackParams` | poststack-2d-flicker |
| 6 | P | `light` | `Render.lightAt` | light-pool-center |
| 7 | P | `y ソート` | `Depth.orderAt` | y-sort-2d |
| 8 | P | `手前 クリック 当たり` | `SortingLayer.pickFrom` | click-front-layer |
| 9 | P | `追いかける 壁` | `Steering.chase` | enemy-chase-grid |
| 10 | P | `camera` | `Camera`（Mod） | （範囲外が出やすい語） |
| 11 | P | `headless gif` | `HeadlessRender.renderGifFull` | headless-gif-full（tools の scope が常に範囲外になる確かめ） |
| 12 | P | `ピクセル アニメ 歩き` | `PxSprite`（Mod） | pixel-walk |
| 13 | D | `金属 つや` | `Scene3d.withMetallicRoughness` | pbr-metal-sphere |
| 14 | D | `後がけ 夕方 ブルーム` | `PostStack`（Mod） | post-stack-dusk-town |
| 15 | D | `同じ形 大量 毎コマ` | `MultiMesh3d.build` | same-shape-moving |
| 16 | D | `1 体 色 変える` | `Scene3d.withTint` | few-pickable |
| 17 | D | `歩く 壁 止まる` | `CharacterBody3d.moveAndSlide` | walk-3d-collide |
| 18 | D | `効果音 時刻表` | `Timeline.build` | sfx-on-timeline（3d でも core の語＝変わらないはずの対照） |
| 19 | D | `light` | `Light`（Mod の頭） | （範囲外＝2D の光が出やすい語） |
| 20 | D | `camera` | `Camera3d`（Mod） | （範囲外＝2D の Camera が出やすい語） |

   - 期待の順位は、期待の Mod（と名前）に当たる最初の件の順位（Mod まとめは Mod の順位）。出力に出ない（上位から落ちた）時は「圏外」。
2. 見込みの注意: 「迷い」の 10 題（Sprite/PxSprite・Render.at/boxAt・soundsBetween/soundsOnClock・withPostStack・lightAt/glowAt…）は**同じ scope の中の取り違え**なので scope では減らない。効くのは legacy の沈めと Mod まとめ。scope が効くのは 3D・ブラウザ版の語（`light`・`camera` など）。
3. **claude -p（人の承認の後）**: 前後で同じ組を `make agent-eval REPEAT=3` で流し、`make agent-eval-compare A= B=` で並べる。**流すゲームは絞りが効く設定にする**: game-starter を `topics: ["2d-pixel"]`、game-starter-3d を `["3d"]` にした作業場のコピーで（テンプレ本体を変える話は問い 1）。`["all"]` のままだと前後で差が出ない。**前も後も topics を変えた同じ作業場のコピーで流し、違いは guide の bin（scopes.json の有無）だけにする**（topics を変えると `make sync-agents` で早見表が小さくなり、agent-eval の `gameTopics` がお題を飛ばすので、topics の効き目と scope の効き目を混ぜない）。
4. 見る物: 点（本命の strict）・入力 token・ターン数・guide の呼び数と 1 回の出力行数。点が下がった題は、範囲外へ落ちた当たりが答えだったかを見る（見落としの検査）。
5. 費用の目安（agent-eval.md の表）: 1 回分 約 6 分・$6、3 回分 約 20 分・$18。前後・2 ゲームで $36 前後。

## 6. 段と見積もり（go の変更が主。**engine の Flix のコードには触らない**。digest の生成器も変えない）

| 段 | 直すファイル | go のテスト | 見積もり |
|---|---|---|---|
| S0 下書きと足場 | 新 `go/internal/scopes/`（読み込み・割り当て・origin・cover・開く scope の計算・requires の循環検査・plannedOrigin の凍結検査）・`go/cmd_scope.go`（`scope draft`・`scope check`） | 小さな manifest と digest の fixture。3d を `uses` する架空プラグインで「開く scope が絞りへ効く」例・循環・未知名・origin 不明・plannedOrigin の増加を止める | 0.75 日 |
| **門** go の測り | 測りの台本（go のテスト内か `scope measure`・一時） | §5.1 の 20 問 | 0.25 日。**効かなければ S1 以降を止める分岐** |
| S1 表を決める | `bin/lint-rules/scopes.json`（手で直す・例外 25〜35 本）・`make lint ONLY=scopes`・`bin/lint-rules/stage-engine.json` | 全 Mod が付く・未知 scope・効かない規則・消せる例外 | 0.75 日（人の確認 15 分を含む） |
| S2 guide | `go/internal/doclookup/{index,guide,rules}.go`（Item.Origin・Scope・絞り・`--scope`・範囲外の 1 行・Mod まとめの出し方）・`go/cmd_doclookup.go`・`bin/lint-rules/docsearch.json`（topics は公開済みの `agentdocs.Choose` を使う。新しい口は作らない） | topics が無い・all・engine の根（Choose の Source 3 つ: project.json・自動の判定・目印が無いので全部）・Mod まとめで recall の床の数え方が変わらない・module の Mod 名の取り出し・`route` と `bin/fge api` の名指しが絞られない・当たり 0 件で範囲外 3 件を出す順・origin が path の頭で決まる。recall の床を更新 | 1.25 日 |
| S3 legacy | scopes.json の legacy（Mod と宣言の両方）・index の沈め・行の印 | 宣言単位・同じ点で新しい口が先・名指しは出る | 0.25 日 |
| S4 配る・文書 | `agents-pack/AGENTS.core.md`（guide の使い方 1 行）・`docs/agent-eval.md`・migration | `make sync-agents` の差・agentdocs の既存テスト | 0.25 日 |
| S5 測る（人の承認の後） | なし（記録は agent-eval/history） | — | 流し 1 時間・読み 0.5 日 |

合計 約 3.25 日（門で止まれば S0＋門＋S3＋Mod まとめの出し方で約 1.75 日。§5.1 と同じ）。go の変更だけで engine 本体の再ビルド・Flix のテストは要らない（流すのは担当 1 人）。

## 7. 見込みの数（docs/api-digest の宣言行 3,406 本・置き場からの下書き）

| scope | 宣言行 | 備考 |
|---|---|---|
| core | 約 2,265＋約 60 | 常に開く。Yarn 77 を含む。scene3d の Hit・Vec3・Mat4・Quat（56 宣言）と engine_world の混ざりの一部は core へ戻す |
| 3d | 約 780（840 から減る） | 誤りを直した分。正確な数は S0 の draft で出す |
| tools | 197 | |
| 2d-pixel | 74 | |
| web | 30 | |

- 2d-pixel のゲーム（core＋2d-pixel）が見るのは約 2,400 本（70%）。範囲外は約 1,000 本（30%）。3d のゲームは約 3,100 本（9% 減）。
- **本数の減りは 3 割強で小さく、手数の見込みは別**（出るのは上位 8 件だけ）。本数でなく §5.1 の「上位 8 件に範囲外が入る件数」で判断する。語ごとの当たりの行数は `light` が約 203→88・`camera` が 54→31・`sprite` は 105→100。sprite は scope でなく legacy の沈めと Mod まとめで効かせる。
- 数は digest の `pub` 行の近似（refactor 索引の pub 5,144 とは単位が違う）。S0 の draft が本物の数を出す。

## 8. 人へ聞く問い（2 つ・推し付き）

決定済みの 3 つ（Mod 単位・置き場から／2d-pixel は engine の scope・test-flow は check・all は絞らない・RichText は talk へ／古い口は沈めるだけ）は問いから外した。

1. **テンプレ（game-starter 2D・game-starter-3d）の `topics` が `["all"]` のままだと、新しいゲームでは scope の絞りが 1 件も効かない**（決定②の「all は絞らない」は守ったまま、効き目が 0 になる食い違い）。どうするか。
   - 案 a（推し）: テンプレの topics を具体にする（2D は `["2d-pixel"]`、3D は `["3d"]`）。all は「明示で全部」の意味に限り、決定②と食い違わない。ただし topics は AGENTS.md の早見表の載り方も決めるので、新しいゲームの AGENTS.md が小さくなる副作用がある（それは topics の本来の目的）。範囲外は件数で見え、`--scope all` で広げられるので、見落としの保険はある。hd2d などほかのテンプレは触らない。
   - 案 b: topics は変えず、project.json に guide だけの別の欄（`agentDocs.guideScope`）を足す。早見表は変わらないが、欄が 2 つになる。
   - 案 c: all の時だけ `Detect`（素材の目印）で推定して絞る。決定②の「all は絞らない」と**食い違う**ので、推しではない。
2. **UiDialog・UiTypewriter（会話ウィンドウ・文字送り）も talk へ出すか**（RichText は決定済み）。engine の src の使い手は UiTypewriter→UiDialog だけだが、templates は索引の外で、game-starter が使っていれば talk を入れないと 2D の会話窓が消える。**推し: 先に templates の使い手を数え（S0 の前・refactor を各テンプレで）、2D テンプレが使うなら engine に残し、使わないなら talk へ。**

## 10. プラグインの依存・呼ぶ向き・Mod の振り分け（人の決定: talk はプラグイン・novel と rpg は talk の子）

今回の段では何も移さない。表と足場の形だけ。

### 10.1 依存の宣言
- 宣言（将来の `plugin.json` 相当）に `uses: [engine の scope…]`・`requires: [プラグイン名…]`（将来の `engine` 版の欄は空けておく）。例: `talk: uses [ui, audio-time]`（今は core なので実質何も開かない）・`novel: requires [talk]`・`rpg: requires [talk]`。**例は core 以外の scope でテストを書く**（§2.4）。
- 入れる時は `requires` を**推移的にたどり**（novel → talk）、集めた `uses` の scope を全部開く。開く scope ＝ `core` ∪ topics ∪ 入れたプラグイン（推移）の `uses`。
- **循環は検査で止める**。宣言に無いプラグイン・scopes.json に無い scope 名も止める。
- 今回作るのは宣言の型・開く scope の計算・循環検査とそのテストだけ。プラグインの実体・`plugins` 欄・配る仕組みは作らない。

### 10.2 呼ぶ向き
- 許す: **子 → 親**（novel → talk・rpg → talk）・プラグイン → engine。**禁止**: engine → プラグイン・親 → 子・兄弟どうし。
- layers と同じ考えで止められる（参照ごとに（する側 origin, される側 origin）を refs.tsv から数え、`requires` から作った許す組以外が 1 件でもあれば止める）。**プラグインが 0 個の間は、この一般検査は何も止めない。**今日から効くのは §2.4 ③の `plannedOrigin` の凍結（engine → talk 候補の参照数を今の 1 件に凍結）で、今回入れる検査はこれ（と §2.4 ②）に 1 つにそろえる。
- 今ある逆向きは 1 件だけ（索引で確認）: **`Flow.vocabJson` が `Yarn.escape` を呼ぶ**。`Yarn.escape` は JSON の文字列を逃がすだけなので、直し先は **engine/core の JsonCodec（JSON の文字列を作る口）に 1 つに決める**（移す段の 5 分仕事。今回は直さない）。
- 索引（resolved）は engine の src・test だけ。templates・bench は外なので、ゲーム・テンプレから talk への向きは `cd templates/<名前> && bin/fge refactor usages …` で別に数える（S0 の前・問い 2）。

### 10.3 今の Mod の振り分け表（refs.tsv で、自分以外の src から参照する Mod と test ファイル数）
| Mod | 他の src から参照 | test | 行き先（案） | 理由・迷い |
|---|---|---|---|---|
| Yarn（Yarn 系の中心） | Flow だけ（`escape` 1 か所） | 5 | **talk** | 逆向きの 1 件を先に JsonCodec へ外す |
| YarnRunner | 0 | 4 | **talk** | |
| YarnCommands・YarnCommands.Param | 0 | 1 | **talk** | |
| YarnStorage | YarnRunner だけ | 2 | **talk** | セーブの口は engine に残る |
| RichText | UiDialog・Yarn だけ | 3 | **talk**（決定②） | 移す時は layers.json の ui の役の説明（RichText・メニュー）も直す |
| UiDialog・UiTypewriter | UiTypewriter→UiDialog だけ | 1・1 | **未定（問い 2）。数え終わるまで plannedOrigin に入れない** | game-starter 2D・3D の使い手は 0 件（12-07 数えた・notes）。rpg-starter・sound-novel-starter・retro3d-horror-starter は使う。決めるまで凍結の対象にしない |
| TextDraw・UiMenu・UiFocus 系・Timeline・SceneSeq・Clock・Worldline | 多数 | 多数 | **engine に残る** | 汎用 |
| Journey・Calendar | 0 | 1・1 | **今は engine** | rpg 以外（シム）も使う。templates を数えてから |
| novel 専用・rpg 専用の engine の Mod | **無い** | — | novel・rpg | 中身は templates（`Cast`・`Commands`・`NovelBeat`・`Page`…）・docs/novel.md・guide の節・お題 |
| Go 側（`bin/fge yarn`・`go/internal/yarn`・`go/internal/talk`） | — | — | **talk** | 今回は触らない |

engine の Mod で talk へ行く物は 約 8 Mod・digest で約 85〜95 行。

### 10.4 guide の節・topics の振り分け（変えるのは将来。今は何も変えない）
| 今 | 将来の置き場 | 条件 |
|---|---|---|
| 節 `talk`（7 行）・guide/talk.md | プラグイン talk の guide の行 | 親。novel・rpg を入れると一緒に出る |
| 節 `novel`（17 行）・guide/novel.md・docs/novel.md・topics の `novel` | プラグイン novel の guide の行 | 子。入れると talk も出る（topics `novel` は互換で残す） |
| agent-eval の novel・talk の題（`engine.json` で novel を含む行 約 18・正確な数は agent-eval-refresh の組が持つ） | 各プラグインのお題の束 | 今のまま |
| rpg | 節が無い（rpg-starter だけ） | プラグイン rpg を作る時に節を起こす |

## 9. やらない事

- layers.json の役・unusedPub・publicApi は変えない（Mod 名も変えない）。api-digest の生成器と書式は変えない。
- novel の scope・novel 向け API の絞り・早見表の novel 節と talk 節・agent-eval の novel のお題・topics の `novel` は今のまま（scope は触らない）。プラグインの読み込み・project.json の `plugins`・配る仕組みも作らない。
- engine の Flix は触らない。go のビルド・テスト・claude -p はこの計画の段では流していない。
