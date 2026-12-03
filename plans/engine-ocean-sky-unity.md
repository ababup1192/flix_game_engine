# 夕焼けの海と空の太陽を engine の汎用の API で書けるようにする（Unity の Ocean.shader を手本に）

2 回戦の比べで Unity が作った「夕焼けの海と、海に映る太陽」と同じ見た目を、ゲームの真似を engine に足すのではなく、
どのゲームでも使える汎用の API（材質・空・Doc の欄）で書けるようにする。pub は少なく、低レイヤーは Internal。

手本（読むだけ）: `vrc_home_unity/VRCHome/Assets/Home/Shaders/Ocean.shader`・`Editor/WorldBuilder.cs`（空・太陽・霧）。

## 段 0: 手本の要素と engine の今

| 手本の要素 | Unity での形 | engine の今 | 分け |
|---|---|---|---|
| 頂点を 4 つの Gerstner 波で揺らす | vert で world の頂点に 4 本を足す | `Scene3d.WorldPositionOffset`（材質の頂点の変形・今は `Wind` だけ）。風は world の頂点を動かすが法線は動かさない | 新しい仕組み（WPO の種類に `Waves` を足す・法線も波から出す） |
| 波の法線 | 4 本の接線の和の外積 | 無い（風も法線を動かさない） | 新しい仕組み（上と同じ段） |
| 2 枚の法線を流す | `_NormalMap` を 2 つの倍率と向きで | `Scene3d.withNormalLayers`・`Water3d.Settings.flowA/flowB` | 既にある |
| smoothness 0.93 | Standard の smoothness | `Water3d.Settings.roughness`（0.07 相当） | 既にある |
| 深さで浅い色・深い色 | 深度の差で lerp | `Field.SceneDepthDifference`・`shallowColor`・`deepColor`・`absorption` | 既にある |
| 岸の泡 | 深度の差 0.18 m 以内 | `foamWidth`・`foamColor` | 既にある |
| 波の頂の泡 | `saturate(crest − 0.6) × 0.3` | 無い。材質の木（ShaderDoc）が頂点を動かした量を読めない | 新しい仕組み（ShaderDoc の葉 `PositionOffset`）＋ Water3d の欄 |
| 空の太陽の円盤とにじみ | HDRI の空の絵の中の太陽 | 空はグラデーション（`Scene3d.SkyFields`）か環境マップの絵。円盤もにじみも無い | 欄を足せば済む（式は LightModel3d の木に足すので GPU と CPU が 1 つの元から出る） |
| 水に空が映る（SSR が当たらない所） | Skybox の Reflection | `Reflections.ScreenSpace` の材質は、写しで当たらない所を空（`skyColorToward`）か環境マップで埋める | 既にある（太陽の円盤は段 1 で空の式に入れれば映る） |
| 水に太陽が映る（照り返し） | directional light の鏡面 × smoothness | `LightModel3d.sunSpecular`（GGX・材質の roughness） | 既にある |
| 霧を太陽の色に | ExponentialSquared・fogColor | 場面の fog（線形の near/far・色） | 既にある（指数の霧は無いが、色を太陽に寄せる事はできる） |
| bloom 1.6 / threshold 1.05・ACES | Post Processing | `PostStack`（bloom・ACES） | 既にある |
| 波の届く範囲（島から 90 m で消す） | `_IslandCenter` で fade | 無い | 汎用にするなら「頂点の色の R を重みにする」（風の `VertexColorRed` と同じ考え）。島の中心は持たない |

### 決めたこと

1. **空の太陽は `Scene3d.Sky3d` の欄（`withSkySun`）にする**。向きは `DirectionalLight#direction` と同じ「光が進む向き」を
   そのまま渡せる形（空の円盤は −direction に出る）。既定は円盤なし（強さ 0）。
   - 空の frag（sky.fs）は uniform の枝で足す（場面に空は 1 つ・既定は Select で今の式の値をそのまま返す）。
   - 映り込みに円盤を入れるのは **`Reflections.ScreenSpace` の材質（鍵の +sr）だけ**。
     WhyNot: 全部の metallic/roughness の材質に入れない — 円盤は鋭い鏡の映り込みで、粗い面では GGX の太陽の鏡面（既にある）が受け持つ。
     全部に入れると、太陽を使わない場面の材質の字（GLSL）まで変わる。+sr の材質の字は変わるが、値は Select で同じ。
   - CPU の描き手は cpuVariant（screenReflections = 真）の木を回すので、+sr でない材質には円盤の色を 0 で渡して GPU とそろえる。
