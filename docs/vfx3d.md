# 3D VFXアセット

3D VFXは複数のレイヤーを持つ、有限の演出。ゲームやTimelineが開始時刻と配置を決め、プレイヤーは指定した時刻の描画要素だけを返す。設定の実例は[炎の竜巻](../bench/scene3d/assets/vfx/vortex.vfx.json)と[着弾](../bench/scene3d/assets/vfx/impact.vfx.json)。

## 再生

読み込み時にJSON文字列を Vfx3dDoc.parse に渡す。Ok の Spec から、配置ごとにプレイヤーを一度作る。座標はエンジンのワールド単位、配置の回転はラジアン、時刻は秒。

```flix
let placement = { id = "impact-1", position = hitPosition, rotation = Vec3.zero(), seed = 11 };
let player = Vfx3d.prepare(spec, placement, receivingInstances);
let sample = Vfx3d.sampleAt(player, elapsedSeconds, None);
Vfx3d.applyTo(sample, scene)
```

receivingInstances はデカールの投影先。まっさらなシーンに貼る場合は Nil を渡せる。各フレームでその時点のゲームシーンに sample を合成する。グループまたはレイヤーのIDを Some で渡すと単独表示になる。アセットの終了時刻ちょうどで描画要素は空になる。

## ファイル

ルートは version（1）、duration（秒）、groups。各グループは id、layers を持ち、name で表示名を指定できる。各レイヤーは id、kind、life が必須。IDはグループとレイヤーを通して一意。start は秒で、既定は0。

| kind | 主な設定 |
|---|---|
| ribbon | width、segments、path。centerOffset、width、twist のカーブはリボンの根元から先端に沿って評価する |
| particles | count、rate、particleLife、velocity、accel、spread、width。alignment、rotation、angularVelocity で姿勢を指定する。rate が0なら一括発生 |
| mesh | shape（quad、box）、scale、path |
| decal | size、normal。貼る相手のメッシュを prepare に渡す |
| light | range、intensity、color |
| volume | size、radius、density、densityByHeight、emission など。下の「ボリュームを作る」を参照 |

位置の基点は offset。path に travel、radius、endRadius、height、turns、spin、phase を指定する。turns と phase は回転数、spin は毎秒の回転数。色は "#ffb752" の形式。カーブはたとえば opacity に `[[0,0],[0.2,1],[1,0]]` と書く。横軸は0〜1で昇順。粒子の個別カーブは粒の有効寿命、その他の時間カーブはレイヤー寿命に合わせて評価する。透過材質の blend は alpha または emissive。emissive はアルファ合成する材質に自己発光を加える。

## プレビュー

bench/scene3d のプレビューはゲームと同じ Vfx3d.sampleAt を使う。JSONを差し替えて、同じ時刻にすべてのレイヤーを重ねたり、IDを指定して1つだけ取り出したりできる。

bench/scene3d から `make vfx-preview` で起動する。Space で再生・停止、左右キーまたは下端バーでスクラブ、A/D でカメラ回転、S でソロの対象を順送り、0 で全表示、Tab でアセット切り替え、R でファイルを読み直す。ファイルパスは VFX_FILE と VFX_ALT で指定できる。

固定時刻のPNGを書き出す例。

```sh
cd bench/scene3d
VFX_TIME=3 VFX_SOLO=fire-swirl make vfx-capture
```

## 軌道と時刻

リボンは軌道の両端を0と1として、各分割点の位置を同時刻に評価する。メッシュとライトはレイヤー寿命に沿ってこの軌道を進む。粒子では出生時のレイヤー進捗で発生源の位置を確定し、その位置から初速と一定加速度で動く。spread は初速に加える各軸のばらつき。デカールは静的な受け面に固定し、アニメーションは色と不透明度で行う。

描画するレイヤーの material には任意で ShaderDoc のJSONをインライン指定できる。レイヤー色と不透明度は素材の出力に掛かる。時間に同期したい式は予約パラメータ vfxTime を使う。ライトは Scene3d に合成したあと、ゲーム側の既存ライトと一緒にレンダラーの可視性・距離選別を受ける。

同じ時刻で全グループを個別に書き出すときは VFX_GROUPS=1 を指定する。VFX_ORBIT=1 と VFX_FRAMES を併用すれば、VFX_TIME の時刻を固定してカメラを一周させ、帯の交差や奥行き順を確認できる。

## リボンの中心線とひねり

