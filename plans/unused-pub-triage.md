# 参照 0 の pub 369 本の仕分け

調べた日: 2026-12-07。根拠は plans/unused-pub-triage.notes.md。コードは直していない。

## 5 つの数

| 区分 | 本数 | 意味 |
|---|---|---|
| U | 118 | 使われている（索引の穴） |
| P | 75 | 公開 API として価値が高い（docs・規約・対の口） |
| T | 0 | テストからだけ |
| D | 116 | 価値がなさそう |
| ? | 60 | 判断が要る |
| 計 | 369 | |

- 外のリポジトリ（15 本）の .flix・.go から使われている: **55 本**（すべて U）。多い順: touhou-rebuild 31、calamity-dragon-bride 27、home-tape 27、physics2d-lab 25、cinder-lab 23、bistro-lab 22。

- T が 0 なのは、engine 側のテスト（engine*/test・render_gl/test）にだけ出る名前が無かったため（テンプレートの test/ から出る物は U に入れた）。

## 見方の約束

- 呼び手の探し方: `Mod.名前`（入れ子は後ろ 1 段 + 名前）の字、と `use Mod.{名前}` で入れた素の名前。コメント行・.md は使用に数えない。生成物（docs/api-digest・module-index・modules・src/・.layers・engine_full/src の engine 写し）は除いた。
- 「外」= 外のリポジトリの .flix・.go での使用。lib/・build/ は除いた。
- P の「docs に載る」は docs/・agents-pack・bin/lint-rules の言及（使い方か禁止の案内）。D・? は全リポジトリの grep で言及 0。

## Mod ごとの表

### Anchor

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| applyAnchor | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| fromString | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Annotate

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| defaultBadgeFontSize | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### App

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| DevTools.browser | U |  | 索引の外: web engine_web/src/WebLayer.flix |
| DevTools.browserWithTelemetry | U |  | 索引の外: web engine_web/src/WebLayer.flix |
| DevTools.none | U | 7 | 外 7 本（cinder-lab,fge-collision-sample,physics2d-lab…）・他 4 ／ TEST,bench,tmpl |
| Headless.envOf | U | 13 | 外 13 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 10 ／ tmpl |
| Headless.gpuJob | U |  | 索引の外: tmpl templates/game-starter-3d/src/render/SceneRender.flix |
| Headless.requestFromProcess | U | 13 | 外 13 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 10 ／ tmpl |
| Headless.serve | ? |  | コメント・説明文にしか出ない。呼び手無し。残す理由が薄いが対の口があるか未確認 |
| Headless.serveJobsOnly | ? |  | コメント・説明文にしか出ない。呼び手無し。残す理由が薄いが対の口があるか未確認 |
| Headless.writeShotRecord | U | 13 | 外 13 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 10 ／ tmpl |
| Internal.Paint.paintOnce | U |  | 索引の外: efull engine_full/src/full/GpuShot.flix |
| debugFromEnv | U | 13 | 外 13 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 10 ／ tmpl |
| fontsOf | U |  | 索引の外: tmpl templates/sound-novel-starter/src/render/FlowVideo.flix |
| launch | P |  | docs・agents-pack・規約に載る: agents-pack/guide/tools.md ほか 6 |
| launchForBench | U | 2 | 外 2 本（cinder-lab,physics2d-lab…） ／ bench |
| loadAndLaunch | U | 14 | 外 14 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 11 ／ bench,tmpl |
| mixerOf | U |  | 索引の外: efull,tmpl engine_full/src/full/VideoOut.flix |
| onRenderRequest | U | 12 | 外 12 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 9 ／ tmpl |
| onRequest | P |  | RemoteDebug の help 文字列がゲーム側の入口として名指す（ゲーム向けの builder） |
| startOrBug | U | 8 | 外 8 本（bistro-lab,cinder-lab,night-school…）・他 5 ／ TEST,tmpl |
| withAnnotationContext | U | 8 | 外 8 本（bistro-lab,cinder-lab,night-school…）・他 5 ／ tmpl |
| withCameraBounds | P |  | RemoteDebug の help 文字列がゲーム側の入口として名指す（ゲーム向けの builder） |
| withCloseRequest | U | 10 | 外 10 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 7 ／ tmpl |
| withCursor | P |  | docs・agents-pack・規約に載る: docs/flow.md |
| withDiagnostics | U | 3 | 外 3 本（bistro-lab,night-school,voxel_lab…） ／ bench,tmpl |
| withFonts | U | 2 | 外 2 本（home-tape,voxel_delivery…） ／ bench |
| withFullscreen | U | 3 | 外 3 本（calamity-dragon-bride,home-tape,slapjam3_sky…） ／ tmpl |
| withLoadGate | U | 3 | 外 3 本（night-school,slapjam3_sky,voxel_lab…） ／ tmpl |
| withLoadWait | U | 1 | 外 1 本（calamity-dragon-bride…） ／ tmpl |
| withLoadWaitCancelKeys | P |  | docs・agents-pack・規約に載る: docs/startup.md |
| withLoadingIndicator | P |  | docs・agents-pack・規約に載る: docs/startup.md ほか 1 |
| withMixer | U | 5 | 外 5 本（calamity-dragon-bride,home-tape,night-school…）・他 2 ／ tmpl |
| withMouseCapture | U | 2 | 外 2 本（night-school,voxel_lab…） ／ tmpl |
| withPipelinedRendering | P |  | docs・agents-pack・規約に載る: agents-pack/agent-eval/engine.json ほか 4 |
| withPixelSnap | U |  | 索引の外: tmpl templates/rpg-starter/src/Game.flix |
| withSustained | U | 8 | 外 8 本（calamity-dragon-bride,home-tape,night-school…）・他 5 ／ bench,tmpl |
| withTileLayers | U | 1 | 外 1 本（touhou-rebuild…） ／ tmpl |
| withWorldDump | P |  | RemoteDebug の help 文字列がゲーム側の入口として名指す（ゲーム向けの builder） |