2. **Gerstner 波は `WorldPositionOffset` の 2 つ目の種類 `Waves` にする**（風の仕組みを広げる）。
   - 波の値は「1 組の基準値（向き・波長・高さ・速さ・とがり）から 4 本を導く」形。
     WhyNot: 4 本を 1 本ずつ書かせない — 1 本 4 つの数で 16 個になり、風の 8 つの枠（uWindWave・uWindShape・WebGPU の r3dDraw の 12〜19 番）に入らず、
     材質ごとの値の並びと WGSL の struct を広げることになる。基準値から導く形は Unity の手本と同じで、Doc に書く数も 5〜6 個で済む。
     4 本の向き・長さ・高さの比は engine が持つ（手本と同じ比）。1 本ずつ書きたくなったら 3 つ目の種類として足す。
   - 枠の 8 つ目（風では 0）を種類のフラグにして、頂点シェーダーは uniform の枝で風か波かを選ぶ（プログラムの鍵は風と同じ +wind のまま）。
     WhyNot: 鍵に +waves を足さない — `ProgramKind` の欄は 67 か所で組まれ、ブラウザの書き出しの表も版の数だけ増える。枝は頂点ごとに 1 回の比べ。
   - 法線は波の接線 2 本の外積で出し、法線マップの TBN の接線も波の接線に替える（手本と同じ）。
   - **pub にする**: `Scene3d.Waves`・`Scene3d.withWaves`・`Scene3d.waveOffsetAt`（浮かぶ物・当たり判定がゲームの側で同じ高さを引くため）。
     風の `withWind`・`windOffsetAt` と同じ並びで、種類が増えても `WorldPositionOffset` 1 つに収まる。
3. **波の頂の泡は ShaderDoc の葉 `Field.PositionOffset({ axis })`**（頂点シェーダーが world の頂点を動かした量）。
   風の揺れの先を明るくする、などにも使える汎用の葉。動かさない材質と 2D では 0。
   - 葉を読む材質は、WPO が無くても +wind の頂点シェーダーで描く（動かす量 0 の枠）。frag は `in vec3 vOffset;` を読む。
   - Water3d に `crestFoam`（泡の濃さ 0..1・既定 0）と `crestStart`（波の高さの何割から泡が立つか）を足す。

### 影・staticGroup・ピッキング・当たり判定

- **影の地図**: 風と同じく、影の pass は材質を見ずに描くので揺らさない。水は写しを読む材質で影の地図に入らないので、水では差が出ない。
  ほかの材質に波を付けると、影は平らな形のまま落ちる（docs/scene3d.md に書く）。
- **staticGroup**: 風の物と同じく StaticBatch でつながない（材質の WPO の有無で分かれる）。
- **ピッキング・当たり判定**: 形の上の三角形（動かす前）で引く。揺れた面と当たりは最大で波の高さ × 1.1 ずれる。
  浮かぶ物・泳ぐ物の高さは `Scene3d.waveOffsetAt` で引く（GPU と同じ式）。
- **CPU（SoftRaster）**: 風と同じく `instanceTris` で world の頂点を動かし、法線も同じ式で替える（同じ式を Flix で書く。
  GLSL・WGSL の式は ShaderAst の木 1 つから出す）。CPU で揺らせない物は無いので、backend-parity の表の「差」は増やさない。

### 重さの見込み

| 段 | 型検査 | 実行 |
|---|---|---|
| 1 空の太陽 | LightModel3d の入力 6 つ（Codegen の match に行が増える）・生成した SoftRaster3dLight の skyAt・pbrAt の引数が増える。大きな record は増やさない | 空の画素ごとに dot 1・pow 2・smoothstep 1（太陽のある場面だけ）。+sr の材質の画素も同じ |
| 2 水に映る | 段 1 に含む | 段 1 に含む |
| 3 Gerstner 波 | Scene3d の enum に case 1 つ・Wind.flix に値を並べる関数・頂点シェーダーの字 | 頂点ごとに 4 本 × sin/cos（GPU）。CPU は頂点ごとに同じ |
| 4 頂の泡 | ShaderDoc の葉 1 つ（ShaderGen・ShaderEval・ShaderJson・SpecKey の match に 1 行ずつ） | varying 1 つ（+wind の版だけ） |

## 段ごとの結果

- 段 1・2（`5f8993f31`）: `Scene3d.SkySun`・`skySun`・`withSkySun`。式は `LightModel3d.skyModel` と、+sr の材質の `skyReflection`。
  WebGPU の既定の R3dScene の struct は変えず、空と +sr の材質の frag だけが太陽の欄まで宣言する（`Render3dWgsl.sceneDeclarationsFor`）。
  段 2 の「水の欄で強さを調整」は欄を足していない: 照り返しの鋭さは既にある `roughness`、円盤の明るさは `SkySun#intensity`、
  映り込みの強さは Fresnel の式どおり。材質ごとの映り込みの倍率は uniform を 1 つ増やす割に、ほかの欄で足りるため。