`centerOffset` は `path` の中心線に足す配置ローカルの XYZ オフセット。定数なら `[x,y,z]`、カーブなら `[[0,[0,0,0]],[0.5,[0,0.4,0]],[1,[0,0,0]]]` と書く。`twist` は中心線の接線周りの角度（ラジアン）で、数値またはスカラーカーブを取る。どちらも既定はゼロで、キー間は線形補間する。分割数は `segments` で決まる。大きくひねる場合は帯の途中にも分割点を置く。正のひねりは始点から終点へ向く接線を軸にした右手回転。幅と同様、カーブの横軸は始点が0、終点が1。マテリアルからは `uv.x` で帯に沿った位置、`uv.y` で幅方向の位置を読める。

## 粒子の姿勢とマテリアル

`alignment` を省くと `quad` はカメラに向き、`box` は配置の向きを使う。明示指定では次の向きを選べる。

| alignment | 姿勢 |
|---|---|
| camera | カメラを向く。初期姿勢と角速度の Z 成分だけを画面内のロールに使う |
| velocity | 粒子のローカル +Y が、その時刻の速度を向く |
| axis | 粒子のローカル +Y が、配置ローカルの `axis` を向く。既定方向は `[0,1,0]` |

`rotation` は初期角度（ラジアン）、`angularVelocity` は角速度（ラジアン毎秒）。どちらも XYZ 配列で、既定はゼロ。軸または速度を基準にする場合は、基底に初期回転、次に出生からの経過秒によるローカル回転を合成する。速度がゼロに近い場合は初速、それもゼロなら `axis` を使う。

粒子マテリアルでは `param.vfxParticleAge` が正規化した粒子寿命、`param.vfxParticleRandom` が配置の seed・レイヤーID・放出番号で決まる 0 以上 1 未満のスカラー。時間に沿った透明度は前者、粒ごとの配色は後者で作れる。`param.vfxTime` は従来どおりレイヤーの経過秒を返す。

## 小さな作例

| アセット | 注目する設定 | 見やすい時刻 |
|---|---|---|
| [斬撃](../bench/scene3d/assets/vfx/slash.vfx.json) | `centerOffset` で刃の軌跡を弧にし、`twist` で帯の縁を手前へ向ける。消える時刻は別の `opacity` カーブで設定 | 0.30秒 |
| [紙吹雪](../bench/scene3d/assets/vfx/confetti.vfx.json) | 落下する短冊が `angularVelocity` で自転する。色は粒ごとに固定し、寿命の終わりに薄くする | 0.90秒 |
| [風の竜巻](../bench/scene3d/assets/vfx/wind-spiral.vfx.json) | 螺旋のリボンを先端に向けて曲げ、ノイズで輪郭を崩す。飛び出した砂粒は速度方向にそろう | 0.70秒 |

```sh
cd bench/scene3d
VFX_FILE=assets/vfx/confetti.vfx.json VFX_TIME=0.9 make vfx-capture
```

## ボリュームを作る

`kind: "volume"` は空間内の密度と発光をサンプルするレイヤー。竜巻の [funnel レイヤー](../bench/scene3d/assets/vfx/fire-vortex-volume.vfx.json) と [床霧](../bench/scene3d/assets/vfx/ground-fog.vfx.json) を同じプレイヤーで再生できる。テクスチャは不要。

| 調整する箇所 | フィールド |
|---|---|
| 空間の形 | `size` は底中心を基準とする XYZ 全幅。`radius` は高さに沿う半径倍率、`densityByHeight` は同じ高さでの密度倍率。根元が0、頂点が1 |
| 寿命に沿う変化 | `heightScale`、`density`、`rotation`、`emission` はレイヤーのローカル時刻を寿命で割って評価する。開始秒と長さは `start` と `life` |
| 模様と色 | `twist` は高さ方向のねじれ、`rotation` とともにラジアン。`frequency` は模様の周波数。`baseColor` と `hotColor` は低温側と発光側の色 |
| サンプリング | `slices` は奥行きの断面数、`resolution` は断面内の解像度。いずれも2〜64。全ボリュームの `slices × resolution²` の合計上限は262144 |

白い部屋のプレビューは `bench/scene3d` から起動する。スライス版の竜巻は、作者側の [密度と発光の関数](../bench/scene3d/src/render/VortexField.flix) を柱と接地部に登録している。S でレイヤー単独表示、Tab でJSONだけの床霧に切り替える。

```sh
VFX_MATERIAL=vortex make vortex-preview
```