### AudioMixdown

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| loadLoopStart | U | 2 | 外 2 本（calamity-dragon-bride,home-tape…） ／ efull,tmpl |
| peakOf | ? |  | コメント・説明文にしか出ない。呼び手無し。残す理由が薄いが対の口があるか未確認 |

### AudioMixerDoc

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| load | U | 2 | 外 2 本（calamity-dragon-bride,home-tape…） ／ tmpl |

### AudioStreamPlayer

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| applyAttach | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| make | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| play | P |  | docs・agents-pack・規約に載る: docs/audio.md |
| setLooping | P |  | docs・agents-pack・規約に載る: docs/audio.md |
| setPitch | P |  | docs・agents-pack・規約に載る: docs/audio.md |
| setVolume | P |  | docs・agents-pack・規約に載る: docs/audio.md |
| stop | P |  | docs・agents-pack・規約に載る: docs/audio.md |

### Bezier

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| cubic | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### BootFont

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| fontSize | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### BootFontData

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| source | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Calendar

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| dateLabel | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |
| dayOfWeek | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |

### Camera

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| getZoom | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| mapTransform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| transform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |

### Clock

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| compare | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |
| countdown | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |
| eq | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |
| startAt | U | 2 | 外 2 本（calamity-dragon-bride,home-tape…） ／ TEST,tmpl |
| tick | P |  | docs・agents-pack・規約に載る: agents-pack/agent-eval/engine.json ほか 3 |
| toString | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |

### Collider2d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| circleRadius | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| vertices | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |

### CollisionEvent2d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| isRemoved | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| pairOf | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |

### Color

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| cool | U | 3 | 外 3 本（bistro-lab,cinder-lab,physics2d-lab…） ／ tmpl |
| warm | U | 3 | 外 3 本（bistro-lab,cinder-lab,physics2d-lab…） ／ tmpl |

### Curve

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| toString | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |

### Daylight

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| groundShadow | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| tint | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### DocField

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| choice | U |  | 索引の外: tmpl templates/game-starter-3d/src/LookDoc.flix |
| group | U |  | 索引の外: tmpl templates/game-starter-3d/src/LookDoc.flix |

### DocSpec

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| writeSchemas | U |  | 索引の外: tmpl templates/game-starter-3d/assets/game.schema.json |

### DrawCmd

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| eq | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |
| toString | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |

### DualGrid

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| roundOff | ? |  | コメント・説明文にしか出ない。呼び手無し。残す理由が薄いが対の口があるか未確認 |
| segmentsOf | U |  | 索引の外: tmpl templates/tidepool-starter/src/View.flix |

### Duration

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| divBy | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |
| isPositive | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |
| scale | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |

### Emit

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| countOf | U | 2 | 外 2 本（calamity-dragon-bride,home-tape…） ／ tmpl |

