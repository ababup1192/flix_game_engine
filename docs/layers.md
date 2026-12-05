# 役（レイヤー）の一覧と「ここを開く」早見

このファイルは `bin/lint-rules/layers.json` から `bin/fge layers docs` が作る。手で直さない（`bin/fge layers check` が食い違いを止める）。
計画は plans/layer-split.md。役は「ファイルを置く区画の名前」で、抽象の境目（interface）は増やさない。

- 役でしぼって探す: `bin/fge refactor search <語> --layer <役>[:区画]`
- 新しいファイルを足した時: `bin/fge layers check` が当たる規則が無いと止める。`bin/fge layers add <ファイル>` で 1 行足す
- 役の向き（下の「依存してよい先」と逆の参照）は `bin/fge layers check` が止める。今ある物は凍結の件数で通し、増えた時だけ止める

## 役

| 役 | 役割 | 依存してよい先 | 純粋 / effect | package |
|---|---|---|---|---|
| **base** | ベクトル・行列・色・ノイズ・ハッシュ・並べ替え・多角形・Log・文字列の候補出し（Suggest） | なし | 純粋 | engine・engine_world |
| **platform** | 実機・ブラウザとの口の契約（Platform・RenderTarget・ProjectLoader・BackgroundLoad・ContentCache・AtomicFile・ProcessEnv・ゲームパッド） | base・scene | effect | engine・engine_world・engine_tools |
| **scene** | 描く物の記述（DrawCmd・2D の部品・Scene3d/Mesh3d/Camera3d・ShaderDoc・Gltf・Mip・画像と文字の型・Ray3d・当たりの形・Hit・AudioStreamPlayer） | base | 純粋 | engine・engine_world |
| **shading** | 見た目の式（LightModel3d・ShaderGen/Eval/Json・ShaderAst・PostProcess） | base・scene・platform | 純粋 | engine・render_gl |
| **framework** | ゲームの土台（ECS・Doc/Schema/JSON・セーブ・Clock・Tween・TaskPool・WarnSink・Grid・PropertyTest 以外の検査の道具 AllocMeter・GameLogger） | base・scene・platform | 混ざり | engine_world |
| **audio** | 音の合成・ミキサー・フェード・Sfx・Emit | base・platform・framework | 純粋 | engine_world |
| **physics** | 物理のシミュレーション（PhysicsWorld2d/3d・RigidBody・Collider・CharacterBody3d・PhysicsDoc2d・HitDoc・Scene3dCheck） | base・scene・framework | 純粋 | engine_world |
| **drawing** | 作家向けの絵の部品（Render・RawDraw・Px*・Fx・Light/Shadow/Mirror/Daylight・PostStack・Water3d・Material・Terrain・Bezier・SortingLayer・RenderManifest） | base・scene・shading・platform・framework | 純粋 | engine_world |
| **ui** | 画面の部品（UiDoc・UiLayout・Flex・メニュー・RichText） | base・scene・platform・framework・drawing | 純粋 | engine_world |
| **story** | 台本・時刻表・会話の進行（Yarn*・Timeline・Journey・SceneSeq・Calendar・Worldline） | framework・ui・audio・drawing | 混ざり | engine_world |
| **renderer** | 描き手（区画 4 つ） | base・scene・shading・platform | effect | render_gl |
| **backend_cpu** | CPU の描き手 SoftRaster・SoftRaster3d・RenderCache・DrawHash・HeadlessFont・ShadowmaskBake | base・scene・shading・platform | effect | engine_tools |
| **app** | ゲームループ（App・Flow・Runner・RemoteDebug・HitchDetector）と、app に結ばれた口（Resources・InputMap・Loop・Tape・Annotate・PropertyTest） | framework・drawing・physics・ui・story・audio | effect | engine_world |
| **devtools** | 作り手の道具（Headless 描き出し・ReferenceSite/Diff・RenderLint・Filmstrip・GifEncoder・SfxSynth・CpuTiming・LogCapture） | backend_cpu | effect | engine_tools |
| **assembly** | 組み立て（engine_full/src/full・engine_web）。役でなく末端 | * | effect | engine_web・engine_full |

`renderer` の区画（`--layer renderer:<区画>`）:

| 区画 | 中身 | 区画の中で依存してよい先 |
|---|---|---|
| plan | ScenePlan・SceneList・StaticRows・Material・Uniforms・ShaderLibrary・Render3dShaders/Glsl/Wgsl・RenderFrame の合成・RenderPaint の決め・フォント・スプライト | なし |
| gl | Gl*（GlRows・GlStatic・GlScreenPasses…）・RenderTargetGl・RenderBuf・GpuTimer・GlCallLog | plan |
| webgpu | WebGpu*・Render3d/WebGpuRenderer 以下・RenderPaint/Internal/WebGpu* | plan |
| desktop | LwjglLayer・Lwjgl*・SdlPad・RenderAudio・GlOffscreen・WebGpuOffscreen・GpuOffscreen・WebGpuWindowLayer | gl・webgpu |

## ここを開く（性能）

| 困りごと・やりたい事 | 開く役 | 補足 |
|---|---|---|
| CPU が重い（描く準備）。draw call の数・間引き・バッチ・持ち越しを減らす | `renderer:plan` | scene3dCounts#batchBreaks・--top |
| 1 つの draw・1 つの pass を軽くする（GPU が重い・shader が長い・分岐が多い） | `shading` | pass の数・影の地図の数なら renderer:plan（ScenePlan.ShadowCasters）、ポストの段の数なら drawing（PostStack）。数を減らす＝renderer(plan)／drawing(PostStack)・1 つの式を軽くする＝shading |
| 2D の draw call・同じ絵が多い時の置き方 | `drawing` | Render・MultiMesh2d の置き方。描き方の決めは renderer:plan。置く側を先に見る |
| GL でだけ／WebGPU でだけ遅い | `renderer` | gl／webgpu の区画。2 つの区画は同じ plan を流す。段 3 までは GL の driver が plan 区画の 4 本（Render3d 根・Paint・Frame・Shadow）にあるので、この 4 本も見る |
| 物理が重い | `physics` |  |
| UI が多くて重い | `ui` |  |
| 描く物を組み立てる CPU（Scene3d の with 連鎖・record の大きさ） | `scene` |  |
| ヒッチ・起動・毎コマ全体 | `app` | App.withDiagnostics・HitchDetector |
| make render-all・スナップショットが遅い | `backend_cpu` |  |
| 型検査・テストが遅い | （その役の `--top`） | その役の --top（役ごとに測れる） |

## ここを開く（表現）

| 困りごと・やりたい事 | 開く役 | 補足 |
|---|---|---|
| 新しい種類の物を描けるようにする（欄・図形・光の種類の宣言） | `scene` | Scene3d に欄を足す・ShaderDoc に材質の宣言を足す |
| 光・材質・ポスト・水の見た目の式を強くする | `shading` | ShaderGen の式・LightModel3d・PostProcess |
| 作家が呼ぶ口を足す（部品・レシピ） | `drawing` | Light・Water3d・PostStack の引数・Fx |
| 2D の絵の作り込み（ドット絵・粒・光・ポスト） | `drawing` |  |
| 音の見た目 | `audio` |  |
| UI の見た目 | `ui` |  |
| 描き手が GL・WebGPU・CPU で食い違う | `renderer` | 食い違った区画（または backend_cpu）＋ docs/backend-parity.md の表 |

1 つの変更が複数の役にまたがる時は、宣言（scene）→ 式（shading）→ 作家向けの口（drawing）の順に、1 つずつ別の問いとして 1 役に引く。
