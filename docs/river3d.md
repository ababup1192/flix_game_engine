# River3d で渓流を描く

`engine_world` の River3d は、水平な川の流速と、水面や川底に使うシェーダーを提供する。水面を描くには Water3d と water-surface プラグインを併用する。既存の Water3d の設定と保存形式は変わらない。

地形に沿う格子と水中のポストエフェクトをまとめて使う場合は [WaterKit](../plugins/water-kit/README.md) を参照。Kit のサンプルでは +Z が下流。

## 流れを一度だけ作る

川の下流が +X、上が +Y。Vec2 の第2成分は世界の Z。水面を 0、1 単位を 1 m にすると、次の例では格子間隔が 12.5 cm、岩から離れた場所の流速が毎秒 68 cm になる。

```flix
let current = {
    origin = Vec2.v2(-4.0,-2.0), spacing = 0.125, width = 65, height = 81,
    speed = 0.68, rocks = List#{{ center = Vec2.v2(-1.8,2.0), radius = 0.68 }}
};
River3d.build(current,90)
```

戻り値は Result。成功時の Grid をリソースに保存する。外周の流れ関数は Z、円柱の内部は中心の Z に固定し、残りを上下左右の平均で反復更新する。反復回数は第2引数。各辺は3〜1024点、反復回数は0〜512。岩が重なる場合は先に指定した岩を優先する。格子の外では一様流を返す。岩の半径は格子間隔の数倍以上にし、外周に余白を設ける。

## 魚と粒子

- `velocityAt(grid, position, wakes)` は流れ関数を双線形補間した勾配から流速を求める。岩の中はゼロ。Wake は尾の XZ 座標 tail、影響半径 radius、速度 strength、ラジアンの phase を指定する。魚は -X を向き、後流は +X へ広がる。
- `advect(grid, position, wakes, dt)` は中点法で1ステップ進める。経路が岩に交差すると元の位置を保つ。1ステップで格子間隔を越えないように分割すると、岩の近くで停滞しにくい。
- `trace(grid, position, wakesAt, birth, age, steps)` は粒子ごとに放出位置から軌道を復元する。関数 wakesAt に渡るのは各ステップの中間時刻。シークや巻き戻しに使える。計算量は粒子数、ステップ数、岩と後流の個数に依存する。
- `withWakes(wakes, material)` は ShaderDoc のバンプを使って水面の法線を変える。元のバンプがあれば加算する。引数の材質には毎回元の水面を渡す。波紋のスロット数を固定し、使わないスロットは strength をゼロにするとシェーダーの種類を増やさずに済む。パラメーター名の接頭辞は `wake_`。

## 光と限界

`River3d.caustics(0.0,0.24)` は水面高度と模様の移動速度を受け取り、Scene3d.withEmission に渡す Shade を返す。上向きの水没面を世界座標で評価する。Scene3d.withEmissionIntensity で強さを調整する。元の発光は置き換わる。

流速は定常の2次元近似。水位の時間積分、砕波、剛体への力の伝達は含まない。水面の高さには Scene3d.waves と waveOffsetAt を使う。集光模様は歪ませた Worley ノイズによる近似で、屈折した光線から照度を積算する計算は行わない。テストは `make test-engine_world`。

## WebGPU で水位を時間積分する場合

上の River3d の定常流とは別に、開発版の Texture3d.withComputeGrid で時間変化する水面を作れる。実行例は bench/river_gpu。以下は旧データでの例。2560×1408 の地形画像 channel.png（640×1408 の格子 4 枚を横に並べる）を用意し、次の設定で作った tex を Scene3d の textures に入れる。

```flix
let tex = Texture3d.withComputeGrid({
    hz = 150, step = stepSource, resolve = resolveSource,
    a = 0.68, b = 1.0, c = 1.0
}, initial);
```

