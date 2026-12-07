# レイヤー分けの計画 第 3.1 版（役割で分ける・12-06・計画だけ。ソースは触っていない）

第 3.1 版: レビュー 3（plans/layer-split.review3.md・84 点 GO）の残る穴 5・小さな直し・9 節の漏れ 2・見積もりを入れた（notes.md の「第 3.1 版」節）。
第 2 版へのレビュー（plans/layer-split.review2.md・76 点・新必須 N1〜N6）に沿って直した。直した点は plans/layer-split.notes.md の「第 3 版」節。
第 1 版へのレビュー（plans/layer-split.review1.md・62 点）の直しは第 2 版のまま入っている。
材料: plans/layer-inventory.md（数字の元）・refactor の索引（build/refactor/spans-resolved.{decl,refs}.tsv・12-06 05:19）・
スパイク（plans/layer-split.spike.md）・過去コミット（git log 900 本）・docs/flix-conventions.md 193〜221 行・Makefile・go の道具。
数え方: **役をまたぐ辺は索引の参照（def-use・type-use・case-construct・case-pattern）を、ファイル → 役に振って機械で数えた**
（同じ役の中の参照は数えていない。台本は scratchpad の `v2/*.py`。段 0 で `bin/` へ正式に置く）。**数えた対象は src だけ（test は入っていない）**。
索引外は字の出現の見積もり（engine_web・外のゲーム・テンプレ・bench）と明記する。

## 0. 結論

- **「役割（役）」と「package」は別の物として決める。** 人の軸（性能はここ・表現はここ）は**役**で答える。package に割るかは別の判断で、
  型検査の総量・RAM・build/ 容量・Makefile と go の書き換えに見合う所だけにする（6 節）。
- **おすすめの案は B**（package は今の 4 のまま・役の manifest と lint。6.4 節。最終決定は人）。理由はスパイクとレビュー 2 の 3 点:
  ① 人の軸は B で全部足りる。② 今の 4 package は C' の境とほぼ同じ（renderer の 135 ファイルは全部 render_gl・backend_cpu の 33 ファイルは全部 engine_tools）。
  ③ A' は型検査の CPU が今の約 2.7 倍になるのに、5 題で B より良かった所は「逆向きがコンパイルで止まる」だけで、それは索引を読む lint で代わる。
- 役は **14 + 組み立て 1**（1 節）。第 1 版の 18 役（renderer を 4 区画に割った 17 役＋組み立て）から、render_core・backend_gl・backend_webgpu・desktop を
  **1 つの役 `renderer`（区画 4）にまとめた**。過去コミット 50 本を当てると、18 役で 1 役に収まるのが 18/50、まとめると 30/50（7 節。単位の大きさも並べた）。
- **「性能はここ・表現はここ」は問いごとに 1 役で引ける表にした**（2 節）。この表は manifest から生成する（13 節）。
- **DAG は機械で確かめた**（3 節）。第 1 版の振りは 22 組・677 参照が逆向きだった。直した振りは **9 組・166 参照**。うち役の境をまたぐのは **20 参照**、
  残る 146 は renderer の区画の間（plan・gl・webgpu・desktop）。
- **守り方は型 → lint → docs の順**（13 節）。外に出さない物は `Internal`・不透明型で型が止め、向き・登録・ラベル・使われない pub は索引を読む lint が止め、
  問い→役の表は manifest から生成する。「linter を強くするか」への答えは「はい。ただし型で閉じられる所を先に閉じ、向きは lint が主」。
- **Flix の制約を計画へ反映した**（N1）: 動かせる単位は**ファイル（子の mod 1 つ）**で、def や型をファイルの間で動かすと名前が変わる。
  このため「根の型を `Render3d/Types.flix` へ」の段 3 は名前が変わる書き換えになり、どの案でも package の境にならないので**合計から外して後回し**にした（4.2・7 節）。
- **役は今の package をまたぐ**（N3）。manifest に役ごとの package の列を持ち、はみ出し 9 本は engine へ寄せる（1.1 節・段 2）。
- 置き場の決め（a〜d）は「テストの道具」と「テストだけが確かめている公開 API」に分ける（5 節）。別 package の test が使う道具は `engine/testkit/` に置く（N5）。
- 区画 LOD の計画（plans/cell-lod-engine.md）との順番は 14 節。
- **見積もり**（段 3・7 は別）: 案 B は **16〜21 h**（段 0・1 だけなら 9.5〜11.5 h）。C' は 19〜25 h・A' は 42〜60 h（7 節の表と同じ）。

### この計画の「層」の言葉（flix-conventions の物差しとの関係）

docs/flix-conventions.md の「層を置く物差し（実装が 2 つある所にだけ）」は**抽象の境目**（interface を挟む所）の決まり。この計画の「役」は**ファイルを置く区画の名前**で、
**抽象の境目は 1 つも増やさない**（役の間に interface・effect の口を新設しない）。package に割る場合も、境は今 flix-conventions 201 行にある `RenderList`・backend の境目
（実装が 2 つある所）だけを抽象の境目とし、ほかの境は Flix の名前の見え方を変えるだけの作業上の境にする。呼び方は「役」で統一し、「層」は物差しの文脈だけに使う。

### Flix の事実（案を比べる前提・N1 で直した）

- **1 つの mod は 1 つのファイルに書く**。同じ `mod X {` を 2 ファイルに書くと `Duplicate module`（スパイク 2 節の 1）。
  `Render3d` の 71 ファイルは、根の `mod Render3d`（Render3d.flix の 1 本だけ）のほかは `mod Render3d.GlRows` のような**子の mod**（1 ファイル 1 つ）。
  **動かせる単位はファイル（＝mod 1 つ）**。def や型をファイルの間で動かすと `Mod.名前` が変わる（旧名を残せるのは record の `type alias` と薄い def だけ。enum と case は alias で運べない）。
- 各作業場（`.layers/<層>`）は閉包のソースだけを束ね、下の package のファイルから上の package に置いた物は見えない（Makefile 36〜38 行の WhyNot：0.78 から fpkg を依存にできず、閉包のソースを毎回組み直す）。
  fpkg を lib/ に置いても素の名前で届かない（スパイク 2 節の 3）。
- だから **動かせる単位＝ファイル ≦ 役の振りの単位**。役はファイルに振る（同じ mod の根と子で役を分けてもよいが、引く側が上の役になる向きだけ）。
  第 1 版が 4 def を同名 mod のまま別の層へ置いた案（Scene3d・Decal3d → shading）は、書けないので取り下げた（4.1 節）。
- 役と package の関係は「役の境 ≦ package の境」**ではない**（今は 6 つの役が 2〜3 package にまたがる。1.1 節）。lint は「役の向き」と「package の閉包」の両方を見る（13 節 L7）。

## 1. 役の表（manifest の source は `bin/lint-rules/layers.json`。段 0 で作る）

| 役 | 役割（1 行） | 行 / 本 | 依存してよい先（直接） | 純粋 / effect |
|---|---|---|---|---|
| **base** | ベクトル・行列・色・ノイズ・ハッシュ・並べ替え・多角形・Log・文字列の候補出し（Suggest） | 2,458 / 29 | なし | 純粋（Log のみ effect） |
| **platform** | 実機・ブラウザとの口の契約（Platform・RenderTarget・ProjectLoader・BackgroundLoad・ContentCache・AtomicFile・ProcessEnv・ゲームパッド） | 2,019 / 16 | base, scene | effect |
| **scene** | 描く物の記述（DrawCmd・2D の部品・Scene3d/Mesh3d/Camera3d・ShaderDoc・Gltf・Mip・画像と文字の型・Ray3d・当たりの形 CollisionShape2D/3d・Hit） | 14,630 / 87 | base | 純粋（データ） |
| **shading** | 見た目の式（LightModel3d・ShaderGen/Eval/Json・ShaderAst・PostProcess） | 11,536 / 31 | base, scene, platform | 純粋 |
| **framework** | ゲームの土台（ECS・Doc/Schema/JSON・セーブ・Clock・Tween・TaskPool・WarnSink・Grid） | 3,583 / 37 | base, scene, platform | 混ざり |
| **audio** | 音の合成・ミキサー・フェード・Sfx・Emit | 901 / 7 | base, platform, framework | 純粋中心 |
| **physics** | 物理のシミュレーション（PhysicsWorld2d/3d・RigidBody・Collider・CharacterBody3d・PhysicsDoc2d・HitDoc） | 4,978 / 30 | base, scene, framework | 純粋 |
| **drawing** | 作家向けの絵の部品（Render・RawDraw・Px*・Fx・Light/Shadow/Mirror/Daylight・PostStack・Water3d・Material・Terrain・Bezier・SortingLayer） | 10,469 / 52 | base, scene, shading, platform, framework | 純粋中心 |
| **ui** | 画面の部品（UiDoc・UiLayout・Flex・メニュー・RichText） | 4,113 / 22 | base, scene, platform, framework, drawing | 純粋中心 |
| **story** | 台本・時刻表・会話の進行（Yarn*・Timeline・Journey・SceneSeq・Calendar・Worldline） | 2,774 / 10 | framework, ui, audio, drawing | 混ざり |
| **renderer** | 描き手（区画 4 つ。下の表） | 約 33,400 / 135 | base, scene, shading, platform | effect |
| **backend_cpu** | CPU の描き手 SoftRaster・SoftRaster3d・RenderCache・DrawHash・HeadlessFont・ShadowmaskBake | 7,095 / 33 | base, scene, shading, platform | effect（画像） |
| **app** | ゲームループ（App・Flow・Runner・RemoteDebug・HitchDetector）と、app に結ばれた口（Resources・InputMap・Loop・Tape・Annotate） | 11,251 / 39 | framework, drawing, physics, ui, story, audio（と下） | effect |
| **devtools** | 作り手の道具（Headless 描き出し・ReferenceSite/Diff・RenderLint・Filmstrip・GifEncoder・SfxSynth・PropertyTest・Scene3dCheck・RenderManifest・GameLogger・AllocMeter） | 3,233 / 16 | backend_cpu（と下）。**app は引かない**（1.1 の選択肢 a。engine_world の 5 本の振り直し後） | effect |
| （組み立て） | `engine_full/src/full`・`engine_web`（役でなく末端） | 2,495 / 11 | 全部 | effect |