### Flow

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| Cli.envOr | P |  | docs・agents-pack・規約に載る: agents-pack/guide/input-platform.md ほか 2 |
| Cli.main | ? |  | docs には出るが計画・未使用部品の表・説明文の言及だけ: docs/design/render-speed.md |
| Cli.writeVocabOf | ? |  | docs には出るが計画・未使用部品の表・説明文の言及だけ: docs/flow.md |
| Record.pathFromEnv | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |
| holds | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |
| rolesOf | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |

### FontAtlasBake

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| main | U |  | go/internal/fontbake/jar.go が main から呼ぶ jar を組む |

### GameLogger

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| withLogger | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### GifEncoder

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| encodeWithFrames | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |

### GlOffscreen

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| await | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |
| connect | U |  | 索引の外: efull engine_full/src/full/GpuShot.flix |
| drawDepthTriangles | U |  | 索引の外: bench bench/gl_parity/src/OrthoBox.flix |
| drawFloatRows | U |  | 索引の外: bench bench/gl_parity/src/ExprRows.flix |
| ensureGlyphs | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |
| freshBuffer | U |  | 索引の外: bench,efull bench/webgpu_v1/src/Main.flix |
| lastDraw2dCounts | U |  | 索引の外: bench bench/webgpu_v1/src/Main.flix |
| prepareInBackground | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |
| readRgba | U |  | 索引の外: bench,efull bench/webgpu_v1/src/Main.flix |
| setDiagnosticsEnabled | U |  | 索引の外: bench bench/webgpu_v2/src/Main.flix |
| takeScene3dCounts | U |  | 索引の外: bench bench/webgpu_v2/src/Main.flix |
| uploadImage | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |
| withHistoryKept | U |  | 索引の外: bench bench/webgpu_v1/src/Main.flix |

### Gltf

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| Internal.preparse | U |  | 索引の外: web engine_web/src/WebLayer/Internal/GlbWorker.flix |

### GpuHandle

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| staticVaoInt | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| staticVboInt | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| wrapStaticVao | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |

### GpuOffscreen

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| errorsOf | U |  | 索引の外: efull engine_full/src/full/GpuShot.flix |
| fontTable | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |
| openWebGpuOnly | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |
| painterOf | U |  | 索引の外: efull engine_full/src/full/GpuShot.flix |
| refreshTextures | U |  | 索引の外: efull engine_full/src/full/GpuShot.flix |

### HeadlessLoad

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| handle | U | 9 | 外 9 本（bistro-lab,calamity-dragon-bride,home-tape…）・他 6 ／ TEST,tmpl |

### HeadlessRender

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| generatedTextureInfo | U |  | 索引の外: tmpl templates/game-starter/src/render/SceneRender.flix |
| imagePngs | U | 4 | 外 4 本（cinder-lab,physics2d-lab,stack-town…）・他 1 |
| noteStaticItems | U | 1 | 外 1 本（touhou-rebuild…） |
| renderGif | U | 1 | 外 1 本（spine-spike…） |
| renderImageSoft | U |  | 索引の外: bench bench/hd2d_town/src/Video.flix |
| renderPngFonts | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| renderPngWithImages | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| renderPngWithPasses | U | 1 | 外 1 本（bistro-lab…） |
| silhouettePng | P |  | docs・agents-pack・規約に載る: agents-pack/skills/critique-render/SKILL.md ほか 3 |

### Hit

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| anyHit | P |  | docs/performance.md が Hit.firstHit・hits・anyHit を 1 組で載せる |
| firstHit | P |  | docs・agents-pack・規約に載る: docs/performance.md |
| hits | P |  | docs/performance.md が Hit.firstHit・hits・anyHit を 1 組で載せる |

### HitDoc

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| loadOrBug | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### HoldPress

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| cleared | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### JoyoKanji

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| text | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Lifetime

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| aliveOn | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |
| remainingOn | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |

### LightDoc

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| load | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### LoadProgress

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| Internal.makePreparsed | U |  | 索引の外: web engine_web/src/WebLayer/Internal/GlbWorker.flix |

### Loop

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| plain | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### LwjglLayer

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| ensureMainThread | U | 14 | 外 14 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 11 ／ bench,tmpl |
| withProject | U | 14 | 外 14 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 11 ／ bench,tmpl |