stepSource と resolveSource はそれぞれ step.wgsl と resolve.wgsl の本文。材質では Texture3d.name(tex) を Field.Tex に渡す。各格子内の座標は u = (x + 5) / 10、v = (z + 6) / 22。格子の端から半画素以上内側に制限してから U を (u + 格子番号) / 4 にする。格子 0 の R は水位差（m）、G は泡、B と A は水深 34 cm と 125 cm の集光強度。格子 1 は水中の気泡、乱流強度、平均流からの速度差 XZ。格子 2 は R が 79 cm の集光強度、G が日照、B が水面の曲率の強さ、A が上半球の輝度。格子 3 は半球に投影した環境の線形 RGB。水面の法線は格子 0 の R で変え、泡の明るさを元の Water3d の emission に加算すると川底の透過色が残る。水面メッシュの頂点変位は別に指定する。

シーン時刻で進み、巻き戻しでは初期化して再計算する。初期化を含めて 4096 ステップを超えるシークでは、時刻 0 で初期化し、指定時刻の直前 1 秒分を再計算する。通常再生と履歴が異なる場合がある。WebGPU 以外は initial を表示する。Texture3d.withGridInputs で追加の 60 値を同じ格子に渡せる。

## 反射と屈折の描画パス

開発版の WebGPU では Water3d.Planar を選べる。通常の Water3d.material は従来どおり。1 つの水平な水面を想定する。

1. 読み込み時に Water3d.Planar.material(settings) を作る。normalTexture に登録済みの法線マップを指定する。
2. App.withPassPlan で Water3d.Planar.passes(level, reflected, through) を渡す。level は水面の世界 Y。どちらのシーンにも水面を入れない。reflected にはカメラと同じ側の物、through には水越しに見える物を入れる。水中に入ったら入れ替える。レンズの一部が水中にある間は両側の物を含める。水をまたぐメッシュを平面で切る処理はない。
3. 最終シーンの水面に Water3d.Planar.withView(level, scene, material) を付ける。カメラ、画面サイズ、水面高度はパスとそろえる。

反射・透過の色と深度はすべて Rgba16Float にする。water3d_mirror と water3d_mirror_depth は鏡像カメラの 66% 解像度、water3d_through は元のカメラの等倍。water3d_depth は同じ視点の距離を far で割って格納する。WebGPU では water3d_ で始まる描画先を 3D 材質から直接サンプルする。描画先を所有するのは TargetTable。読み取りより先に描画を完了させる。循環参照は避ける。

水面の法線に、異なる速さで流れる 3 帯域の法線マップを合成する。Water3d.Planar.materialWithSlope(settings, dx, dz) には水位の勾配を渡せる。River Lens は水位テクスチャの X と Z で前後 1 セルの差を 0.03125 m で割る。合成した法線、屈折率 1.333 と入射角から偏光 2 成分の平均反射率を求める。透過の参照位置は不透明な面の深度から推定する。屈折した先の深度で再投影し、距離が一致しない輪郭では補正量を減らす。画面外と水面通過時は元の画面の屈折色へ滑らかに戻す。屈折光線とシーン全体の交差判定は行わない。

水上では水を通る距離に応じて透過色を deepColor に近づける。これは散乱光の近似。木漏れ日を川底にも落とすには透過用の場面で directionalLight の shadow を有効にする。集光に使う resolve.wgsl の光線方向はシーンの directionalLight と合わせる。

materialWithFlow は速度差 vx、vz と turbulence の 3 つの Field を受け取る。局所速度を積分する時間を制限し、位相が半周期ずれた 2 組の波を補間する。ゲームの Waterline はカメラの手前の面に 9 点を置いて Scene3d.waveOffsetAt で境界を推定する。水面シェーダーでは視線ごとに球面上の GPU 水位で補正する。ポストエフェクトの水膜は 9 点の近似のまま。