renderer の区画（役の中のタグ。`search --layer renderer:gl` のように絞る）:

| 区画 | 中身 | 行 / 本 |
|---|---|---|
| plan（render_core） | ScenePlan・SceneList・StaticRows・Material・Uniforms・ShaderLibrary・Render3dShaders/Glsl/Wgsl・RenderFrame の合成・RenderPaint の決め・フォント・スプライト | 約 18,900 / 74 |
| gl | Gl*（GlRows・GlStatic・GlScreenPasses…）・RenderTargetGl・RenderBuf・GpuTimer・GlCallLog | 約 2,100 / 14 |
| webgpu | WebGpu*・Render3d/WebGpuRenderer 以下・RenderPaint/Internal/WebGpu* | 8,588 / 34 |
| desktop | LwjglLayer・Lwjgl*・SdlPad・RenderAudio・GlOffscreen・WebGpuOffscreen・GpuOffscreen・WebGpuWindowLayer | 約 3,850 / 13 |

第 1 版との違い:
- **Render3dShaders/Glsl/Wgsl を shading から renderer の plan へ**。これらは `Render3d.Uniforms`・`ProgramKey`・`ScenePlan` を 212 回引く（shading → render_core の逆向き）。式そのもの（ShaderGen・ShaderEval・ShaderAst）は shading のまま。
- **Resources・InputMap・Loop・Tape・Annotate を framework・story・devtools から app へ**（9 節の表）。`App.Frame`・`App.ViewCtx`・`Flow` の型を直接引く口は app の役。
- **Ray3d・CollisionShape2D/3d・CollisionWorld3d・Hit を scene へ**。Camera3d（scene）が Ray3d を引き、Ray3d が CollisionShape3d を引き、Shadow（drawing）が Hit を引くので、当たりの形は「データ」の側に置く。物理のシミュレーションは physics のまま。
- **Display・LoadProgress・ImageData・FontAtlas・TextLayout・PixelBuffer・Gltf を platform から scene へ**（scene → platform の 60 参照を消す）。platform は契約の effect だけに絞る。
- 外へ出す devtools の 2 つの顔: ゲームの中で動く物（Annotate は app へ）と、作る側の道具（Headless・Reference*・Filmstrip・RenderLint・SfxSynth）に分けた。devtools は後者だけ。

### 1.1 役 × package（N3・manifest の `packages` 列）

v2 の振りを今の package に重ねた（索引のファイルのパス。台本 scratchpad/rolepkg.py）。役の主な package と、はみ出し:

| 役 | 主な package | はみ出し（本数） | 直し方 |
|---|---|---|---|
| base | engine 28 | engine_world 1（`Suggest`） | **engine へ寄せる**（純粋・Sort だけを引く） |
| scene | engine 86 | engine_world 1（`Hit`） | **engine へ寄せる**（引く先は engine の中。呼び手は engine_world 25・engine 48） |
| platform | engine 13 | engine_world 1（`ProcessEnv`）・engine_tools 2（`AtomicFile`・`ToolsProcessEnv`） | **engine へ寄せる**。`ToolsProcessEnv`（`snapshot` だけ・呼び手 3・engine_tools の中）は `ProcessEnv.snapshot` と同じ形なので、寄せる時に **ProcessEnv に 1 本化**する（S7） |
| shading | engine 27 | render_gl 4（`ShaderAst` 一式。引く先は自分と標準だけ・使うのは render_gl だけ） | **engine へ寄せる**（ファイルごと・mod 名は変わらない） |
| audio | engine_world 6 | engine 1（`AudioStreamPlayer`） | engine_world へは**動かさない**。**役を scene に振り直す**（Godot の `AudioStreamPlayer` も node の部品）。索引で確かめた: `AudioStreamPlayer` を**引くファイルは自分以外に 0**（src も test も）。引く先は `GameEngine.Audio` の effect だけで、GameEngine は scene なので逆向きは出ない。呼び手 0 なので 5 節の (a)〜(d) のどれかに入る物（段 7 の審査にも載せる） |
| devtools | engine_tools 11 | engine_world 5（`PropertyTest`・`AllocMeter`・`GameLogger`・`Scene3dCheck`・`RenderManifest`） | 下の「devtools の割り」 |

- **はみ出し 9 本**（Suggest・Hit・ProcessEnv・AtomicFile・ToolsProcessEnv・ShaderAst 4 本）を engine へ寄せる。どれも引く先は engine の中か標準だけ。段 2 に入れる（+1 h）。
  ファイルごと動かすので mod 名は変わらず、外のゲームの名前も変わらない（`bin/fge api-diff` と `make check-external` で確かめる）。
- **段 2 の逆向き 9（ShaderLibrary → LwjglEnv の環境変数の読み）を ProcessEnv へ**: ProcessEnv は今 engine_world にあり、render_gl の木（engine＋render_gl だけ・Makefile 1557 行）から見えない。
  **先に ProcessEnv を engine へ寄せてから**この直しに入る（順番を段 2 の先頭へ）。
- **devtools の割り**（N3・人が決める。9 節 #3）: devtools の依存「app と backend_cpu」を同時に見える package は今 engine_full しか無い（engine_world と engine_tools は兄弟）。

  | 選択肢 | 中身 | 良い所 | 悪い所 |
  |---|---|---|---|
  | **a（おすすめ）** | engine_world の 5 本を既存の役へ振り直す（`PropertyTest`・`AllocMeter`・`GameLogger` は framework か app、`Scene3dCheck`・`RenderManifest` は drawing か app。索引で引く先を数えて決めた下の表のとおり）。devtools は engine_tools の 11 本だけで、依存は backend_cpu と下 | 役の向きと package が合う。今のままコンパイルが通る。ファイルを動かさない | 「作り手の道具」の一部が app・framework に混ざる（`search --role` の印で補える） |
  | b | 役 devtools を 2 つに割る（engine_world の 5 本は `devtools_app`・engine_tools の 11 本は `devtools`） | 名前が実態と合う | 役が 15 になる。「1 役に収まる」が下がる見込み |
  | c | devtools を engine_full 側（組み立て）へ移す | 依存が自由 | 組み立て（全部の上）に道具が溜まる。engine_full の check が重くなる |

  選択肢 a の 5 本の振り先（レビュー 3 が索引で確かめた。どれも src の呼び手 0 で、振り直しても逆向きは出ない）:

  | ファイル | 引く先（役・回数） | 呼び手 | 振り先 |
  |---|---|---|---|
  | PropertyTest | app（App）17・base 10・scene 7 | engine_world の test 43 だけ | **app** |
  | Scene3dCheck | base 34・physics（CharacterBody3d）17・scene 31 | test 13 だけ | **physics** |
  | RenderManifest | drawing（ViewProjection）27・base 7・framework（JsonCodec）3 | test 11 だけ | **drawing** |
  | AllocMeter | engine の宣言を引かない（標準と Java だけ） | test 26 だけ | **framework** |
  | GameLogger | base（Color）4。`eff GameLogger` を持つ | 0（engine・テンプレの .flix に名前の出現も 0） | **framework**。ただし 5 節の (d) 消す候補（外のゲームを段 7 で確かめる） |

  engine_world の登録は名前の頭の語の表で持つ（13.2 の L2）。「`layer-assign.tsv` の 1 手が無い」のは engine（フォルダの規則）と render_gl（区画の式）だけで、
  engine_world は頭の語が既にある時を除き `bin/fge layers add <ファイル>` の 1 行が残る。
  engine_world にフォルダを役で切る案（ファイルの移動・mod 名は変わらない）は B では採らない（lint-rules の skip のパス 17 本と根の symlink が全部動く）。

## 2. 「ここを開く」早見（問いごとに 1 役）

この表は `bin/lint-rules/layers.json` の `questions` から生成する（13 節 D1）。手で直さない。

### 性能

| 困りごと | 開く役（区画） | 補足 |
|---|---|---|
| CPU が重い（描く準備）。**draw call の数・間引き・バッチ・持ち越しを減らす** | renderer（plan） | `scene3dCounts#batchBreaks`・`--top` |
| 1 つの draw・1 つの pass を軽くする（GPU が重い・shader が長い・分岐が多い） | shading（式）。pass の数・影の地図の数なら renderer（plan の `ScenePlan.ShadowCasters`）、ポストの段の数なら drawing（`PostStack`） | 「数を減らす＝renderer(plan)／drawing(PostStack)」「1 つの式を軽くする＝shading」の 1 行で決める |
| 2D の draw call・同じ絵が多い時の置き方 | drawing（Render・MultiMesh2d の置き方）→ 描き方の決めは renderer（plan） | 置く側を先に見る |
| GL でだけ／WebGPU でだけ遅い | renderer（gl／webgpu） | 2 つの区画は同じ plan を流す。**段 3 までは GL の driver が plan 区画の 4 本（Render3d 根・Paint・Frame・Shadow）にある**ので、GL の遅さは gl 区画と合わせてこの 4 本も見る |
| 物理が重い | physics | |
| UI が多くて重い | ui | |
| 描く物を組み立てる CPU（Scene3d の with 連鎖・record の大きさ） | scene | |
| ヒッチ・起動・毎コマ全体 | app | `App.withDiagnostics`・HitchDetector |
| make render-all・スナップショットが遅い | backend_cpu | |
| 型検査・テストが遅い | その役の `--top` | 役ごとに測れる（B は package が変わらないので `--top` を役で絞る） |

### 表現（足したい物ごとに 1 役。1 つの変更が複数の役にまたがる時は順が固定）