独立した Timeline クリップで発光を制御する例は同じプレビューにある。次の指定では柱の発光だけが4秒から始まり、3秒間で立ち上がって減衰する。地表の炎は元のJSONの時刻で再生される。

```sh
VFX_MATERIAL=vortex VFX_EMISSION_LAYER=funnel VFX_IGNITION_TIME=4 VFX_EMISSION_DURATION=3 make vortex-preview
```

通常のゲームでは `Vfx3d.prepareWithVolumes(spec, placement, targets, fields)` で、レイヤーIDから作者の関数（`Vfx3d.VolumeField`）を引くMapを渡す。その後は `sampleAt` と `applyTo` で再生する。関数は正規化したローカル座標（XZは−1〜1、Yは0〜1）とレイヤーのローカル秒を受け取り、`{density, emission}` を返す。独自の場では作者が半径・回転・高さ別の密度を関数に反映する。エンジンはJSONによる配置、高さ、時間ごとの密度・発光倍率、クリップ、透明合成を担当する。登録しないレイヤーには既定の場を使う。JSONだけで竜巻を試すには `VFX_FILE=assets/vfx/fire-vortex-volume.vfx.json make vfx-preview`。

スライスは視線方向に並ぶ透明メッシュで、通常の不透明シーンの深度に従う。他の半透明物との前後関係は通常の透明描画のソートに従う。交差する物体の境界や細い筋は断面間隔と解像度に影響される。既定の散乱色は場のマスクに沿ったグラデーションで、自己シャドウのレイマーチは行わない。

竜巻の全尺をOpenGLで保存するには、同じディレクトリで `VFX_MATERIAL=vortex FGE_GPU=on VFX_OUT=debug/vortex-video make vortex-video` を実行する。既定は24 fps・214コマ。出力先の `frames.mkv` と `frames.json` に映像と使用したレンダラーが記録される。

## WebGPUのボリューム材質

シーンの `volumeDivisor` を2〜8にすると、ボリュームを縦横それぞれ指定の比率に縮小して描き、不透明物の深度を照合しながら元の解像度へ合成する。既定の1は等倍。粒子、デカール、ゲーム内のモデルは元の解像度で描く。縮小すると細い煙の筋や、細い物体の周囲ではボリュームが欠ける場合がある。作例は `make -C bench/scene3d elemental-volume-play` で再生できる。

ボリュームレイヤーの任意の文字列 `materialId` で、複数レイヤーから同じGPU材質を参照できる。省略するとレイヤーIDを使う。通常のスライスに与えるFlixの場は、従来どおりレイヤーIDで指定する。

ロード時に `Vfx3d.validateWebGpuVolumes(spec, registered)` に登録済みWGSL材質IDの集合を渡すと、明示したIDの登録漏れをレイヤー名とともに返す。ゲームでは各フレームの `sample` を `Vfx3d.applyToWithWebGpuVolumes(sample, scene, materials)` でシーンへ合成する。辞書の値は `{ source = String, steps = Int32, parameters = Vector[Float64] }`。未登録のレイヤーをスライスで描くには `materialId` を省く。

WGSLは `fn sampleVolume(localPosition: vec3f, localTime: f32, emission: f32, ds: f32) -> vec4f` を定義する。返り値のRGBは線形色、Aは単位長あたりの消散係数。マテリアルから `volumeSeed()` でレイヤーのseed、`volumeParams0()` と `volumeParams1()` で配置ごとの2組のvec4を読める。parametersの先頭8個を使い、足りない成分はゼロ。ステップ数は1〜192。

## OpenGL のボリュームレイマーチ

OpenGL の通常のゲームシーンでは `Vfx3d.applyToWithRayVolumes` に材質IDとGLSLマテリアルの対応を渡せる。登録したレイヤーについて、レンダラーが各画素からローカルのボックスへレイを飛ばす。カメラの手前・奥のクリップ面と不透明シーンの深度で区間を切り、奥行き方向にサンプリングする。未登録のレイヤーは通常のスライス経路を使う。CPUのシーンを作る場合はスライス用の場を登録し、`applyTo` で合成する。

ユーザーのゲームが用意するGLSLファイルには、次の関数を定義する。座標は配置ローカルのワールド単位、時刻はレイヤーのローカル秒。`emission` はJSONまたはTimelineから渡る発光倍率。`ds` はワールド空間の1ステップの長さにレイヤーの密度倍率を掛けた値で、自己シャドウの評価を省く判断などに使える。戻り値のRGBはマテリアルの色、Aは単位長あたりの消散係数。散乱色や自己シャドウをどう求めるかはマテリアルで決める。