### Material

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| blotch | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Mirror

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| glassStyle | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| plainStyle | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Model3d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| load | U | 4 | 外 4 本（bistro-lab,demo-repro-lab,slapjam3_space…）・他 1 ／ bench,tmpl |

### PhysicsDoc2d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| applyTo | P |  | docs・agents-pack・規約に載る: docs/physics.md |
| load | P |  | docs・agents-pack・規約に載る: docs/physics.md |
| loadOr | P |  | docs・agents-pack・規約に載る: docs/physics.md |

### PhysicsWorld2d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| angularVelocityOf | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| bodies | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| bodyCount | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| colliderOf | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| contains | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| rotationOf | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| setAngularVelocity | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| settingsOf | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| wakeUp | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |

### PhysicsWorld3d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| Internal.Shape.massOf | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |

### PostStack

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| customOf | P |  | PostStack の欄ごとの取り出し口（使われる口と対） |
| debugViewOf | P |  | PostStack の欄ごとの取り出し口（使われる口と対） |
| eq | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |
| exposureOf | P |  | PostStack の欄ごとの取り出し口（使われる口と対） |
| load | P |  | docs・agents-pack・規約に載る: docs/doc-conventions.md ほか 1 |
| loadOr | P |  | docs・agents-pack・規約に載る: agents-pack/agent-eval/engine.json ほか 6 |
| msaaOf | P |  | PostStack の欄ごとの取り出し口（使われる口と対） |
| timeOf | P |  | PostStack の欄ごとの取り出し口（使われる口と対） |
| toString | P |  | 基本の型の比較・文字化・四則（instance 相当の対の口） |

### ProjectLoader

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| findSceneFiles | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Projection

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| applyToWorldPos | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### PxShade

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| defaults | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### PxSprite

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| draw | U | 4 | 外 4 本（cinder-lab,physics2d-lab,stack-town…）・他 1 ／ bench |
| drawQuadTopLeft | U | 2 | 外 2 本（cinder-lab,touhou-rebuild…） ／ tmpl |
| drawQuadTurned | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### PxSpriteAtlas

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| asImages | U | 4 | 外 4 本（cinder-lab,physics2d-lab,stack-town…）・他 1 |
| empty | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### PxSpriteDoc

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| emptySprite | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| fromJsonValue | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| load | U | 5 | 外 5 本（bistro-lab,cinder-lab,physics2d-lab…）・他 2 ／ TEST,bench,tmpl |

### RadialGlow

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| defaultHoleFrac | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### RandomUtil

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| pick | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### RawDraw

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| ellipseSegsAt | U | 1 | 外 1 本（touhou-rebuild…） |
| ellipseSegsFor | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| polygonWithTriangles | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Rect

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| mapTransform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| mapVisual | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| transform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| visual | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |

### ReferenceDiff

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| pairs | U |  | Makefile の flix run --entrypoint ReferenceDiff.pairs |

### ReferenceSite

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| generate | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |
| noFilmstrip | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |
| noLint | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |

### Render

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| clippedAll | U | 4 | 外 4 本（calamity-dragon-bride,fge-collision-sample,home-tape…）・他 1 ／ tmpl |
| darkAt | U | 2 | 外 2 本（physics2d-lab,spine-spike…） ／ bench,tmpl |
| masked | ? |  | docs には出るが計画・未使用部品の表・説明文の言及だけ: docs/art-ref/visual-dict/unused-parts.md |
| outlineA | U | 4 | 外 4 本（calamity-dragon-bride,home-tape,spine-spike…）・他 1 ／ tmpl |
| passSpecOf | P |  | docs・agents-pack・規約に載る: docs/headless-render-recipe.md |
| passStripDy | ? |  | コメント・説明文にしか出ない。呼び手無し。残す理由が薄いが対の口があるか未確認 |
| shaderFillMasked | U | 2 | 外 2 本（calamity-dragon-bride,home-tape…） ／ bench,tmpl |
| targetScaleOf | ? |  | コメント・説明文にしか出ない。呼び手無し。残す理由が薄いが対の口があるか未確認 |
| vgrad | U | 6 | 外 6 本（calamity-dragon-bride,home-tape,physics2d-lab…）・他 3 ／ bench,tmpl |