| やりたい事 | 開く役 | 例 |
|---|---|---|
| **新しい種類の物を描けるようにする**（欄・図形・光の種類の宣言） | scene | Scene3d に欄を足す・ShaderDoc に材質の宣言を足す |
| **光・材質・ポスト・水の見た目の式を強くする** | shading | ShaderGen の式・LightModel3d・PostProcess |
| **作家が呼ぶ口を足す**（部品・レシピ） | drawing | Light・Water3d・PostStack の引数・Fx |
| 2D の絵の作り込み（ドット絵・粒・光・ポスト） | drawing | |
| 音の見た目 | audio | |
| UI の見た目 | ui | |
| 描き手が GL・WebGPU・CPU で食い違う | renderer の食い違った区画（または backend_cpu）＋ docs/backend-parity.md の表 | |

水は Water3d（口＝drawing）と水の式（shading）の 2 役にまたがる。「新しい見た目を足す」は**宣言（scene）→ 式（shading）→ 作家向けの口（drawing）**の順に、1 つずつ別の問いとして 1 役に引く（1 役に引けない時は問いを割る）。

## 3. DAG の機械検査（M1）

**やり方**: 索引の参照 198,178 件のうち、宣言に解決できた 103,932 件（残りは標準ライブラリ）から、`src` 側のファイルを役に振り、役をまたぐ向きを数える
（役をまたぐ参照が 16,573 件。同じ役の中は数えない）。許す向きは 1 節の表。
**数えた DAG の前提**: 振りは **18 役（renderer を 4 区画に割った 17 役＋組み立て 1）・src だけ（test は入っていない）**。
test が引く向きは 5.2 節の「引く物の一番上の役」で振るので、test からの逆向きは出ない（test は何でも引ける）。

### 3.1 第 1 版の振り（v1）の逆向き: 22 組・677 参照

| 向き（逆） | 参照 | 中身 |
|---|---|---|
| shading → render_core | 212 | Render3dShaders/Glsl/Wgsl → ProgramKey・Uniforms・ScenePlan |
| render_core → backend_gl | 135 | Render3d 根・Paint・Frame・Shadow → Gl*・RenderTargetGl |
| app → devtools | 83 | App → Annotate 61・Suggest 8・ProcessEnv 14 |
| scene → platform | 60 | Scene3d → Display・Model3d → Gltf・Text → FontAtlas・Texture3d → ImageData |
| backend_webgpu → backend_gl | 44 | WebGpuWindowLayer → LwjglLayer・WebGpuOffscreen → GlOffscreen・WebGpuTimer → GpuTimer |
| backend_gl → backend_webgpu | 20 | GpuOffscreen → WebGpuPaint・LwjglLayer → WebGpuWindowLayer |
| backend_cpu → devtools | 18 | HeadlessRender → ReferenceSite・Filmstrip・GifEncoder・RenderCache |
| math → scene/physics | 31 | Ray3d → Mesh3d・Scene3d・CollisionShape3d |
| framework → app | 15 | Resources → App 11・InputMap → App 3・Loop → App 1 |
| story → app | 15 | Tape → Flow 15 |
| scene → shading | 9 | Texture3d → Mip 5・MaterialBuild/Decal3d/StaticBatch → ShaderGen 4 |
| shading → platform | 9 | ShaderEval → RenderUtil・PostProcess → Log |
| framework → drawing | 8 | Bezier → Render.PlacedItem・RawDraw |
| drawing → ui | 5 | LightDoc・TerrainDoc・FxDoc → UiDoc.colorOf |
| そのほか 7 組 | 13 | SfxSynth → RenderCache（audio→devtools 3）・Shadow → Hit 3・SortingLayer/AudioMixdown → App 3・story → Suggest 2・DocSpec → PaletteExport 1・Color → RenderUtil 1 |

第 1 版の「循環は 3 つ」は少なかった。**1 件ずつなら直せるが、「どれを同じ役に置くか」の決めそのものを変える量**だったので、役を決め直した（1 節）。

### 3.2 直した振り（v2）に残る逆向き: 9 組・166 参照（うち役の境 20・区画の間 146）。解き方

| # | 向き | 参照 | 中身 | 解き方 |
|---|---|---|---|---|
| 1 | renderer の plan → gl（根） | 134（区画の間） | `Render3d.flix` 根・`Paint.flix`・`Frame.flix`・`Shadow.flix` が GlRows・GlStatic・RenderTargetGl を呼ぶ | **凍結して後回し**（段 3・4.2 節）。どの案でも package の境にならず、名前が変わる書き換えになる |
| 2 | webgpu → gl | 11（区画の間） | WebGpuTimer・WebGpuPaint → GpuTimer | **移す**: GpuTimer（205 行・GPU のタイマー）を plan 区画へ（ファイルごと・mod 名そのまま） |
| 3 | scene → shading | 9（役の境） | Texture3d → Mip 5・MaterialBuild/StaticBatch/Merge → ShaderGen 4 | **移す**: SpecKey（481 行・外への依存は ShaderDoc・Color・Vec2 だけ）を scene へ。`ShaderEval.TexData` を scene へ下ろし alias を元に残す。Mip は scene（4.1 節） |
| 4 | drawing → ui | 5（役の境） | LightDoc・TerrainDoc・FxDoc → `UiDoc.colorOf` | **口を切る**: `colorOf`（色の文字列の読み）1 def を DocJson 側へ移し、UiDoc の側は元の名前の def で包む。API の名前は変えない |
| 5 | scene → platform | 2（役の境） | Gltf・Model3d → `ProjectLoader.Internal.gltfOptionsOf` | **口を切る**: `gltfOptionsOf` 1 def を Gltf の側へ移す（Internal の def） |
| 6 | drawing → app | 2（役の境） | SortingLayer → `App.ViewCtx` | **口を切る**: ViewCtx を引く 1 def を app 側の薄い入口にする（公開 API の名前が変わるなら**事前相談**。9 節） |
| 7 | audio → app | 1（役の境） | AudioMixdown → `App.Sustain` | 同上（1 def） |
| 8 | backend_cpu → devtools | 1（役の境） | RenderCache → Filmstrip | **口を切る**（1 参照） |
| 9 | plan → desktop | 1（区画の間） | ShaderLibrary → LwjglEnv | **口を切る**: 環境変数の読みを ProcessEnv へ。**先に ProcessEnv を engine へ寄せる**（1.1 節。今は engine_world で render_gl から見えない） |

どの逆向きも、`bin/fge layers check` の**凍結リストへ件数つきで入れ**、段 2 で 1 件ずつ減らす。新しい違反だけ止める（forbid 規則と同じ形）。
段 2 の後に残るのは #1 の 134 だけ（区画の間で、役の境は 0）。

**M1 の変更で第 1 版の「人が決める 11 項目」の答えが出たもの**: 項目 3（Flow は app のまま）・4（GameEngine は scene）・6（story は独立。ただし Tape が app へ移ったので Tape→Flow は消え、story の外への参照は framework・ui・audio・drawing だけ）・8（Bezier は drawing、Curve・Hash01・Grid は framework のまま）。

## 4. 難所 2 つの解き方（M2・M3）

### 4.1 scene ⇄ shading（M2）

第 1 版の「Scene3d・Decal3d の 4 def を shading のファイルへ移す」案は取り下げた。**呼び手が `Scene3d.material`（公開の入口）と MaterialBuild の def 5 つ**で、4 def を動かすと材質の組み立てが scene の単独の check で解けず、Scene3d の芯が shading へ付いていく。さらに同名 mod の def を別ファイルへ置く事は Flix で書けない（N1）。

1. `ShaderGen.hashMaterial`・`eqMaterial` の実体は `ShaderGen.Internal.SpecKey`（481 行・子の mod の 1 ファイル）。依存は ShaderDoc 52・Color 5・Vec2 3 と標準だけ。**SpecKey のファイルを scene へ下ろす**（子の mod はファイルごと動かせる）。
   `ShaderGen.hashMaterial`・`eqMaterial` は SpecKey を呼ぶ薄い def として shading に残し、scene 側（MaterialBuild・StaticBatch・Decal3d.Internal.Merge）は SpecKey を直に呼ぶ。外からの名前は変わらない。
   **名前の選択肢（S5・9 節 #6）**: (i) `ShaderGen.Internal.SpecKey` のまま（動かすのはファイルだけ・呼び手の書き換え 0）。(ii) **`ShaderDoc.Internal.SpecKey` へ改名（おすすめ）**。
   scene に置くのに名前が `ShaderGen`（shading）では `search --layer shading` の答えと食い違う。Internal で外のゲームに出ない（呼び手は ShaderGen 5・MaterialIntern 1・test 83）ので、書き換えは 89 箇所・機械の置換で済む。
2. `ShaderEval.TexData`（record の alias・Mip から 5 参照・SoftRaster が 24）を **scene へ下ろして `ShaderEval` に `type alias TexData = …` を残す**（record の alias は旧名が通る。確かめは段 2 の先頭の 1 本のテスト）。
   scene 側の名前は段 2 の先頭で決める（例: `Mip.TexData`）。
3. **Mip（207 行）は scene に置く（1 案に決めた）**: 1 節の表も scene。`Mip` が `ShaderEval.TexData` を引く 5 参照は、上の 2 で TexData が scene に下りるので scene の中。
   `ShaderEval → Mip.lodOf` は shading → scene で下向き。3.2 の #3 の「Mip 5」は Mip を shading に振って数えた物で、振り直すと同じ役の中になる（段 0 の台本で数え直す）。
4. `ShaderGen.Wgsl.copyBinding → Scene3d.maxMaterialTextures` は shading → scene で下向き。引数へ直す必要は無い。
5. 「同名 mod を役に割る」ことは Flix で書けない（N1）。**動かすのはファイル単位**。

### 4.2 renderer の根（M3）と backend の向き（段 3 は後回し）

事実（索引・字の出現で確認）:
- 向きは第 1 版の逆。**`LwjglLayer`（デスクトップの入口）が WebGpuWindowLayer 39・WebGpuPaint 24・WebGpuRenderer を引く**。`engine_web` は `GlContext` 14・`GlConst` 18・`WebGl2` 2・`RenderFrame` 3 を引く（WebGL2 の代わりの道・索引外の字の出現）。
  つまり**入口（desktop・engine_web）が gl と webgpu の両方の上**にある。gl と webgpu は互いに引かない形に直す（3.2 の #2・GpuTimer を plan へ）。
