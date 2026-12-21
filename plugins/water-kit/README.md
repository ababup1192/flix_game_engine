# WaterKit

ゲームのカメラ・地形・キャラクターに合わせて流れる水面を描く。水の描画とゲームの進行は別々に扱う。1 単位は 1 m、+Z が下流、+Y が上。1 つのシーンにつき平面反射を使う水域は 1 つ。

## 導入

ゲーム側で `bin/fge plugin add water-kit` を実行する。依存する water-surface も入る。接続例も一緒に導入する場合は、ゲーム側で `bin/fge plugin add water-kit --example` を実行する。

エンジンのルートから次を実行する。GAME はゲームの絶対パスにする。

```sh
node tools/river/build.cjs "$GAME/assets/water" tools/river/examples/stream.cjs
```

川底や岩の形と太陽方向を変える場合は [生成ツール](../../tools/river/README.md) の設定も更新する。地形メッシュはゲーム側で配置する。生成した PNG 2 枚、WGSL 2 本、manifest.json を一緒に配布する。

1. [example.flix](example.flix) のように初期化時に load → build を呼ぶ。load に渡す Config は manifest の origin、size、hz、wakeSlots に合わせる。columns と rows はメッシュの枚数。level(x,z) は波を含めない平均水位で、生成時の elevation と合わせる。
2. ゲームの更新時に scene.time を秒で進める。水面を追加する前の scene で `WaterKit.frame(layer,scene)` を呼ぶ。frame を Render.scene3d に、plan を App.withPassPlan に渡す。反射用の空などを個別に選ぶ場合は frameWith を使う。below は水面を除くシーン全体を渡す。
3. `App.withPostStackParams` に `WaterKit.post(layer,scene,base)` と `WaterKit.params(layer,scene)` を返す関数を渡す。水際の位置はカメラと水位から算出する。水中ポストは水域の外ではゲーム側で切る。地形や岸の高さで水域の内外を判定する処理は含まない。
4. ゲーム内で設定を変えるときは `Water3d.profileSpec()` を DocRow に登録する。読み込み済みの Assets と新しい Profile で build をやり直す。毎フレームの再生成は避ける。

[比較サンプル](../../bench/water_styles/) に App の組み込み例がある。

## 画風と負荷

| 設定 | 描画 |
| --- | --- |
| Photoreal、Cinematic の High | WebGPU の流れ、微細波、白波、反射・屈折用の描画パス。Cinematic は吸収を強め、深い水を青くする |
| Stylized、Toon、Pixel、LowPoly、Fantasy | ノイズ、色の段階、サンプル位置、メッシュ密度、発光を画風ごとに変更 |
| Lava、Mist | 同じ格子を発光や半透明の層に使用。水中ポストは無効 |
| Medium | WebGPU の格子と簡易材質。平面反射パスを省く |
| Low | 格子の計算と平面反射パスを省く。非 WebGPU では明示的に選ぶ。水位はパネル中心の値で近似するため平坦な水域向け |

色と明るさの調整項目は画風によって使うものが異なる。Low でも load は同じアセットを読む。Lava と Mist は表面の見た目を変えるプリセットで、溶岩の熱や霧の体積を計算するものではない。

## 動く物体とほかの材質

- 通常の格子では `WaterKit.withSources` に最大 15 個の中心 XZ・半径・強さを渡す。結果の Layer を全パスで共有する。波源が消えたら Nil に戻す。ゲームが物体の座標を渡す。浮力や衝突の反力は計算しない。
- 同時刻には最初の入力を使う。シーク時に過去の入力は復元しない。魚の動きを時刻から再現する River Lens の設定は独自の force を使うため wakeSlots が 0。
- `Water3d.Surface.caustics(layer#atlas)` は魚や川底の emission 用。格子が有効な時だけ使う。しぶきは WaterKit.spray の変換行列に粒子メッシュを配置する。
- `FlowAtlas.sample`、`gradient`、`advect` と `Texture3d.withComputeGridParams` は水面に依存しない。独自の ShaderDoc から速度・高さを読み、色、頂点変位、発光に使える。