- 段 3（`115c99559`）: `WorldPositionOffset.Waves`・`Scene3d.Waves`・`withWaves`・`waves`・`wavesOf`・`waveOffsetAt`。
  **pub にした理由**: 風（`withWind`・`windOffsetAt`）と同じ並びで、浮かぶ物・当たり判定がゲームの側で同じ高さを引く API が要るため。
- 段 4（`efe7dca06`）: ShaderDoc の葉 `PositionOffset`・JSON の `positionOffset`・`Water3d.Settings` の `waves`・`crestFoam`・`crestStart`（Doc と schema も）。
  CPU の頂点の欄は 23 → 26（動かした量の xyz）。`ShaderEval.SurfacePoint` に `offset` を足した（pub の record の欄が 1 つ増える）。

## 数字（前後）

- 着手前 `flix check --top`（engine の根・alloc の上位）: `withGl` 43MB・`fresh` 44MB・`drawSky` 20MB・`lightDataOf` 12MB・`packSceneValues` 24MB・`litProgramOfVariant` 53MB・`billboardProgramFor` 54MB（`build/ocean/top-before`）
- 段 4 の後: `withGl` 45MB・`fresh` 44MB・`lightDataOf` 13MB・`packSceneValues` 30MB・`putLights` 17 → 20MB・`litProgramOfVariant` 53MB・`billboardProgramFor` 54MB。
  新しく上位に出た関数は無い（`build/ocean/top-after`。秒は機械が混んでいて比べない）
- 実行（2 回戦の Flix のゲームの写しの桟橋の場面・WebGPU・1280×720・`FLIX_GE_FRAME_STATS=1`・vsync なし）:
  前（元の engine・海は 6 × 6 の板）は 1 コマの間隔 avg 6.07ms / p99 6.8〜7.6ms・画面待ち avg 4.4ms（engine の仕事 約 1.6ms）。
  後（空の太陽・±3000 m の 200 × 200 の格子に波・頂の泡）は avg 6.05〜6.12ms / p99 6.6〜7.7ms（1 回だけ 11.4ms）。
  間隔は同じだが、後は「画面待ち」の行が出ない（GPU の仕事が増え、待ちの閾値を下回った）。GPU の pass ごとの時間は `FLIX_GE_GPU_TIMER=1` でも行に出ず、測れていない
- 絵の変わらなさ: gl-parity の 113 場面の GL と CPU の絵が、段 1 の後と段 4 の後でバイトで同じ（風の `windSway3d`・水の `water3d` を含む）。
  段 1 の後の `make gl-capture-check`（WebGPU）は 3D の場面がバイト一致・小さい差は 3D を描かないノベルと 2D のテンプレの文字だけ（段 1 の前の木では流していない）
- 段 4 の後の `make gl-capture-check`: WebGPU は 54 枚が基準と合った（バイト一致 30・小さい差 24 はノベルと 2D のテンプレの文字）。
  GL は 42 枚がバイト一致（bench/scene3d を含む 3D は全部）・sound-novel-starter の 12 枚が SHA 違いで、画素で比べる基準の絵が手元に無く NG
  （3D を描かないノベルのテンプレ。段 1 の前の木では流していないので、前から出る差かは確かめていない）
- 前後の絵: `build/ocean/shots/pier-before-after.png`（左が前・右が後）・`before-pier.png`・`after-pier.png`・gl-parity の GL | CPU | 差は `build/ocean/shots/parity-*.png`

## main の取り込みの後

- `Water3d.Settings.waves` は Option でなく `Scene3d.Waves`（高さ 0 で揺らさない・既定）。main で Doc が DocField の宣言になり、無い欄を表せないため（Option のままだと書き戻した Doc を読み直すと揺れる水に変わる）。
- 波の頂の泡を直した: 桟橋の場面の左下で、4 本が重なった山の面が白い塊になっていた（`crestFoam` を 0 にすると消えた）。山の先ほど濃く、波の幅ほどの模様で筋に崩す形にした（`build/ocean/shots/crest-fix-before-after.png`・`pier-before-after-v2.png`）。
- 取り込みと泡の直しの後も、gl-parity の 113 場面の GL と CPU の絵は段 1 の後とバイトで同じ。
- 取り込みの後の `make gl-capture-check`（WebGPU）も、54 枚が基準と合った（3D はバイト一致・小さい差は前と同じノベルと 2D のテンプレの 24 枚）。