- **根の `Render3d.flix`（918 行）は GL の driver であり、同時に状態の溜まり場**: 85 のシンボル（`Render3d.State` 121 参照・MeshDraw 72・TextureSource 42・TextureSlot 27 …）を他のファイルが 692 回引く（Material 95・ScenePlan 62・Shadow 59・ShaderLibrary 49 …）。
  根を gl に置くと plan → gl が 503 参照、plan に置くと plan → gl が 134 参照（根と Paint・Frame・Shadow が Gl* を呼ぶ）。**どちらに置いても逆向きが出る**。

**段 3（根を割る）は合計から外し、後回しの段にする**（N2）。理由:
1. 「根の型を `Render3d/Types.flix` へ」は、Flix では `Render3d.State` → `Render3d.Types.State` と**名前が変わる**（動かせる単位がファイル・N1）。外のファイルが引く 85 シンボルの内訳（索引）:
   record の alias 23（360 参照）→ 元の場所に `type alias` を残せば旧名が通る。**enum 5・case 23（211 参照）は alias で運べず書き換え**。def 34（121 参照）は薄い def か書き換え。ほかに render_gl/test から 180 参照。
2. `Render3d.State` は `GlStatic.StaticCache`・`GlScreenPasses.Data`・`RenderTargetGl.Entry` を欄に持つので、**欄の分け（State の GL の id を持つ欄を GL 専用の record へ）をしないと plan → gl は消えない**。
3. C'・A' でも **renderer は 1 package**（render_gl）なので、plan → gl の 134 は区画の中の話で、型検査は今のまま通る。**どの案でも package の境にならない**。
4. 段 3 でやる事: 型を plan へ（enum・case の書き換えを含む）・State の欄を分ける・driver を gl へ。`Paint.flix`（2D の GL driver）・`Frame.flix`・`Shadow.flix` も同じ割り方。見積もり **5〜8 h**（旧 4〜6 h＋enum・case の書き換えと alias の確かめ）。
5. **やる意味があるのは「区画 gl の答えを正確にしたい時」だけ**。それまでは 134 参照を凍結リストに入れ、2 節の補足（GL の driver は plan 区画の 4 本）で答える。やる時は段の中に enum・case の書き換えの数を書き、`Render3d` の pub API に出るなら事前相談（9 節 #8）。

## 5. 置き場の決め（M6）

第 1 版の a〜d の分け方を作り直した。字の出現（テンプレ・bench・外のゲーム 2 本（bin/check-external.sh の既定 `flix_ge_studio/server`・`internet_dungeon`）・engine_web・engine_full/src/full）と docs の記載で、外から使われない pub 2,130 を分類した。

| 行き先 | 件数 | 決め方 |
|---|---|---|
| 残す（2 本以上のテンプレ・テンプレ＋bench） | 161 | 公開 API として |
| (a) ゲーム側へ（テンプレ 1 本だけが使う） | 122（外のゲームも使う 41 を除くと 81） | テンプレの src か agents-pack のレシピへ。外のゲームが使う物は移さず残す |
| (b) benchkit（bench だけが使う） | 154（外のゲームが使う 9 を除くと 145） | `bench/common` の道具（**新しい package にしない**。人の「ベンチ用のレイヤー」への答え・9 節 #11） |
| (c1) **テストの道具**（テストの作り手・比べる道具） | 852 | 自分の package の `test/` の中のファイル。**別 package の test が使う物は `engine/testkit/`**（下の 5.1） |
| (c2) **テストだけが確かめている公開 API** | 127（外のゲーム 95 か docs/api-digest・docs/modules に載る物） | **本番の API として残す**。testkit へ移さない（移すとゲームが API を失い、テストは本番に無い関数を確かめる形になる）。engine の中から呼ぶ道が無いので、「公開 API に載せるか」を人が 1 つずつ決める（段 7a）。残す物は manifest の `publicApi` に載せる（13 節 L4）。**区画 LOD の `LodGroup` の pub 10 はここに載せて残す**（14 節） |
| (d) 消す | 257（参照 0 の 286 から、外のゲーム・docs・engine_web が使う 29 を除く） | `bin/fge api-diff` と移行メモに載せる |
| pub を外す | 377 | 宣言の可視性（置き場の話ではない） |
| assembly | 51 | 残す |

- **engine_web**（索引外）: 字の出現で pub を引く物は「消す」には 0 件（engine_full_own 20・テンプレと共通 5）。dead の判定には入った。
- **外のゲーム**を数えた結果: dead 23・テスト補助 95・ほか 3 を「使われている」に直した。字の出現はテンプレの自前の同名 mod（例: `Layout`）を拾い、`use X.{a => b}` の別名を落とすので、**段 7 の直前に `bin/fge refactor usages` と bin/check-external.sh の通りで確かめ直す**。
- **plans/unused-pub-removal.md は存在しない**。この計画の中の段にした（7 節 段 7a〜7d）。段 7 の突き合わせ先は「この節の表」。
- (c) testkit・(b) benchkit を新しい package にする案は取り下げ、**既存の置き場（`test/`・`bench/common`）で足りる**。新しい package は「必要性と既存で済まないか」を示す決まりに当たるが、示せないので作らない。

### 5.1 別 package の test が使う「テストの道具」の置き場（N5）

索引で数えると、src の pub def のうち **test からしか呼ばれない物は 836**（5 節 (c1) の 852 は字の出現の見積もり。段 7 の前に索引の数へ 1 本化）。そのうち **82 は別 package の test が使う**
（engine の src を render_gl・engine_tools・engine_world の test が使う物が大半。台本 scratchpad/tonly.py）。
今の `.layers/<pkg>/test` は自分の test だけを張る（Makefile 1557 行）ので、これらを `engine/test` へ移すと他の package の test から見えない。
`engine/test` ごと張ると engine の @Test が全部の package で重ねて走る。

**決め**: 別 package の test が使う道具は **`engine/testkit/`（package にしない・本番の src に入れない）に置き、sync-layers が各作業場の test の木へ張る**
（スパイクの題 4 と同じ形。Makefile の 1 行の変更を段 0 に入れる）。自分の package の test だけが使う道具は、その package の `test/` に置いたままにする。
`engine/testkit/` に**段 0 で入れるのは test のファイルだけ**（`engine/test/TestGltf`（76 参照）・`TestDecoder`（49）のように他の package からも引かれ、ファイルごと動く物）。
src の 82 の pub def を testkit のファイルへ動かすと `Mod.名前` が変わる（N1）。数えると test の 133 ファイル・897 参照の書き換えで、うち 29 本は `Scene3d.*`（公開 API に近い物）。
**82 は段 7a で (c2) と同じ審査に掛け**、本当にテストの道具と決まった物だけ testkit へ移す（名前が変わる書き換えとして件数を段に書く）。
選択肢と比べ: ① `engine/testkit/`（**おすすめ**）。② `engine/test` を全部の作業場へ張る（@Test が重複して走る・不可）。③ testkit を package にする（5 節の「新しい package を作らない」に反する）。

### 5.2 テスト 393 ファイルの振り（M5）

test は「引く物の一番上の役」で振る。引く先が下の役だけなら下へ、複数なら一番上へ。機械で振った結果（392 は索引で振れた。自前の道具だけを引く 6 ファイルは同じ package の中）:

| 役 | test 本 | 行 | 役 | test 本 | 行 |
|---|---|---|---|---|---|
| base | 11 | 1,170 | drawing | 44 | 5,769 |
| platform | 4 | 461 | ui | 14 | 1,338 |
| scene | 64 | 10,320 | story | 11 | 1,859 |
| shading | 30 | 6,417 | renderer | 84（plan 51・gl 5・webgpu 22・desktop 6） | 14,779 |
| framework | 28 | 2,531 | backend_cpu | 26 | 3,343 |
| audio | 1 | 224 | app | 39 | 8,983 |
| physics | 6 | 1,781 | devtools | 25 | 3,441 |
| 自前の道具だけ | 6 | 269 | 計 | 393 | 62,685 |

- **案 B では test のファイルを動かさない**（package が今のまま）。この表は manifest の「test → 役」の印（`search --layer`・`layers check` の test の向きの検査）の分で、物理の置き場は C'・A' のときだけ動く。
- 今の package からの動き（C'・A' のとき）: engine の test 103 本は base 11・platform 4・scene 60・shading 28 へ割れる。engine_world の 154 本は framework 28・drawing 44・app 39・ui 14・story 11・physics 6・audio 1・devtools 10・自前 1 へ。engine_tools の 47 本は backend_cpu 26・devtools 15・そのほか 6。
- **共有の test 部品**（他の test から引かれる）: `render_gl/test/Render3dFakeGl`（881 参照・GL の偽物）・`engine/test/TestGltf`（76）・`TestDecoder`（49）・`engine_world/test/RenderStub`（28）・`engine_tools/test/TestSoftRaster3d`（27）。
  別 package から引かれる物は 5.1 の `engine/testkit/`。同じ package の中だけで引かれる物（FakeGl は render_gl の中）は動かさない。C'・A' では「それを使う test のうち一番下の役の `test/`」に置く。
- **test が読む資料の道**: `.layers/<役>/test/{assets,gen}`・engine_tools の test が読む `../templates`（フォント）・engine_world の test が読む `../docs/water.schema.json`（Makefile 1548〜1549 行）。C'・A' で振った先の役の作業場へ同じ symlink を張る（`sync-layers` を manifest から回す）。
  段 0 の門は「src 555 本と test 393 本が（規則で）1 度ずつ覆われる」。
- テストの本数が多い役: scene 64・renderer 84・drawing 44・app 39。

## 6. package に割る判断（M4）

### 6.1 固定費を数で出す（流さずに見積もった）

前提: Makefile 36〜38 行の WhyNot のとおり、役を package にすると**閉包のソースを毎回組み直す**。型検査の量は閉包の行数に比例すると見る（スパイク 4 節の実測: 閉包 38.2k 行で wall 13.2 秒・CPU 52.9 秒・ピーク RAM 4.0 GB）。