### Render3d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| GlRows.drawBlendedRows | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| GlScreenPasses.release | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| GlShadowCache.sizeOf | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| Internal.Compute.clearBuffer | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| SceneList.needsCopyWith | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| Uniforms.put1fv | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| Uniforms.put2fv | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| WebGpuMaterials.groupCacheStatsOf | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| WebGpuRenderer.makeScenesWithPlatformImages | U |  | 索引の外: web engine_web/src/WebLayer.flix |
| WebGpuRenderer.none | U |  | 索引の外: web engine_web/src/WebLayer.flix |
| WebGpuShadowBoards.invalidationsOf | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| WebGpuShadowCache.sizeOf | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| makeRendererWith | U |  | 索引の外: web engine_web/src/WebLayer.flix |

### Render3dGlsl

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| billboardVertexSource | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |

### Render3dWgsl

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| applyNormalLayersSource | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |

### RenderBuf

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| room | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |

### RenderCache

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| copyPaintedPng | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |
| statsLine | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |
| storePaintedPng | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |
| writeFramePng | U |  | 索引の外: efull engine_full/src/full/VideoOut.flix |

### RenderLint

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| check | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |

### RenderManifest

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| pathOf | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |
| write | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |

### RenderPaint

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| Internal.TargetTable.rows | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| Internal.WebGpuPaint.makeOpaque | U |  | 索引の外: web engine_web/src/WebLayer/Internal/WebGpuLayer.flix |
| Internal.WebGpuPaint.submitCount | U |  | 索引の外: bench bench/webgpu_v1/src/Main.flix |
| registry | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |

### RenderService

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| bytesReply | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |
| idleSecondsFromEnv | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |
| jsonReply | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |
| portFromEnv | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |
| serve | ? |  | 開発の道具（resident・サイト生成・manifest・lint）の入口 main 相当の可能性。呼び元が .flix に無い |

### Resources

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| system | U | 12 | 外 12 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 9 ／ TEST,bench,tmpl |
| view | U | 12 | 外 12 本（bistro-lab,calamity-dragon-bride,cinder-lab…）・他 9 ／ bench,flix-other,tmpl |

### RigidBody2d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| withAngularVelocity | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| withCollider | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |

### SaveFormat

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| loadValue | P |  | docs・agents-pack・規約に載る: docs/save-compat.md |

### SaveManager

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| read | P |  | セーブ枠の基本（write と read の対）。docs/save-compat.md にモジュール名 |
| write | P |  | セーブ枠の基本（write と read の対）。docs/save-compat.md にモジュール名 |

### Scene3d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| StaticBatch.instanceOf | ? |  | コメント・説明文にしか出ない。呼び手無し。残す理由が薄いが対の口があるか未確認 |
| pointLight | U | 7 | 外 7 本（bistro-lab,demo-repro-lab,night-school…）・他 4 ／ tmpl |
| withIrradiance | P |  | docs・agents-pack・規約に載る: docs/scene3d.md |

### Schema

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| load | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### SensorEvent2d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| isRemoved | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| startedPair | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |
| stoppedPair | P |  | 物理 2D の取り出し・差し替えの口（docs/physics.md の面。使われる口と対）。cinder-lab の UPDATE_PLAN.md が名指し |

### SfxSynth

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| rasp | U | 3 | 外 3 本（night-school,touhou-rebuild,voxel_lab…） ／ tmpl |
| renderLooped | P |  | docs・agents-pack・規約に載る: agents-pack/agent-eval/engine.json ほか 2 |
| renderLoopedStereo | P |  | docs・agents-pack・規約に載る: docs/audio.md |
| renderSetOnce | P |  | docs・agents-pack・規約に載る: docs/render-cache.md |

### ShaderDoc

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| materialParamValues | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| missingParams | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| paramValues | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### ShaderJson

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| load | U |  | 索引の外: bench bench/gl_parity/src/WgslRows.flix |
| loadOr | U | 3 | 外 3 本（cinder-lab,physics2d-lab,stack-town…） ／ tmpl |

### SoftRaster

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| renderPassImage | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |
| writeRadialPng | U |  | 索引の外: bench bench/sprite_stress/src/BenchPx.flix |

### SoftRaster3d

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| fogAt | D (B) |  | 呼び手・docs が無い統計・内部口（Internal・sizeOf・stats） |

### SortingLayer

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| isStacked | U | 6 | 外 6 本（bistro-lab,night-school,physics2d-lab…）・他 3 ／ TEST |
| isWithin | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| toList | U | 1 | 外 1 本（touhou-rebuild…） |

