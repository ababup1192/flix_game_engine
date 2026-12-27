# 3D の場面（Scene3d）の口の案内

3D の部屋や物を 1 つの描き物（`Render.scene3d`）にまとめる時に、どの口を使うかを引く所。型と引数は `make api Q=<名前>`、
座標の約束（左手系・表の面は時計回り）は `engine/src/scene3d/Scene3d.flix` の頭の doc。光・かすみ・空の式は `engine/src/scene3d/LightModel3d.flix` の木（GL のシェーダーは走る時に木から作り（`render_gl/src/Render3dGlsl.flix`）、CPU の描き手はその木から生成した `engine_tools/src/gen/SoftRaster3dLight.flix` を回す。木の外に残る影の地図の PCF・法線マップの TBN・lightmap の段つきの読みは、2 つの描き手が別々に書き、`make gl-parity` の式の行が値をそろえて確かめる。木の外の入力の作り方は `engine_tools/src/SoftRaster3d.flix` の頭）。
Blender でベイクした光は [lightmap.md](lightmap.md)。

GL と WebGPU（窓・ブラウザ）と CPU（画面なしの描き出し・テスト・agent-eval）の描き手が、同じ場面を同じ式で描く。

ゲーム側の入口は `bin/fge api Scene3d` の基本の 7 関数。配置は `placeMany` に渡せばよく、光源の選択と描画順の計算も描画時に行う。
`Scene3d.Backend` はレンダラーと診断ツールが判定を共有するための API。移行先は `bin/fge api` に旧名をモジュール名付きで渡すと分かる。
光の単位や影などの設定は `{ lightUnits = Scene3d.LightUnits.Physical, pointShadows = Some(shadowMap) | scene }` のようにまとめて更新する。
プリセットを後で適用する場合は `let applyLook = (s: Scene3d.Scene3dCmd) -> { psx = look | s };` と書ける。
名前とディザの不透明度は `let fields = Scene3d.instanceFieldsOf(i);` で取り出した値の `fields#name` と `fields#ditherOpacity` を読む。

## 目次