| 案 | package 数 | `make test` の型検査の総量（src の行） | 今との比 | 最大 1 つの閉包 | 直列の wall / CPU の見込み | build/ の見込み |
|---|---|---|---|---|---|---|
| 今 | 4（engine・engine_world・engine_tools・render_gl） | 約 198,000（engine 28.7k＋engine＋render_gl 63.9k＋engine＋engine_world 67.7k＋engine＋engine_tools 38.2k） | 1.0 | 約 68k | 約 69 秒 / 約 277 秒 | 191 MB（.layers 3 本）。engine_world の test の build は 267 MB |
| **B**（package は今のまま・manifest と lint だけ） | 4 | 約 198,000 | 1.0 | 約 68k | 同じ | 変わらない |
| **C'**（今の 4 package ＋ devtools を package に・S2） | 5 | 約 277,000（今 198k＋devtools の閉包 79.0k） | 1.4 | 約 79k（devtools） | 約 97 秒 / 約 388 秒 | 約 +95 MB |
| **A'**（14 役を全部 package。renderer は 1 つ） | 14 | **約 539,000**（役ごとの閉包の合計。第 2 版の 517k は framework の閉包を依存 base のみで数えた誤差） | 2.7 | 約 79k | 約 189 秒 / 約 755 秒 | 約 650 MB（1.2 MB / 千行） |
| A（18 役。renderer を 4 区画に割る） | 18 | 約 678,000 | 3.4 | 約 79k | 約 237 秒 / 約 949 秒 | 約 800 MB |

- 役ごとの閉包の行数（A）: base 2.5k・framework **22.7k**（base 2.5k＋scene 14.6k＋platform 2.0k＋自分 3.6k。第 2 版の 6.0k は誤り）・scene 17.1k・platform 19.1k・audio 23.6k・physics 25.7k・shading 28.6k・backend_cpu 37.7k・drawing 44.7k・ui 48.8k・plan 49.5k・gl 51.6k・story 51.6k・webgpu 58.1k・desktop 64.0k・app 68.7k・devtools 79.0k。
- 第 2 版の C'（本体＝engine と engine_world を 1 つにした 4 package・約 250k・1.26）は採らない。engine 単独の check（28.7k 行）を失うため。今の 4 package との差は「devtools を分ける」だけなので、C' は B に devtools の package を足した形（S2）。
- **devtools は第 1 版の見込みより重くなる**（閉包が backend_cpu と下全部で 79k 行。今の engine_tools の 38k の 2 倍）。下がる役（base・framework・scene・shading・audio）と上がる役（devtools・app・renderer の区画）の両方を表に出した。
- JVM の RAM: 1 本の最大の閉包は今 68k → 79k で 1.2 倍。JOBS=8 でも CPU の総量は変わらず、A' は今の約 2.7 倍の CPU 秒（約 +480 秒）。1 本 4 GB 級の JVM が並ぶと RAM が頭打ちにする。**「重い処理は同時に 1 人」の決まりで足りる**が、総秒は 6.3 の実測で出す。
- 書き換えの数（M4 の「Makefile/go の書き換え」）:
  - go: 層の名前を持つ .go **54 本・30 ディレクトリ**（`go/exportweb_fullweb.go` の `fullWebSourceDirs`・`go/internal/apidiff`（`flixdecl.Packages` が render_gl を「ゲームが直接呼ばない層」と外す＝境が変わる）・testselect の `EngineSrcDirs`・apidigest・doclookup・yarn・flow・f32・wasmsize）。
  - bin: 4 本（20 本のうち）・`bin/lint-rules`: 17 本・docs: 24 本・Makefile: 48 行（mk/ 含め 2 ファイル）・`bin/lint-rules/stage-engine.json`: 1 本（`render_gl/lib/external` の道）・`GL_JAR` は `render_gl/java` から組む・Makefile 1222 行の ExprStage の rm は `engine/shader/...` の道に依る。
  - **toml: 4 種**（今は 4 本: 純粋（engine・engine_world）／tools（lwjgl＋lwjgl-stb＋natives）／gl（LWJGL 6 モジュール＋Dawn の WebGPU＋fge-gl の jar）／engine_full）。A' では純粋・tools・gl の 3 種を共有する（`[package]` の名前 14 本の共有で困らないかは段 0 で 1 本作って確かめる）。
  - 書き換えの数は A が B の約 6 倍（package 名の列が 14 に伸びるため）、C' は B の約 1.3 倍（devtools の 1 本）。

### 6.2 package にしない役は manifest と lint で守れる

「性能はここ・表現はここ」（2 節）は manifest と `search --layer` だけで答えが出る。package にする理由は **check・test の範囲を狭める**ことだけ。
範囲が狭まる大きさは、下の役を直した時の影響を見て決める。**B では package が変わらないので testselect が選ぶ test は役から引いても同じ**（S3）。testselect を manifest から引く形にするのは C'・A' の段（4a・5）へ回し、段 1 から外す。
package の中の test を役で絞って流したい時は、`make test-engine_world ONLY=<test の名前>` の既存の口と `search --layer` の件数で足りる（新しい手段は作らない）。

### 6.3 測り（段 0 で前を取る）

前（今）の測りに**総秒・ピーク RAM・build/ の容量**を足す: 今の 4 package の `make test` の総秒と peak RSS（`/usr/bin/time -l`）・`du -sh build .layers/*/build`・根の `make check` の秒（約 20 秒・docs/performance.md §14）。
C'（devtools を割った時）は、`.layers` に devtools の作業場を 1 本足して `make test-devtools` 1 本の秒・ピーク RAM を測る。**重い処理は同時に 1 つ・~/cmp/heavy.lock の下で**。

### 6.4 案の決め（スパイクの結果。おすすめは B・最終決定は人）

スパイク（plans/layer-split.spike.md・模型 7 役 143 行で 5 題）の数と、第 2 版の見積もりを並べた。

| 見る数 | 案 B | 案 C' | 案 A' |
|---|---|---|---|
| 題 1〜4 で型検査を流した package の数（スパイクの「確かめた範囲」。A は 7 役の模型） | 1 / 1 / 1 / 1 | 3 / 3 / 1 / 3 | 6 / 4 / 1 / 7 |
| 題 1〜4 の check 秒の合計（模型の 1.4 秒 × 範囲） | 1.4 / 1.4 / 1.4 / 1.4 | 4.2 / 4.2 / 1.4 / 4.2 | 8.4 / 5.6 / 1.4 / 9.8 |
| 逆向きの止まり方（題 5） | lint が止める（コンパイルは通る） | 境の内側は**止まらない** | 直した役自身の check でだけコンパイルが止める |
| 手数の固定費 | manifest 1 枚＋lint（新ファイルは規則で自動・13 節 L2） | B ＋ package 1 本 | toml 14 本・束ね 14 組・testkit の張り先 14 |
| `make test` の総量（本物の見込み） | 約 198k（1.0）・約 69 秒 | 約 277k（1.4）・約 97 秒 | 約 539k（2.7）・約 189 秒・CPU 約 755 秒 |
| build/ | 変わらない | 約 +95 MB | 約 +650 MB |
| 見積もり（段 3 を除く・7 節） | **16〜21 h** | 19〜25 h | 42〜60 h |

**おすすめ: B**。根拠 3 つ: ① 「性能はここ・表現はここ」は役の名前 1 語で答えが出て、フォルダか package かで変わらない（スパイク 3 節）。
② 今の 4 package は C' の境とほぼ同じ（render_gl＝renderer＋ShaderAst 4 本・engine_tools ⊇ backend_cpu）で、足りない境は devtools だけ。
③ A' で得るのは「逆向きがコンパイルで止まる」「直す役の check が小さい」だけで、前者は索引を読む lint（13 節）が代わり、後者は C' の devtools と renderer の 2 点で足りる見込み。
package を足す候補は **devtools だけ**（最上位で閉包が重く他へ波及しない）。6.3 の測り（affected が選んだ package 数・devtools の check 秒）で効きが出た時に C' へ進める（B の段 0〜2 は C' の前提としてそのまま使える）。

材料として分かっている事: 過去コミット 50 本で、1 役に収まる割合は 14 役で 30/50、今の 4 package では 38/50（7 節。単位の大きさを並べて読む）。細かくするほど 1 本の変更が複数の package にまたがる。

## 7. 段の切り方（実時間の見積もり・各段で緑）

第 1 版の 18〜27 h は、違反の解消・test の振り・go の道具が入っていなかった。出し直した（直近の中規模の段 1〜3 時間の実績から）。**案に依らない段 0〜2** を先にやり、段 4 以降は C'・A' を採る時だけ。