Water3d.Planar.withPort は画面の左端から右端まで等間隔に 9 点の水際の V 座標（上端 0、下端 1）を受け取る。画面を横切る水際は、同じ 9 点をレンズの水膜用のポストエフェクトにも渡す。カメラ全体で一斉に反射率を切り替えず、視線ごとに入射側の屈折率を決める。

### 波の高さと反射

Water3d.Planar.materialWithGrid の最後の引数に Some({name,origin,size,width}) を渡すと、WebGPU の波の頂点はワールド XZ で高さを読む。origin は格子の左下、size は世界座標での幅と奥行き、width はテクスチャの横幅のうち格子が占める割合（River Lens は左 1/4）。R に世界座標での高さを入れ、境界付近で変位を弱める。Scene3d.withWaves が有効な面に使う。頂点では高さだけを加えるため、dx と dz に同じ格子の勾配を渡す。反射色・透過色と 2 枚の深度、法線、格子で 6 組を使う。格子と法線マップは Linear で統一する。Nearest を併用すると別の 1 組を使う。

反射レイは鏡像カメラの座標に写し、鏡像の深度から 2 回距離を推定する。画面外や手前の物体に当たる場合、水上は空のグラデーションと平面反射、水中は平面反射へ戻る。映り込む物が他の物の後ろに隠れた部分は復元できない。River Lens の太陽光の粗さは格子の水位の 2 階差分、乱流、画面上の法線の変化量で決める。

### River Lens の水面

主流は +Z。CPU の River3d.trace に限り、引数と戻り値の XZ を入れ替える。水面を 3×8 のパネルに分け、1 枚を 134×160 分割する。格子から読み取る波と別に Scene3d.waves のうねりも加える。

Water3d.Planar.materialWithRiverOptics は materialWithGrid と同じ寸法を使う。固定の視点から樹冠と岸の頂点色を上半球へ投影し、空の輝度に 1 を超える値を許す。太陽光を水面の法線と日照から求めるため標準 PBR は外す。水中の色には屈折経路の推定距離と、表面・経路の 42%・86% の日照を使う。影は実行前に固定の太陽方向で地形へ投影しておく。水面をまたぐレンズと空中の粒子には GPU の水位の読み戻しを行わない。

微細波は ShaderDoc.UnOp.Fwidth で画面の 1 画素が占める距離を推定し、解像できない周波数帯を弱める。法線の変化に合わせて環境色と近傍 4 点を混ぜる。直接光には GGX、Smith の可視性と水の F0 を使う。Fwidth は GPU のフラグメントで使い、近傍画素を持たない CPU の単一点評価では 0 を返す。

### WebGPU の計測と高速化

- `App.withDiagnostics` を設定したゲームで `FLIX_GE_GPU_TIMER=1 FLIX_GE_FRAME_STATS=1 bin/fge run` を実行すると、GPU のタイムスタンプを利用できる環境では、格子の更新（grid:step）と表示用テクスチャの計算（grid:resolve）を別々に計測できる。fps だけを記録する場合は `FLIX_GE_FPS_EVERY_SECOND=1 bin/fge run` を使う。
- [格子のシェーダー生成](../tools/river/README.md) で compactDispatch を有効にすると、横に並べた 4 枚に同時に書き込むシェーダーの起動数を減らせる。resolveCulling を使うときは通常カメラと反射カメラの両方を渡し、波の変位を含む高さの範囲を指定する。画面外でも流体の更新は続く。
- `FLIX_GE_OPAQUE_FAST=1 bin/fge run` は実験用。WebGPU の不透明なマテリアルで不要な discard を省く。カットアウト、ディザフェード、グループ、マルチメッシュを含むシーンが同時に処理される場合は通常の経路を使う。ブレンドとアルファカバレッジの描画も通常のまま。画素に差が出る場合があるためデフォルトでは無効。
- 同じ ComputeGrid2D による溶岩、雲、ガラス、草原、火の粉のサンプルと動画の生成手順は [tools/fields](../tools/fields/README.md) を参照。