### Sprite

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| make | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| mapTransform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| mapVisual | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| setAlpha | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| setFlipH | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| setFrame | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| setHframes | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| setOffset | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| setSourceRect | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| setVframes | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| transform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| visual | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |

### SpriteFrames

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| addAnimation | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| animationNames | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| empty | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| frameRegion | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| frameTexture | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |

### Sway

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| drift | U | 1 | 外 1 本（touhou-rebuild…） ／ tmpl |

### TaskPool

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| forEachChunk | P |  | docs・agents-pack・規約に載る: agents-pack/guide/perf2d.md ほか 1 |

### Terrain

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| fromRows | P |  | docs・agents-pack・規約に載る: agents-pack/skills/critique-code/SKILL.md ほか 2 |
| maskPolys | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| surfaceItems | P |  | docs・agents-pack・規約に載る: docs/performance.md |

### TerrainDoc

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| load | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| palette | ? |  | docs には出るが計画・未使用部品の表・説明文の言及だけ: docs/backlog.md |
| specOf | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Text

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| mapTransform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| setText | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| setVerticalAlignment | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| transform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| visual | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |

### TextDraw

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| errorBanner | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### TextLayout

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| lineHeightMultiplier | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### TileLayer

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| cellCenterOf | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| isFloor | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| make | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| mapTransform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| mapVisual | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| toRenderCmd | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| transform | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| usedRect | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| visual | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| withGpuResources | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |

### TileSetAtlasSource

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| make | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |

### TileState

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| cells | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| countValues | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| filterValues | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| mapAt | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### TimeScale

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| scaled | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Timeline

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| progressOn | P |  | docs・agents-pack・規約に載る: bin/lint-rules/forbid.json ほか 1 |

### UiBinding

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| apply | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |

### UiDoc

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| loadOrBug | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| renderWith | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |

### UiFocusNav

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| isFocusVisible | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| rectOf | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |

### UiMenu

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| applyHighlight | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| applyItemTints | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| clampSelection | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| metaAtSelection | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |

### UiRender

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| renderUi | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |

### UiScroll

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| moreAbovePx | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| moreBelowPx | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |

### UiSpec

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| countPrefixedChildren | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| parseAt | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| reloadAll | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| spawnAsset | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| spawnAssetAs | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |

### UiStore

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| clearFocus | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| focusOn | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| forgetSource | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setBoxAlpha | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setBoxBorderColor | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setBoxBorderWidth | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setBoxColor | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setHeightPx | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setPolyPolys | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setShapeBorderColor | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setSprite | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setSpriteScale | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setSpriteTint | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| setWidthPx | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| widthPxOf | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |

### UiWidget

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| selectionMove | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |
| selectionMoveSkipping | ? |  | UI の口。ui.json 経由で足りて Store の setter は不要か、動的 UI のために残すかの判断 |

### ViewProjection

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| all | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| topDown | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Viewport

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| bounds | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |
| offscreenEntities | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |

### Visual

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| getZIndex | D (A) |  | make・set* は呼び手も docs も無い。同じ型の別の口は使われている（Godot 風の旧い道）。engine_world/test に TileLayer のテストあり要確認 |

### WebGpuOffscreen

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| close | U |  | 索引の外: bench bench/gl_parity/src/WgslRows.flix |
| drawFloatRows | U |  | 索引の外: bench bench/gl_parity/src/WgslRows.flix |
| readRgba | U |  | 索引の外: bench bench/webgpu_check/src/Checks.flix |
| sizeOf | U |  | 索引の外: bench bench/webgpu_check/src/Checks.flix |
| targetOf | U |  | 索引の外: bench bench/webgpu_check/src/Checks.flix |

### WebGpuWindow

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| backingScaleOf | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |
| close | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |
| formatOf | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |
| open | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |
| pollEvents | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |
| resizeCount | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |
| setWindowSize | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |
| sizeOf | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |
| surfaceOf | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |
| windowSizeOf | U |  | 索引の外: bench bench/webgpu_check/src/Main.flix |

### Worldline

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| replaceCurrent | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### Yarn

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| namesOf | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |
| rubiesOf | U | 2 | 外 2 本（calamity-dragon-bride,home-tape…） ／ TEST,tmpl |
| tagOf | U | 2 | 外 2 本（calamity-dragon-bride,home-tape…） ／ tmpl |
| writeVocab | U |  | 索引の外: tmpl templates/rpg-starter/src/Talk.flix |