| 段 | 内容 | 見積 | 門 | 画素の確かめ |
|---|---|---|---|---|
| 0 | **準備**: `bin/lint-rules/layers.json`（役・区画・役ごとの package の列・依存・性能の問い・表現の問い・登録の規則と例外表）。辺の検査の台本（索引 → ファイル → 役 → 向き。3 節の表を出す）を `bin/` へ。測りの前（6.3）。過去コミットの当てはめを正式に。**`engine/testkit/` と sync-layers の張りの 1 行**（5.1） | 4.5〜5.5 h | 規則と例外表が src と test を 1 度ずつ覆う（機械の検査）・辺の検査が 3.2 の表と一致 | 触らない |
| 1 | **manifest・lint・検索・docs 生成**: `bin/fge refactor search --layer <役>[:区画]`・`bin/fge layers check`（13 節の L1〜L7。逆向きを凍結リストに入れ、新しい違反だけ止める）・docs の「ここを開く」（2 節）を manifest から生成。物理の移動なし。**testselect は B では作り直さない**（S3・C'・A' の時の 4a・5 へ） | 5〜6 h（testselect −1.5 h・lint の強化 +1.5 h・L1 の effect の補い +0.5 h・L2 の候補出し +0.5 h） | `make check`・`make lint ONLY=layers`・go のテスト | 触らない |
| 2 | **逆向きを減らす＋はみ出しを寄せる**: **先に** ProcessEnv ほか 9 本を engine へ寄せる（1.1・+1 h）。次に 3.2 の 2〜9（SpecKey・TexData・Mip を scene へ・colorOf・gltfOptionsOf・GpuTimer・環境変数の読み…の 8 件）。ファイルの移動は役の package のはみ出しと上の 3 件だけ（ほかは動かさない）。**package は今の 4 のまま** | 5〜7 h | `make check`・`make test-engine test-render_gl`・affected 1 回・`layers check` の凍結リストが **役の境 20 → 0・全体 166 → 134** | `make shader-dump` の前後 diff（字が 1 バイト違えば止める）・render-all の digest（0 画素）・gl-parity |
| 3（**後回し・合計に入れない**） | **renderer の根を割る**（4.2 節）: 型を plan へ（enum 5・case 23 の 211 参照の書き換え・record 23 の alias を残す）・State の GL の欄を分ける・driver を gl へ | 5〜8 h | 上と同じ＋`make gl-capture-check`・凍結リストが **134 → 0** | gl-parity の行と SHA が前後で同じ・webgpu-v1/v2 |
| 4a（C'・A' のとき・任意） | render_gl を renderer の package にする（改名・`.layers/renderer`・sync-layers を manifest から回す・testselect・go・docs・jar pin） | 1〜2 h | `make test-renderer`・sync-engine-full・sync-engine-full-web・webgpu-v1-check・gl-jar-pin-check | webgpu-v1 / v2・gl-parity が前後で同じ |
| 4b（C'・A' のとき） | devtools を package にする（engine_tools の割り。testselect を manifest から引く形にする） | 3〜4 h | `make test-devtools`・reference-check | reference 画像のバイト比較 |
| 5（A' のとき） | base・scene・shading・platform・framework・audio・physics・drawing・ui・story・app を 1 役ずつ package にする | 1 役 2〜3 h × 11 ≒ 22〜33 h | 層ごとの `make test-<役>` | render-all の digest |
| 6 | 後始末: 空の殻（engine_core・engine_ecs）・docs（module-index・modules・flix-conventions の物差し・api-digest）・移行メモ・engine-dev.md の 1 行 | 1〜2 h | `make check-docs-sync`・`make lint` | 触らない |
| 7a〜7d | **置き場の決めの実行**（5 節）: 7a (c2) 公開 API として残す物の審査（127・`publicApi` へ）・7b (d) 消す（257・外のゲームの `make check-external` が基準から増えない）・7c (a) ゲーム側へ（81・1 モジュールずつ）・7d (b) bench へ（145）・pub を外す（377） | 各 1〜2 h（計 5〜8 h） | 役ごとのテスト・`bin/fge api-diff`・`make check-external` | render-all の digest（念のため） |

**合計**（実時間・段 3 と 7 は別）:
- **案 B = 段 0〜2 ＋ 6 ＝ 16〜21 h**（段 0 の 4.5〜5.5 ＋ 段 1 の 5〜6 ＋ 段 2 の 5〜7 ＋ 段 6 の 1〜2。第 2 版の 13〜18 h から、はみ出しの寄せ +1・testkit +0.5・lint の強化 +1.5・testselect −1.5 の差し引き。段 0・1 だけなら 9.5〜11.5 h）。
- 案 C' = B ＋ 段 4b ＝ **19〜25 h**（4a を足すなら +1〜2 h）。
- 案 A' = B ＋ 段 4a・4b・5 ＝ **42〜60 h**。
- 段 3 を足すと +5〜8 h（どの案も同じ）。置き場の決め 5〜8 h は別。
段 0 の検査の後に出し直す。各段は 1 コミット 1 役（移動と Makefile・lint の更新は同じコミット）。段ごとに notes へ引き継ぎ。

### 測り（効きを数で見る）

| 測る物 | 道具 | 前 | 見る事 |
|---|---|---|---|
| 役ごとの型検査の秒 | `bin/flix check` を役の作業場で | 今の 4 package と根（約 20 秒） | 小さい閉包（base・framework・scene・shading・audio）の秒が今の engine 単独より短いか |
| `make test` の総秒・ピーク RAM・build/ | `/usr/bin/time -l`・`du` | 今の 4 package | C'・A' で 6.1 の見込みの比（1.4 / 2.7）に収まるか |
| 重い関数の上位 | `--top` | engine_world と render_gl の上位 10 | 役ごとの上位が出る |
| テストの範囲 | `make test-<役>`・`bin/fge test-select` | 代表の変更 5 種（Vec2・Scene3d の欄・ShaderGen・WebGpuRenderer・App）で選ばれる package 数と総秒 | WebGpuRenderer を直した時に GL・engine_world の test が走らない事（C'・A'）。Vec2 は全部走る（正しい） |
| 検索 | `search --layer` の件数 | `search Scene3d` 223 件 | 役で絞って 1 桁〜数十件 |
| **人の軸（役で 1 つに引けるか）** | 過去コミットを役に当てる | 下の表 | 1 役で収まる割合**と単位の大きさ**（S1）。**予想の当たり**: 2 節の問いから当て先の役を先に予想し、変えた行の 8 割が予想の役に入った割合（段 0 で 50 本に当てる） |
| 絵と音の不変 | shader-dump の diff・render-all の digest・gl-parity・webgpu-v1/v2・reference-check | 段ごとに 0 | 動いたら止める |

### 過去コミットを振りの表に当てた（M7・S1 で単位の大きさを足した）

性能の直し 25 本・表現/描き出しの直し 25 本（直近 900 本のうち、題に性能・見た目の語が付き、src の .flix を触る物。命名の語で拾ったので、影・キャッシュの題は両方に入る）。ファイル → 役は 1 節の振り（.flix の本文は読んでいない・`git log --name-only` だけ）。

| 粒度 | 1 単位の大きさ（src の行） | 1 役（package）に収まる | 2 つ以内 | 備考 |
|---|---|---|---|---|
| 今の 4 package | 平均 約 28k（engine 28.7k・render_gl 35.2k・engine_world 39.0k・engine_tools 9.5k） | 38/50（76%） | 46/50 | 粗いので収まるが、「性能はここ」を一意にできない |
| 18 役（renderer を 4 区画に割る・第 1 版） | 平均 約 6.6k（17 役。0.9k〜18.9k） | **18/50（36%）** | 38/50 | renderer の plan と webgpu が一緒に動く物が 14 本あった（影の持ち越し・WebGPU の控え） |
| **14 役（renderer を 1 つに・この計画）** | 平均 約 8.0k（中央値 約 6.0k・0.9k〜33.4k） | **30/50（60%）** | 43/50 | |
| 14 役の gameplay（physics・ui・story・audio・framework）を 1 つにまとめる | | 30/50 | 43/50 | まとめても増えない＝この 5 役は割ったままで良い |
| 小さい変更（3 ファイル以内の 25 本）で | | 14/25（18 役）・16/25（14 役）・19/25（今の 4） | | |

読み: **「1 役に収まる」は大きい単位ほど上がる**（今の 4 package が一番高いのは、単位が 14 役の 3.5 倍大きいから）。だから率だけで比べず、**単位の大きさと組で読む**。
14 役は 4 package の約 3.5 分の 1 の大きさで 60% 収まり、同じ大きさに近い 18 役（約 6.6k）より 30/50 で高い。**細かく割りすぎる（18 役）と、同じ大きさでも収まる率が落ちる**＝renderer を 1 つにまとめる結論は変わらない。
収まらない 20 本は、横断の変更（`fad0d273a` 全体を Internal へ寄せる 14 ファイル・`MultiMesh2d` の導入）と、scene → renderer の組（材質の intern・太陽の空）が主。後者は 2 節の「宣言 → 式 → 口」の順の例で、役の割りの失敗ではない。

## 8. 検索のスコープ

- 役の名前がそのまま印: `bin/fge refactor search --layer shading`・`usages … --layer renderer:webgpu`・`outline`・`bin/fge guide` の行。印は宣言のファイルのパス → 役（manifest の規則と例外表）で**機械で付く**。engine の area（core・platform・render2d・physics2d・scene3d・shader）は役になって消える。
- `Scene3d` の 223 件のような同名の混ざりは `--layer scene` で engine の宣言だけに絞れる。併用: `--pub`・`--no-internal`・`--role perf|look`（manifest の「性能」「表現」の印）。
- 索引の作り方は変えない。engine_web・engine_full/src/full は今も索引外（役は「組み立て」の印だけ付ける）。

## 9. 事前相談が要る所の一覧（M8・S6）

**人が決める事（最終 10 行・おすすめ付き。下の 19 行の表の要約）**

| # | 決める事 | おすすめ |
|---|---|---|
| 1 | 案 | **B**（package は今の 4 のまま。devtools の package は段 0 の測りで効きが出たら） |
| 2 | 役 | **14 役＋組み立て**（renderer を 1 役・区画 4） |
| 3 | devtools の割り | **a**（PropertyTest → app・Scene3dCheck → physics・RenderManifest → drawing・AllocMeter と GameLogger → framework。ファイルは動かさない） |
| 4 | はみ出し 9 本を engine へ寄せる（ProcessEnv を先に・ToolsProcessEnv は 1 本化） | 寄せる。AudioStreamPlayer は **scene に振るだけ**（呼び手 0 なので段 7 の審査にも載せる） |
| 5 | 段 2 の居場所の直し（SpecKey を `ShaderDoc.Internal.SpecKey` へ改名・TexData を alias つきで下ろす・colorOf ほか 1 def ずつ名前を変えない形・Annotate ほか・当たりの形を scene へ） | **全部その形で** |
| 6 | 段 3（Render3d の根の割り） | **後回し**（合計に入れない） |
| 7 | 守りの強さ | **新しい違反だけ止める**（凍結リスト・減る一方）。engine_world の登録は**名前の頭の語の表**（フォルダは切らない） |
| 8 | テストの道具 | **`engine/testkit/`**（package にしない）。段 0 は test のファイルだけ、src の 82 def は段 7a の審査の後 |
| 9 | 公開 API を減らす（消す 257・ゲーム側へ 81・残す審査 127・bench へ 145） | **1 モジュールずつ・bench は bench/common**（新しい package にしない） |
| 10 | 区画 LOD | **L1〜L3 は先に入れてよい・P は段 2 と重ねない・LodGroup は `publicApi` に最初から** |