- [3D の色（線形の量で計算する）](#3d-の色線形の量で計算する)
- [動く光](#動く光)
  - [スポットライト（懐中電灯）](#スポットライト懐中電灯)
  - [点光源（8 本を超えた時の選び方）](#点光源8-本を超えた時の選び方)
  - [点光源の影（街灯・たいまつの放射状の影）](#点光源の影街灯たいまつの放射状の影)
  - [光の量の読み方（Legacy / Physical）](#光の量の読み方legacy--physical)
  - [太陽（平行光源）と、その影](#太陽平行光源とその影)
  - [ビルボードの影（太陽・点光源）](#ビルボードの影太陽点光源)
  - [置いた物ごとに影を落とさない（光る箱・炎・手）](#置いた物ごとに影を落とさない光る箱炎手)
  - [ドット絵のアトラスを貼る（mip のレベルの上限）](#ドット絵のアトラスを貼るmip-のレベルの上限)
  - [ビルボードを画素にそろえる（ゲームの側の手本）](#ビルボードを画素にそろえるゲームの側の手本)
  - [縦の線を平行のまま見下ろす（レンズシフト・HD-2D のカメラ）](#縦の線を平行のまま見下ろすレンズシフトhd-2d-のカメラ)
  - [画面ごと傾ける（roll・鳥や飛行機の旋回）](#画面ごと傾けるroll鳥や飛行機の旋回)
- [.gltf を glb にまとめる（外のファイルつきの glTF）](#gltf-を-glb-にまとめる外のファイルつきの-gltf)
- [glb のノードを名前で引く](#glb-のノードを名前で引く)
- [glb の emissive](#glb-の-emissive)
- [glb の頂点の色（COLOR_0・Blender でベイクした明るさ）](#glb-の頂点の色color_0blender-でベイクした明るさ)
- [金属っぽさと粗さ（鏡面ハイライトと空の映り込み）](#金属っぽさと粗さ鏡面ハイライトと空の映り込み)
- [周りの景色を映す（環境マップと箱の補正）](#周りの景色を映す環境マップと箱の補正)
- [環境マップから拡散の光（SH）](#環境マップから拡散の光sh)
- [頂点の色で地面の絵を混ぜる](#頂点の色で地面の絵を混ぜる)
- [描く量（視錐台の外を間引く）](#描く量視錐台の外を間引く)
  - [物の置き方を選ぶ（instances / staticGroup / MultiMesh3d）](#物の置き方を選ぶinstances--staticgroup--multimesh3d)
  - [同じ形の動く物をたくさん（MultiMesh3d）](#同じ形の動く物をたくさんmultimesh3d)
  - [視錐台の外を間引く](#視錐台の外を間引く)
  - [ビルボードの draw の数（同じ絵の板をまとめる）](#ビルボードの-draw-の数同じ絵の板をまとめる)
  - [動かない物をまとめる（staticGroup）](#動かない物をまとめるstaticgroup)
- [空（グラデーション）](#空グラデーション)
- [半透明と両面（窓ガラス・網・水面）](#半透明と両面窓ガラス網水面)
- [流れる法線マップ（水・溶岩・川・同じ絵の細かい凹凸）](#流れる法線マップ水溶岩川同じ絵の細かい凹凸)
- [奥を読む（屈折・柔らかい粒子）](#奥を読む屈折柔らかい粒子)
- [濡れた床と水面の映り込み（画面の上の映り込み）](#濡れた床と水面の映り込み画面の上の映り込み)
- [デカール（壁・床に血・汚れ・弾痕・標示を貼る）](#デカール壁床に血汚れ弾痕標示を貼る)
- [TAA とカメラモーションブラー](#taa-とカメラモーションブラー)
- [細い物の欠けを抑える（MSAA）](#細い物の欠けを抑えるmsaa)
- [画面の歪み（熱のゆらぎ・水の中・魔法）](#画面の歪み熱のゆらぎ水の中魔法)
- [地面を這う霧（高さの霧・街灯のにじみ）](#地面を這う霧高さの霧街灯のにじみ)
  - [明るい所へ入った直後の白飛び（ExposureAdaptation）](#明るい所へ入った直後の白飛びexposureadaptation)
- [画面の上の技（SSAO）](#画面の上の技ssao)
- [PS1 風の描き方（色の丸めとディザ・頂点の揺れ・アフィンの uv）](#ps1-風の描き方色の丸めとディザ頂点の揺れアフィンの-uv)
  - [テレビのにじみ（CRT・コンポジット映像）](#テレビのにじみcrtコンポジット映像)
  - [3 つの描き手の違い](#3-つの描き手の違い)
  - [見送った物（頂点ごとの光）](#見送った物頂点ごとの光)
- [ブラウザ版のシェーダー（書き出しの時に作る）](#ブラウザ版のシェーダー書き出しの時に作る)
- [場面の絵の予算](#場面の絵の予算)
- [初めて出る物を先に上げる](#初めて出る物を先に上げる)
- [一人称の視点](#一人称の視点)
- [一人称で歩く（当たり判定の箱・段差・坂・落ちる）](#一人称で歩く当たり判定の箱段差坂落ちる)
- [見ている物を調べる（レイ）](#見ている物を調べるレイ)
- [重さを測る](#重さを測る)

## 3D の色（線形の量で計算する）

- 書く値は 2D と同じ画面の値（sRGB の値）: 材質の Spec（albedo・emission）・`withTint`・頂点の色・光の `color`・`ambient`・かすみの色・空の 3 色・絵。
  描き手は 3D の中だけそれを線形の量へ戻してから光を足し掛けし、3D の色を作った直後に 1 回だけ画面の値へ戻す（Godot 4 の Compatibility と同じ形）。
- 線形の量のまま効く数: 光の `intensity`・`range`・`hemisphere`・lightmap の `intensity`・`Scene3d.withEmissionIntensity`。画面では約 1/2.2 乗で効くので、
  0.78 と同じ数を書くと光の届く端が広く明るくなる。同じ値の `ambient` と `hemisphere` では `hemisphere` の方が明るい。
- 1 を超える明るさ（光る看板・glb の emissive_strength 40）は Spec の emission に書かず `Scene3d.withEmissionIntensity(k, m)` で渡す
  （1 を超える画面の値を線形へ戻すと 1 次より強く伸びる: 2.0 → 約 4.95）。
- 変換しない物: 法線マップ・影の地図・`Output.Depth` の灰色・`background`。
- 半透明の混ぜと MSAA の平均は、画面の値へ戻した後の値どうし（2D と同じ）。材質の中の Mix などの足し算も画面の値の中で混ぜる。
- 材質の絵の段（mip）は線形の量で平均する（白と黒の市松の 1 段上が 188）。法線マップは値のまま・lightmap は `colorSpace` のとおり。
- 画素の値のまま計算する式（0.78 まで）へ戻す口は無い。0.78 の見え方に合わせるなら、`ambient`・光の `intensity` と `range` を線形の目盛りで
  合わせ直す（`docs/migrations/0.79.0.md`）。

## 動く光

### スポットライト（懐中電灯）

```flix
let flashlight = { color = Color.rgb(1.0, 0.95, 0.85), intensity = 3.0, range = 12.0, innerFovY = Some(0.35)
                   | Scene3d.spotLight(eye, Vec3.add(eye, forward), 0.9) };
{ spotLights = flashlight :: Nil | scene }
```

- `fovY` = 円錐の全体の角（ラジアン）。`innerFovY` = 縁で暗くなり始める角（全体の角）。その内側は縁による減りが無く、`fovY` まで暗くなる
  （Unity の Inner Spot Angle・Bevy の `inner_angle`）。小さくするほど輪の縁が広くぼける
- `innerFovY = None` は `fovY × 0.8`。`fovY` より大きい値は `fovY` に、負と NaN は 0 に直る（`Scene3d.Backend.spotConeOf`）
- 字で全部の欄を書かず、`Scene3d.spotLight(position, target, fovY)`（白・intensity 1・range 10・影なし）を `{ .. | }` で替える。欄が増えても止まらない
- 円錐の縁が床に輪として映るのを、円錐を広げて range で消す形で隠さない。`innerFovY` で縁をぼかす
- 1 つの場面で計算するのは 2 本まで（目に近い順。点光源と違って境をまたぐとぱっと切り替わる）。影を落とすのは `shadow` が Some の最初の 1 本
- スポットの影の地図の目は光から `min(1, max(2, range) / 100)` より手前を切る（`Scene3d.Backend.shadowCamera` はスポットの影の地図のカメラ。太陽と点光源の影は使わない）。卓上の灯り（range 3）なら 3 cm から影が入る。
  スポットの `bias` は near が 1 の時の地図の奥行きの値（0..1）で書く（太陽の `bias` は m で単位が違う）。near が 1 より小さい光は描き手が
  `Scene3d.Backend.spotShadowDepthBiasOf` で縮めて引くので、world で表す長さは range に依らずそろう

### 点光源（8 本を超えた時の選び方）

通常は `pointLights` に登録すると、エンジンが自動で選ぶ。以下は既定の上限 8 本での例。
上限を下げる場合は `Scene3d.withMaxPointLights(n, scene)` を使う。実際の上限は `Scene3d.Backend.effectiveMaxPointLights(scene)` で読める。
画面サイズに応じた目安が必要な場合だけ `Scene3d.pointLightBudgetFor(sizeClass)` を使う。この値は自動適用されない。

影の上限は `Scene3d.shadowLimits()` でまとめて読める。`#pointLights` は影を落とす点光源の最大数、`#mapSize` はシャドウマップの一辺、`#pcfRadius` は PCF の半径。サイズと半径の単位は px。

- 作るのは `{ color = .., intensity = 2.0 | Scene3d.pointLight(position, range) }`（白・intensity 1 から書き替える。字で全部の欄を書かない）。
  intensity の意味は下の「光の量の読み方」で替わる（Legacy は光の所の明るさの倍率・Physical は 1 m の所の照度）
- 1 つの場面で計算するのは 8 本まで（`Scene3d.maxPointLights()`）。**8 本を超えても `pointLights` に全部入れてよい** —
  描き手（GL・WebGPU・CPU）が `Scene3d.Backend.pickLights` で選ぶ。ゲームの側で選び直さない
- 選び方（8 本を超えた時だけ。8 本以下は並びも強さもそのまま）:
  1. range の球が視錐台に掛からない光（画面に光が届かない）と、range か intensity が 0 以下の光を落とす
  2. 残りを点数の小さい順に 8 本選ぶ（同じ点数なら並びの前）。点数は「見ている向き（画面の真ん中）から光の球のふちまでの角」。
     球が画面の真ん中に掛かる光ほど小さい。球が画面の端から半分出ている光は点数が大きくなる（`Frustum.sphereInsideRatio` で割る）。
     目が球の中にある光（手に持つ灯り・目の周りの灯り）は、目が球の中心に近いほど小さく、向きに依らず先に選ばれる
  3. 選んだ光の強さに重みを掛ける: 選ばれない最初の光（9 番目）の点数で 0、6 番目の点数より小さければ 1、その間はまっすぐつなぐ。
     7・8 番目は 9 番目に近いほど暗くなるので、カメラや光が動いて入れ替わっても、ぱっと点いたり消えたりしない
- 目からの距離では選ばない。見下ろしの遠いカメラでは、画面の真ん中（キャラの周り）の光が先に選ばれる。
  画面に入る光が 8 本より多いと、画面の端と奥の端の光の溜まりは出ない（bench/webgpu_v2 の `lampsMany`・24 本で画面の真ん中の 2 列が手前から 3〜4 行目まで照らされ、その先と両脇は暗い。`lampsSweep` はカメラを 0.2 m ずつずらした入れ替わり）。
  動かない街灯の地面の光の溜まりを全部出したいなら、頂点の色か lightmap（ベイク）に入れる
- 8 本を超える場面は、7・8 番目の光が元の強さより暗く描かれる。全部の光を元の強さで出したいなら 8 本以下にまとめる。
  光を 8 本から 9 本へ増やしたコマでは、7・8 番目がその場で暗くなる（光そのものが増えるので、つなぎはしない）
- F3 の診断の `droppedPointLights` と `Scene3d.droppedLightsOf` は「渡した本数 − 実際の上限」（最小 0）。画面の外で落とした光も数える（カメラを回すたびに数が揺れないように）。画面なしのテストで 1 コマの合計を見るのは `Scene3d.droppedLightsOfScenes(Render.drawScenes3d(items))`

### 点光源の影（街灯・たいまつの放射状の影）

```flix
let scene = { pointLights = lamps,
              pointShadows = Some({ maxShadowedLights = 2 | Scene3d.pointShadowMap() })
              | Scene3d.scene(camera, size) };
```

光から見た 6 方向（+X・−X・+Y・−Y・+Z・−Z）の深度を、1 面 = 1 layer の 2d-array（GPU。CPU の描き手は 1 枚の絵に並べる。以降も atlas と呼ぶ）に描き、受ける点が落ちる方向の面を引く（Unity・Unreal の Shadow Atlas・Bevy の PointLightShadowMap）。
GL・WebGPU・CPU が同じ約束（`Scene3d.PointShadows.atlasOf` の doc）で描く。

| 欄 | 既定 | 意味 |
|---|---|---|
| `maxShadowedLights` | 4 | 影を落とす灯りの数の上限（0 以下で影なし・8 まで） |
| `mapSize` | 512 | 面 1 つの一辺の画素（16 以上。atlas が 4096 に収まるよう縮める: 8 本で 512・4 本で 682・1 本で 1365） |
| `bias` | 0.05 | world の長さ。比べる奥行きから引く量（太陽の `bias` と同じ単位） |
| `normalBias` | 1.0 | 受ける点を形の法線の向きに「面 1 画素の world の幅 × normalBias × (pcfRadius + 1)」ずらす（すれすれに光を受ける床が自分の影を拾う縞を消す） |
| `pcfRadius` | 1 | 周りを平均する幅（画素）。大きいほど影の縁が柔らかい |
| `strength` | 0.8 | 影の濃さ（0〜1） |

- 影を落とす灯り: `pickLights` で選んだ光（「[点光源](#点光源8-本を超えた時の選び方)」）のうち、画面の真ん中に近い順に `maxShadowedLights` 本。候補が上限より多い時は最後の 1 本の影の濃さを次の候補との点数の差でなめらかに 0 へ寄せ、入れ替わる瞬間に影がぱっと出たり消えたりしない（上限 1 本の時は寄せない）
- 灯り 1 本ごとの影の切り替えは無い（`PointLight` の欄は増やさない）。影を落とさない灯りを混ぜたいなら上限で絞る
- 影を落とす物: 不透明の置いた物（骨つきも曲がった形で）と `withCastShadows(true)` のビルボード（「[ビルボードの影](#ビルボードの影太陽点光源)」）。半透明は落とさない
- 影を受ける物: 頂点の色の物と材質の物（lightmap の面も。点光源はベイクの上に足す光なので影も掛かる）
- 影の割合は木の外で画素ごとに 1 回求め、点光源の拡散と鏡面の両方に掛ける。光が届かない点（range の外）と面が光に背を向けた点は地図を引かない
- 面の継ぎ目は guard band（面の角を 90° より少し広く取り、PCF の周りの画素が隣の面へはみ出さない）で筋を出さない
- 重さ: 影の地図の draw は面 6 × 灯り × 範囲に入る物（`drawCalls` の `shadowPass`・時間は `Phase.Shadows`）。PCF は (2r+1)² 回を光が届く画素だけ。
  端末で重さを替えるなら `Scene3d.pointShadowMapFor(ctx#display#sizeClass)`（Small = 1 本・256（面 1 つ 256 × 256 の layer 6 枚）・Medium = 2 本・512・Large = 4 本・512 = `pointShadowMap()`）。
  太陽の影も `Scene3d.directionalShadowFor(ctx#display#sizeClass)`（Small = 1024・Medium と Large = 2048 = `directionalShadow()`）。どちらも `{ .. | }` で欄を替えてよい
- 既定（`pointShadows = None`）は今までの絵と同じ（GPU のシェーダーの字も同じ）。影つきの場面だけ別のプログラム（`+ps`）を組む
- 点光源の影と `Physical` の場面は、その場面が初めて出たコマに変種のプログラム（`+ps`・`+pu`）を組む（そのコマが重い）。先に組むなら `App.withPreload3d` の `variants` に `Scene3d.preloadVariantOf(場面)` を渡す（「初めて出る物を先に上げる」）

### 光の量の読み方（Legacy / Physical）

```flix
let scene = { lightUnits = Scene3d.LightUnits.Physical, unitsPerMeter = 16.0
              | Scene3d.scene(camera, size) };
```

| 項 | `Legacy`（既定） | `Physical` |
|---|---|---|
| 点・スポットの落ち方 | (1 − d² / range²)² | 逆二乗 × range の窓 clamp01(1 − (d² / range²)²)² / max(d_m², 1e−4)（d_m = d / unitsPerMeter。Filament・UE4 と同じ形） |
| 点・スポット・太陽の拡散 | albedo × E × facing | albedo / π × E × facing |
| 鏡面・ambient・hemisphere・lightmap・emission | — | 同じ（ambient と hemisphere は入る放射輝度の意味で、一様な空の拡散は albedo × L と 1/π が相殺する） |

- `Physical` の intensity は点・スポットが 1 m の所の照度（cd に当たる）・太陽が照度（lux に当たる）。単位の型（lux・cd・EV100）はまだ無い
- 今の値のまま切り替えると拡散が 1/π に暗く、光の近くが明るく遠くが暗くなる。intensity（拡散を同じ明るさにするなら π 倍）と ambient を決め直す
- 場面の長さが m でない時は `unitsPerMeter`（逆二乗を m で測る）。`Legacy` では unitsPerMeter は描き方を変えない

### 太陽（平行光源）と、その影

屋外の町・都市・野原の光は、遠くの 1 つの光（太陽）で足りる。Unity・Unreal の Directional Light・Godot の DirectionalLight3D に当たる。

```flix
let sun = { intensity = 1.2, color = Color.rgb(1.0, 0.96, 0.88),
            shadow = Some({ distance = 600.0 | Scene3d.directionalShadow() })
          | Scene3d.directionalLight(Vec3.v3(-0.4, -1.0, -0.3)) };
let base = Scene3d.scene(camera, size);
{ directionalLight = Some(sun), environment = { ambient = Color.rgb(0.35, 0.37, 0.42) | base#environment } | base }
```

- `direction` = 光が進む向き（長さは問わない。描く時に長さ 1 にする）。場面に 1 つまで（`directionalLight`。既定は `None`）
- **`Scene3d.scene()` の `ambient` は白なので、太陽を足すと白く飛ぶ。** 上の例のように `ambient` を下げる
- 拡散は 点光源と同じ `facing`（面が光へ向く度合い）に `color × intensity` を掛ける。`metallic` と `roughness` を持つ材質には鏡面も足す
- **lightmap の面には拡散を足さない**（ベイクに太陽を含めるのが普通で二重になる）。鏡面は足す（ベイクに入るのは拡散だけ）
- ビルボード（lit）は点光源と同じく法線をカメラへ向けて光を受ける。影は既定では落とさず受けない（「[ビルボードの影](#ビルボードの影太陽点光源)」）
- 向きの長さが 0・`intensity` が 0 以下・色が黒の太陽は、太陽なしと同じに描く（影の地図も描かない。理由は 1 回だけ知らせる）。
  描き手が使う太陽は `Scene3d.Backend.directionalLightOf(scene)` 1 つで決まる

影（`shadow = Some(..)`。`Scene3d.directionalShadow()` の既定値を `{ .. | }` で替える）はカスケード 1 段の影の地図で、スポットの影と並べて使える:

| 欄 | 既定 | 意味 |
|---|---|---|
| `mapSize` | 2048 | 地図の一辺の画素（0 以下で影なし。4096 まで） |
| `bias` | 0.05 | **world の長さ（m）**。自分の面に影を落とさないための奥行きのずらし（描く時に `bias / 奥行きの幅` の値へ直す） |
| `normalBias` | 1.0 | 受ける点を、法線の向きに `normalBias × 地図の 1 画素の world の幅` だけずらしてから地図を引く（法線マップを当てる前の法線で） |
| `pcfRadius` | 1 | 周りを平均する幅（画素。8 まで） |
| `strength` | 0.8 | 影の濃さ（0〜1） |
| `distance` | 150 | カメラからどこまでに影を落とすか（Unity の Shadow Distance）。`min(distance, カメラの far)`。手前の 1 割で影を薄める |
| `casterReach` | 200 | 光の側へ、影を落とす物を拾う箱をどこまで延ばすか（画面の外の高い建物の影を拾う） |
| `snapCells` | 0 | 箱の中心を動かす格子の細かさ（0 = 地図の 1 画素ごと。n > 0 = 半径の 1/n の格子ごと。下の「動かない物の影を持ち越す」） |
| `softness` | 0.0 | PCSS（距離に応じたソフトシャドウ）の広がり（太陽の視直径ラジアン目安。0 = 固定幅 PCF・0.005〜0.02（実際の太陽 ≈ 0.009）で接地影はくっきり、遠い遮蔽物の影ほど自然にぼける） |

- 地図の箱は、カメラの視錐台の `near..distance` の部分を囲む球から決める（半径はカメラの向きで変わらない）。地図の 1 画素の幅
  （`2r / mapSize`）に丸めるので、カメラを動かしても影の縁が画素の中で動かない。**太陽の向きを毎コマ変える場面（日没の動画）は軸が回るのでちらつく**
  （向きを変えながら撮る時は `mapSize` を大きくして `pcfRadius` で縁をならす）。式は `Scene3d.Backend.directionalShadowOf` の doc
- **動かない物の影を持ち越す（`snapCells`）**: 既定（0）は箱の中心を地図の 1 画素ごとに動かすので、カメラが 1 画素ぶん動くたびに光の行列が替わり、
  staticGroup の物だけを描いた深度の控え（`@shadow-cache-miss-hint`）を毎コマ描き直す。`{ snapCells = 4 | Scene3d.directionalShadow() }` のように
  n を入れると、中心は半径の 1/n の格子（地図の画素の整数倍）でしか動かず、半径も 2 の累乗の 1/8 刻みの段階へ切り上げる。格子の中でカメラが動いても・
  寄り引きで `distance` や画角が少し動いても光の行列が同じなので、控えを写すだけで済む（WebGL2 のスマホで動かない物の多い場面の draw が減る）。
  代わりに、格子 1 つぶんずれても視錐台が出ないよう箱を広げるので、地図の 1 画素が少し粗くなる（n = 4 で約 1.25 倍・段階の切り上げで最大 1.125 倍）。
  格子をまたぐコマだけ控えを描き直す。n は 2〜8 から選ぶ（小さいほど描き直しが減り、影が粗くなる）
- **太陽の向きを毎コマ変えても控えは持ち越す**: 影の地図に使う向きだけ、前に使った向きから 0.25° 以上ずれるまで前の向きのまま使い、ずれたコマに今の向きで
  描き直す（日没の動画で控えを毎コマ捨てない）。太陽の光による陰影と動く物の影は毎コマ正確な向きのままなので、`Scene3d.directionalLight` は毎コマ渡してよい。
  動かない太陽と 1 枚だけ描く場面は今と同じ画。毎コマ外れるのは、点光源（`pointShadows`）を毎コマ動かした時
- 半透明の物は影を落とさない。cutout の穴の影は埋まる（スポットの影と同じ）
- **距離に応じたソフトシャドウ（`softness`・PCSS）**: 既定（`0.0`）は固定幅 PCF（`pcfRadius`）。`{ softness = 0.01 | Scene3d.directionalShadow() }` のように正の値を渡すと、
  遮蔽物からの距離に応じてぼけ幅（penumbra）が広がる 16 タップ Vogel ディスクの PCSS（シェーダー変種 `+pcss`）で描く。
  机に置いた小物の接地影は締まったまま、窓やブラインドなど離れた遮蔽物の影だけが柔らかくぼける（実際の太陽の視直径は `0.009` 付近）
- 影の地図の draw は `drawCalls`・時間は `Phase.Shadows` に入る。1 つの場面にスポットの影と太陽の影があれば地図は 2 枚
- `Scene3dCmd` を丸ごと書いているゲームは、欄 `directionalLight = None` を足す（`{ .. | Scene3d.scene(..) }` で替えているゲームは何も要らない）

### ビルボードの影（太陽・点光源）

ドット絵のキャラや木の板が影を落とす・受ける。ビルボードの影の説明はこの節だけに置く。

```flix
let hero = Scene3d.billboard("chars", frame, at, { x = 0.9, y = 1.6 })
    |> Scene3d.withCastShadows(true)      // 太陽と点光源の影の地図に描く（Unity の Cast Shadows・Godot の cast_shadow）
    |> Scene3d.withReceiveShadows(true)   // 太陽の影を受ける（Unity の Receive Shadows。lit の時だけ）
    |> Scene3d.withShadowCasterScale(Vec2.v2(0.6, 0.7))   // 影に描く板だけ細く・短く（既定 (1, 1)）
```

| 何が | 太陽の影 | 点光源の影（`pointShadows`） | スポットの影 |
|---|---|---|---|
| 落とす（`withCastShadows(true)`） | する | する（板を灯りの方へ向けて立てる） | しない（地図に描かない） |
| 受ける（`withReceiveShadows(true)`） | する | しない | しない |

- **影を落とす**: 影の地図の中では、同じ大きさの板を地面に垂直に立てて光の方へ向け（太陽は `Scene3d.Backend.billboardShadowRightOf`）、絵の α < 0.5 を捨てて描く。
  影は絵の形で光の向きに伸び、太陽が横でも細らない。見えている板（カメラへ向く）とは別の向きの板。光が前（逆光）だと、光の側から見た絵なので影の絵は左右が返る
- **影の板の大きさ**（`withShadowCasterScale`）: 影の地図に描く板だけ幅（x）と高さ（y）に倍率を掛ける（見えている板は変えない）。ドット絵のキャラの影が
  「人形がそのまま大きくなった」ように太く長い時に、幅を 0.5〜0.7・高さを 0.6〜0.8 に絞る。板は anchor を中心に縮む（anchor が足元なら影の根元は足元のまま）。
  太陽と点光源の影の両方に効く。成分が 0 以下なら影を描かない。既定 (1, 1) は今までの絵と同じ（描き出しの鍵も同じ）
- **影を受ける**: 絵の中の高さごとに、影の地図の板の真ん中の縦の線の上の点を、板から水平に幅の半分だけ離れるまで太陽の方へ進めた点で影を引く（`Scene3d.Backend.billboardShadowPointOf`）。
  建物の影に入ると絵の行ごとに暗くなる。太陽の高さ約 75° までは自分の影を受けない（それより高い太陽では足元から自分の影を拾い始める）。
  幅の広い板（看板・木）は点が板から遠くへ出るので、軒の影の縁では明るさの切り替わりが板の幅の半分ずれる
- カメラへ向いた板なので、太陽がカメラの正面（板の裏）にあると板は太陽の光を受けず、影を受けても見え方は変わらない
- 影の地図の無い場面（置いた物が 1 つも無い・Output.Depth）では何もしない。既定はどちらも偽で、今までの絵のまま
- 重さ: 影の地図の draw は、地図 1 枚（点光源は面 1 つ）ごとに影を落とすビルボードの絵 1 種類につき 1 つ増える（`drawCalls` の `shadowPass`・同じ絵の板は 1 回の instanced draw）。地図の画素の数は変わらない

### 置いた物ごとに影を落とさない（光る箱・炎・手）

自分で光る箱・炎・一人称の手のように、影を落としてほしくない置いた物がある（中に置いた点光源を自分の箱が遮る）。
置いた物ごとに影の地図へ描くかを決める（Unity の Cast Shadows・Godot の cast_shadow と同じ考え）。

```flix
let lantern = Scene3d.meshInstance(box, at) |> Scene3d.withMaterial(glow)
    |> Scene3d.withInstanceCastShadows(false);   // 太陽・スポット・点光源の影の地図に描かない（既定は真）
```

- 偽の物は太陽・スポット・点光源の影の地図に描かない。**色の pass・奥行きの場面には今までどおり描く**（見えるし、ピントの奥行きにも入る）
- 名前に `Instance` が入るのは、ビルボードの `withCastShadows` と同じ mod に同じ名前を置けないため（ビルボードの影は上の節）
- `staticGroup` の中の物は、持ち越す集まりの**影の束から外れる**（影の地図の控えを作る時に描かない）。偽の物は `StaticBatch` でつながない。`MultiMesh3d` は受けない
- 影を避けるために材質を半透明にしない（半透明は材質の鍵が変わって batch が分かれる）
- 描き出しの鍵は、偽の時だけ変わる（真のままなら今までの鍵と同じ）。gl-parity の `castShadowsOff3d`

### ドット絵のアトラスを貼る（mip のレベルの上限）

`Scene3d.texturedMaterial(atlas, Nearest)` で、タイルを詰めたアトラスを貼った床や壁が、遠くや斜めで 1 つのタイルが 1 画素より小さく縮むと、
mip の上のレベルで隣のタイルの色が混ざる（地面すれすれの画角の地平線に赤紫の帯が出た。見下ろしの HD-2D の画角では出なかった）。
材質に `Scene3d.withMaxMipLevels(Scene3d.atlasMipLevelsFor(タイルの一辺 px))` を付けると、1 つのタイルの中だけを平均するレベルまでしか読まない（16 px のタイルで 5・48 px で 5・24 px で 4。タイルは一辺の倍数の位置に詰め、アトラスの幅と高さも 2^(レベルの数 − 1) で割り切れる大きさにする）。
Lightmap の `maxLevels` と同じ考え。法線マップの絵には掛けない。
タイルのふちの 1 画素で隣のタイルを読む線は mip と関係なく出るので、アトラスのタイルのふちを外へ 1〜2 px 伸ばす（ゲームの側）。

### ビルボードを画素にそろえる（ゲームの側の手本）

ドット絵のキャラを 1 テクセルより細かく動かすと、絵のテクセルの境が毎コマ画面の画素の上で動いて揺れる（ドットの太さが揺れる）。
置く位置と**カメラの位置の両方**を world の 1 テクセル（1 / 密度 m）に丸める。engine の口は要らない。

```flix
let texelsPerMeter = 32.0;
let snap = (v: Float64) -> Float64.floor(v * texelsPerMeter + 0.5) / texelsPerMeter;
let at = Vec3.v3(snap(hero#x), hero#y, snap(hero#z));           // 位置は遊びの値のまま持ち、描く時だけ丸める
let camera = { eye = Vec3.v3(snap(eyeX), eyeY, snap(eyeZ)) | camera0 };
```

- CPU の描き手で 1/8 テクセルずつ 16 コマ動かして比べた: 丸めないと 15 回中 13 回絵が変わり、丸めると 2 回（テクセルの境をまたいだ時だけ）。
  カメラがキャラを追う時はカメラも丸めないと 15 回とも変わる（地面が揺れる）
- 1 テクセルが画面の 3 px 前後の拡大（`Resolution.Native`）では、丸めた後もテクセルの幅が ±1 px 揺れる。気になれば `Resolution.Design` で描く

### 縦の線を平行のまま見下ろす（レンズシフト・HD-2D のカメラ）

カメラを水平（`pitch = 0`）に向けたまま、写す範囲だけを下へずらす。建物の縦の線は平行のまま、地面だけが奥へ強くすぼまる
（建築写真のあおり補正と同じ見え方）。Unity の Physical Camera の Lens Shift・Blender の Shift X/Y・Godot の Camera3D の frustum offset と同じ物。

```flix
// 画面の上の端で地面を 15°、下の端で 50° 見下ろす（目の高さ h・水平に向ける）
let tanOf = (deg: Float64) -> Num.sin(deg * Num.pi() / 180.0) / Num.cos(deg * Num.pi() / 180.0);
let ta = tanOf(15.0); let tb = tanOf(50.0);
let tanHalf = (tb - ta) / 2.0;                       // 縦の画角の半分の tan
let camera = { far = 60.0, lensShift = Vec2.v2(0.0, 0.0 - (ta + tb) / 2.0 / (2.0 * tanHalf))
             | Camera3d.camera(Vec3.v3(x, h, z), 0.0, 0.0, 2.0 * Num.atan2(tanHalf, 1.0)) };
```

- `lensShift` の単位は画面の幅（x）と高さ（y）に対する比。y = −0.5 で画面の高さの半分だけ下を写す。向き（`pitch`・`yaw`）は変えない。既定は `Vec2.zero()`（今までの絵とバイトまで同じ）
- `Camera3d.projectionMatrix`・`frustum`・`worldToScreen`・`screenPointToRay`・空の向き（`Scene3d.Backend.skyBasisOf`）・太陽の影の範囲・点光源の選び方（画面の真ん中 = `Camera3d.centerRayDirection`）が同じ値を読む。GL・WebGPU・CPU の描き手は `projectionMatrix` を使うので、描き手ごとの設定は要らない
- 奥が透ける材質（`SceneColor`・`SceneDepthDifference`）と映り込み（`ScreenSpace`）が読む不透明の写しの距離も、射影の [2][0]・[2][1] を入れて深度から戻す（3 つの描き手が同じ式・gl-parity の `opaqueCopyLensShift3d`）
- カメラが水平なので、カメラへ向くビルボードは地面に垂直に立つ。板の高さを `1 / cos(pitch)` 倍に伸ばす補正は要らない
- `pitch` を傾けてシフトで縦を直す形にはしない（縦の線が平行になるのは pitch 0 の時だけ）
- 下へ大きくずらすと視錐台が横と下へ広がり、太陽の影の地図がその全部を覆おうとして粗くなる。`far` と `directionalShadow` の `distance` を、画面の上の端の地面までの距離の少し先（見下ろしの町なら 40〜60 m）に絞る
- カメラは欄を全部字で書かず `Camera3d.camera(eye, yaw, pitch, fovY)` から `{ .. | }` で替える

### 画面ごと傾ける（roll・鳥や飛行機の旋回）

```flix
// 旋回の速さに合わせて画面を傾ける（正の roll で左へ傾く = 左旋回で左の翼が下がる）
let camera = { roll = 0.0 - turnRate * 0.35 | Camera3d.camera(eye, yaw, pitch, fovY) };
```

- `roll` は forward のまわりの傾き（ラジアン）。正で左へ傾き、`roll = π/2` で `Camera3d.right` が傾ける前の `up` になる（Unity の rotation の z と同じ向き）。既定は 0（今までの絵とバイトまで同じ・描き出しの鍵も同じ）
- `Camera3d.right`・`up` が回るので、`viewMatrix`・`frustum`（間引き）・`worldToScreen`・`screenPointToRay`・空・かすみ・太陽の影の範囲がそろって傾く。GL・WebGPU・CPU の描き手ごとの設定は要らない
- **ビルボードはカメラと一緒に傾く**（板は `right`・`up` に沿って立つので、画面の中では立ったままに見え、world の中では傾く）。影の地図に描く板は傾けない（地面に垂直のまま）
- `lensShift` は傾いた画面の上下左右へずらす
- 描いた絵を 2D で回して代わりにしない（照準のレイと間引きが傾きに合わず、画面の四隅が欠ける）
- Camera3d を全部の欄を字で書いたゲームは、この版で `roll = 0.0` を足す（`bin/fge refactor add-field` は型を持つ engine の中でしか使えないので、ゲームの側では `{ .. | Camera3d.camera(..) }` の形へ直すのが早い。`bin/fge forbid` が知らせる）

## .gltf を glb にまとめる（外のファイルつきの glTF）

engine が読むのは .glb に埋めた buffer と画像だけ（外の uri は読み飛ばす）。拾ってきたモデルが
`.gltf` と隣の `.bin`・`.png` に分かれているなら、先に 1 つの glb にまとめる:

```
bin/fge gltf-pack Models/Foo/glTF/Foo.gltf -o assets/models/foo.glb
```

- buffer が何本あっても 1 本の BIN にまとめ、画像は bufferView に埋める（base64 の data URI も解く）
- `.gltf` のフォルダの外（絶対パス・`..`・`http://`）を指す uri は読まずに止まる
- 知らない拡張・extras の欄はそのまま通す。`extensionsUsed` を最後に 1 行出すので、engine が読む拡張か
  （KHR_texture_transform・KHR_materials_emissive_strength など）をこのページで確かめる
- Blender で開き直して書き出すより速く、材質の欄が変わらない

## glb のノードを名前で引く

glb の読み込み（`Model3d.load` / `decode`）は、glTF のノードを全部（mesh の無い empty・ライト・カメラも）`model#nodes` に入れる。
Blender で付けた名前で引けば、扉・調べる物・当たり判定の箱・印の点（炎の芯の先など）を、位置や大きさから探さずに済む。

```flix
let door = Model3d.findNode("door_202", doors);                 // 同じ名前が複数あれば並びの前
let hinge = door |> Option.map(Model3d.nodeOrigin);              // 原点 = Blender のオブジェクトの原点（engine の座標）
let colliders = Model3d.nodesWithPrefix("COL_", collision);      // 書き出しの名前の決まりで集める
let byName = Model3d.nodesByName(collision);                     // たくさん引く時は 1 回作って Map で引く（findNode を繰り返さない）
let marks = Model3d.nodeOrigins("MK_tv" :: "MK_bed" :: Nil, m);  // 印の位置の表。欠けがあれば Err(欠けた名前の一覧)。読み込みの時に 1 回呼び、既定の位置で続けない
```

- `node#world` / `node#local` = engine の座標（X の反転を済ませた）行列。`node#localBounds` = world を掛ける前の形の min / max
  （mesh の無いノードは None）。向きのある箱は `localBounds` × `world` でそのまま作れる（焼き込まれた頂点から推し量らない）
- 部品の形（`model#parts`）は今までどおり world を焼き込んである。回す扉は、そのノードの部品（`Model3d.partsOfNode`。
  たくさんのノードに回すなら `Model3d.partsByNode` を 1 回作って引く）を `node#world × 回転 × Model3d.partLocalToNode(node, model)` の行列で置く
  （ノードの原点のまわりで回る）。skin のある glb は None
- ジョイントのノードの `world` もノードの TRS（休みの姿勢）から作った行列（逆バインド行列からは作らない・アニメーションでは動かない）
- mesh の無い glb（印の点だけ）も読める（形は頂点 0・parts は空）

## glb の emissive

glb の読み込みは材質の `emissiveFactor`・`KHR_materials_emissive_strength`・`emissiveTexture` を読み、材質の emission と emissionIntensity にする
（glTF の決まりどおり光る。Godot・Unity と同じ）。baseColorTexture の無い emissive だけの材質（炎など）も、頂点の色の材質に emission を付けて光る。

- 止めたい時は `Scene3d.withoutEmission(m)`
- emissive の付く材質の spec の名前は `gltf:` で始まり、木の形を変える物を全部入れる（`gltf:tex:<絵の読み方>:et<emissive の絵の読み方>(r,g,b)`・
  `gltf:vc:ec(r,g,b)`）。emissive の無い材質は今までどおり `scene3d:textured:<絵の読み方>`
- emission を差し替えた材質（点滅の mask を掛けるなど）は、名前を替えなくてよい。GL は材質のプログラムを spec と emission の中身の鍵
  （`ShaderGen.hashMaterial`・読む絵の名前は入れない）で引くので、名前が同じで木だけ違う材質が並んでも組み直さない。名前は知らせの文面と GL のプログラムの名前に
  出るだけ（替えるなら `Scene3d.withSpecName`）。毎コマ変わる数は木の `Const` に入れず、ShaderDoc の `param` + `Scene3d.withShaderParams`（全部の材質で共通）か `Scene3d.withParams`（その材質だけ）で渡す（木の数が変わると組み直す）
- 材質の情報（alphaMode・alphaCutoff・doubleSided・絵の名前・emissive の値）は `part#gltfMaterial`。alphaMode と doubleSided は材質に当たる
  （下の「半透明と両面」）。Blender の書き出しは全部の材質を `doubleSided: true` にするので、片面で描きたい物（壁越しに部屋の中を覗かせる壁など）はゲームが材質の名前で選んで `withDoubleSided(false, ..)` に替える
- emissiveTexture を指しているのに読めない時（texCoord ≠ 0・画像が読めない・形に TEXCOORD_0 が無い）は光らせず、材質ごとに 1 行知らせる
- 絵の上限は `TextureLimits#baseColor`（emissive の絵も同じ色の絵）。`emissiveFactor` は emission の色（画面の値として読む）に、
  `KHR_materials_emissive_strength`（Blender の強さ 40 など）は線形の倍率として `emissionIntensity` に入る。spec の名前には factor だけが入る
  （強さだけ違う材質は同じプログラムを使う）。`Scene3d.withoutEmission` は `emissionIntensity` も 1 に戻す

## glb の頂点の色（COLOR_0・Blender でベイクした明るさ）

project.json に `"gltf": { "vertexColors": true }` を書くと、`Model3d.load` / `decode` が primitive の `COLOR_0` を頂点の色として読み、baseColorFactor と頂点ごとに掛けて
形の頂点の色にする。書かなければ COLOR_0 は読まない。絵つきの材質は「絵 × 頂点の色」なので、Blender で部屋の明るさを頂点の色にベイクした glb は、ベイクした明るさで描かれる（GL・WebGPU・CPU とも同じ式）。

```flix
// 読み込みの時に 1 回。PS1 の GPU と同じく頂点の色の 0.5 を 1 倍として扱う（0.5 より明るくベイクした所が絵より明るくなる）
// project.json に "gltf": { "vertexColors": true }
let model = Model3d.load(Model3d.loader(), "assets/room.glb") |> Result.map(Model3d.scaleVertexColors(2.0));
// ベイクした明るさだけで見せる場面: 環境光を白・光なし（かすみは掛かる）
{ environment = { ambient = Color.rgb(1.0, 1.0, 1.0), hemisphere = 0.0 | s#environment } | s }
```

- 読める形: `VEC3` と `VEC4`（α は読まない）。型: `FLOAT`・正規化した `UNSIGNED_BYTE`（÷255）・`UNSIGNED_SHORT`（÷65535）。ほかの型・正規化していない整数・
  数が頂点の数と違う・NaN は、COLOR_0 を使わずに読んで 1 行知らせる（形は描ける）
- 色の空間: glTF の決まりどおり線形の値として読み、0..1 に切ってから画面の値（sRGB の値）へ戻す（`Gltf.Internal.colorsOf`）
  - WhyNot（ベイクの道具が画面の値を書く時）: 決まりは線形。画面の値（sRGB の値）を線形に直さずに COLOR_0 へ書くと、読む時にもう一度画面の値へ戻すので、
    暗い所が持ち上がって明るく白っぽく出る（0.5 → 約 0.74）。書き出す前に線形へ直す（スクリプトで数を直に入れる時は sRGB → 線形の式を通す）
- 選ばなければ COLOR_0 は読まない（今までと同じ。baseColorFactor だけ）。`COLOR_0` の無い glb は選んでも baseColorFactor だけ
  - WhyNot（既定で読まない）: Blender の書き出しは頂点の色の層があると COLOR_0 を書くので、白でない COLOR_0 を持つ既存のゲームの glb の色が engine を上げただけで変わる
- `"gltf"` のほかの欄: `maxTextureSide`・`maxNormalSide` = 絵の大きさの上限・`pbr` = metallic・roughness も読む・`occlusion` = AO の絵も読む（欄の意味は `Gltf.LoadOptions`）
- `Model3d.scaleVertexColors(k, model)` = 形と全部の parts の頂点の色に k を掛ける（`Mesh3d.scaleColors`。既定の読み込みは 1 倍・中身の鍵も変わる）。
  今の色に掛けるので 2 回呼ぶと k × k 倍。k が NaN・負・無限の時は 1 として扱い、1 行知らせる。
  頂点の色の 1 を超える値はそのまま描き手へ渡り、絵 × 頂点の色の後に画面の値で切れる（PS1 の 2 倍の掛け算と同じ）
- WhyNot（Blender の見た目とのずれ）: 描き手は「絵 × 頂点の色」を画面の値どうしで掛け、その後で線形へ戻して光を掛ける。Blender は線形の値どうしで掛けるので、
  暗くベイクした所（頂点の色が 0.2 前後）は engine の方が少し明るく、絵の色の差も少し大きく見える。線形どうしで掛けると、絵つきの材質を使う今までの全部の glb の色が変わるので掛け方は変えていない。
  合わせるなら Blender の側でベイクした色を少し下げるか、`scaleVertexColors` で寄せる
- 材質の無い part（頂点の色だけの形）は頂点の色を線形へ戻してから光を掛ける。`scaleVertexColors(2.0)` の 1 を超える色は線形へ戻すと 2 倍より強く伸びる（2.0 → 約 4.95）
- gl-parity の `vertexColorTexture3d` が、絵 × 頂点の色（1 倍と 2 倍）の GL と CPU のそろいを見る（32 px・±1）

## 金属っぽさと粗さ（鏡面ハイライトと空の映り込み）

材質に metallic（0 で絶縁体・1 で金属）と roughness（0 で鏡・1 でざらざら）を付けると、点光源とスポットの鏡面ハイライトと、空の映り込みが足される
（Unity の Standard・Godot の StandardMaterial3D と同じ 2 つの値）。付けない材質は今までどおり拡散光だけで、絵も GL のプログラムも変わらない。

```flix
let gold = Scene3d.material(spec) |> Scene3d.withMetallicRoughness(1.0, 0.25)   // 値は 0..1 に丸める
let matte = Scene3d.withoutMetallicRoughness(gold)                                   // glb の材質を今までの絵に戻す時
Scene3d.materialFieldsOf(gold)#metallicRoughness  // Option[{ metallic, roughness, texture }]
Scene3d.withMetallicRoughnessTexture("tex3d:orm", gold)                              // 絵で決める（B = metallic・G = roughness。値は絵に掛ける係数）
```

材質の絵を外から持ってくる時は `bin/fge texture-import <フォルダか zip> --out <dir>` が、取り先ごとの名前の揺れを吸って `albedo.png`・`normal.png`（GL 向き。DX 向きは緑を反転）・`orm.png`（R = AO・G = 粗さ・B = 金属。上の `withOcclusionTexture`（R）と `withMetallicRoughnessTexture`（G・B）の約束）に揃え、出典（`source.json`・`CREDITS.md`）を残す。`polyhaven:`・`ambientcg:` は `bin/fge texture-fetch <取り先>:<id>` が取ってきて同じ道に渡す。

- **glb は使う時だけ読む**: project.json に `"gltf": { "pbr": true }` を書くと、`Model3d.load` / `decode` が、`pbrMetallicRoughness` があり
  `metallicFactor`・`roughnessFactor`・`metallicRoughnessTexture` のどれかが書いてある材質に付ける（書いていない値は glTF の既定の 1。Blender は metallic 1 の時に
  `metallicFactor` を書かないので、この扱いで合う）。`pbrMetallicRoughness` が無い材質と baseColor だけの材質には付けない（色だけの古い glb が全部金属に見えるのを避ける）。
  絵が無く emissive も無い材質も、付く時は頂点の色の材質（`gltf:vc`）になる。書かなければ読まない（材質・鍵・絵は今までと同じ。
  `part#gltfMaterial` の `metallic`・`roughness` の値だけ載る）。
  `pbr` が真の時は `baseColorFactor` と `emissiveFactor` を glTF の決まりどおり線形の値として読む（`baseColorTexture` の画素は今までどおり sRGB の絵）。
  // WhyNot: `pbr` が偽の時は線形として読まない — OBJ の Kd と同じく画面の値として読んでいて、変えると既存のゲームの色が変わる。`pbr` が真の時まで画面の値として読むと、
  //   金・赤が濃く、暗い色が黒く潰れて Blender の手本と合わない。
  // WhyNot: 既定で読まない — Blender の書き出しは絵も emissive も無い材質にも metallic 0・roughness 0.5 を書くので、読むと今まで頂点の色だけ（`part#material` が `None`）
  //   だった part が材質を持つ物になり、鏡面のプログラムを使い、part を束ねるゲームの条件も外れる（箱庭の町は 473 → 1283 draw/コマ・1 コマ 5.3 → 13 ms）。使うかはゲームが選ぶ。
- **絵**: `metallicRoughnessTexture` は texCoord が 0 で読めた時だけ付く（絵の上限は `TextureLimits#baseColor`）。読めない時は値だけにして材質ごとに 1 行知らせる。
  TEXCOORD_0 の無い形には絵を付けず値だけの材質を付ける。`part#gltfMaterial` に `metallic`・`roughness`（書いていなければ 1）と `metallicRoughnessTexture` が載る
- **式**（`LightModel3d.pbrModel`・GL のシェーダーと CPU の描き手は同じ木から作る）: `色 = albedo × (1 − metallic) × light + Σ 鏡面 + 映り込み`、その後に今までどおりかすみ → emission。
  鏡面は GGX の分布・Smith（Schlick-GGX）・Schlick の Fresnel（F0 = mix(0.04, albedo, metallic)・α = roughness²・0.002 より小さくしない）で、
  光の color × intensity × 減衰（スポットは cone と影も）を掛ける。映り込みは `reflect(−目への向き, 法線)` の向きを roughness² で法線の側へ寄せ
  （粗いほど面の向きに応じた明暗になる）、その向きの空の色に roughness 込みの Fresnel を掛ける。ベイクした光（lightmap）は拡散の側で、鏡面と映り込みは同じに足す
- **空が無い場面**: 映り込みの色は ambient + hemisphere（真っ黒にしない）。`LightModel3d.reflectionSkyOf` が GL と CPU の入力を決める
- **toon**（`toonSteps`）は拡散の光だけを段にし、鏡面と映り込みは段付けしない（決めた事）
- **重さ**: 持つ材質だけが別のプログラム（`+mr`）を使い、光に届く 1 本ごとに鏡面の式が増える（届かない光と背を向けた面は式を飛ばす）。値（metallic・roughness）は
  params で渡すので、値だけ違う材質は同じプログラムを使い回す（batch は値ごとに分かれる）。絵の有無は別のプログラム
- **`"pbr": true` にするゲームの注意**: 上のとおり `None` だった part が材質を持つ。`None` を目印に part を束ねているなら、束ねる条件を `part#material` が `None` か
  spec の名前が `gltf:vc` の材質まで広げ、`Scene3d.materialFieldsOf(m)#metallicRoughness` の値ごとに束ねる。鏡面が要らない材質は `Scene3d.withoutMetallicRoughness`
- やらない事: キューブマップ・反射プローブ・スクリーン空間の反射・異方性・クリアコート

### 隙間・隅の暗さの出し方を選ぶ

隙間や隅を暗くする手は 4 つある。出したい暗さで選び、右の列の物とは重ねない（同じ暗さが 2 回掛かって隅が黒くつぶれる）。

| 出したい暗さ | 使う物 | 重ねない物 |
|---|---|---|
| 物の細かい溝・継ぎ目（作者が絵に描いた物） | [材質の AO の絵](#材質の-ao-の絵gltf-の-occlusiontexture)（`"gltf": { "occlusion": true, "pbr": true }`） | AO 入りでベイクした lightmap |
| 家具の足元・物どうしが接する所（置き方で変わる） | [SSAO](#画面の上の技ssao)（`PostStack.withAmbientOcclusion`） | なし（材質の AO の絵とは重ねてよい。SSAO の後に掛かる） |
| 動かない部屋全体の隅（光ごと固める） | lightmap（`docs/lightmap.md`）か[頂点の色](#glb-の頂点の色color_0blender-でベイクした明るさ)にベイク | AO 入りのベイクなら材質の AO の絵 |
| （使わない） | albedo（baseColor の絵）に AO を描き込む | 直接光の当たる所まで暗くなる。材質の AO の絵に分ける |

### 材質の AO の絵（glTF の occlusionTexture）

隙間・角・くぼみの暗さを絵で持つ材質（glTF の `occlusionTexture`・Blender の Ambient Occlusion のベイク・ORM / ARM の絵の R）を、環境から来る光にだけ掛ける
（Unity の Occlusion Map・Godot の AO と同じ扱い）。

```flix
// project.json に "gltf": { "occlusion": true, "pbr": true }
let model = Model3d.load(Model3d.loader(), "assets/helmet.glb");     // 材質に AO が付く（part#gltfMaterial の occlusionTexture・occlusionStrength）
let m = Scene3d.texturedMaterial("tex3d:base", ShaderDoc.FilterMode.Linear)
    |> Scene3d.withMetallicRoughnessTexture("tex3d:arm")
    |> Scene3d.withOcclusionTexture("tex3d:arm", 1.0)                  // R = 光の届く割合・strength は 0..1
Scene3d.materialFieldsOf(m)#occlusion  // Option[{ texture, strength }]
```

`#occlusion` は設定した値を返す。実際に AO を描く条件は `Scene3d.Backend.hasMaterialOcclusion(fields)` で確認する。
標準の PBR 材質に `Scene3d.withParams` で独自の値を渡しても、金属度、粗さ、AO の強さは保持される。

### 材質の全部で共通の値（`Scene3d.withShaderParams`）

目の位置・灯り・時刻のように、どの材質でも同じ値は場面に 1 回だけ書く。材質は読み込みで作った物をそのまま置く。

```flix
{ groups = ground :: Nil, instances = actors | Scene3d.scene(camera, size) }
    |> Scene3d.withShaderParams(Map#{ "eye_x" => eye#x, "eye_y" => eye#y, "eye_z" => eye#z })
```

- **引く順**: 材質の `Field.Param` は、材質の値（`withParams`）→ 場面の値 → 0。読み込みで材質に入れた名前は場面から変えられない（変えたい名前は材質に入れない）。
  2D の `Render.withShaderParams` は後から渡した値が前の値を替えるので、順番が違う。
- **使い分け**: 全部の材質で同じ → `withShaderParams`・その材質だけ → `withParams`・1 体ごと → `withTint`。
- **速さ**: 値を毎コマ替えても、材質・バッチ・`staticGroup` は作り直さない。物ごとに同じ値を `withParams` で入れると、物の数だけ `Map` を作り直し、`staticGroup` も毎コマ作り直しになる。
- **足し方**: `withShaderParams` は前の値に足す（プラグインとゲームの両方が呼べる。同じ名前は後の値）。
- **名前**: プラグインが場面へ入れる名前には、頭にプラグインの語を付ける（`Water3d.Planar` の `wport…` のように）。「渡さなければ 0」に頼る材質の名前と重なると、その材質にも効く。
- **場面ごとに別**: 同じ `staticGroup` を 1 コマに 2 つの場面で描いても、それぞれの値で描く。
- **カメラを替えて描く所**: 自由カメラ・水の鏡（`Water3d.Planar`）・`SceneCapture3d` は場面のカメラだけを替える。`eye_x` のようにゲームが入れた目の位置は元のカメラのまま。

- **既定は読まない**: `"occlusion"` を書かなければ AO の絵は decode もせず、材質・プログラム・絵は今までと 1 字も同じ。`pbr` と一緒に書く
- **掛かる所**: 環境の光（ambient・hemisphere・景色の拡散の光・lightmap にベイクした光）と映り込み（空・環境マップ）に `1 + strength × (R − 1)` を掛ける（glTF の勧め）。
  直接光（太陽・点光源・スポット）とその鏡面ハイライトには掛けない。SSAO（`ambientOcclusion`）とも重ねて掛かる（SSAO の後に掛ける）。
  なお SSAO 有効時（`+ao` 変種）は、映り込み（IBL / 空）にも Lagarde / Frostbite の **Specular Occlusion**（`clamp01((n·v + ao)^(roughness²) − 1 + ao)`）が自動で掛かり、机の下や隙間の不自然な環境反射漏れを抑える
- **lightmap と重ねる時の注意**: ベイクした光に AO が入っている（Blender の Combined のベイクなど）と、AO が 2 回効いて隅が暗くなりすぎる。その時は `occlusion` を入れない
- **metallic・roughness を持つ材質だけ**: AO の値は metallic・roughness の色の b で運ぶので、`withMetallicRoughness`・`withMetallicRoughnessTexture` の付いた材質だけが描く
  （`Scene3d.Backend.hasMaterialOcclusion`）。glb で metallic・roughness の付かない材質（`pbrMetallicRoughness` が無い・baseColor だけ）は AO の絵も読まない。
  Blender の書き出しはどの材質にも roughness を書くので、Blender の glb の材質はいつも描く側に入る。`withMetallicRoughnessShade` で色の場を書いた材質は AO を描かない
- **ARM / ORM の 1 枚**: AO と metallicRoughness が同じ画像なら、decode 1 回・sampler 1 つ・絵の読み 1 回（材質の絵の上限の 1 組）。別の画像なら 1 組増える
- **重さ**: AO の付いた材質は別のプログラム（`+occ`）。strength は params なので値だけ違う材質はプログラムを使い回す
- **読まない物**: occlusionTexture が TEXCOORD_1 を読む glb（AO を 2 本目の uv に置く書き出しは多い）は読まずに知らせる。TEXCOORD_0 の無い形にも AO を付けず 1 行知らせる。`"occlusion"` だけで `"pbr"` の無い project.json も読まずに 1 行知らせる
- **絵の上限を超えた材質**: 読む絵の組が上限（`Scene3d.Backend.maxMaterialTextures()`）を超えて AO の絵が落ちると、AO は `1 − strength` の暗さになる（知らせの行に書く）
- 3 つの描き手（GL・WebGPU・CPU）は同じ光の木（`LightModel3d` の変種 `materialOcclusion`）から作る

### クリアコート（上塗りの透明な光沢層・Clearcoat）

車の塗装・漆・ニス・カーボン上の樹脂層・濡れた艶のように、下の PBR 層の上に透明な絶縁体（`F0 = 0.04`）の 2 層目の光沢を重ねる（glTF `KHR_materials_clearcoat`・Godot `clearcoat`・Unity Lit Coat Mask・Bevy `clearcoat` に相当）。

```flix
let carPaint = Scene3d.solidMaterial(Color.rgb(0.75, 0.08, 0.1))
    |> Scene3d.withMetallicRoughness(0.65, 0.38)
    |> Scene3d.withClearcoat(1.0, 0.04)               // strength = 0..1・roughness = 0..1
Scene3d.materialFieldsOf(carPaint)#clearcoat                         // Option[{ strength, roughness }]
Scene3d.withoutClearcoat(carPaint)                    // 外す
```

- **metallic・roughness を持つ材質だけ**: `withMetallicRoughness`・`withMetallicRoughnessTexture`・`withMetallicRoughnessShade` が付いていて `strength > 0` の材質だけが描く（`Scene3d.Backend.hasClearcoat`）。付いていない材質のシェーダーは今までと 1 字も同じ
- **法線**: glTF `KHR_materials_clearcoat` と同じく、上塗り層は法線マップで傾ける前の幾何法線（両面の裏は裏返した法線）を使う。法線マップのある粗い下地の上に滑らかなクリア層を乗せられる
- **エネルギー保存**: 2 層目の Schlick Fresnel（`F0 = 0.04`）で下の層を `(1 − strength × F)` 倍に抑え、太陽・点光源・スポットの鏡面と環境マップ / 空の映り込み（`roughness` の mip 段）を 2 層目として足す
- **重さ**: クリアコート付きの材質は別のプログラム（`+cc`）。`strength` と `roughness` は描く物ごとの uniform（`uClearcoat`）なので、強さや粗さを毎コマ変えてもシェーダーを組み直さない。3 つの描き手（GL・WebGPU・CPU）で同じ式を使う

### glb の KHR_texture_transform

材質の index のある絵（baseColor・normal・emissive・metallicRoughness・occlusion）が全部同じ `KHR_texture_transform` で、実際に読む uv（transform の `texCoord` の上書き、無ければ textureInfo の `texCoord`）が全部 0 番なら、
読み込みの時に TEXCOORD_0 へ焼き込む（シェーダーは変えない）。回転の向きは KHR_texture_transform の README の行列（Khronos の TextureTransformTest で確かめた向き）。

- 絵ごとに違う transform・TEXCOORD_1 を読む transform は書き込まずに今までどおり読み飛ばし、1 行知らせる（uv は 1 本なので、どれか 1 枚の絵がずれる）
- project.json の旗は無い（読み飛ばすのは作者の置いた絵と違う絵を出す誤りで、`pbr`・`vertexColors` のような見た目の選択ではない）
- 回転のある・倍率が 0 以下の transform を書き込んだ形は、ファイルの `TANGENT` を使わず書き込んだ uv からタンジェントを求め直す（法線マップの傾く向きを合わせる）。ずらすだけ・正の倍率は `TANGENT` のまま
- 同じメッシュを別の transform の材質で使っても壊れない（primitive ごとに書き込む）

## 周りの景色を映す（環境マップと箱の補正）

空のグラデーション 3 色だけでは、鏡のような金属（クロム）が「のっぺりした球」になる。周りの景色のパノラマの絵を 1 枚渡すと、metallic と roughness を持つ材質の映り込みが
その絵を読む（Unity の Skybox（Panoramic）と Reflection Probe の Box Projection・Godot の PanoramaSkyMaterial と ReflectionProbe の box_projection に当たる）。

```flix
let env = Scene3d.environmentMap(panorama)                      // Texture3d の絵（正距円筒・横 2：縦 1）
            |> Scene3d.withEnvironmentIntensity(1.0)              // 線形の量に戻した後に掛ける倍率（0 で映り込み無し）
            |> Scene3d.withEnvironmentBox({ min = Vec3.v3(-4.0, 0.0, -4.0), max = Vec3.v3(4.0, 4.0, 4.0), center = Vec3.v3(0.0, 1.4, 2.0) })  // 室内だけ
{ environmentMap = Some(env), textures = panorama :: Nil | Scene3d.scene(camera, size) }   // 絵は textures にも載せる（"tex3d:" の名前）
```

- **絵の作り方**: 部屋の中の 1 点から全方向を、正距円筒（equirectangular）で描く（Blender は Cycles のカメラを Panoramic → Equirectangular）。
  映したくない物（映る側の球・銃）は隠して描く。PNG / JPEG は 8bit の sRGB の絵として読み、1 を超える明るさ（光る板・太陽）は 1 に頭打ちになる。
  **.hdr は 1 を超える明るさのまま読む**（`Texture3d.decodeHdr(bytes)`・Radiance の RGBE・half で持つ・段も half のまま CPU で作る）。EXR は読まないので
  `oiiotool in.exr -o out.hdr` か Blender で .hdr に替える。Blender・Poly Haven のパノラマは engine と左右が鏡なので、渡す前に左右を反転する
  （`oiiotool in.hdr --flop -o out.hdr`・Blender は Compositor の Flip X で書き出す）。half の絵は 1 画素 8 バイト（2048 × 1024 で段込み約 22 MB）。
  half の絵を材質の `Tex` で読むと 0（黒）で読んで 1 回知らせる（HDR の絵は環境マップと lightmap だけ）
- **向き**: 座標の約束（X = 東・Y = 上・Z = 北）のまま。向き d（長さ 1）の絵の座標は `u = 0.5 + atan2(d.x, −d.z) / 2π`・`v = 0.5 − asin(d.y) / π`
  （`LightModel3d.environmentUvOf`）。絵の真ん中が −Z・u = 0.75 が +X・u = 0.25 が −X・継ぎ目（u = 0 と 1）が +Z・上の行が真上
- **段**: roughness × (段の数 − 1) の段を、段どうしを混ぜて読む（`LightModel3d.environmentLodOf`）。roughness 0 の鏡は一番細かい絵・1 は 1 × 1 の平均。
  段は微分でなく roughness から決めるので、向きの継ぎ目（atan2 が 1 跳ぶ所）で段が跳ねて縦の筋が出ることは無い。
  絵は横も縦も Repeat で読む（横の継ぎ目は回り込んで混ざる。縦は真上・真下の 1 画素が反対の極と少し混ざる）
- **箱の補正**（`withEnvironmentBox`）: 無限に遠い景色として読むと、部屋の中の物が壁の近くでも景色の位置がずれない。箱があれば、点から跳ね返りの向きへ伸ばした線が
  箱の内側の面と交わる点を求め、`その点 − center` の向きで絵を読む（Unity の Box Projection と同じ）。center は絵を撮った点。
  部屋の中の物にだけ付ける（屋外の空には要らない）。点が箱の外にある時は、点から見た向きになる
- **映すもの**: metallic と roughness を持つ材質の映り込み（`Fresnel` を掛けた色）だけ。拡散の光（ambient と hemisphere）は変わらず（変えるのは次の節の `withSkyContribution`）、鏡面ハイライト（光源の映り）も今まで通り。
  環境マップの無い場面（`environmentMap = None`）は今までと同じ（空のグラデーションを映す・絵も GL のプログラムの字も同じ）
- **重さ**: 絵を 1 回読む（画素 × 1 回）と、箱があれば向きの計算が少し増える。環境マップの無い場面は何も増えない
- やらない事: エンジン自身で景色を撮る（反射プローブ・キューブマップ）・複数の環境マップの切り替えと混ぜ
- `Scene3dCmd` に欄 `environmentMap = Option[EnvironmentMap]` が増えた（`Scene3d.scene` は None）。場面のレコードを全部の欄で書いている所は `environmentMap = None` を足す
- **背景**（`Scene3d.withEnvironmentAsBackground(true, env)`）: 何も描かれない画素にも景色の絵を空として描く（屋外の景色の絵向き・室内の見本の部屋では使わない）。
  向きは画素の NDC を通る向き（空と同じ）・絵は段 0 で読み、強さも掛かる。`sky` があれば `sky` が勝つ（環境マップの背景は描かず、映り込みだけに使う）

## 環境マップから拡散の光（SH）

陰の中が灰色に平たい屋外の場面で、空の青と地面の照り返しの色を陰にも拾わせる。環境マップの絵から 2 次までの球面調和 9 個（SH）を求め、
拡散の光（ambient）をその光へ混ぜる（Godot の `ambient_light_sky_contribution`・Filament の `IndirectLight.irradiance`・three.js の `LightProbe` と同じ）。

```flix
let sky = Texture3d.decodeHdr(bytes)                               // .hdr（太陽の明るさまで SH に入る）か decodeUsing の画素を持つ絵
discard SphericalHarmonics.fromEquirectangular(sky);               // 読み込みで 1 回求めておく（初めて描くコマで止まらない）
let env = Scene3d.environmentMap(sky) |> Scene3d.withSkyContribution(1.0);
{ environmentMap = Some(env), environment = { hemisphere = 0.0 | base#environment } | base }   // hemisphere は 0（同じ空の光を 2 回足さない）
```

- **式**: 光 = ambient + (景色の拡散の光 × 環境マップの強さ − ambient) × k（k = `withSkyContribution`・0..1・既定 0）。hemisphere・点光源・スポット・太陽はそのまま足す。
  lightmap の面には足さない（ベイクした光が空の光を含む）。明るさ 1 の一様な景色で、拡散の光は ambient 1.0 と同じ明るさ
- **求め方**: 絵を 128 × 64 へ線形の量で縮めて足し込む（2048 × 1024 で 50〜150 ms）。絵ごとに 1 回だけ求め、2 回目からは控えを返す。
  環境マップは毎コマ作り直してよい（控えは絵の側にある）
- **外から渡す**: 前に求めた係数を持つ・空の色から作る時は `SphericalHarmonics.fromCoefficients(9 個の Vec3)` → `Scene3d.withIrradiance(sh, env)`（絵から求める物より先に使う）
- **向き**: 環境マップと同じ（Blender・Poly Haven のパノラマは左右を反転してから渡す。渡さないと東西の色が逆になる）
- **太陽を 2 回足さない**: 太陽を `DirectionalLight` で照らす場面では、.hdr のパノラマの太陽の円盤を頭打ちにしてから渡す（空の明るさの 99.9 % 点ほど・
  `oiiotool in.hdr --clamp:max=8 -o out.hdr` か書き出しの台本で）。円盤を残すと太陽の光が拡散の光にもう 1 回入り、影が持ち上がる
  （Bistro の通りで木の影の暗さ（影と日なたの比）が 0.70 → 0.78 に薄まり、頭打ち 8 で 0.70 に戻った）。映り込みの太陽の光りは `DirectionalLight` の鏡面が描く
- **知らせ**: 機種の側の絵で求められない時は ambient のまま描いて `@sky-irradiance-unavailable`・hemisphere も 0 より大きいと `@sky-irradiance-double`（どちらも 1 回）
- **重さ**: k > 0 の場面だけシェーダーの変種 `+sh`（uniform 28 個）。k = 0 の場面はプログラムの字も CPU の絵も今と同じ

## 頂点の色で地面の絵を混ぜる

Blender で頂点の色を塗った地面の glb を、土・草・石の絵に塗り分ける（Godot の地面の ShaderMaterial で COLOR を割合に使うのと同じ）。
形を色ごとに分けて材質を替えない。材質の Spec の中で、頂点の色を割合にして絵を混ぜる（project.json に `"gltf": { "vertexColors": true }`）。

```flix
let tex = (name: String, chan: ShaderDoc.TexChan) -> ShaderDoc.Field.Sampler({ filter = ShaderDoc.FilterMode.Linear, of = ShaderDoc.Field.Tex({ name = name, chan = chan }) });
let mix = (chan: ShaderDoc.TexChan) -> ShaderDoc.Field.Blend({ a = tex(dirt, chan), b = tex(grass, chan), by = ShaderDoc.Field.VertexColor({ chan = ShaderDoc.TexChan.G }) });
let ground = Scene3d.material({ name = "ground", cycleRate = 0.0, bindings = Nil,
                                out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Rgb({ r = mix(ShaderDoc.TexChan.R), g = mix(ShaderDoc.TexChan.G), b = mix(ShaderDoc.TexChan.B) }),
                                                           alpha = ShaderDoc.Field.Const(1.0) }) })
    |> Scene3d.withMetallicRoughnessShade(ShaderDoc.Shade.Rgb({ r = ShaderDoc.Field.Const(0.0),
                                                               g = ShaderDoc.Field.Blend({ a = tex(dirtOrm, ShaderDoc.TexChan.G), b = tex(grassOrm, ShaderDoc.TexChan.G),
                                                                                           by = ShaderDoc.Field.VertexColor({ chan = ShaderDoc.TexChan.G }) }),
                                                               b = ShaderDoc.Field.Const(0.0) }))
```

- **metallic と roughness**: `Scene3d.withMetallicRoughnessShade(shade, m)` の shade の r = metallic・g = roughness（b は使わない）。
  `withMetallicRoughness`・`withMetallicRoughnessTexture` とは後に呼んだ物が勝つ（どれも同じ欄を書き替える）
- **3 枚**: `Blend` は入れ子にできる（R・G・B の割合で 3 枚）。絵の組は (名前, 補間) で数え、albedo 3 枚 + ORM 3 枚の 6 組が上限（`Scene3d.Backend.maxMaterialTextures()`）
- **高さで境目を尖らせる**: 高さは albedo の α に詰めて `Tex({ chan = A })` で読む（組の数が増えない）。式は `Smoothstep`・`Bin(Max)`・`Bin(Sub)` で書ける
- **割合の値**: engine は頂点の色（COLOR_0）を画面の値（sRGB）へ戻して持つので、線形 0.5 の割合は 0.735 として読む。線形の割合にそろえるなら `Pow({ p = 2.2 })` を挟む
- **混ぜる空間**: Spec の中の足し算は画面の値で混ぜる（Godot は線形）。境目の帯がわずかに明るくなる
- **法線マップ**: 材質に 1 枚だけで、割合では混ぜられない。(a) 付けない（地面は lightmap の陰影で足りる）・(b) 一番広い層の法線マップだけ付ける・(c) 外の道具で混ぜた法線マップを作る

## 描く量（視錐台の外を間引く）

### 物の置き方を選ぶ（instances / staticGroup / MultiMesh3d）

まずは `instances` に置く。Native の GL / WebGPU のインスタンシングでは、位置・形・材質が変わらない不透明な物が
64 体以上あると、自動で StaticGroup の候補にする。準備中は通常どおり描き、用意ができたら切り替える。
候補が続けて見つからない場面では探索の頻度を下げる。採用済みの配置は毎回照合し、動いたコマから通常の描画に戻す。
影を落とさない同形の群れは、移動中の物とまとめて描ける場合などに通常のバッチに残す。半透明、スキニング、頂点変形のある物も通常の描画に残す。
自動準備は各フレームの先読み予算の先頭 1 ms を使う。分割できない処理や初回の描画でこの時間を超えることがある。
比較するには環境変数 `FLIX_GE_NO_AUTO_STATIC=1` で起動する。明示したグループと MultiMesh は引き続き描く。

種類と位置の表がある固定物の一括配置には **`Scene3d.placeMany`** を使う。建物や植栽の種類と位置を渡せばよい。
種類には `Order` を持つ型が使える。メッシュと材質を返す関数は種類ごとに 1 回だけ呼ばれる。

```flix
// 読み込み時。addStreet を Resources に持つ。
let rows = {kind = "post", at = Vec3.zero()} :: {kind = "post", at = Vec3.v3(2.0, 0.0, 0.0)} :: Nil;
let addStreet = Scene3d.placeMany(_ -> {mesh = postMesh, material = wood}, rows);
// View でカメラや動く物を入れた scene に適用する。
scene |> addStreet
```

配置数が合計 4,096 個以下で、配置位置の範囲がどの軸でも 32 ワールド単位以内なら、種類ごとに 2,000 個未満は標準のバッチ処理、2,000 個以上は MultiMesh にする。
それ以外では同じ種類を一辺 16 ワールド単位の区画で分け、4 個未満は個別、4〜47 個は StaticGroup、48 個以上は MultiMesh にする。
この境界は実装上の目安で、実行中に解像度や部品数は変えない。半透明・スキン・風・法線マップなど一括描画の対象外は個別に残す。
個別の回転・名前・削除キーが必要な固定物は `staticGroup` を使う。動く親に子を置くには `Scene3d.withParent(parentMatrix, child)` を使う。
大量の動く物や個別の描画設定を扱う場合は次の表を参照。

| 口 | 目安 | 向かない物 |
|---|---|---|
| `instances` | 同じ形が 2,000 体未満・1 体ずつ違う物 | 同じ形の動く物が 2,000 体以上（`@same-shape-hint` が知らせる） |
| `staticGroup` | 動かない物（数の上限は無い） | 毎コマ動く物（毎コマ作り直しになる） |
| `MultiMesh3d` | 同じ形の動く物が 2,000 体以上（群れ・弾・草・雨・火の粉） | 1 体ずつ選ぶ・光らせる・材質を変える物（番号でしか呼べない）・透けて重なる大きな板（不透明で描く）・骨で動く物（バインドポーズで描く）・マップ全体に散らばった 1 つ（区画に分ける）・遠近で細かさ（LOD）を変えたい物 |

置き方を誤ると、描き手が場面の様子から 1 回だけ知らせる（どれも 120 場面続いたら・散らばりは 600 場面）:
`@static-group-hint`（置いた物が 2,000 超で staticGroup が無い時に、自動バッチの条件と配置方法を案内）・
`@same-shape-hint`（instances に同じ形と材質の物が 2,000 体以上）・`@multimesh-spread-hint`（MultiMesh の境界が far の 2 倍超）・
半透明の材質と骨つきの形を MultiMesh3d に渡した時（初めて描くコマ）。

120 fps を目指す場合は、1 フレームの予算が 8.33 ms になる。まず単位メッシュと材質を共有する。
それでも時間が足りなければ、JVM の GL / WebGPU では起動時に `FLIX_GE_SAME_SHAPE_HINT_COUNT=1000` を指定して同じ形の候補を早めに探せる。
正の整数以外や未指定の場合は 2,000 体。変わるのは診断だけで、描画方法や `Scene3d.placeMany` の判定は変わらない。
同じ形が 1,000 体あれば必ず速くなるわけではない。行列と色を更新する場合は `MultiMesh3d.build` と通常の `instances` を同じカメラと影で比較する。
一括描画はグループ単位でカリングするため、全景に加え一部だけが映る場面でも確認する。

同じ中身を作り直し続けている時も 1 回だけ知らせる（数は F3 の `3D uploads` の行と hitch の表の `remade materials`・`remade groups`、`scene3dCounts#remadeMaterials`・`remadeGroups`）:
`@static-group-rebuild-hint`（staticGroup の items は同じまま、`withoutItems` の組が替わって作り直すのが 300 コマの内に 30 回 → 外す組は替わった時だけ新しい値を作る・毎コマ出入りする物は集まりに入れず instances に置く）・
`@material-rebuild-hint`（前に組んだ材質と同じ木を、新しく作った木で 30 コマ続けて受けた → 材質は読み込みで 1 回作って Resources に持つ・毎コマ変える数は `withShaderParams`（共通）か `withParams`（その材質だけ）・1 体ごとの色と透けは `withTint`・`withDitherOpacity`）。
items の値そのものを毎コマ作り直している時は、集まりの名前ごとの `@staticGroup:<名前>` が知らせる。

### 同じ形の動く物をたくさん（MultiMesh3d）

Godot の MultiMesh・three.js の InstancedMesh に当たる。形 1 つと i 体目の行列を返す関数を渡し、場面の `multiMeshes` に載せる。
GL と WebGPU は 1 体ずつの計画と詰めをせず、並びを直に上げて 1 回の instanced draw で描く（ブラウザで 1 万個の箱が 1 コマの CPU 20 ms → 5 ms・M4 Pro の Chrome）。

```flix
let fish = MultiMesh3d.build(fishMesh, n, i -> Mat4.mul(Mat4.translate(posOf(i)), Mat4.rotateY(yawOf(i))))
    |> MultiMesh3d.withMaterial(scales)               // 材質は全部の体で 1 つ
    |> MultiMesh3d.withColors(i -> teamColorOf(i));   // 頂点の色に掛ける（instances の withTint と同じ）
{ multiMeshes = fish :: Nil | Scene3d.scene(camera, size) }
```

初期値と時刻で動きが決まる装飾は `MultiMesh3d.animated` で作る。たとえば横一列に並び、順番に上下する群れでは、各個体の横位置を `item`、時刻を `frame` で選ぶ。位置・回転・拡縮には `MultiMesh3d.Signal` の式を使う。`F` や `Sin` は式を組み立てる enum のコンストラクタ。`+`・`-`・`*` も式を組み立てる。

```flix
// 起動時に一度作り、sample を保持する。m はメッシュ、n は個数、mat は材質。
let sample = region rc {
    let make = MultiMesh3d.animated(rc, {
        mesh = m, count = n, material = mat,
        seed = i -> Int32.toFloat64(i), color = _ -> Color.rgb(1.0, 1.0, 1.0)
    }, (item, frame) -> {
        let x = item(i -> i);
        let t = frame(f -> f#time);
        let zero = MultiMesh3d.Signal.F(0.0);
        let one = MultiMesh3d.Signal.F(1.0);
        _ -> { position = (x, MultiMesh3d.Signal.Sin(t + x), zero),
               rotation = (zero, t, zero), scale = (one, one, one) }
    });
    make(())
};
// View では時刻だけを渡す。
{ multiMeshes = sample({time = seconds}) :: Nil | Scene3d.scene(camera, size) }
```

- 動きが 1 種類なら `make(())`。複数あれば 起動時に `make(mode)` で銀河やワープなどの動きをモードごとに作る。毎フレーム使うのは選んだモードの `Animation` だけ。
- `frame` の値を使わないモードは初回の行列を再利用する。動くモードでは、式に使う `item` が 9 個以内、`frame` が 4 個以内なら WebGPU と GL の頂点シェーダーで個体の行列を計算する。同じ入力は `let` で共有する。上限を超える場合や材質で風・波を使う場合も同じ式を CPU で計算し、描画時に理由を一度知らせる。
- `animated` の影の投影は初期状態で無効。GPU で動かす群れは移動後の境界が CPU にないため、群れ全体のカリングを省く。行列を取り出すとき、材質・行列を上書きするとき、影の投影を有効にするときは CPU で式を計算する。物理や当たり判定で個体を追う場合は `build` と `withTransforms` を使う。

- 配置が変わらない間は同じ値を渡す。描き手が詰めた並びを再利用する。
- 行列だけ変わるなら、初回に作った `fish` を `fish |> MultiMesh3d.withTransforms(i -> Mat4.trs(posOf(i), Vec3.v3(0.0, yawOf(i), 0.0), Vec3.one()))` で更新する。色・材質・影の設定はそのまま。回転はラジアンで Z → X → Y の順。
- 一部だけ動かすときは `fish |> MultiMesh3d.withTransformsIn({start = 10, end = 20}, worldOf)` で 10〜19 番の行列だけ計算する。添字は元の群れのもの。行列と境界は更新範囲と重なる 256 体単位のブロックだけ作り直し、全体の境界は各ブロックの境界から求める。色や発光などが同じなら、描画時も変わらないブロックのデータを再利用する。WebGPU は転送先の先頭で前回のデータを再利用できる場合、先頭と末尾の一致する範囲の転送を省く。
- 影を落とさなくてよい群れ（遠い草など）は `MultiMesh3d.withCastShadows(false)`。色の pass・奥行きには今どおり描き、影の地図（太陽・スポット・点光源）にだけ描かない。毎コマ掛け直しても控えは外れない（群れの 1 体ずつの値を持つ `transforms` の参照は変わらない）。島の木のような `staticGroup` の中の物は `Scene3d.withInstanceCastShadows(false)`
- 群れ全体の境界で視錐台の外を間引く（1 体ずつは間引かない）。マップ全体に散らばる物（草・木）は区画（数十 m 角）ごとに分け、弾は届かない距離で消す
- 点光源の影（`pointShadows`）がある場面では、群れが数百体を超えたら区画ごとの `MultiMesh3d` に分けて `multiMeshes` に並べる。1 辺は点光源の range の約 1.1〜1.3 倍（range 11 m・広場 50 m で 3×3〜4×4）、細かい 8×8 は draw が増えて逆効果。1,999 人・たいまつ 4 本で 2.87 → 2.1 ms。灯り 1 本・500 人以下は分けない（数と理由は [performance.md](performance.md) の「点光源の影と群れの区画分け」）
- 影は落とす（スポット・太陽・点光源。並びは 1 回だけ詰めて影の pass と共有する）。奥行きの書き出し（`Output.Depth`）にも書く
- 半透明の材質は不透明として描く（中の 1 体ずつを奥から手前に並べられないため。細い粒は cutout の材質にする）
- 骨の重みを持つ形はバインドポーズで描く（骨で動く物は instances に `withPose` で置く）
- 名前を持たない（F8 の注釈に出ない）・`Scene3dCheck.check` は見ない（当たりはゲームが持つ）
- 先に用意する時は、形を 1 つ置いた物を `App.preload3d(key, Scene3d.meshInstance(形, Mat4.identity()) |> Scene3d.withMaterial(材質) :: Nil)` に渡す
  （`MultiMesh3d.toInstances` は全部の体を作るので使わない）
- CPU の描き手（描き出し）は 1 体ずつに開いて描く（絵は instances に置いた時と同じ）

### 視錐台の外を間引く

GL・WebGPU・CPU の描き手は、場面のカメラの視錐台の外の置いた物とビルボードを描かない（ゲームは何も書かなくてよい）。
判定は外れる側に倒してある（画素を 1 つも出さない物だけを間引く）ので、絵は間引かない時と同じ。

- 骨つきの物（Pose で形が境界の外へ出うる）と頂点の無い形は間引かない。ビルボードは外接球で見る
- 影の地図は光の視錐台で別に間引く（目に見えない物も影は落とす）
- 間引いた物の形・絵・材質のプログラムは、今のコマで使った物として GPU に残す（振り向いても上げ直さない）
- 間引くのは視錐台の外だけ。壁の向こう（部屋ごとに描くか）はゲームが決める
- 効き目は `FrameDiagnostics.Diagnostics.scene3dCounts`（`instances` = 置いた物・`drawn` = そのうち描いた物）で見る
- 光や羽虫をゲームの側で間引く・数える時は `Camera3d.frustum(camera, aspect)` → `Frustum.intersectsSphere` / `intersectsBox`。
  場面と同じ判定は `Scene3d.frustumOf(scene)` + `Scene3d.isOutsideFrustum`・置いた物の world の境界は `Scene3d.worldBoundsOf`

### 動かない物をまとめる（staticGroup）

町の建物・木・家具のように動かない物が数千〜1 万個ある場面は、読み込みで 1 回 `Scene3d.staticGroup` で集まりを作り、毎コマ `groups` に載せる
（Unity の Static・Unreal の Mobility = Static に当たる）。中の物は `instances` に置いた時と同じ絵で描かれる。

```flix
// 読み込み: 鍵は集まりの中で重ならない名前にする（withoutItems が鍵で外す）
let town = Scene3d.staticGroup("town", buildings |> List.map(b -> (b#id, b#instance)));
// 毎コマ: Resources に持った同じ値を載せる
{ groups = res#town :: Nil, instances = movers | Scene3d.scene(camera, size) }
```

- 描き手は、同じ集まりが続くコマで計画と描く命令を持ち越す。同じ集まりかは、`staticGroup` で作った items の値そのもの・外した鍵で見る（`withGroupTint` の色は見ない。色だけ替えたコマは 1 体ごとの色を上げ直す）
- **毎コマ `staticGroup` を呼ばない**（絵は同じだが毎コマ作り直しになって遅い）。集まりは Resources に持つ
- 中の 1 個だけ動かす・色を変える物は `Scene3d.withoutItems(鍵の Set, 集まり)` で外して `instances` に置く。外す物を変えたコマは持ち越しを作り直す（そのコマで全部作る）
- 読み込みの後に `staticGroup` で作り直した集まり（後から届いた束を足した階など）は、同じ名前の前の集まりを描き続けながら 1 コマ数 ms ずつ作り、作り終えたコマで替わる（作り直しで 1 コマが止まらない）。
  初めて描く集まり（前の物が無い）はそのコマで全部作るので、遊んでいる最中に初めて見せる集まりは先に払う
- 遠くを描かないなら、区画ごとの集まりに分けて載せ外しする
- 効き目: スマホのブラウザ（WebGPU）で 12,000 個が 1.6 fps → 60 fps（[performance.md](performance.md) の §12）
- 奥行きの書き出しの場面（`Output.Depth`。DoF・HeightFog・SceneDepth の Pass が描き直す場面）も持ち越す。色の場面とは別の行を控えるので、同じ集まりを両方で描くと控えは 2 つ
- 半透明の物と骨つきの物は持ち越さず、毎コマ instances と同じに計画する
- **集まりの中で 1 回しか使わない形は、GPU の描き手（GL・WebGPU）が 1 つの形につなぐ**（Unity の static batching に当たる。書き方は変えない）。
  glb の part（`Model3d.partInstances`。world を頂点に掛けた違う形）を数百個置いた部屋でも、draw call は「つなぐ単位の数 + 2 回以上使う形の数」まで減る
  （bench/scene3d の違う形 777 個・材質 20 種で 778 → 21）。2 回以上使う形は今までどおり同じ形をまとめて 1 回の instanced draw で描く
  - つなぐ単位: 材質の無い物は 1 つ（tint は頂点の色へ掛けておく）・材質のある物は材質の値（絵の名前・emissionIntensity を含む）ごと。
    GL の描き手（PC の GL・ブラウザの WebGL2）は tint の違いを越えて繋ぐ（物ごとの tint を頂点に持たせる）。WebGPU の描き手は tint ごとに分ける
    （WebGPU で絵つきの小物の tint が物ごとに違うと 1 個ずつの draw に戻る）
  - GL の描き手は、2 回以上使う形でも小さな物（使う回数 × 形の頂点の数が 4096 以下）は繋ぐ。大きな形を沢山置く時は今までどおり instanced で描く。
    初めて描く集まりの最初の 1 枚はこの繋ぎを待たず（同じ形を繋がない仮の形で描く）、次のコマから描きながら繋いで替える（絵は同じ・起動の最初の 1 枚を延ばさない）
  - つながない物: lightmap つき・骨の重みのある形・法線マップの材質・半透明。CPU の描き手（比べる描き出しの `build/shots/`・CPU の 1 枚）はつながない（絵は同じ・`make gl-parity` の `staticBatch3d` と `staticBatchInstances3d`）
  - F8 の注釈が指す物の名前（`withName`）は、つないでも場面の値から引くので変わらない
  - 集まりの tint（`withGroupTint`）は毎コマ変えてよい。替えたコマは 1 体ごとの値の色だけを上げ直す（つないだ材質の無い物は中の物の tint だけを頂点の色に掛けておき、集まりの tint は後から掛ける。中の物の tint が白でない時は、前と比べて色がわずかに違いうる。
    GL の描き手が tint の違う材質のある物を繋いだ単位も同じで、物の tint と集まりの tint を別々に線形に直して掛ける）
  - 同じ集まりを 1 コマに違う色で 2 つの場面へ描かない（持ち越しは集まりごとに 1 つで、後の場面の色が両方に付く）。色違いで並べるなら名前の違う集まりにする
  - 初めて描く集まりを 1 コマで作る時（前の控えが無い時）は、つなぐ分だけそのコマが延びる（違う形 777 個・17 万頂点で 100 → 110〜125 ms）。遊ぶ最中に初めて見せる集まりは engine が黒の間に先に作る（「動かない物の集まりを先に作る」）
- **影の地図も持ち越す**（Unity HDRP の cached shadow・Unreal の動く光の影の持ち越しと同じ形。書き方は変えない）。GPU の描き手（GL・WebGPU）は、影の地図ごと（太陽・スポットの地図 1 枚・点光源の atlas の面 1 つ）に
  集まりの物だけを描いた深度を控え、毎コマ控えを地図へ写してから、動く物（instances・MultiMesh・影を落とすビルボード）だけを上に描く。
  控えを描き直すのは光の行列か集まりが替わったコマだけ（点光源が動いた・太陽の向きを変えた・集まりを作り直した）。深度は小さい方が残るので絵は控えない時と同じ。
  CPU の描き手（描き出し）は控えない。効き目と描き直しの数は `scene3dCounts#shadowMapsReused`・`shadowMapsRedrawn`（[performance.md](performance.md) の §11）。
  **点光源の面はもう 1 段、面ごとに持ち越す**: 面（layer）に最後に描いた中身の鍵（光の行列・集まりの識別・動く物の world と姿勢の行・形の中身・板の絵の版と板の値）と同じなら、その面の pass 自体を積まない。
  灯りが動かず、動く物が面の中で動かないコマは 6 面とも省ける。灯りの並びが入れ替わっても、同じ灯り（位置・range・near・far）は同じ layer の塊に描くので鍵が保たれる。
  骨つきの物・動く物と板が 512 を超える面・絵が見つからない板やレンダーターゲットの絵の板が入る面・一部の行を描けなかった面は鍵を控えず、毎コマ描く。
  積んだ面と省いた面の数は `scene3dCounts#shadowPasses`・`shadowPassesSkipped`。省いた数が増えないなら、灯りか動く物の値が毎コマ変わっている。
  切って比べるのは PC が `FLIX_GE_SHADOW_CACHE=off`・ブラウザが `?fge=shadowcache-off`（engine のリポの試しの旗）
- 置いた物が 2,000 個を超え groups の無い場面が約 2 秒（120 場面）続くと、1 回だけ「動かない物は staticGroup に」と知らせる
- 場面の draw call が 300 を超え、その半分超が形の違い（`batchBreaks#mesh`）で分かれた場面が約 2 秒（120 場面）続くと、1 回だけ「動かない物は staticGroup に（WebGPU では絵つきの小物の tint もそろえる）」と知らせる
- **点光源の影と使う時は、集まりを区画（街区・部屋）ごとに分ける。** 持ち越した集まりの影の行は光の視錐台で間引かず、影を落とす灯り 1 本 × 面 6 つごとに集まりの全部の物を描く。
  町 1 つを 1 つの集まりにすると、街灯 4 本の影で 24 回町の全部を描く。灯りの届く区画だけの集まりなら、その区画の分だけで済む
- **材質は読み込みで 1 回作って持ち、毎コマ `Scene3d.material` を呼ばない。** 描き手は材質の値（参照）でまとめ描きの分け方を控えるので、毎コマ作った材質は控えに当たらず、物ごとに材質の中身を比べ直す
- `Scene3dCmd` を字で組み立てているゲームは `groups = Nil` を足す（`Scene3d.scene` は空）

### ビルボードの draw の数（同じ絵の板をまとめる）

GL と WebGPU の描き手は、`scene#billboards` の**来た順で続く同じ絵の板**を 1 回の instanced draw で描く（Unity の GPU Instancing・Godot の MultiMesh と同じ考え。ゲームは何も書かなくてよい）。
板ごとの位置・大きさ・anchor・tint・貼る範囲・光の当て方は instance の値で渡るので、まとまりを切らない。まとまりが切れるのは絵が替わった時だけ。

- 視錐台の外の板はまとまりを切らない（間の外の板を飛ばして前後がつながる）
- 来た順は崩さない。カメラを向く板はどの画素も同じ深度で、目からの奥行きが同じ板どうし（格子に並べた木の列）が重なると先に描いた方が勝つため、
  描き手が絵ごとに並べ替えると絵が変わる。**draw を減らしたいゲームは、同じ絵の板を続けて `billboards` に並べる**（森の木を絵ごとに出す・人を絵ごとに出す。
  重なる板の前後を来た順で決めている所は崩さない）
- 影の地図（太陽・点光源の 6 面）は深度だけなので、描き手が絵ごとに並べ替えてからまとめる（ゲームの並べ方に依らない）
- まとまりの数と絵の種類の数は `scene3dCounts#billboardRuns`・`billboardImages`（F3 の 3D の行の「billboard runs 100 / images 12」）。
  runs が images よりずっと多いなら、違う絵の板が交互に来ている
- 効き目は `drawCalls` の `billboard`・`shadowPass`（まとまり 1 つで 1）。bench/hd2d_town の立ち始め（WebGPU・1280×720）で 3D の draw 584 → 250・
  billboard 318 → 100・shadowPass 155 → 39（絵は 0 差）

## 空（グラデーション）

何も描かれない画素に、上下のグラデーションの空を描く（Godot の ProceduralSkyMaterial の空の部分と同じ考え）。

```flix
let sky = Scene3d.gradientSky(Color.rgb(0.05, 0.07, 0.2), Color.rgb(0.9, 0.6, 0.4), Color.rgb(0.2, 0.15, 0.1)); // 天頂・地平・地面
{ sky = Some(sky |> Scene3d.withSkyCurve(0.7)) | Scene3d.scene(camera, size) }
```

- 色は目から見た向き d で決まる: 上を向けば地平から天頂へ `d.y ^ curve` だけ寄せ、下を向けば地平から地面へ `(−d.y) ^ curve`。
  向きは画素ごとにカメラの pitch・yaw・画角から出すので、**見上げても振り向いても地平は合う**（2D の面を場面の下に敷いて地平の高さを毎コマ手で計算しない）
- `curve`（既定 1）を小さくすると地平の色の帯が細く、大きくすると広くなる。0 以下・NaN は 1
- 空にはかすみを掛けない（距離が無い）。**地平の色をかすみの色にそろえると、遠くの物と空の継ぎ目が消える**
- `sky` が Some なら `environment.background` は使わない（両方 Some なら窓の描き手が 1 回知らせる。`Scene3d.Backend.skyWarning`）。Output.Depth では空は白（一番奥）
- 既定は None（今までどおり background の単色か、下の 2D が見える）

### 空の太陽（円盤とにじみ）

```flix
let d = Vec3.v3(0.15, -0.12, -1.0);                                   // 光が進む向き（DirectionalLight と同じ値）
let sky = Scene3d.gradientSky(zenith, horizon, ground) |> Scene3d.withSkySun({ angularDiameter = 3.0 | Scene3d.skySun(d) });
{ sky = Some(sky), directionalLight = Some({ intensity = 1.5 | Scene3d.directionalLight(d) }) | Scene3d.scene(camera, size) }
```

- 円盤は **−direction の向き**に出る。`DirectionalLight#direction` をそのまま渡せば、空の太陽と物の陰影の向きがそろう
- 欄: `angularDiameter`（円盤の直径・度）・`color`（sRGB）・`intensity`（円盤の明るさ）・`glow`（にじみの明るさ）・`glowSpread`（にじみが半分に落ちる角・度）。
  色は線形の量に戻してから掛けるので、`intensity` が 1 を超えると PostStack の bloom が拾う（夕日のにじみは bloom と ACES で作る）
- にじみは広い山と狭い山（角が約 1 / 3）を半分ずつ足した形。円盤の縁は半径の ±15% でなめらかにつなぐ
- 円盤とにじみは **`Reflections.ScreenSpace` の材質（水・濡れた床）の映り込みにも出る**（写しで当たらない所の空）。
  ほかの metallic / roughness の材質の映り込みには足さない（粗い面の太陽は DirectionalLight の鏡面が受け持つ）
- 環境マップを背景に描く場面（`withEnvironmentAsBackground`）では空を描かないので出ない。太陽の無い空（既定）の絵は今までと同じ

## 半透明と両面（窓ガラス・網・水面）

```flix
let glass = Scene3d.material(spec) |> Scene3d.withAlphaBlend(true) |> Scene3d.withDoubleSided(true);  // spec の α が透け具合
```

- `withAlphaBlend(true, m)`: 色 = 材質の色 × α + 下の色 × (1 − α)。深度は読むが書かない（ガラスの向こうのガラスも見える）
- 描く順: 不透明の物 → ビルボード → 半透明の物を **world の境界の真ん中が目から遠い順**（同じ距離なら並びの前。`Scene3d.Backend.blendOrderOf`）。
  **1 つの物の中の三角形は並べ替えない**（Unity・Godot と同じ）。入り組んだ半透明（水面と網が交わる）は物を分けて置く
- `withCutout(true)` と両方なら、α が 0.5（`withAlphaCutoff(t, m)` なら t）未満の画素を捨ててから重ねる
- 半透明の物は影を落とさない・Output.Depth（ピントの Pass）には描かない（ピントはガラスの奥に合う）。lightmap は付けられる
- `withDoubleSided(true, m)`: 裏の面も描く。裏の面は光の計算の法線を裏返す（spec の Normal は裏返さない）。網・葉・ガラスの板に
- glb: 読み込み（`Model3d.load` / `decode`）は `alphaMode: BLEND` を `withAlphaBlend(true)`・`MASK` を `withAlphaCutoff(alphaCutoff)`（glTF の既定は 0.5）にする。**`doubleSided` も材質のある部品にそのまま当てる**（材質の無い・頂点の色で描く部品は片面のまま。`"pbr": true` で metallic・roughness を読んだ頂点の色の材質（`gltf:vc`）は材質があるので両面になる）。
  Blender の書き出しは全部の材質を真にするので、閉じた形の裏は表に隠れて見えないが、部屋の外から壁越しに中を覗かせる作り
  （裏の面を描かないで中を見せる壁）は、その壁だけ片面に戻す:

  ```flix
  let m = part#material |> Option.map(mat ->
      if (part#gltfMaterial |> Option.exists(g -> String.startsWith(prefix = "cutaway_", g#name))) Scene3d.withDoubleSided(false, mat) else mat);
  ```
- 色の α は材質の spec の α（絵の α）。baseColorFactor の α は読まない（頂点の色に色だけ書き込んである）
- 半透明の物が 1 つも無い場面は、今までと 1 bit も同じ絵（描く順も GLSL の字も変わらない）

### 抜きの境（cutout のしきい値）

- `Scene3d.withAlphaCutoff(t, m)`: α が t 未満の画素を捨てる（cutout も真にする・t は 0..1 に丸める・既定の `withCutout(true, m)` は 0.5）。読むのは `Scene3d.materialFieldsOf(m)#cutoutThreshold`
- しきい値は描く物ごとの uniform（`uCutout`。cutout でない材質は 0）で、変えてもプログラムを組み直さない。しきい値の違う材質は GL の batch・付け直し・staticGroup のつなぎで分かれる
- alpha to coverage（MSAA の場面）の縁も同じしきい値で抜く

### 画素の模様で透かす（スクリーンドア）

カメラと主役の間に入った葉・幹・柱を透かす。半透明（`withAlphaBlend`）と違い不透明の pass のまま描くので、並べ替えも深度の書き忘れも起きず、batch も分かれない。

```flix
let tree = Scene3d.meshInstance(mesh, world) |> Scene3d.withDitherOpacity(0.4);  // 4×4 の画素のうち 4 割ほどを残す
```

- `Scene3d.withDitherOpacity(o, i)`: 4×4 の Bayer の表で、しきい値 (表の値 + 0.5) / 16 が o 以上の画素を捨てる（`Scene3d.Backend.ditherKeepsPixel`）。
  o は 0..1 に丸め、1 で全部描く・0 で色の pass に描かない。模様は場面の描き先の左上を 0 とする画素にそろい、GL・WebGPU・CPU（SoftRaster3d）で同じ
- `Scene3d.withDitherComplement(o, i)`: `withDitherOpacity(o)` が捨てる画素だけを残す（見える割合 1 − o）。**o は相手に渡した値**で、
  古い段に `withDitherOpacity(1 - f)`・新しい段に `withDitherComplement(1 - f)` を掛けると、2 体の画素は重ならず欠けない（LOD の Cross-fade）。
  同じ欄なので後から `withDitherOpacity` を掛けると上書きになる。`ditherOpacityOf` は補いの物で 1〜2 を返す（透かし中かは `< 1.0` でなく値が 1 でないかで読む）
- 毎コマ o を変えてよい（1 体ごとの値の 31 番。プログラムの版は増えない）。近づくほど下げると、物が画素の目でほどけるように消える
- 影は残る（影の地図は o を読まない。0 の物も影は落とす）
- 奥行きの書き出し（`Output.Depth`・SSAO の奥行き）: 材質のある物は透かした画素を書かない。**材質の無い（頂点の色の）物は奥行きの frag が o を読まず、全部書く**（CPU も同じ）。ピントの Pass で透かした物にピントが合うなら、その物に材質を付ける
- `staticGroup` の中の物はつながない（o が 1 でない物・補いの物は StaticBatch が外す）。毎コマ o を変える物は `withoutItems` で外して `instances` に置く（集まりの値が変わると持ち越しを作り直す）
- MultiMesh3d の体は透かせない（いつも 1）
- 「そのコマだけ材質を半透明に替える」書き方は、物が重なる所で前後が崩れ、材質の鍵が変わって batch も分かれる。透かすのは `withDitherOpacity` で

### 風で揺らす（草・葉・旗。World Position Offset）

草の板・葉・吊るした植物を、頂点シェーダーで揺らす（Unreal の材質の World Position Offset・SimpleGrassWind、Godot の `vertex()` の `VERTEX += …` と同じ考え）。
CPU の仕事は増えない（時刻は場面の `time` を 1 つ渡すだけ・MultiMesh3d の 1 体ごとの値も増えない）。

```flix
let grass = Scene3d.texturedMaterial("tex3d:grass", ShaderDoc.FilterMode.Nearest)
    |> Scene3d.withAlphaCutoff(0.4) |> Scene3d.withDoubleSided(true)
    |> Scene3d.withWind({ strength = 0.12, weight = Scene3d.WindWeight.Height(0.6) | Scene3d.defaultWind() });
let field = MultiMesh3d.build(card, 400, i -> worldOf(i)) |> MultiMesh3d.withMaterial(grass);
{ multiMeshes = field :: Nil, time = 経った秒 | Scene3d.scene(cam, size) }
```

- `Scene3d.withWind(w, m)`: world の頂点に `Scene3d.windOffsetAt(w, 形の座標, world の位置, 頂点の色の R, 場面の time)` を足す。欄は
  `direction`（地面の上の揺れる向き (x, z)・長さは使わない）・`strength`（揺れの幅の上限・world の長さ）・`frequency`（1 秒に揺れる回数）・
  `wavelength`（風の波の間隔・隣の草と位相がずれる・0 以下でずらさない）・`weight`（揺れの重み）。既定は `Scene3d.defaultWind()`
- 重み `WindWeight.Height(h)`: 形の座標の y ÷ h を 0..1 に丸めた値（**形の原点を根元に置いた板**なら根元は動かない）。
  `WindWeight.VertexColorRed`: 頂点の色の R（DCC で幹を 0・枝先を 1 に塗った形。旗の竿側を 0 にする）
- 式: 量 = (向きの x, 0, 向きの z) × strength × 重み × sin(2π (frequency × time − (world.x × 向きの x + world.z × 向きの z) / wavelength))。
  根元は動かない・長さは strength 以下・1 / frequency 秒で同じ形に戻る。GL・WebGPU・CPU（SoftRaster3d）で同じ式（gl-parity の `windSway3d`）
- 時刻は場面の `time`（`Scene3dCmd#time`）。**`time` を毎コマ進めない場面では揺れない**（描き出しは決まった時刻なので、同じ絵になる）
- 位相は頂点の world の位置で決まるので、MultiMesh3d の体・instances・staticGroup の中の物が別々に揺れる（1 体ごとの値は要らない）
- 法線は動かさない（光の向きは揺れる前のまま）
- **影の地図は揺らさない**（3 つの描き手とも）。影の pass は材質を見ない深度だけのプログラムで描き、動かない物の影は控えに描いて写すため。
  草が自分の影を受けると、光から遠ざかる向きに揺れた時に自分の揺れていない影の奥へ入り、揺れの周期で暗くなりうる。
  気になる時は草に影を受けさせない場面にするか、`strength` を影の bias の内に収める
- 視錐台の間引きは揺らす前の境界で行う（画面のふちで `strength` の分だけ早く消えうる）
- 値の違う風の材質は 1 回の draw に混ぜない（batch・付け直し・WebGPU の持ち越しで分かれる）。`staticGroup` の中の風の物は StaticBatch でつながない
  （つなぐと形の座標が world になり、高さの重みが地面からの高さでなくなる）。1 つの形と材質の物は 1 回の instanced draw のまま
- 骨つきの物は曲げた後の形の座標で重みを取る。半透明・cutout・両面・`Output.Depth`（奥行きの書き出し）も揺れる
- プログラムの版: 材質の鍵 `+wind`・頂点の字の鍵 `material.vs…+wind`（frag の字は風の無い版と同じ）。ブラウザ版は PC で一度その場面を通して
  `web/shader-variants.json` に記録する（材質の形に `"wind": true`）
- 外すのは `Scene3d.withoutWorldPositionOffset(m)`・読むのは `Scene3d.windOf(m)`

### 波で揺らす（海・湖の水面。Gerstner 波）

水平な板の頂点を Gerstner 波で揺らし、法線も波の傾きから出す（風と同じ World Position Offset の 2 つ目の種類）。

```flix
let waves = { direction = Vec2.v2(0.3, -1.0), choppiness = 0.8 | Scene3d.waves(18.0, 0.35) };  // 波長 18・高さ 0.35
let sea = Water3d.material(settings) |> Scene3d.withWaves(waves);
let surface = Scene3d.meshInstance(格子の板, Mat4.identity()) |> Scene3d.withMaterial(sea);
```

- `Scene3d.withWaves(w, m)`: 1 組の基準の値から、向き・波長・高さの違う 4 本の波を導いて重ねる（比は `Scene3d.Internal.Wind.waveRows`）。欄は
  `direction`（一番長い波の進む向き (x, z)）・`wavelength`（一番長い波の波長・world の長さ）・`amplitude`（揺れの基準の高さ。4 本を足した山は約 2 倍まで）・
  `speed`（進む速さの倍率。1 で長さ 1 を 1 m とした深い海の速さ）・`choppiness`（山のとがり。0 で縦にだけ動く sin の波）・
  `vertexColorWeight`（真なら頂点の色の R を揺れの重みにする。岸・島のまわりを 0 に塗って波を消す）。既定は `Scene3d.waves(波長, 高さ)`
- 法線は波の式で**置き換える**（水平な板向け）。法線マップのタンジェントは新しい法線に垂直へ直すので、`withNormalLayers` の細かい波がそのまま乗る
- 波の細かさは板の頂点の間隔で決まる。一番短い波（波長の 0.23 倍）の 1 / 4 より細かく割った格子にする（粗いと波が角ばり、法線だけが細かい）
- 浮かぶ物・泳ぐ物の高さは `Scene3d.waveOffsetAt(w, world の位置, 頂点の色の R, 場面の time)` で引く（GPU と同じ式）
- **影の地図・ピッキング・当たり判定は揺らさない**（風と同じ）。揺れた面と当たりは最大で amplitude × 2 ずれる。水の材質（`Water3d.material`）は影の地図に入らない
- GL・WebGPU・CPU（SoftRaster3d）で同じ式（gl-parity の `waves3d`）。プログラムの版は風と同じ `+wind`（頂点シェーダーが値の 8 つ目で風か波かを選ぶ）
- `withWind` と同時には付けない（後から付けた方が勝つ）。読むのは `Scene3d.wavesOf(m)`

## 流れる法線マップ（水・溶岩・川・同じ絵の細かい凹凸）

法線マップの絵 1 枚を、倍率と流れる速さの違う 2 通りで重ねて読む（Unity の Normal Blend・Unreal の Panner を 2 つ重ねた水の材質と同じ考え）。
CPU が毎コマ法線マップの絵を作り直さず、場面の `time` だけで流れる。

```flix
// 読み込みで 1 回作って Resources に持つ（材質を毎コマ作らない）
let water = base |> Scene3d.withNormalLayers("tex3d:ripple",
    { strength = 0.5, tiling = 1.0, scroll = { x = 0.02, y = -0.05 } },
    Some({ strength = 0.3, tiling = 2.7, scroll = { x = -0.04, y = 0.03 } }));
// 溶岩: 1 通りをゆっくり流す
let lava = base |> Scene3d.withNormalLayers("tex3d:crust", { strength = 1.0, tiling = 1.0, scroll = { x = 0.0, y = 0.01 } }, None);
// 同じ絵の細かい凹凸を足す（止めて重ねる）
let rock = base |> Scene3d.withNormalLayers("tex3d:rockN", { strength = 1.0, tiling = 1.0, scroll = Vec2.zero() },
                                           Some({ strength = 0.4, tiling = 6.0, scroll = Vec2.zero() }));
{ time = 経った秒 | Scene3d.scene(cam, size) }
```

- `Scene3d.NormalLayer = { strength, tiling, scroll }`。`strength` は `withNormalMap` と同じ意味、`tiling` は uv の倍率（0 以下は 1 に戻して 1 行知らせる）、`scroll` は 1 秒に uv がずれる量
- **絵は 1 枚**（型で 1 つしか書けない）。2 通り目は `Option` で、3 通り目は書けない。違う絵 2 枚の重ね（Unity の Detail Normal Map）は材質の絵の枠の段の平均で傾きが崩れるので書けない
- 読む uv は `uv × tiling + offset`（`offset = fract(scroll × 場面の time)` を CPU が Float64 で求めて渡す。`Spec` の `Scaled` と同じ順）。傾きの重ね方は whiteout（x・y は足し算・z は掛け算）。2 通り目の強さが 0 なら足さない
- 長く遊んでも崩れない: scroll を 2 の累乗の分数（1/64 など）にすると 2²⁰ 秒の後も offset は bit まで同じ。ほかの値でも折り返した値を Float64 で求めるので float32 の桁が足りなくなる事はない
- **後に呼んだ方が勝つ**: `withNormalMap` は流れを外し、`withNormalLayers` は法線マップの欄も入れ直す。`withNormalLayers(t, { strength = s, tiling = 1.0, scroll = Vec2.zero() }, None)` は `withNormalMap({ texture = t, strength = s })` と同じ値になる
- 2 回の読みはどちらも段つきの Linear（法線マップの unit 1 つ・texture unit は増えない）。倍率を上げるので、流すには絵が繰り返す必要がある（材質の `wrap` は既定の Repeat のまま）
- 毎コマ変わるのは場面の時刻だけなので、**`staticGroup` の外の材質でも毎コマの CPU は増えない**。法線マップの材質は `staticGroup` の StaticBatch でつながない（今までと同じ）
- 値の違う流れの材質は 1 回の draw に混ぜない（batch・付け直し・WebGPU の持ち越しで分かれる）

### GPU 高さ場バンプマップ（`Scene3d.withBumpField`）

テクスチャを CPU で生成せずに、`ShaderDoc.Field` の高さ場からフラグメントシェーダー内の画面空間微分（`dpdx`/`dpdy`・`dFdx`/`dFdy`）で法線摂動を計算します。

```flix
let mat = Scene3d.material(spec)
    |> Scene3d.withBumpField(ShaderDoc.Field.Ref("height"), 0.14);
```

- `strength` は専用 uniform（`uBumpStrength`）で渡されるため、ライブエディタのスライダーで動かしてもシェーダー再コンパイルは発生しません（`BatchKey` は `strength` ごとに分かれます）。
- **連続 UV 推奨**: 高さ場 `height` を `floor(uv * res) / res` のように階段状に量子化すると、境界ピクセルで `dpdx`/`dpdy` がスパイクして黒いドットが出ます。ドット絵調にする場合は `strength = 0.0` にするか、高さ場だけ連続 UV で計算してください。
- `SoftRaster3d`（CPU 描き出し）は `withBumpField` を反映しないため、見た目の検証は GPU 経路（`bin/fge render`）で行います。
- プログラムの版: 材質の鍵 `+nl`・frag の鍵 `material.fs…+nl`（頂点の字は変わらない）。ブラウザ版は PC で一度その場面を通して `web/shader-variants.json` に記録する（材質の形に `"normalLayers": true`）
- GL・WebGPU・CPU（SoftRaster3d）で同じ式（gl-parity の `normalLayers3d` と、式の行 `exprTbnLayers`）

## 奥を読む（屈折・柔らかい粒子）

材質の式から、**不透明の物を描き終えた時の画面**（写し）を読める。ガラス・氷・陽炎の板の向こうを歪めて見せる（Unity の Scene Color・Unreal の SceneColor）と、煙や霧の板が床に刺さる線を柔らかく消す（Scene Depth Difference・Soft Particles）に使う。

```flix
// ガラス越しに奥を歪めて見せる（色は光を当てずに emission へ。歪みは法線マップの傾きから engine が足す）
let behind = (c: ShaderDoc.TexChan) -> ShaderDoc.Field.SceneColor({ chan = c, refraction = 0.03, dx = ShaderDoc.Field.Const(0.0), dy = ShaderDoc.Field.Const(0.0) });
let glass = base |> Scene3d.withNormalMap({ texture = "tex3d:glassBumps", strength = 1.0 })
                 |> Scene3d.withEmission(ShaderDoc.Shade.Rgb({ r = behind(ShaderDoc.TexChan.R), g = behind(ShaderDoc.TexChan.G), b = behind(ShaderDoc.TexChan.B) }));
// 柔らかい粒子: 床に刺さる所の α を 0 へ近づける（床までの距離 0..0.3 で 0..1）
let gap = ShaderDoc.Field.SceneDepthDifference({ vertical = false });
let alpha = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul, a = smokeShape, b = ShaderDoc.Field.Smoothstep({ lo = 0.0, hi = 0.3, of = gap }) });
```

- `Field.SceneColor({ chan, refraction, dx, dy })` = 写しをこの画素の位置からずらして読んだ色。ずらす量は **法線マップの傾き × `refraction`**（法線マップの無い平らな板は歪まない）に、ゲームが書く `(dx, dy)`（画面の uv。陽炎の板なら `FbmTile` を時刻で流した値）を足す。ずらした先がこの画素より手前の物なら、ずらさない点で読み直す（手前の物は歪めない）
- `Field.SceneDepthDifference({ vertical })` = この画素から奥の**不透明な面**までの距離（場面の長さ）。`vertical = true` は縦の深さ（距離に目の向きの y の大きさを掛ける）
- 色は「画面の値」（Spec のほかの色と同じ）で、**1 を超える明るさは場面の描き先が `Rgba16Float` の時だけ**残る。`Rgba8` の場面では 1 で頭打ちになる
- **読めない所の値**: `SceneColor` は 0・`SceneDepthDifference` は 1000（奥に何も無い扱い）。2D の Spec・後がけ・ビルボード・写しを作れない場面で、その材質の鍵ごとに 1 回知らせる。奥に何も無い画素の `SceneDepthDifference` も 1000
- これらを読む材質は、描き手が**不透明の物の後・半透明の物の前**に描く（不透明なら深度を書く）。**影の地図には描かない**（`withInstanceCastShadows` を書き忘れても底に影を落とさない）。光を当てる `Out` の色には置かず、`withEmission` に置く
- `PostStack.withDistortion` との使い分け: 画面全体（陽炎の場面・水の中の場面）は後がけの `withDistortion`、場所に付いた物（ガラスの板・陽炎の板・水面）は `SceneColor`。`SceneColor` は奥行きを見て手前の物を歪めない。`PostStack.Read.SceneColor`（後がけの宣言）と `ShaderDoc.Field.SceneColor`（材質の葉）は別の型

### 映らない・弱く映る物

| 物・場面 | 起きること |
|---|---|
| MSAA の描き先（`RenderTarget.withMsaa`） | 写しは標本をまとめた色と、標本 0 の奥行きから作る（縁の画素の色は 1 標本ぶんの代表）。スマホは標本の書き出しと読み戻しが重い（「[細い物の欠けを抑える](#細い物の欠けを抑えるmsaa)」） |
| `staticGroup` の中の、写しを読む材質 | 写しの後に描く（読まない行は写しの前）。写しに入る |
| デカールの板（写しを読む材質のある場面） | 写しの前に描くので、水・ガラス越しにも見える。**制限 2 つ**: 写しを読む材質に貼ったデカール（水面・ガラスの板）は材質に塗りつぶされて見えない（`Decal3d` が組む時に 1 回知らせる）／デカールの板は半透明の行の中で先に描くので、デカールより奥にある半透明の板（深度を書かない）は、デカールの上に重なる。写しを読む材質の無い場面は今までの順（半透明の行の並び）のまま |
| 写しの後に描く物どうし（水・ガラス・柔らかい粒子） | 互いを写さない（Godot・Unity と同じ） |
| `Rgba8` の場面 | 写しの色が 1 で頭打ちになる（屈折の向こうの灯りが白く平らになる） |
| `Rgba16Float` に描けない機種（WebGL2 で `EXT_color_buffer_float` が無い） | 写しを作らず葉は読めない所の値。`@screen-effects-no-float-target` を 1 回知らせる |
| 窓へ直に描く場面で写しを読む材質がある時 | 内側の描き先（標本なし）へ描いて窓へ写し戻すので、窓の MSAA が効かない |
| 透けて見える底（SSAO の場面） | 水面の AO が掛かり、底の隅の暗がりが消える |

## 濡れた床と水面の映り込み（画面の上の映り込み）

濡れた石畳・磨いた床・氷・水面に、周りの柱や灯りを映す。材質に付けると、描き手が**不透明の写し**の上で反射の線を辿り、当たった所の色を環境マップ（無ければ空）の映り込みと混ぜる（Unity の SSR・Godot の SSR に当たる。場面ごとの後がけではなく**材質ごと**）。

```flix
// 読み込みで 1 回作って Resources に持つ（毎コマ作らない）
let wetStone = Scene3d.texturedMaterial("tex3d:cobble", ShaderDoc.FilterMode.Nearest)
    |> Scene3d.withMetallicRoughness(0.0, 0.15)
    |> Scene3d.withReflections(Scene3d.Reflections.ScreenSpace);
```

- `Scene3d.Reflections` = `EnvironmentMap`（既定・今の映り込み）| `ScreenSpace`。`ScreenSpace` は `withMetallicRoughness` のある材質だけに効く（無い材質に付けると映り込みが出ないので、材質ごとに 1 回知らせる）。後に呼んだ方が勝つ
- 反射の線を、画面の上で等間隔に 16 歩進む。面を通過した区間を 4 回二分して交点を求める。画面の端、視点へ戻る方向、交点と面の距離差が大きい場所では環境マップの重みを増やす。場面の縮尺には左右されない。
- 交点の色は周囲の 2 × 2 画素から補間する。輪郭で別の物の色が混ざらないように、深度差が大きい画素の重みを減らしてから正規化する。roughness が 0.24 から 0.30 に近づくにつれて環境マップへ移り、0.30 を超えると探索を省く。
- **粗い面ほど、また当たった物が遠いほど、映り込みが広くにじむ**（柱の根元はくっきり、上へ離れるほどぼける）。写しの色を半分ずつ縮めた絵を多くて 6 段作り、交点までの距離と roughness の 2 乗から決めた広さに合う段を読む。縮める時は線形の光に戻して平均し、奥に何も無い画素は色に入れず、その割合だけ環境マップへ移す。にじみの調整の値は無く、広さは Blender Cycles の roughness 0.1・0.24 の絵に合わせてある
- WebGPU の、流れる法線を重ねた透ける水は、このぼかしを使わず、反射の向きを少しずつ揺らして前のコマと混ぜる。GL の水とは細かい所の絵が違う
- GPU の法線マップ付き PBR では法線の画素間の変化から粗さを補正する。細いハイライトのちらつきを抑えるため、法線の変化が大きい場所では SSR の寄与も下がる。CPU の描画では材質の粗さをそのまま使う。
- **`ScreenSpace` の物どうしも映る**: 映り込みだけを読む不透明の物は、写し 1 の前に環境マップの映り込みで 1 回描き、写しの後に描き直す。写るのは環境マップの映り込みの姿なので、合わせ鏡のような繰り返しは映らない。色の描画がこの物の分だけ 1 回増える（staticGroup・MultiMesh も同じ）
- **写しは 2 段**: 映り込みだけを読む不透明の物（濡れた床）は写し 1（ビルボードまでの不透明の物と、環境マップの映り込みで描いた濡れた床）を読み、奥が透ける物（水・ガラス）は写し 2（濡れた床も入る）を読む。だから**濡れた床の映り込みが水面の屈折・映り込みにも写る**。両方の組が視錐台の中にある時だけ写しを 2 回作る
- 映り込みだけを読む材質は**影を落とす**（奥が透ける材質と違い、影の地図に描く）
- `PostStack` の画質が **Low** の時は、PostStack が一番大きい 3D の場面に入れる印で材質の `ScreenSpace` を辿らず環境マップへ戻す（屈折と `SceneDepthDifference` は切らない）。AO の無い PostStack でも Low なら切る。**PostStack の無い場面では切れない**（ほかの 3D の場面にも効かない）
- 重さ（推測・S24 の実機で測り直す）: SSR を付けた物の全部の画素が 16 歩 + 4 回を払う。画面の 6 割の床で GPU +1.2〜3 ms（描き先 960 × 540）。写しの 2 段目は全画面の pass が 1 回増える（+0.2〜0.5 ms）。写しの前に 1 回描く分は、机の板と刃に付けた場面（2560 × 1600・M5 Pro・WebGPU）で GPU +1.5 ms（実測）
- gl-parity の `screenReflection3d`（低い角度と上からの床に柱と光る箱が映る）・`screenReflectionMutual3d`（濡れた床に `ScreenSpace` の柱が映る。Msaa は 4 標本）・`screenReflectionVersions3d`（cutout・骨つき・風・網目の透過・staticGroup）・`screenReflectionRough3d`（粗さ 0.2 と 0.24 の床のにじみ）・`opaqueCopyTwoStage3d`（濡れた床の脇の水・床に貼ったデカール）で見る

### 映らない・弱く映る物（映り込み）

| 物・場面 | 起きること |
|---|---|
| 映った物の中の映り込み（濡れた床に映る、`ScreenSpace` の塗装の車の映り込み） | 環境マップの映り込みで映る（画面の上の映り込みの繰り返しは映らない） |
| `ScreenSpace` の面と同じ深さに重ねた面（床と同じ高さの標示の板） | 描き直しで `ScreenSpace` の面が上に出る。少し浮かせるか `Decal3d` を使う |
| 奥が透ける物（水・ガラス・柔らかい粒子） | 濡れた床には映らない（写し 2 の後に描く） |
| 半透明の物・加算の光の板・デカールの板 | 映らない（写しの後に描く）。デカールは濡れた床に貼ってもその床の映り込みには入らない |
| 画面の外・手前の物に隠れた所 | 当たらず、環境マップのまま（画面の端の 1 割で絞る） |
| 細い物・遠くの薄い物 | 画面の上を 16 歩で進むので、歩の間にある細い柵や柱は抜けることがある |
| 粗い面に映った物の輪郭 | にじみは写しの上の隣の色で作るので、映り込みの中でだけ隣り合う物（手前の物と、その向こうに映る壁）の境はくっきり残ることがある。線を面の凹凸に沿って何本も飛ばす本物の反射より弱いにじみになる |
| 距離の霧のある場面 | 写しの色は霧を掛けた後の色なので、映り込みにも霧が 1 回掛かり、そこへ床の自分の霧がもう 1 度掛かる（遠くの映り込みが少し霞む） |

## 水（池・運河の板）

池・運河の平らな板を水にする。底が透けて屈折し、深いほど赤から先に抜けて青緑に寄り、岸と柱の根元に泡が立ち、灯りと岸が映る。
部品は上の 3 節（流れる法線マップ・奥を読む・画面の上の映り込み）で、`Water3d` はそれを Doc の値で組む `engine_world` の入口。

```flix
// 読み込みで 1 回: Doc を読み、材質を作って Resources に持つ（毎コマ Water3d.material を呼ばない）
let water = Water3d.loadOr("assets/canal.water.json");           // 無ければ Water3d.defaults()
let waterMat = Water3d.material(water);
// 置いた物（staticGroup に入れてよい・毎コマ変わるのは場面の time だけ）
let canal = Scene3d.meshInstance(waterMesh, Mat4.identity()) |> Scene3d.withMaterial(waterMat);
// 値をコードで少し替える
let calm = Water3d.material({ roughness = 0.03 | Water3d.defaults() });
```

- `Water3d.Settings`（Doc と同じ欄・`docs/water.schema.json`）: `normalTexture`・`flowA`・`flowB`（`Scene3d.NormalLayer`）・`shallowColor`・`deepColor`・`absorption`（色ごと・**線形の量で 1 m あたり**）・`refraction`・`roughness`・`foamWidth`（m）・`foamColor`・`unitsPerMeter`・`waves`（`Scene3d.Waves`・長さは m・既定は高さ 0 で揺らさない）・`crestFoam`・`crestStart`。全部の欄を書かず `{ 欄 = 値 | Water3d.defaults() }` で替える（欄を足しても壊れない。Doc に無い欄は欄ごとに既定値で読む）
- `Water3d.material` が組む物: 不透明の材質・`withMetallicRoughness(0, roughness)`・`withNormalLayers(normalTexture, flowA, Some(flowB))`・`withReflections(ScreenSpace)`。底の色は `SceneColor` を線形に直して「深さで残る割合 × shallowColor」を掛け、画面の値へ戻して emission に置く。底の色には（1 − Fresnel）も掛かり（F は光の式の映り込みと同じ式・F0 4%）、映り込みが強い浅い角度で底が透けすぎない。光を当てる色は deepColor × (1 − 残る割合) に岸の泡を重ねる。**写しを読む不透明の材質なので影の地図に入らない**
- 泡: 縦の深さが `foamWidth` より浅い所に、世界の位置で読んだ雲状の模様で崩した泡が出る（柱の根元も同じ）。`foamWidth = 0` で泡なし
- 波（海）: `waves` の高さ（amplitude）が 0 より大きいなら板の頂点を Gerstner 波で揺らす（上の「波で揺らす」。`Water3d.material` が m を場面の長さへ直し、速さに √unitsPerMeter を掛けて `Scene3d.withWaves` に渡す）。
  `crestFoam`（0..1）が 0 より大きいと、頂点を動かした高さ（ShaderDoc の `PositionOffset` の Y）÷ amplitude が `crestStart` を超えた山の先ほど濃く（crestStart + 1 で一番濃い・`crestFoam` がその濃さ）、波の幅ほどの模様で筋に崩した泡が乗る。0.3 前後で淡い泡（0.6 を超えると山の面が白く見える）。
  岸の泡と波の頂の泡は a + b × (1 − a) で重ねる。`crestFoam = 0`（既定）の水の材質の木は、欄を足す前と同じ
  （例: `{ waves = { direction = Vec2.v2(0.3, -1.0) | Scene3d.waves(18.0, 0.35) }, crestFoam = 0.6 | Water3d.defaults() }`）
- 長さ: `SceneDepthDifference` は場面の長さ、Settings は m。`unitsPerMeter` で直す。映り込みの辿りは場面の長さ 1 = 1 m のまま
- 場面の描き先が Rgba16Float でないと透けと映り込みは弱い（上の「奥を読む」「映らない・弱く映る物」）。Low の PostStack では映り込みが環境マップへ戻る
- 手書きの Spec で水を組まない・毎コマ法線マップの絵を作らない。形は作らない（今の `ChunkMesh` のような上の面の板に付ける。uv は法線マップを読む向き）
- gl-parity の `water3d`（低い角度と上からの坂の岸の水・柱・底の市松）で見る

## デカール（壁・床に血・汚れ・弾痕・標示を貼る）

形を作り直さずに、壁・床・道の上へ薄い板（mesh decal）を貼る（Unreal の mesh decal・Bevy の ForwardDecal と同じ考え）。ゲームが見るのは 3 つ:

| API | いつ使うか |
|---|---|
| `Decal3d.Decal`（record） | 貼る材質・点・面の向き・大きさ・回り・atlas の矩形・角の上限・浮かせる量 |
| `Decal3d.decal(材質, 点, 面の向き)` | 既定値から作る（大きさは `{ size = … \| Decal3d.decal(…) }` で替える） |
| `Decal3d.buildInstances(デカールの列, 的の列)` | 的の三角形を箱で切って、板の置いた物の列を返す。**読み込みか当たった時に 1 回**呼び、結果を Resources に持って `instances` に足す |
| `Decal3d.contactShadow()` | 動く足や荷物に使う柔らかい接地影。読み込み時に関数を作り、毎フレーム `shadow(world, density)` でインスタンスを作る。半径 1 の XZ 平面を行列で拡縮し、床の傾きに合わせて面から少し浮かせる。中心の濃さは 0〜1。段差の端ではクリップしない |

```flix
// 読み込みで 1 回: 壁と床（staticGroup に入れる前の置いた物）に、1 枚の atlas から血と汚れを貼る
// atlas は読み込んだ絵（Texture3d）。名前は字で書かず Texture3d.name で引く（"tex3d:" の後ろは絵の中身の hash）
let blood = Scene3d.texturedMaterial(Texture3d.name(atlas), ShaderDoc.FilterMode.Linear);
let decals = { size = Vec3.v3(0.8, 0.8, 0.4), uvRect = { position = Vec2.v2(0.0, 0.0), size = Vec2.v2(0.5, 0.5) } | Decal3d.decal(blood, point, Vec3.v3(0.0, 0.0, -1.0)) }
    :: { rotation = 30.0, uvRect = { position = Vec2.v2(0.5, 0.0), size = Vec2.v2(0.5, 0.5) } | Decal3d.decal(blood, floorPoint, Vec3.v3(0.0, 1.0, 0.0)) } :: Nil;
let plates = Decal3d.buildInstances(decals, wallsAndFloor);   // Resources に持つ
// 毎コマ: 板を instances に足し、絵を場面の textures に載せる（載せない名前は 0 で読まれ、半透明の板は消える）
{ instances = wallsAndFloor ::: plates, textures = atlas :: Nil | Scene3d.scene(camera, size) }
// 撃った所: Ray3d の RayHit の点と面の向きをそのまま渡し、当たった時に 1 枚ずつ作って控えに足す
let hole = Ray3d.pickNearest(ray, 50.0, targets) |> Option.map(match (_, hit) -> Decal3d.decal(bulletHole, hit#point, hit#normal));
```

- 箱は `center` から `−normal` の向きへ投げ、奥行き（`size#z`）の半分ずつ前後へ延びる。`angleCutoff`（度）を超えて斜めの面には貼らない
  （床に投げた血が壁を這い上がらない）。板は面の向きへ `offset`（既定は幅と高さの短い方の 1%・場面の長さ）だけ浮かせる
- 板は (的, 材質) ごとに world の座標の 1 つの形へつなぎ、形の中はデカールの列の順（**列の後ろが上**）。名前は `<的の名前>:decal`。
  **重ねる物は同じ材質（atlas の `uvRect`）にまとめる** — 違う材質の板どうしは物の境界の真ん中で並ぶので、歩くと前後が入れ替わりうる
- `blend` も `cutout` も偽の材質は半透明にする（不透明の板は下の面と奥行きを奪い合う）。cutout の板は不透明の物と一緒に描くので
  `staticGroup` に入れてよい。半透明の板は staticGroup でまとまらないので `instances` へ
- 骨つきの的と半透明の的には貼らずに 1 行言う（動く物に貼るのは範囲の外）。大きな 1 枚の床は、板の形も大きくなってほかの半透明の物との並びが
  崩れやすいので、的を部屋・区画ごとの part に分けておく
- 重さは「箱が掛かる的の三角形の数 × デカールの数」（10 万三角形の的に 1 枚で JVM 約 3.7 ms）。**毎コマ呼ばない**
- 板は的の tint・頂点の色・lightmap（uv2 に的の矩形を掛けた物）を写すので、ベイクした明るさの壁に貼っても同じ明るさに見える。
  材質の無い的（頂点の色だけ）に絵つきの板を貼ると、頂点の色を線形へ戻す前に掛けるぶん板の方が少し明るく見える
- 半透明の板も **画面の上の SSAO を受ける**（ほかの半透明の物は受けない。板は真下の不透明な面に貼りつくので、mask の値がちょうどその面の値）。
  隅の暗がりの上の血だけが明るく浮かない
- ブラウザ版: SSAO を掛ける場面の板は材質の版の鍵 `+ab` を使う。PC で遊んで `web/shader-variants.json` に記録してから書き出す
  （記録に無い鍵は頂点の色で描かれる。「[ブラウザ版のシェーダー](#ブラウザ版のシェーダー書き出しの時に作る)」）
- gl-parity の `decal3d`（壁と床の角・atlas の 3 枚・頂点の色の的・lightmap の的・cutout の板）と `decalAmbientOcclusion3d`（SSAO の隅の上の板）で
  GL と CPU の違う画素の数を見る

## TAA とカメラモーションブラー

通常の App でカメラの履歴を自動管理する場合は `withTaa` を使う。単一の全画面 Native 3D シーンで有効。次の例では手前 3.12 m の機体を履歴の対象から外し、背景では最大 76% の履歴を使う。

```flix
PostStack.preset(PostStack.Preset.Neutral)
    |> PostStack.withScreenSpaceGi(0.88)
    |> PostStack.withTaa(0.76, 3.12)
```

- 自動 TAA は描画したフレームのカメラを骨組みと一緒に保存する。初回、サイズ変更、大きな視点移動や画角変更では履歴の重みが 0 になる。動く物体のモーションベクトルは使わないため、強い色変化では履歴を弱める。独自に描画する場合は `PostStack.buildReusingAt` に物理画素数と前回の骨組みを渡す。
- `withScreenSpaceGi` は直接光を含む画面の色と距離用の深度から、拡散反射を 1 回近似する。強さは 0〜2、既定は 0。半解像度で 12 点を調べ、深度の近い画素を使って等倍で線形合成し、TAA に渡す。画面外や遮蔽物の裏からの光にはライトマップや環境光を併用する。TAA と独立して使用でき、深度は SSAO と共有する。

手動でサンプルやカットを制御したい場合は次の指定を使う。`withTaa` と `withTemporal` は後から指定した方が有効。

`PostStack.withTemporal` に前回のカメラと描画先の実寸を渡す。既定は両方オフ。
全画面を覆う `Resolution.Native` の 3D 場面 1 枚を world に置き、HUD は後から合成する。
複数の場面、部分表示、クリップ、2D との混在では適用しない。

```flix
let stack = PostStack.preset(PostStack.Preset.Neutral)
    |> PostStack.withTemporal({ frame = frameIndex, previous = lastCamera, pixels = renderSize,
                                historyWeight = 0.72, shutter = 0.38, protectNear = 0.0 });
PostStack.build({ size = design, clear = Color.rgb(0.0, 0.0, 0.0), world = Render.scene3d(Vec2.zero(), scene) :: Nil }, stack)
```

- `frame` は描画ごとに進める 0 始まりの連番。`previous` は前に描いたジッター適用前のカメラ。初回、カメラカット、リサイズ、効果の切り替え、描画の中断後は `None` にして履歴と速度をリセットする。`pixels` は実際のカラーターゲットの幅と高さ。0 以下は無効。
- `historyWeight` は履歴の最大比率（0〜0.98）。0 でジッターと TAA を切る。色と深度を同じ 4 点パターンでずらして描き、前の画面へ再投影し、履歴を現在の中心と上下左右の色の範囲に収める。画面外・カメラの後ろ・無効な履歴には現在の色を使う。FXAA は独立した設定で、重ねたくなければ `withFxaa(false)`。
- `shutter` はフレーム間隔に対する露光時間の比（0〜1）。0 でブラーを切る。ジッターを除いた移動方向に 5 点を読み、深度差が大きいサンプルは中心色に戻す。履歴にはブラー前の色を使う。
- `protectNear` は追走カメラの自車など、手前の履歴とブラーを抑える距離。0 で保護なし。単位は場面の長さ。遠くの動く物体、半透明、反射の速度はカメラの再投影と一致しないので、残像が目立つ場合は履歴比率を下げる。この方式では物体ごとのモーションベクトルを作らない。
- どちらかを使うと距離用の深度パス（SSAO と共有）を作り、効果ごとに全画面パスを 1 回追加する。TAA には同じ描画コンテキストでの連続した履歴読み出しが必要。単発のヘッドレス出力では履歴は蓄積されない。分割収録では直前の数フレームから再描画する。

## 細い物の欠けを抑える（MSAA）

手すり・金網・電線のような細い物は、画素の真ん中に掛からないと抜け、歩くとちらつく。場面を描く Pass に標本を持たせる:

```flix
let plan = { targets = Map#{ "scene" => RenderTarget.withMsaa(4, RenderTarget.windowDescriptor() |> RenderTarget.withHdr) }
           | Render.passPlan(scenePass :: Nil) };
```

- `RenderTarget.withMsaa(n, d)`: n は 1・2・4・8（ほかは近い下の値。GPU の上限 `GL_MAX_SAMPLES` でも頭打ち）。Pass を読む前に標本の平均へ
  まとめる（resolve）ので、読む側は今までどおり Pass の名前で読む。2D と 3D の両方に効く（その Pass に描く物の全部の縁）
- cutout の材質は、その Pass では discard でなく **alpha to coverage** で抜く（金網・葉の縁が 1 画素の幅でなめらかになる）。
  Output.Depth（ピントの Pass）と影の地図は今の discard のまま
- **画面なしの描き出し（CPU）は MSAA をしない**（絵は MSAA の無い絵のまま。agent-eval と render-loop の絵は縁が固い）。FXAA の Pass は CPU でも効く
- 窓そのもの（Pass を使わない 3D）には掛けない。窓の MSAA は 2D の縁も変えるので口を作っていない
- Design の解像度の場面（`Resolution.Design`）には掛からない（ドット絵と画素をそろえる場面に縁のならしは要らない）
- 重さ: 色と深度の置き場が標本の数の倍（1920 × 1080 の Rgba16Float で 4 標本なら色 約 63 MB・深度 約 32 MB）。塗りは縁の分だけ増える。
  効き目と GPU の時間は `App.withDiagnostics()` の `gpuPasses`（Pass ごと）で見比べ、切れるようにしておく
- 既定は 1（今までどおり）
- 写しを読む材質（水・ガラス・柔らかい粒子）がある場面でも標本つきの描き先に描ける。写しは「標本つきの色を、描き先と同じ形式の絵へまとめた物」と「標本 0 の奥行き」から作る。
  **スマホ（タイルで描く GPU）は標本つきの色と深度を写しの前後で書き出して読み戻す**（960 × 540・4 標本・RGBA16F で 1 往復 色約 16.6 MB + 深度約 8 MB・推測）ので、
  写しを読む場面は MSAA を切るか FXAA の Pass にする。自動では切らない（細い物の欠けが写しを読むコマだけ出て、見た目が揺れる）。窓へ直に描く場面は写しを読む時に内側の描き先（標本なし）へ描くので MSAA が効かない
- gl-parity の `opaqueCopyMsaa3d`（4 標本の Pass・GL と CPU は縁の画素の差だけ）・`opaqueCopyStatic3d`（staticGroup の水と床）・`opaqueCopyDecal3d`（写しの前のデカール）で見る

## 画面の歪み（熱のゆらぎ・水の中・魔法）

火山の陽炎のように、時間で流れるノイズで画面の絵を読む位置をずらす。PostStack の欄の 1 つで、3D の場面にも 2D の View にも掛かる（HUD には掛からない）:

```flix
// 読み込み時に作り、Resources の post に保存する。
let post = PostStack.preset(PostStack.Preset.DuskOutdoor)
    |> PostStack.withDistortion(Some({ mask = PostStack.DistortionMask.BottomBand({ top = 0.5, soft = 0.3 }) | PostStack.distortion() }));

// App の組み立て時
app |> App.withPostStackParams(Resources.read((res, _) -> res#post),
    Resources.read((_, w) -> PostStack.noParams() |> PostStack.withParamsTime(Clock.nowOf(w#playClock))))
```

- `strength` = ずらす最大の量（design の px・x と y 別）・`noiseSize` = ノイズの粒（design の px・縦横比を直した丸い粒）・
  `speed` = 模様が流れる速さ（px / 秒・y は下が +。陽炎は上へ流すので負）
- `mask`: `Full`（画面全体）・`BottomBand({ top, soft })`（上から top で 0、top + soft で 1。地面から立つ陽炎）・`Texture(名前)`（project.json の絵か Pass の r を重みに。
  画面いっぱいに引き伸ばして読む。無い名前は歪まない）
- 時刻は `withTime` で渡す（渡さなければ止まった模様）。遊びの時計を渡せばポーズで止まり、描き出しは決まった時刻で同じ絵になる
- 毎コマ動かしてよいのは `strength` と時刻（Param で渡る。溶岩に近づくほど強める、など）。`noiseSize`・`mask` を動かすと描き手が program を作り直す
- 掛かる順は後がけの一番先（自分の BeforeBloom の Pass の後・奥行きのぼかしとブルームの前）。ぼかしの奥行きの絵は歪めないので、ぼけの縁が strength px ほどずれる
- `strength` が x・y とも 0 か `noiseSize` ≤ 0 なら Pass を足さない（使わない時の絵と DrawHash は前と同じ）
- 3 つの描き手（GL・WebGPU・CPU）は同じ Spec を読む（新しい式は無い）。揺らぎの模様は向きと長さの違う波を 4 本ずつ重ねた物で、hash のノイズ（Fbm）を使わないので
  GPU の float32 と CPU の Float64 でも同じ模様になる（bench/scene3d の部屋で GL・WebGPU・CPU の絵の PSNR は 61〜67 dB。歪みなしの描き手どうしの差は 60 dB）。
  流した位相は CPU で 2π に折り返して渡すので、長く遊んでも崩れない
- 重さ: 960×540 の窓（M4 Pro・GL の GPU 時間の query）で後がけ全体が 0.71〜0.77 ms → 0.78〜0.86 ms（+0.1 ms ほど）。スマホは【未測定】
- 確かめの入口: bench/scene3d の `make haze-video`（`FGE_GPU=on` で GL・`FGE_PNG_PAINTER=webgpu` で WebGPU・`FGE_GPU=off` で CPU）・`make run POST=haze`
- 値は post.json の `distortion` でも書ける（schema は [post.schema.json](post.schema.json)）
- Unity の Lens Distortion（樽型の歪み）とは別物。Unreal・Unity HDRP の Distortion（読む位置をずらす屈折）と同じ系統

## 地面を這う霧（高さの霧・街灯のにじみ）

夜の町の低い霧。地面の近くほど濃く、遠いほど濃くなり、むらがゆっくり流れ、点光源のまわりの霧が明るくなる。PostStack の欄の 1 つ:

```flix
// 読み込み時に作り、Resources の post に保存する。
let post = PostStack.preset(PostStack.Preset.NightOutdoor)
    |> PostStack.withHeightFog(Some({ color = Color.rgb(0.42, 0.46, 0.56), density = 0.05, heightFalloff = 0.15, maxOpacity = 0.92,
                                      noise = Some({ size = 40.0, amount = 0.6, speed = { x = 10.0, y = 4.0 } | PostStack.fogNoise() }), lightGlow = 0.5
                                      | PostStack.heightFog() }));

// App の組み立て時
app |> App.withPostStackParams(Resources.read((res, _) -> res#post),
    Resources.read((_, w) -> PostStack.noParams() |> PostStack.withParamsTime(Clock.nowOf(w#playClock))))
```

効果の値は既定値の関数から欄を書き替えて作る（`PostStack.bloom()`・`vignette()`・`colorGrade()`・`distortion()`・`heightFog()`・`fogNoise()`。
post.json で効果の欄を書いた時の出発点も同じ値）。字で全部の欄を書かないので、欄が増えても書き直さなくてよい。

- 式は Unreal の Exponential Height Fog と同じ（名前もそろえた）: 高さ y の濃さ = `density × e^(−heightFalloff × (y − baseHeight))`。目から面までその濃さを積み、
  `1 − e^(−積んだ量)` だけ `color` に寄せる（`maxOpacity` で上限）。`startDistance` までは積まない
- 長さは Scene3d の場面の長さ（Blender の 1 m を 16 にした場面なら、地面から 0.4 m で e 分の 1 に薄くするには `heightFalloff = 1 / (0.4 × 16)`）
- `noise`: むらの大きさ（場面の長さ）・揺らす割合・流れる速さ（x と z）。遠くでは細かい波がちらつかないよう、粒の 24 倍の距離で消える
- `lightGlow`: 場面の `pointLights` の目に近い 8 つのまわりの霧を明るくする（届く距離の 0.2 倍を画面へ写した半径のにじみ・灯りの高さの霧の濃さで強さが決まる・
  灯りより手前に面があればにじまない・目の前の灯りを先に選ぶ）。Unreal の体積の霧（Volumetric Fog）の光の散らしの、安い代わり
- 3D の場面の奥行きの絵（目からの距離・窓の画素）を PostStack が作って読む。奥行きの絵のために場面がもう 1 回描かれる（bench/scene3d の部屋で draw call 10 → 20）。奥行きのぼかし（`withDepthOfField`）と同じ奥行きの絵を使うので、両方掛けても 1 回。DoF が `DepthBand` の時だけ、霧は目からの距離の絵をもう 1 回描く。
  奥行きの絵に入らない半透明の物はその奥の面の霧が掛かる。3D の場面の矩形の中の 2D の絵は、その下の 3D の奥行きで霧が掛かる（字の窓は `App.withHudView` に置く）。矩形の外には掛からない
- 何も描かれない空の画素は camera の far まで積む（Unreal と同じく地平の近くの空が霧の色に染まる）。far を大きくすると空が霧の色ばかりになる。
  `skyAffect`（Godot の fog_sky_affect。既定 1）でその霧の濃さに掛ける割合を下げられる（0 で空は霧なし・地面の霧は変わらない）。空の画素は奥行きの絵が 1 の所。下げると、far で切れた地面の端（霧の濃い地平）と澄んだ空の境に段が出る（Godot も同じ）。地平を霧の色で溶かすなら 1 のまま
- `sunScatter`（Godot の fog_sun_scatter。既定 0）: 太陽（`directionalLight`）の方を見る画素ほど、霧の色に `sunScatter × 太陽の色` を足す（見る向きと太陽への向きの内積の 8 乗の重み）。
  夕方の逆光の空気・太陽のまわりの明るい霞。太陽の intensity は読まない（Physical の光の照度を 0..1 の霧の色と足せないため）。太陽の無い場面では何も足さない。
  `lightGlow`（点光源の画面の上のにじみ）とは別の欄: あちらは灯りの位置のまわりの丸いにじみ、こちらは見る向きだけで決まる霧の色の明るさ
- 掛かる順は後がけの一番先（自分の BeforeBloom の後・画面の歪みの前）。霧の中の明るい灯りにもブルームが掛かる
- 毎コマ動かしてよいのは色・濃さ・高さの落ち方・`startDistance`・`maxOpacity`・`noise.amount`・`lightGlow`・`sunScatter`・`skyAffect` とカメラと灯りと太陽の向き（Param で渡る）。
  `noise.size` を動かす・`sunScatter` が 0 とそれ以外の間・`skyAffect` が 1 とそれ以外の間を行き来すると program を作り直す（既定の値の時は式を置かないので、使わない時の絵と DrawHash は前と同じ）
- `density` か `maxOpacity` が 0 以下なら Pass を足さない（使わない時の絵と DrawHash は前と同じ）
- 3 つの描き手は同じ Spec を読む（e^x は `(1 + x/32)^−32` で近づける・むらは歪みと同じ波の和）。bench/scene3d の部屋で GL・WebGPU・CPU の絵の PSNR は 59〜66 dB（霧なしの描き手どうしの差と同じ）
- 重さ: 960×540（M4 Pro・GL）で GPU +0.04〜0.09 ms・1 コマの CPU +0.3〜0.5 ms（奥行きの絵の分）。スマホは【未測定】
- 確かめの入口: bench/scene3d の `make haze-video LOOK=fog`・`make run POST=fog`
- 材質の式の中の霧（`Environment3d.fog` の DistanceFog）とは別物で、両方掛けてもよい（DistanceFog は物ごと・HeightFog は画面全体の後がけ）

### 明るい所へ入った直後の白飛び（ExposureAdaptation）

```flix
// World に ev を持つ。dt は実時間（ポーズ中も目は慣れる）。
let ev = ExposureAdaptation.step(ExposureAdaptation.defaults(), dt, ExposureAdaptation.evOf(placeBrightness), w#ev);
PostStack.withExposure(ExposureAdaptation.computeExposure(ExposureAdaptation.defaults(), ev), stack)
```

- 絵を測らない（ゲームが場所ごとの狙いの明るさを持つ）。3 つの描き手と描き出しで同じ値。明るくなる時は `speedUp`（既定 3/秒）、暗くなる時は `speedDown`（1/秒）で寄る
- 露出はブルームの後に掛かるので、白飛びの間もブルームが光り始める明るさは変わらない

## 画面の上の技（SSAO）

GPU の接触影には、既定の SSAO に加えて `{ gtao = true, radius = 0.225, intensity = 1.08, taps = 16 | PostStack.ambientOcclusion() }` で GTAO を選べます。JSON では ambientOcclusion.gtao に true を指定します。4 サンプルごとに 1 断面、最大 4 断面で、両方向の地平線まで光の遮られた角度を積分します。画面外の物体には作用しません。CPU 描画は SSAO を使用します。既存コードでレコードを全欄指定している場合は gtao = false を足すか、既定値を更新してください。

家具の足元・部屋の隅・物の接する所を暗くする（Godot の Environment の SSAO・Unity URP の SSAO と同じ物）。PostStack の欄の 1 つ:

```flix
// 読み込み時に作り、Resources の post に保存する。
let post = PostStack.preset(PostStack.Preset.NightOutdoor)
    |> PostStack.withAmbientOcclusion(Some({ radius = 0.5, intensity = 2.0 | PostStack.ambientOcclusion() }));

// App の組み立て時
app |> App.withPostStackParams(Resources.read((res, _) -> res#post), _ -> PostStack.noParams())
```

post.json なら `"ambientOcclusion": { "radius": 0.5 }`（null で外す）。値は `ScreenEffects3d.AmbientOcclusion`（PostStack.AmbientOcclusion は同じ型）:

- `radius`（m）・`thickness`（m・これより離れた点は数えない）は場面の `unitsPerMeter` を掛けて使う。`intensity`・`power` で暗さ、`taps`（4〜16）で 1 画素の点の数、
  `scale`（0.25〜1）で mask の解像度、`lightAffect`（0..1）で直接光（点光源・スポット・太陽）にも掛ける割合
- 掛かるのは環境の光（ambient・hemisphere・景色の拡散の光）と lightmap にベイクした光。環境マップの映り込みと半透明の物には掛からない（デカールの板だけは半透明でも受ける。「[デカール](#デカール壁床に血汚れ弾痕標示を貼る)」）
- PostStack が場面の色より先に奥行きを R32Float の Pass（`ps_depth_far`・目からの距離 / far の面の遠い隅までの距離）へ描き、3D の描き手が場面の色を描く前に
  mask → 横のぼかし → 縦のぼかしを描いて、材質の frag が画面の位置で読む。霧と Physical の奥行きのぼかしも同じ 1 枚を読む（場面を 3 回描かない）
- View の絵の一番大きい 3D の場面 1 つにだけ掛かり、`Resolution.Native` の場面だけ（Design の場面は掛けずに `Issue.AmbientOcclusionNeedsNative`）
- `PostStack.withDebugView(PostStack.DebugView.AmbientOcclusion)` で mask だけを灰色で見る（白 = 暗くしない）
- 3 つの描き手: GPU（GL・WebGPU）は render_gl の `Render3d.ScreenPasses` の AST・CPU は `SoftRaster3d.ScreenEffects` の同じ式の Flix。式と表の値は `ScreenEffects3d` の頭。
  gl-parity の `ambientOcclusionMask3d`（mask だけ）・`ambientOcclusion3d` と、霧・奥行きのぼかしとの組 3 つで違う画素の数を見る
- R32Float の Pass を作れない WebGL2（`EXT_color_buffer_float` が無い）は技を切って `@screen-effects-no-float-target` を 1 回知らせる
- 重さ: 奥行きの場面の draw が 1 回増え（霧かぼかしがあれば増えない）、mask の 3 回の全画面の三角形が増える（docs/performance.md）。Low の画質は mask を半分・6 点に抑える

## PS1 風の描き方（色の丸めとディザ・頂点の揺れ・アフィンの uv）

場面ごとに `psx` で指定する。既定は全項目が無効で、通常の描画と同じプログラムを使う。

```flix
let base = { resolution = Scene3d.Resolution.Design | Scene3d.scene(camera, size) };
// 15 ビットの色と PS1 のディザ
let color = { psx = { colorDepth = 5 | Scene3d.psxOff() } | base };
// 頂点の揺れと弱いアフィンも足す
let custom = { psx = { vertexSnap = 1.0, affineTextureMapping = 0.35 | color#psx } | color };
// PS1 の GPU に近いプリセット
let preset = { psx = Scene3d.psxPreset() | base };
```

| 欄 | 値 | 効き方 |
|---|---|---|
| `colorDepth` | 0（切る）・1〜8（PS1 は 5） | 色の 1 成分を何ビットに丸めるか。5 で 15 ビットの色 |
| `dither` | `Psx`（既定）・`Bayer4x4`・`Off` | 丸める前に足すディザの表（4×4 の格子）。`Psx` は PS1 の GPU の表（8 bit の値に −4〜3） |
| `ditherStrength` | 0 以上（既定 1） | ディザの量に掛ける数。0 でディザなし |
| `vertexSnap` | 0（切る）・格子の画素（1 = 1 画素） | 投影した頂点の x・y を描き先の画素の格子に丸める。2 で 2 画素の格子（揺れが大きい）。奥行きは丸めない |
| `affineTextureMapping` | 0（遠近の補正どおり）〜 1（アフィン） | 材質の uv を画面の上でまっすぐつなぐ割合。間は 2 つの uv を混ぜる |

- **格子は場面の描き先の画素**。`Resolution.Design` の場面なら design の画素（320×240 で描いて拡げるなら 320×240 の画素）にそろうので、拡げた後もディザの粒と頂点の揺れが大きな画素のまま見える。
  `Native` の場面は窓の画素（場面の矩形の左上が格子の原点）
- 色の式（3 つの描き手が同じ式・`Scene3d.Psx.quantize`）: 画面の値の色を 8 bit の値 `v = floor(c × 255 + 0.5)` にし、ディザの量 × 2^(8 − bits) を足して 0..255 に切り、
  2^(8 − bits) で割って切り捨てた段 q を `q ÷ (2^bits − 1)` へ戻す。丸めるのは 3D の色を作った直後（emission・かすみの後）で、半透明の物は丸めた色を下に重ねる
- 掛かる物: 置いた物（頂点の色・材質・骨つき・staticGroup で持ち越した物）・ビルボード（角も丸める）。アフィンは材質の 1 本目の uv だけ（lightmap の 2 本目の uv は遠近の補正のまま）
- 掛からない物: 空（`sky`）と地の色（`background`）・奥行きの書き出し（`Output.Depth`。DoF と HeightFog が読む奥行きの絵は丸めない頂点で描く）・影の地図・2D・PostStack の後がけ
- **頂点の揺れは T 字の継ぎ目に隙間を開ける**（辺の途中に別の面の頂点が乗る所。タイルを別々の面で並べた壁・天井と壁の境）。地の色が透けて黒い線になる。PS1 と同じ壊れ方で、
  気になる所は面を共有の頂点でつなぐか、地の色を壁の色に寄せるか、`vertexSnap` を切る
- **アフィンは大きな面ほど強く流れる**（1 枚の床や壁の三角形が画面の大半を覆うと、模様が対角線で折れる）。0.2〜0.4 の弱めから。PS1 のゲームは大きな面を細かく割っていた（割るのはゲームの側の形）
- 1 を超える明るさは丸める時に 1 に切れる（HDR の Pass に描いても、丸めた場面の emission はブルームの元にならない）
- 霧は今の `Environment3d.fog`（DistanceFog）で足りる: 色を黒にすると目から near〜far で黒へまっすぐ溶ける（PS1 の depth cue と同じ形）。far より先は真っ黒で描かれる
  （描く量を減らすなら camera の `far` も縮める）。emission は霧に沈まない（非常口の灯りは遠くでも光る）。地の色を黒にすると継ぎ目がそろう
- 入れていない物: Z バッファを外して奥から塗る形（ordering table）・テクスチャの色数を減らす CLUT・GTE の固定小数点の精度落ち・頂点ごとの光（グーロー。下の「見送った物」）

### テレビのにじみ（CRT・コンポジット映像）

PS1 の頃はテレビに映していたので、画素の境目とディザの網目が横ににじんで柔らかく見えた。PostStack の欄の 1 つで、仕上がりの一番後（FXAA の後）に掛かる:

```flix
// 読み込み時に作り、Resources の post に保存する。
let post = PostStack.preset(PostStack.Preset.Neutral)
    |> PostStack.withCrt(Some({ compositeBlur = 1.5, scanlines = 0.3, chromaBleed = 1.5 | PostStack.crt() }));

// App の組み立て時
app |> App.withPostStackParams(Resources.read((res, _) -> res#post), _ -> PostStack.noParams())
```

- `compositeBlur` = 横だけのぼかしの半径（design の px。1〜2 でコンポジットの帯域の狭さ。縦はにじませない）。横の 5 点（重み 1・4・6・4・1）を Linear で読む
- `scanlines` = 走査線の濃さ（0..1。design の画素の行の境目を `1 − scanlines` まで暗くする。平均の明るさは `scanlines ÷ 2` だけ下がる）。
  窓の画素で読むので、窓が design の 2 倍以上の時だけ見える（gl-parity の 320×180 の窓では効かない）
- `chromaBleed` = 色の信号だけを足す横のにじみ（design の px）。明るさ（Rec.601 の重み）は `compositeBlur` の半径のまま、色（rgb − 明るさ）を `compositeBlur + chromaBleed` の半径で広げる
- PS1 風の色の丸めとディザ（`psx`）は場面の中で掛かるので、にじみはその後: ディザの網目が横に溶けて中間色に見える
- 掛かる範囲は View の絵の全部（2D も）。HUD（`App.withHudView`）には掛からない（字幕をにじませたくなければ HUD に置く）
- どれも 0 以下なら Pass を足さない（使わない時の絵は前と同じ）。`Neutral` の preset だけで掛ける時も、場面を Pass へ描いて写し直す分だけ絵が変わりうるので、
  にじみを使わないゲームは `App.withPostStack` を付けない
- 3 つの描き手は同じ Spec を読む（新しい式は無い・`PostStack.Internal.Crt`）。bench/scene3d の部屋（`make psx-video LOOK=crt`・960×540）の PSNR: GL と CPU 51.6 dB・WebGPU と GL 67.8 dB・WebGPU と CPU 51.7 dB。
  gl-parity の `postStackCrt`（54 px・元の psxBox3d の縁の割れを横のぼかしが広げた物）
- 値は post.json の `crt` でも書ける（schema は [post.schema.json](post.schema.json)）
- 重さ: 本編の面を ps_post へ描いて、画面へ 15 回（横の 5 点 × r・g・b。chromaBleed があれば 30 回）読む面を 1 枚

### 3 つの描き手の違い

GL・WebGPU・CPU は同じ式を書く（GLSL の `r3d_colorDepth`・`r3d_vertexSnap`・WGSL の同じ名前・CPU の `SoftRaster3d.Psx` の `quantized`・`snapVertex`・`affineUv`）。
変種は Unity の shader variant と同じ考えで、場面の psx が `Scene3d.Psx.isOn` の時だけ `+psx` のプログラムを組む（既定の変種（`+ps`・`+pu`・`+psx` のどれも無い場面）の GLSL・WGSL の字は変わらない。`+ps`・`+pu` の WGSL は `R3dLight` の欄が 1 つ増える）。

- 色の丸めは 8 bit の ±1 の差を段の境目で 1 段（5 ビットで ±8）に広げる。頂点の丸めは Float32 と Float64 の丸めが格子の真ん中に落ちた頂点を 1 画素ずらす（縁の 1 列が割れる）
- アフィンの uv: GPU は `noperspective`（WGSL は `@interpolate(linear)`）の補間、CPU は画面の上の重みでつなぐ。手前の面（near）で切った三角形は、GPU の切り方と CPU の切り方（clip 空間でつなぐ）が違い、
  切った所の近くの uv がずれる。Nearest の絵の texel の境が画面の上で長い斜めの線になり、その線の上の画素が隣の texel を読む
- 門の許す差: `make gl-parity` の `psxFloor3d`（アフィン 1 の床・800 px）・`psxBox3d`（Design・staticGroup・ビルボード・20 px）・`psxSkin3d`（骨つき・60 px）。
  bench/scene3d の部屋（`make psx-video`・Design 320×180・960×540 に拡げた絵）の PSNR: 切った時の GL と CPU 50.3 dB・`dither` 49.8 dB・`full` 45.5 dB。WebGPU と GL は切った時 94.5 dB・`full` 61.5 dB

### 重さ

- GL（M4 Pro）の部屋（Design 320×180・16 物・11 draw）で GPU の時間 0.19 ms → 0.20 ms。1 コマの CPU は変わらない（uniform 3 つ）。スマホと Native の大きな窓は【未測定】
- CPU の描き手（bench/scene3d の `make cpu-time`・960×540・`FGE_SOFT_SERIAL=1`・M4 Pro）の切った部屋: 入れる前 中央値 165〜166 ms → 入れた後 166〜167 ms（揺れの幅 ±2 ms の中）。切った場面は頂点の欄が 2 つ（u × w・v × w。中身は 0）増えるだけで、画素ごとの丸めとアフィンの計算は通らない
- 変種の分だけプログラムが増える（場面に初めて `+psx` が出た時に組む）。遊びの途中で初めて出すなら `App.withPreload3d` の `variants` に `Scene3d.preloadVariantOf(その場面)` を渡す

### 確かめの入口

- bench/scene3d: `make psx-video LOOK=off|dither|full`（`FGE_GPU=on` で GL・`FGE_PNG_PAINTER=webgpu` で WebGPU・`FGE_GPU=off` で CPU）・`make run PSX=off|dither|full`（重さ）
- `make gl-parity` の `psx*` の 3 場面

### 見送った物（頂点ごとの光）

頂点ごとに光を計算して面の中をつなぐ形（グーロー）は入れていない。光の式の木（`LightModel3d`）は今は frag で 1 回評価する前提で、頂点の段で評価するには
影の地図の読み（PCF）・点光源の影・lightmap・法線マップの入力を頂点の段に持ち込むか、それらを外した木を別に作ることになり、GLSL・WGSL・CPU の 3 か所で頂点の出口を足す。
大きな面では懐中電灯の丸い光が出ない（三角形の頂点にしか光が乗らない）ので、懐中電灯を主役にする場面では使いにくい。入れるなら
`LightModel3d.Codegen` に頂点の段へ出す口（`toGlslVertex`）を足し、影を引かない光だけの木（`lightingModelFor` の影なしの変種）を頂点で評価して `vLight` で frag へ渡す形が近い。

## ブラウザ版のシェーダー（書き出しの時に作る）

3D の描き手はシェーダーの字を鍵（`Render3d.ShaderSourceKey`）で引く（`Render3d.ShaderSourceProvider`）。PC は `Render3dShaders.makeRuntimeProvider` がその場で木から作り、
ブラウザは書き出し（`bin/fge export-web`）の時に `tools/shader-bake` が記録（`web/shader-variants.json`）から作って wasm に埋めた表を引く。ゲームの側の手順は [web-export.md](web-export.md) の「3D のシェーダーの記録」。

- 材質の frag は部品の所が空いた字（`Render3dGlsl.materialFragmentTemplate`）を作っておき、描き手が ShaderGen の字を `Render3d.ShaderLibrary.withMaterialPart` で入れる。
  cutout の α は名前・呼び出しの形（`ShaderText.isAtomText`）だけを受ける（ShaderGen のテストが止める）
- **新しい pass のシェーダーは `ShaderSourceKey` に case を足し、`makeRuntimeProvider` の match と `Render3d.ShaderLibrary.requiredKeysOf` の広げ方に足す。**
  描き手から `Render3dGlsl`・`Render3dWgsl` の字の関数や `ShaderAst.Glsl`・`ShaderAst.Wgsl` の print を直に呼ばない（lint-forbid の `render3d-shader-source-direct`）。
  漏れは make web-load-check が wasm の中の字を作るコードの関数の数（0 本のはず）で止める
- 既定の一式（既定の変種の頂点の色とビルボード・空・奥行き・blit・置いた物の頂点・ビルボードの影）が表に無いのは `bug!`。
  記録に依る鍵（既定でない変種・材質の形・+ao の pass）が無い時は描かずに鍵ごとに 1 回知らせる
- デカールの板（SSAO を受ける半透明の材質）は +ao の場面でだけ材質の版の鍵に `+ab` が付き、記録の形の行に `"screenAoOnBlend": true` が出る（偽の欄は書かない）

## 場面の絵の予算

場面の絵（Texture3d）を GPU に持つ量は 256 MB・64 枚まで（project.json の `scene3dTextureBudgetMB`・`scene3dTextureBudgetCount`）。
超えた時の縮め方は [lightmap.md](lightmap.md) の「場面の絵の予算」。

## 初めて出る物を先に上げる

訪問先が決まっているゲームでは、起動時に代表的な場面を渡すと、必要な形・絵・材質とシェーダーの変種をまとめて準備できる。ゲームが渡すのは、実際の View と同じ方法で作った `Scene3d.Scene3dCmd` のリスト。次の例は屋外と工場を行き来するゲームで、両方に同じ PostStack を掛ける。

```flix
let plan = App.Preload.fromScenes("district", Some(stack), yard :: factory :: Nil);
App.withPreload3d(plan, app)
```

- PostStack を使わないときは `None`。画面の大きさで画質を切り替える場合は、その区分に合わせて `PostStack.resolveQuality(sizeClass, stack)` を渡す。AO のための深度、HDR と通常の描き先、Low で反射を切った版は描画パスから判断する。
- App を作るときに一度呼ぶ。形は候補の instances、各 staticGroup の中の物、各 MultiMesh の代表から集める。候補間で同じ名前の集まりや絵には同じ内容を使う。先頭の候補の値が残る。候補に出ない形は `{ instances = w -> extra ::: (plan#instances)(w) | plan }` で追加できる。
- 起動時に集まりと場面の版の組を準備するので、候補は初めて表示したときに重かった場面から選ぶ。多くすると起動時間とメモリ使用量が増える。固定候補は途中で再生成しない。Doc 更新や装備によって中身が変わるときは、次の動的な宣言を使う。

`App.withPreload3d({ textures = .., variants = .. | App.preload3d(key, instances) })` は、遊びの途中で初めて出る物の形・絵・材質のプログラムを GPU へ上げる。`key` と `variants` は毎コマ読み、`instances` と `textures` は `key` か `variants` が変わった時と Doc の読み直しの時だけ読む。3D の場面が 1 つも出ていないタイトルの間でも上がる。

- `variants` = 既定の版に足して組むシェーダーの変種。点光源の影（`pointShadows`）か `Physical` の光の場面を出すなら `Scene3d.preloadVariantOf(その場面)` を渡す（`+ps`・`+pu` の材質と頂点の色のプログラムも先に組む）。空なら既定の版だけ

- 描かないので、置く場所は何でもよい。骨つきの物は姿勢を付けたまま渡すと、骨つきの版のプログラムも組める。
- `Instance3d` は `tex3d:` の絵の名前しか持たないので、中身は `textures` で渡す（無い絵は 1 回知らせる）。描く時は今まで通り場面の `textures` にも載せる。
- `key` には中身を決める入力だけを入れる。300 コマの内に 30 回変わると、組み直してばかりだと知らせる。
- 上げた形と絵は、置き場の上限でほかの物より後に捨てる。足りなければそれらも捨てて 1 回知らせる。材質のプログラムは捨てない。

### 動かない物の集まりを先に作る（engine が自動で暗転する）

`staticGroup` の集まりは、初めて描くコマに計画・形の作成・材質のプログラムをまとめて払う（遊んでいる最中に初めて見せると、そのコマが数十 ms 止まる）。
**ゲームは何も書かなくてよい。** engine が毎コマ View の答えに載った `staticGroup` を名前で集め、まだ作り終えていない名前があれば、
描き手に 1 コマ約 8 ms ずつ先に作らせ、済むまでその集まりを場面（本編と Pass・`Clipped` の中も）から外して design 全体を黒で覆う。

| 間 | 画面 |
|---|---|
| 作っている（描き手が返した進み具合が済んでいない） | その集まりを外した場面と 2D を描き、上に黒（z は `ZBand.autoPreloadCover()`。HUD より手前・待ちの表示より奥・余りの letterbox には出さない） |
| 黒だった次のコマで済んだ | 集まりを載せて描き、黒はこのコマまで残す（明けた後の初めてのコマの draw の仕事を黒の下で済ませる）。次のコマで明ける |
| 黒が無かったコマで済んだ（小さな集まり） | 黒を出さない |

- 遊ぶ最中に初めて見せる階の暗転を起動の 1 回にまとめたい時だけ、`withPreload3d` の `groups` と `scenes`（描く時と同じ Output・変種の場面）で先に宣言する。宣言の名前も、一度済むまでは同じに外して黒にする（View で `isPreloaded` を読んで外す分岐と黒の板を書かない）:

```flix
App.withPreload3d({ groups = w -> floorsOf(w#res), scenes = w -> SchoolView.sceneOf(w) :: Nil | App.preload3d(w -> keyOf(w#res), _ -> Nil) })
```

- 断る口: `App.withAutoPreload3d(App.AutoPreload3d.PopIn)` = 外すだけで黒は出さない（作り終えたコマで現れる。区画を順に載せる場面向け）・`Off` = 先に作らず、描いたコマで作る（今までの止まり）。既定は `Cover`
- 中身が無い間（束が届く前）は、その名前の `staticGroup` を View に出さない（仮の物を出すと、それが作り終えた名前になり、届いた後は仮の物を描きながら作り直すので数コマ欠けて見える）
- 版の違う場面（点光源の影・`Physical`・psx・奥行きの書き出し）でも描くなら、宣言の `scenes` にもその版の場面を入れる（宣言の場面に無い版は engine が足し、宣言の集まりのその版まで作る）
- 黒が明けるのは、宣言と自動の物の全部が済んだ時（進み具合が 1 つの数のため）。全部の階を宣言するゲームで宣言が済む前に新しい名前が出ると、その分も暗転が延びる
- 黒くなるのは本当に初めて出た名前だけ（PC で 5〜7 コマ・CPU が 4〜6 倍遅い機械で約 0.5 秒）。Pass（鏡・ミニマップ）だけに出る集まりでも design 全体が黒くなる
- 作っている名前は View から消えても済むまで黒が続く（境目を行き来しても点滅しない代わりに、すぐ引き返しても作り終えるまで黒い）
- 作り終えた名前で値が替わった時は、新しい値を自動の宣言に載せ、描き手が作り終えるまで前の値を描き続ける（外さない・黒にしない・PopIn も同じ）
- 作り終えた名前は View から消えても 1,800 コマ（60 コマで 30 秒）自動の宣言に載せ続け、描き手に控えを手放させない（階段から覗く階に戻っても外れず黒くならない）。それより長く出なかった名前と、載せ続ける名前が 64 を超えた分（出なくなって長い物から）は忘れ、また出た時は黒にせず作り終えるまで外すだけ
- 置き場の上限で作り終えた自動の物が捨てられると、次に描くコマでそのコマに全部作って止まる（黒にしない）
- 名前に時刻を混ぜる・作り終える前に毎コマ値を作り直す、で名前か値が 300 コマに 20 回替わると、自動をやめて 1 回知らせる（Doc の読み直しのコマは数えない）。止めた後も宣言は有効なまま
- 撮る文脈（1 枚撮り・見る 1 枚の GPU の描き出し・dt を固定したウィンドウ・`FLIX_GE_FRAME_SHOT`・ブラウザの撮る頁 `capture:<n>`）の描き手は先に作らないので、黒は出ず、集まりは描いたコマで作る（撮る絵が揃う）
- 宣言（`withPreload3d`）は、最初のコマの前（起動画面の間）に engine が済むまで作る（`preload3dWithin` を 40 ms の予算で繰り返し、1 回ごとに起動画面のゲージを進める）。最初のコマの黒の明けが早くなる代わりに、押してから最初のコマまでが同じだけ延びる。撮る文脈は何も作らず、同期の道のまま。この前の先作りだけを撮る道でも通すのは、頁の `?fge=preloadahead`・PC の `FLIX_GE_PRELOAD_AHEAD=1`
- 宣言が無くても、起動の World の View に映る物は最初のコマの前に作る（`Off` 以外）: 集まりの後に、instances と、集まりの中の半透明か骨つきの物を最大 6 回に分けて上げる。最初のコマより後に初めて出た集まりは、今までどおり自動の道で作り黒で覆う
- 止まりの見張り（`Hitch`）は黒のコマも 1 コマに数える。F8 の注釈を黒の間に書き出すと黒い絵になる
- `MultiMesh3d`・instances・骨つきの人物は対象にしない（黒の間も描くので、黒の下で組まれる。遊ぶ最中に初めて出すなら `App.preload3d` の instances で先に上げる）
- 進み具合は View の `ctx#preload3d`（`{ done, total }`・前のコマの値）でも読める（タイトルの「読み込み中」の字など）。View だけで読む（`Frame` に無い）。描き手の実時間で決まる値で、World を変えると遊んだ記録と再生がずれる
- 宣言で作った集まりは宣言にある間は手放さず、描かないコマでもその形（WebGPU は材質の絵も）を使っている物として扱う（置き場の上限で捨てない）。GL は材質の絵を描くコマに名前で引くので、上限を超えたゲームでは初めて描くコマに絵を上げ直す
- 計画を持たない描き手（CPU の描き出し・ウィンドウの無い描き手）は `{ done = 0, total = 0 }`（済んでいる）を返すので黒にならない
- 宣言の最初のコマと `key` が替わったコマの `ctx#preload3d` は、まだ済んでいない値（0 / 1）。後から届いた束で集まりを作り直したら `key` も替える（groups と scenes は key が替わった時だけ読む）
- `groups` の集まりの名前は別々にする（同じ名前の物は作りかけを捨て合う。宣言の時に 1 回知らせる）
- Doc の読み直しでも宣言の `key` が替わる（一度済んだ名前は、key が替わっても黒にしない）

## 一人称の視点

マウスで視点を回す（カーソルを窓にキャプチャする）のは 2D と 3D で共通の入力の口: `App.withMouseCapture` + `frame#mouseDelta`。
慣習（クリックでキャプチャ・Esc で放す）とフォーカスの扱いは [modules/input.md](modules/input.md) の「一人称の視点」。

## 一人称で歩く（当たり判定の箱・段差・坂・落ちる）

壁で止まる・段差を上る・坂を上る・床が無ければ落ちる、は engine_world の `CharacterBody3d.moveAndSlide` が受け持つ
（Godot の `CharacterBody3D.move_and_slide`・Unity の `CharacterController.Move`）。押し出しや床探しをゲームで書かない。
描き手とは独立した純粋な計算（場面に何を描いたかに関わらず、箱の並びだけで決まる）。

```flix
// 読み込み: Blender で "COL_" の名前を付けた箱を集める（向きと大きさはノードの行列と局所の境界からそのまま）
let statics = Model3d.nodesWithPrefix("COL_", collision) |> CollisionShape3d.boxesOfNodes;
let world = CollisionWorld3d.build(2.0, List.append(statics, groundAndBounds));  // 1 マス 2 m の xz の格子
let s = { stepHeight = 0.35 | CharacterBody3d.settings(0.22, 1.7) };              // 半径・高さ
let body = CharacterBody3d.snapToFloor(world, Nil, s, CharacterBody3d.bodyAt(start)); // 始まりは床に合わせる

// 毎コマ: 向きはゲームが持ち、水平の速さ（m/秒）だけ渡す。扉の板など動く箱は moving へ毎コマ
let motion = Vec3.v3(speed * Num.sin(yaw), 0.0, speed * Num.cos(yaw));
let next = CharacterBody3d.moveAndSlide(world, doorLeaves, s, motion, Clock.dtOf(clock), body);
```

- 体は足元の点（`body#feet`）と足の着き方（`Footing.OnFloor(floor)` / `Airborne(縦の速さ)`）だけ。目の高さ・向き・足音・頭の上下はゲームが持つ。
  足音の種類は `floor#sloped`（床の箱が傾いている）で分けられる
- 体は縦に並べた球（間は半径以下）で、足元から `stepHeight` より上だけを壁として扱う。`stepHeight` より低い箱は上に乗る
- **坂**: 床の面の向きと真上の角が `floorMaxAngleDeg`（既定 45°・Godot と同じ）以下なら床、超えたら壁。
  傾いた箱を全部床として扱いたい（Blender の階段の段板が 45° を少し超える）時は 90
- 立っている間は `snapLength`（0.45 m）の中で下の床に吸い付く（階段を下りても浮かない）。床が消えたら落ち、下の床で止まる
- 1 回に進む水平の距離が `maxSubstep`（半径の半分・5 cm まで）を超えないよう区切って押し出す。速く走っても薄い壁を抜けない。
  1 回の `moveAndSlide` で進める秒は 0.25 まで（ヒッチの時に区切りの数が膨らまない）
- 立っていて速さが 0 なら体は 1 bit も動かない（動く箱が食い込んだ時だけ押し出す）。足元の床が消えた時（箱を外した・動く箱に縁の外へ押し出された）は止まっていても落ち始める。
  動く床に乗っても体は床を追わない
- 押し出しは `world` の箱を `build` に渡した並びの順に、その後に `moving` の並びの順に足し込む。角で 2 枚に挟まれた時の答えは並びで決まる
- **地面と歩ける範囲は箱で入れる**: 当たり判定の箱の無い所の地面は大きな薄い箱、歩ける範囲は外側の厚い箱（1 m 以上・頭より高く）。
  範囲の箱の上面が「足元 + stepHeight」より低いと床として拾って乗り上げる
- **扉**: 閉じた時の板の箱を `CollisionShape3d.transformBox(蝶番のまわりの回転, 板)` で毎コマ回し、`moving` に渡す。
  回している扉が体を押し込まないよう、回す前と後で `CollisionShape3d.penetration(板, CharacterBody3d.capsuleOf(s, body))` を比べ、深くなるならそのコマは回さない
- 1 マスの幅は体の直径から部屋の幅くらい（1〜4 m）。64 マスより多くに掛かる大きな箱（地面）は格子に入れず毎回見る
- 当たり判定の箱を場面に重ねて見る時は `CollisionShape3d.debugMesh(boxes, color)` を `Scene3d.meshInstance(m, Mat4.identity())` で置く
- 形は箱だけで歩く（三角形の壁・正確なカプセル × 箱は無い）。跳ぶ口も無い（`motion` の y は使わない）

## 置いた物と当たりの食い違いを調べる（Scene3dCheck）

見た目（`Instance3d` の列）と当たり（`CollisionWorld3d`）は別の値なので、置き直すたびに食い違いが出る。ゲームのテストに 1 本書いておくと止まる
（配置は Doc の値からコードで作るので、lint には見えない）:

```flix
@Test
def testRoomHasNoProblem(): Unit \ Assert =
    Assert.assertEq(expected = Nil, Scene3dCheck.check(visible, world, bodySettings, start))   // bodySettings は歩く時に moveAndSlide へ渡す値
```

| `Problem` | 拾う物 |
|---|---|
| `InvisibleWall(x, y, z)` | 見た目の三角形がどれも掛からない当たりの箱（見えない壁。座標は箱の真ん中） |
| `PassableVisual(名前)` | 立つ床の上で体の高さ（段の上から頭まで）に掛かる見た目なのに、体の高さに三角形がある所のどこかに体が当たりに掛からずに立てる物（見えるのに通れる柵。名前は `withName`・無ければ `#<番号>`・同じ名前は 1 つ） |
| `EscapeHole(x, y, z)` | `start` から体の半径の升で歩いて、当たりの箱の集まりの外へ出られる所（絵だけの戸。座標は外へ出る手前） |

- 体は `CharacterBody3d.Settings` をそのまま渡す（歩く時と同じ値）。体が当たりに掛かるかは歩く時と同じ `CharacterBody3d.overlapDepth` で見る
- 抜け穴は `start` の高さの 1 階分を見る（段の高さを超える所は上らない）。上の階は、階ごとの立ち位置で `check` を呼び直す。`start` が箱に埋まっていると `EscapeHole(start)`（遊び始めに動けない）
- 机の上の背の高い物（花瓶・地球儀）は、机の箱の上を床とみなして `PassableVisual` に出ることがある。机の上に置く物は `visible` から外す
- 通り抜けてよい物（カーテン・当たりを置かない小物）と、当たりを `moveAndSlide` の `moving` で持つ物（回る戸の板）は、`visible` から外して渡す
- 屋外の端に見えない壁を置く作りは `InvisibleWall` が必ず出る。その箱だけ結果から外す
- 当たりの箱が 1 つも無い時は `EscapeHole(start)`（渡し忘れを緑にしない）
- 重なり・浮きは拾わない（見た目の磨き）

## 見ている物を調べる（レイ）

クロスヘアの先の物は `Camera3d.forwardRay(camera)` → `Ray3d.pickNearest(ray, 届く距離, 的の列)` で引く。
的の鍵はゲームが決める（調べる物の enum・ノードの名前）。**壁も「壁」の鍵で同じ列に入れる** — 一番近い物が壁なら、その向こうの物は選ばれない。

```flix
// 読み込みで 1 回作って描く元（Resources）に持つ
let props = Ray3d.boxTargetsOf(n -> Look.Prop(n#name), Model3d.nodesWithPrefix("COL_PRP_", collision));
let walls = statics |> List.map(b -> (Look.Wall, Ray3d.RayTarget.Shape(CollisionShape3d.BoxShape3d(b))));
// 毎コマ: 持っている的の列にレイを当てる（扉の板の的だけ今の角で作り直して足す）
match Ray3d.pickNearest(Camera3d.forwardRay(camera), 2.5, List.append(props, walls)) {
    case Some((Look.Prop(name), _)) => // 照準を明るくして名前を出す・E で調べた文言（文言は Doc へ）
    case _                          => // 何も見ていない（壁を見ている）
}
```

- 同じ距離なら並びの前。始まりが形の中なら、その形には当たらない（Unity の Raycast・Godot の intersect_ray と同じ）
- 距離と向きの内積（「近くて前にある物」）で代わりにしない — 壁の向こうの物を選び、細長い物の端を外す
- 画面の点（マウスの位置）からは `Camera3d.screenPointToRay(camera, 描き物の大きさ, 点)`（`worldToScreen` の逆。始まりは目）
- 形ごとの問い: `Ray3d.hitBox` / `hitSphere` / `hitCapsule` / `hitTriangle`（表裏とも）/ `hitMesh`（境界の箱で先に外す）/ `hitInstance`
  （骨つきの物は境界の箱だけ）。`RayHit` は距離・点・面の向き（レイの来た側）
- 扉を E で動かすのも、足元からの距離と向きではなく、レイが当たった扉の板にする（扉の板の箱を的に入れる）

## 重さを測る

GPU と CPU の 1 コマの時間・3D の置いた物と draw call の数は、2D と 3D で共通の診断で見る:
`App.withDiagnostics()` → `frame#diagnostics` → `FrameDiagnostics.summaryLines`（[performance.md](performance.md) の §11）。