### YarnCommands

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| Param.toString | D (C) |  | 呼び手・docs が無く、同じ働きの口が別にある／古い道 |

### YarnRunner

| 名前 | 区分 | 外 | 理由・呼び手 |
|---|---|---|---|
| waitUntilOf | U | 2 | 外 2 本（calamity-dragon-bride,home-tape…） ／ TEST,tmpl |
| withStorage | U |  | 索引の外: tmpl templates/rpg-starter/src/WorldTalk.flix |

## D を 1 つのコミットで消せる塊

### C 小さな単独の口（50 本）

- 見込みの手間: 小〜中（1〜2 時間）。Mod ごとに 1〜3 本。消すと本体の他の pub が連鎖で参照 0 になる所が出る（TerrainDoc・UiBinding 等）ので 2 巡目が要る
- 内訳: TileState 4・ShaderDoc 3・Anchor 2・Daylight 2・HeadlessRender 2・Mirror 2・PxSpriteDoc 2・RawDraw 2・TerrainDoc 2・ViewProjection 2・Annotate 1・Bezier 1・BootFont 1・BootFontData 1・GameLogger 1・HitDoc 1・HoldPress 1・JoyoKanji 1・LightDoc 1・Loop 1・Material 1・ProjectLoader 1・Projection 1・PxShade 1・PxSprite 1・PxSpriteAtlas 1・RadialGlow 1・RandomUtil 1・Schema 1・SortingLayer 1・Terrain 1・TextDraw 1・TextLayout 1・TimeScale 1・Worldline 1・Yarn 1・YarnCommands 1

### A 絵のノード風 API（render2d/drawable）（45 本）

- 見込みの手間: 大（半日）。Sprite・SpriteFrames・Text・TileLayer・Tileset・Rect・Camera・Visual・Viewport は型ごと残す物（toDrawable・buildInstances 等）と混ざる。型は使われているので pub 口だけ消す。TileLayer・Rect・Camera には engine/engine_world のテストがあり、消すテストの価値を見る。make と set* が全部無くなると型を作る道が無い物（Sprite）が出るので、型ごとの消しに格上げするかを先に決める
- 内訳: Sprite 12・TileLayer 10・SpriteFrames 5・Text 5・Rect 4・Camera 3・AudioStreamPlayer 2・Viewport 2・TileSetAtlasSource 1・Visual 1

### B 3D・GPU の診断 getter と内部の口（21 本）

- 見込みの手間: 中（1〜2 時間）。Render3d・Render3dGlsl・Render3dWgsl・RenderPaint・GpuHandle の口。layers の internalEdges に絡むので make layers を回す
- 内訳: Render3d 10・GpuHandle 3・RenderPaint 2・PhysicsWorld3d 1・Render3dGlsl 1・Render3dWgsl 1・RenderBuf 1・SoftRaster 1・SoftRaster3d 1

## 索引の穴

U 118 本の「どこから呼ばれているか」（重なりあり）:

| 場所 | 本数 | 索引に足す案 |
|---|---|---|
| tmpl | 55 | templates/*/src・test（7 本すべて）。ゲームの手本なので、使用が 0 かどうかの判定に必ず要る |
| ext | 55 | 外のゲームのリポジトリ。索引の対象にするのは難しい（clone が要る）ので、engine 側の「使い方の例」を templates に置いて代わりにする |
| bench | 43 | bench/*/src・web/。bench 専用の口か、ゲームも使う口かが混ざる。bench を別パッケージとして数え、「bench だけ」の印を付ける |
| efull | 19 | engine_full/src/full（GpuShot・VideoOut）。layers の sources には載るが索引の件数に入っていない。refactor の索引へ足す |
| TEST | 9 | テンプレートの test/（TestStarts 等）。src と別に数える |
| web | 8 | engine_web/src（WebLayer）。make sync-engine-full-web が無いと引かれない（refactor のログ）。索引を自動で作る手順に入れる |
| flix-other | 1 | testdata/ の lint 見本（使用ではない） |

提案: (1) layers の unusedPub を数える時に、templates/*/src・test、bench/*/src、engine_full/src/full、engine_web/src を「外の使い手」として数える。(2) `bin/fge guide` の一覧は 外の使い手が 1 つでもある物を載せ、D・? は載せない。(3) Makefile の `--entrypoint X` と go が組む main（FontAtlasBake.main など）も使い手に数える。