engine（API・置き場・形）を変える所を全部並べる。**各段は、その段の欄の相談が済んでいる事を前提にする**（相談は人へ。実装の前）。おすすめは「そう決めると段が進む」向き。最終決定は人。

| # | 内容 | 選択肢 | おすすめ | 変える物・影響 | 要る段 |
|---|---|---|---|---|---|
| 1 | **案の選び**（6.4） | B / C' / A' | **B**（package は devtools だけ後で測って足す） | B は package・toml・Makefile の層の列を変えない。C' は devtools の package 1 本。A' は 14 本 | 全部 |
| 2 | **役の名前と数**（1 節） | 14 役＋組み立て（renderer を 1 役・区画 4）/ 18 役に割る | 14 役 | 過去コミットで 1 役に収まる率 30/50 と 18/50（7 節） | 0 |
| 3 | **devtools の割り**（1.1 節） | a: engine_world の 5 本を既存の役へ振り直す / b: 役を 2 つに割る / c: 組み立てへ移す | **a** | 5 本の役の印が変わるだけ（ファイルは動かさない） | 0 |
| 4 | **はみ出し 9 本を engine へ寄せる**（Suggest・Hit・ProcessEnv・AtomicFile・ToolsProcessEnv・ShaderAst 4 本）と、audio の engine にある 1 本（AudioStreamPlayer） | 寄せる / 寄せず役の印だけ package 列で例外にする。audio の 1 本: scene へ振り直す / engine_world へ動かす | 寄せる。AudioStreamPlayer は **scene へ振り直す**。ProcessEnv と ToolsProcessEnv は 1 本化 | 居場所だけ（Mod 名は変わらない・ToolsProcessEnv は呼び手 3 の書き換え）。`bin/fge api-diff` と `make check-external` で名前が変わらない事を確かめる | 2 |
| 5 | **段 3（根の割り）の要否**（4.2 節） | 今やる / 後回し / やらない | **後回し**（合計に入れない。区画 gl の答えを正確にしたい時だけ） | 名前が変わる（enum 5・case 23 の 211 参照）。Render3d の pub に出るなら移行メモ | 3 |
| 6 | `ShaderEval.TexData` を scene へ下ろし alias を残す／SpecKey のファイルを scene へ／ShaderGen の `hashMaterial`・`eqMaterial` を SpecKey を呼ぶ薄い def にする／SpecKey の名前 | SpecKey: そのまま / **`ShaderDoc.Internal.SpecKey` へ改名** | 改名（呼び手 89 箇所の機械置換） | ShaderGen・ShaderEval の pub の居場所（名前は alias・薄い def で残る）。alias が通るかを段 2 の先頭で確かめる | 2 |
| 7 | `UiDoc.colorOf` を DocJson 側へ移す・`gltfOptionsOf` を Gltf へ・SortingLayer の `App.ViewCtx` を引く def・AudioMixdown の `App.Sustain` を引く def | 1〜2 def ずつ。名前を変えない薄い def / 名前を変える | 名前を変えない形 | 外のゲームが使うかを字の出現で確かめる | 2 |
| 8 | `Render3d.State` ほか 85 シンボルの置き場と、State の GL の id の欄を分ける | 段 3 と一緒に後回し / 今 | 後回し（#5 と同じ決め） | Render3d の公開の型（pub か Internal かを確かめる）。画素は変えない | 3 |
| 9 | **Annotate・ProcessEnv・Suggest・PaletteExport の居場所**: Annotate を app へ・ProcessEnv を platform へ・Suggest を base へ・PaletteExport を framework へ | 動かす / 動かさず devtools に残す（app → devtools の逆向き 83 が凍結に残る） | 動かす | 4 つの居場所（名前は変わらない）。api-digest の層の節 | 1・2 |
| 10 | Resources・InputMap・Loop・Tape を app へ（`App.Frame`・`Flow` の型を引く）／当たりの形（CollisionShape2D/3d・CollisionWorld3d・Ray3d・Hit）を scene へ | 動かす / 残して逆向きを凍結 | 動かす | 居場所だけ | 1 |
| 11 | **「ベンチ用のレイヤー」**（人の言葉） | 新しい package / `bench/common`（既存の置き場） | **bench/common**（新しい package は 5 節の「必要性と既存で済まないか」を示せない） | (b) 154 の移し先。テンプレ側の書き換えは 7c | 7d |
| 12 | **公開 API を減らす**: (a) ゲーム側へ 81・(d) 消す 257・(c2) 残す審査 127 | 1 つずつ決める / まとめて決める | 1 モジュールずつ（段 7a〜7d） | 公開 API・移行メモ・`bin/fge api-diff`・外のゲーム 2 本（check-external の基準が増えない事）。残す物は `publicApi` へ | 7 |
| 13 | **新しい package**（C'・A' のとき: devtools・renderer など） | 作る / 作らない | 作らない（B）。devtools は測ってから | package・toml・Makefile・go の層の列（6.1）。flix.toml の `[package]` の名前の共有 | 4a〜5 |
| 14 | **区画 LOD との順番**（14 節） | L1〜L3 は先に入れる / 段 0 の後に入れる。P は段 2 と重ねる / 重ねない | L1〜L3 は先に入れてよい・P は段 2 と同時に走らせない・`LodGroup` は 7a の (c2) で残す | scene3d の新しいファイル 2 本（規則で scene に自動で入る） | 0〜2・7 |
| 15 | **守りの強さ**（13 節） | 新しい違反を止める（凍結リスト方式）/ 警告だけ | **止める**（既存の違反は凍結リストの件数で通し、増えた時だけ止める） | `make lint`・precommit の時間（索引が温まっていれば 1 秒） | 1 |
| 16 | **`engine/testkit/` を作る**（5.1 節） | testkit / `engine/test` を全部へ張る（重複して走る）/ package にする | **testkit**（package にしない） | Makefile の sync-layers の 1 行・別 package の test が使う 82 の pub def の移し先（段 7a の審査の後。段 0 は test のファイルだけ） | 0・7 |
| 17 | App の開発の口（hook の record）を足して devtools を App の上から外す案 | 足す / 足さない | 足さない（Annotate を app へ置くので不要。決まっているので上の 10 行からは外した） | App の拡張。やる場合のみ相談 | — |
| 18 | **engine_world の登録の形**（13.2 L2） | 名前の頭の語の表（約 90 行・`bin/fge layers add` で 1 行）/ engine_world に役のフォルダを切る | **表**（ファイルを動かさない。フォルダ案は lint-rules の skip のパス 17 本と根の symlink が全部動く） | `layers.json` の `rules`。新しい頭の語のたびに 1 行 | 1 |
| 19 | **AGENTS.md・engine-dev.md の文言**（13.3 D3） | 段 6 で人に見せて決める / 段 1 で先に書く | **段 6 で見せる** | 規約の本文。engine-dev.md に 1 行・AGENTS.md の読み方の案内 | 6 |

## 10. やらない事・後ろに置く事

- 空の殻 2 つ（engine_core・engine_ecs）は段 6 で消す。第 1 版の「render_core の名前を新しい役が使う」は、役を `renderer` にしたので不要（render_core は空の殻のまま消す）。
- **段 3（renderer の根の割り）**: 後回し（4.2 節）。やる時は 9 節 #5・#8 の相談の後。
- **C'・A' の package 化**: B を入れて測った後（6.4）。
- **Studio**: 凍結。役の前提にしない。**engine_web**: 索引が作れない問題は直さない（役は組み立ての印だけ）。
- **Flix の言語機能・engine の API の追加**: しない（9 節の相談に載った物だけ）。**ゲーム・テンプレの書き換え**: 段 7c の (a) まで無い（ファイルごと動かす限り Mod 名が変わらないので）。

## 11. ゲームへの影響（Mod 名は変わるか）

**ファイルごと動かす限り変わらない**: Flix の mod 名は宣言のファイルの中の `mod X { … }` で決まり、フォルダ名・package 名は無関係。`make sync-engine-full` は ROOT_SRC_PKGS の src をファイル単位の symlink で束ね、ゲームは `engine_full.fpkg` 1 本だけを依存にする。
**def や型をファイルの間で動かすと名前が変わる**（N1）。この計画で名前が変わる所は、(1) 段 2 の TexData・colorOf・gltfOptionsOf・ViewCtx を引く def（alias・薄い def で旧名を残す。**alias が通る事が前提**・段 2 の先頭で確かめる）、(2) SpecKey の改名（Internal なのでゲームは書かない）、(3) 段 3（やる時だけ。enum・case は書き換え）。
変わるのは内側（`make test-<名前>`・`bin/lint-rules/*.json` の skip のパス 17 本・testselect（C'・A' のとき）・api-digest・docs・`jar pin`）。
docs/migrations に書くのは、段 7 の公開 API の移動・削除の一覧、古い層名の口（`make test-engine_world` など）の読み替え（C'・A' のとき）、toml・.layers の置き場の変更。

## 12. 代わりの案（比べの材料）

| 案 | 中身 | 良い所 | 悪い所 |
|---|---|---|---|
| **B（おすすめ）** | 役は manifest・lint・検索で持ち、package は今の 4 つ | 16〜21 h。型検査の総量は今のまま。役の「性能はここ・表現はここ」が答えられる。逆向きは lint で止まる | check・test の範囲は狭まらない（render_gl が 35k 行のまま）。renderer の根の割り（段 3）は後回しで凍結 |
| **C'** | B ＋ devtools を package に（今の 4 ＋ 1 = 5） | 19〜25 h。型検査 1.4 倍。最上位で閉包が重い devtools の check が他へ波及しない。B の続きにできる | gameplay 系の check は狭まらない。境の内側の逆向きは lint が要る |
| **A'** | 14 役を全部 package | 直す役の check・test が最も小さくなる。affected が最も狭い | 42〜60 h。型検査の総量 2.7 倍・build/ +650 MB・書き換えが B の約 6 倍。1 本の変更が複数 package にまたがる（過去コミット 30/50 が 1 役）。逆向きは直した役自身の check でしか落ちない |