```glsl
vec4 sampleVolume(vec3 localPosition, float localTime, float emission, float ds);
```

レンダラーは `alpha = 1 - exp(-max(0, A) * ds)` を計算し、色を手前から積算する。残りの透過率が0.012を下回ったら終了する。レイマーチは不透明物の後、他の半透明メッシュの前に描く。複数のボリュームは中心のカメラ深度で奥から順に合成する。交差する2つの場の内部を同時に積分する処理は含まない。

ボリュームの描画負荷はシーン単位で調整できる。たとえば `{ volumeDivisor = 2 | scene }` は縦横を半分にしてレイの本数を約1/4にする。既定は1（等倍）、有効範囲は1〜8。縮小した色とアルファを拡大する際は、不透明物の深度を照合する。細い炎や煙の筋がどこまで残るかは、ゲームで使う解像度とカメラ距離で確認する。

竜巻の[GPUマテリアル](../bench/scene3d/assets/vfx/fire-vortex.glsl)と[JSON](../bench/scene3d/assets/vfx/fire-vortex-ray.vfx.json)を `bench/scene3d` で再生する。

```sh
make vortex-preview
VFX_CAMERA=reference VFX_OUT=debug/vortex-ray make vortex-video
```

`VFX_RAY_STEPS` は奥行きサンプル数（1〜192）。専用版との比較は192ステップ、648×400の基準カメラを使う。`VFX_STAGE=empty VFX_SOLO=funnel` で背景と周辺レイヤーを外せる。スライス版の比較には `VFX_MATERIAL=vortex` を指定する。

竜巻のプレビューと動画は、Unityのコード版を基準とする等倍・192ステップの `raymarch` が既定。軽量設定の `VFX_MATERIAL=realtime` では、元の風・炎の密度関数を40ステップで積分し、自己シャドウをローカル密度で近似する。シーンの高さに合わせてボリュームの描画高さを約135ピクセルに設定し、縮小率は最大8。部屋と破片は通常の解像度で描く。`VFX_VOLUME_DIVISOR` で縮小率を固定できる。動画の既定は等倍・192ステップの `raymarch`。軽量設定でフルHD動画を撮るには次を使う。

```sh
VFX_MATERIAL=realtime VFX_VIDEO_WIDTH=1920 VFX_VIDEO_HEIGHT=1080 make vortex-video
```

GPU時間を測るには、同じディレクトリで `VFX_STAGE=empty VFX_SOLO=funnel ../../bin/flix run --entrypoint VfxPreview.timing` を実行する。1秒・4.25秒・7秒で時刻を固定し、ボリュームの有無を切り替えた9組のGLクエリーで差の中央値を出す。特定のコマだけを測るには `VFX_TIME=4.25` を指定する。`VFX_BENCH_WIDTH=1920 VFX_BENCH_HEIGHT=1080` で実際の描画先とカメラの縦横比をフルHDに設定できる。

フルHDの部屋で竜巻を最後まで測るには `make vortex-bench` を使う。64コマ暖機してから120 Hz刻みでシーンを更新し、GPUが各コマを完了するまでの時間と8.33 msを超えたコマ数を表示する。ウィンドウへの表示時間とHUDは計測範囲外。

さらに負荷を抑えるには `VFX_MATERIAL=fast make vortex-preview`。簡略化した別のマテリアルで32ステップ、縦横1/3にする。渦の細い筋、すす、地表の炎の形はrealtimeと異なる。

竜巻のボトルネックをフルHDで切り分けるには、`bench/scene3d` で次の2通りを実行する。

```sh
VFX_MATERIAL=raymarch VFX_TIME=4.25 VFX_BENCH_PROFILE=1 make vortex-bench
VFX_MATERIAL=raymarch VFX_TIME=4.25 VFX_BENCH_PROFILE=noise make vortex-bench
```

前者はシーンのみ、消散係数のみ、柱単独、地表ボリューム単独、影なし、自己シャドウ1〜3サンプルを比較する。地表に重なる炎の粒子は全条件で描く。後者は視線上のサンプル数を一定にするため、計算した密度をRGBへ書き、消散係数を低い一定値に置き換える。柱だけ・地表だけ・両方の3Dノイズを位置依存の簡単な式に替えて差を見る。どちらも各条件を2回暖機し、順序を反転しながら9回のGPU時間を出力する。