おすすめは **B**（6.4 節）。最終決定は人。

## 13. 守り方（型 → lint → docs の順・人の問い「これを守るには linter 強化？」への答え）

「はい。ただし順を決める」。**型で閉じられる所を先に閉じ、型が届かない所を lint で止め、docs は手で書かず生成する**（いつもの掟）。

### 13.1 型で止める（先に考える・コストが最小）

| # | 内容 | 止まる物 | 限界 |
|---|---|---|---|
| T1 | **外に出さない物は `Mod.Internal` か不透明型**（pub mod の中の非 pub の enum ＋ pub の type alias・書き方は `/flix-docs`）。役の外へ出す口だけ pub | 他の役が内部の型・def を勝手に引く（pub でなければコンパイルが通らない） | 同じ package の中の `Internal` は見える。**別の役が `X.Internal.*` を引く事は型では止まらない**（T2 で止める） |
| T2 | 役の向き | B では package が変わらないので**コンパイラは止めない**（スパイク 5a）。C'・A' でも「直した役自身の check」でしか落ちない（スパイク 2 節の 6） | **向きの主役は lint**（L1） |

### 13.2 lint で止める（`bin/fge layers check`・`make lint ONLY=layers`・コミット時）

**読むのは索引**（build/refactor/spans-resolved.refs.tsv の解決済みの名前。5 列目は `use` と別名を解いた後の名前）。**スパイクの `Mod.` の字だけを見る lint は採らない**（`use Mod.{a}` と別名を落とす・N4）。
索引が古い時はコミット時に作り直す（温まっていれば 1 秒・作り直しは数秒〜20 秒・docs/performance.md の view-perf と同じ）。
型が通らず索引を作れない差分は**飛ばして知らせる**（その間はコンパイラだけが守る。push 前の `make verify` の門では必ず通す）。

| # | 止める物 | 何を読むか | 止め方 |
|---|---|---|---|
| L1 | **逆向きの参照**（役の向き・`use` の取り込みも含む） | 索引の参照 → 参照元のファイルの役 → 参照先の宣言のファイルの役。許す向きは manifest の `deps`。test からの参照は見ない（test は何でも引ける）。**effect を使う辺（`\ Platform.X`・`with`・handler）は索引に無い**（decl の種類は def・enum・case・alias の 4 つで `eff` は載らない）。effect の宣言は 17 本（Platform 9・GameEngine・RenderTarget・LoadProgress・WebGpuDevice・Loop・GameLogger・Emit・Sfx）なので、manifest に effect の名前と宣言の役を持ち、src の字で `\ <名前>`・`with <名前>` を探して辺に足す（+0.5 h） | **凍結リスト**（組ごとの件数）より増えたら止める。減ったら「リストを縮めて」と促す（一方通行）。新しい役の組は 0 から |
| L2 | **一覧に無いファイル**（新しいファイルの登録） | `layers.json` の `rules`（パスの前方一致。engine はフォルダ 6 つの規則で外れ 31 本・engine_tools は既定の役で外れ 10 本・render_gl は区画の式 7 本）と `exceptions`（例外表）。**engine_world は平らな 140 本なので、規則は名前の頭の語の表（約 90 行。87 語は 1 役だけ・Render・Flow・Input・Hit の 4 語は 2 役にまたがる）**。全体で規則と例外は 140〜150 行の見込み。頭の語が無い新しいファイルは、lint が候補（引く先の一番上の役）を**出して止め**、`bin/fge layers add <ファイル>` が候補の役で 1 行書く。候補は索引に載っていない新しいファイルの分なので、字の `use`・`Mod.` で出す（索引が作り直されるまで） | `layer-assign.tsv` のようなファイルの列挙は持たない（engine・render_gl はフォルダ・式で 1 手が無い。engine_world だけ頭の語が新しい時に 1 行。新しいファイルのたびの 1 手と、区画 LOD のような並行の作業との衝突を避ける）。例: `engine/src/scene3d/LodGroup.flix` は `engine/src/scene3d/` の規則で scene に自動で入る |
| L3 | **役のラベルと中身のずれ** | (a) 役の `kind`（純粋 / effect）と中身: base・scene・shading・physics に `\ IO` を持つ宣言が**新しく**入る。索引の宣言の欄に effect は無いので、`ext=`（宣言の行の範囲）の頭から `=` までの字に `\ IO` があるかを見る（範囲は索引が決める）。**Java import は物差しにしない**（数学・配列で純粋な役にも 25 本ある）。凍結の初めは `\ IO` を持つ 10 ファイル（base 2・scene 8。1 節の base の「純粋（Log のみ effect）」はこの 2 本の事）。(b) 置き場が高い・低い: ファイルの引く先が全部自分の役より 2 つ以上下の役だけ → 情報で出す（止めない） | (a) は止める（凍結リスト）。(b) は情報 |
| L4 | **使われない pub を新しく足す事** | コミットの差分の新しい pub 宣言について、索引で参照（test を含む）が 0 で、manifest の `publicApi` に無い物 | 止める。**公開 API として足す時は `publicApi` に 1 行足す**（意思を示す摩擦）。既存の 2,130 は 5 節の行き先（a〜d）つきの凍結リストに入れ、`usages --unused` の件数が増えたら止める（減らす一方）。`LodGroup` の pub 10 は最初から `publicApi` |
| L5 | **ファイルの行数の上限** | **既にある** `bin/lint-rules/max-lines.json`（engine の 4 package の src・1,200 行・`exempt` あり）を使う。今は上限を超える物が 0 本（最大 1,200 行）。役ごとの合計の上限は置かない | 新しい規則は足さない。manifest の `rules` にも行数は書かない（二重にしない）。1,000 行以上は今 19 本（索引でなく `wc` の数・目安） |
| L6 | **外に出さない物を別の役が引く事** | 索引の参照先が `X.Internal.*` で、参照元の役が宣言の役と違う | 止める（凍結リスト）。今 `app-internal`（forbid.json）が「ゲームが engine の Internal を書く事」を止める形の、engine の役の間への拡張 |
| L7 | **manifest 自身の検査** | 役の依存が循環しない・役の `packages` 列が package の閉包と合う（コンパイラと食い違わない・N3）・`questions` の役が実在・`exceptions` のファイルが実在 | 止める |

- **凍結リスト**は `bin/lint-rules/layers.json` の `frozen`（逆向きの組ごとの件数・使われない pub の名前の列・L3 の例外）に持つ。**減る方向にだけ書き換えられる**（増やす差分は止まる）。
- 作る手間: 段 1 に含める（L1・L2・L7 が核・L3〜L6 は既存の lint の仕組み（forbid・max-lines・`usages --unused`）の読み替えで +1.5 h）。

### 13.3 docs（手で書かず manifest から生成する）

| # | 内容 |
|---|---|
| D1 | **問い→役の表（2 節）・役の一覧（1 節）を `layers.json` の `questions`・`roles` から生成**（`bin/fge layers docs` → docs/layers.md・`bin/fge guide` の行・`--role perf|look` の印）。手書きしない。`make check-docs-sync` が食い違いを止める |
| D2 | docs/module-index.md・api-digest の層の節の「役」の列も同じ manifest から（今は手書きの area を置き換える） |
| D3 | docs/engine-dev.md に 1 行（「直す前に `bin/fge layers where <語>`・役の向きは lint が止める」）。**AGENTS.md・engine-dev.md の文言は段 6 で人に見せて決める** |

## 14. 区画 LOD（plans/cell-lod-engine.md 第 3.1 版）との順番（N6・読むだけ・別の担当がレビュー中）

区画 LOD は新しいファイル `engine/src/scene3d/LodGroup.flix`・`engine/test/TestLodGroup.flix` を足し、L3 で `forbid.json` の `app-internal` に `LodGroup` を足し、P（要る時だけ）で render_gl の `WebGpuStatic`・`StaticRows`・`Preload` を触る。
cell-lod 3.1 の 7.2 は条件で書き直し済みで、この計画の段との食い違いは無い（レビュー 3 で確認）。ただし 7.2 の 1 の `plans/layer-assign.tsv` はこの計画では作らない（規則で自動）ので、**cell-lod 側で 1 行消す**。7.2 の 6 の「相談 8」はこの版の 9 節 #12。

| 区画 LOD の段 | layer-split の段 | 決め（おすすめ） |
|---|---|---|
| S（観測） | 無関係 | いつでもよい（捨てる worktree） |
| L1〜L3（`LodGroup`・docs・forbid） | 段 0〜2 の前でも後でもよい | **先に入れてよい**。案 B は scene3d のファイルを動かさず、新しいファイルは規則（L2）で scene に自動で入る（`layer-assign` の登録の手は無い）。`bin/lint-rules/forbid.json` への追記は layers.json と別の物 |
| L4・L5（ゲーム側・測り） | 無関係 | いつでもよい |
| P（render_gl を触る・要る時だけ） | 段 2（GpuTimer・ShaderLibrary を同じ render_gl で動かす） | **段 2 と同時に走らせない**（同じ render_gl で重なる。java・make は同時に 1 人）。段 3 は後回しなので P とぶつかるのは段 3 をやる時だけ（その時は P を先に） |
| `LodGroup` の pub 10 | 段 7a〜7d | engine の中に呼び手が無く（ゲームは外・bench だけ）、`usages --unused` と L4 に引っかかる。**7a の (c2) 公開 API として残す**（7b で消さない・7d で bench へ移さない）。manifest の `publicApi` に最初から載せる（L4 が止めない） |

申し送り（親が cell-lod 側へ渡す。上の 2 点に加えて 1 行）: 「`LodGroup`（pub 10・`engine/src/scene3d/LodGroup.flix`）は公開 API として残す。engine の中に呼び手が無いが、ゲームの外から使う前提で、使われない pub の審査（7a〜7d）の (c2) に載せる」。
