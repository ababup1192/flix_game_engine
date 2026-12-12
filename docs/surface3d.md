# Surface3d の使い方

室内の反射画像と間接光を使う材質をロード時に組み立て、描画前に視点を渡す。既存の Scene3d.Material3d と同様に法線マップ、両面描画、クリアコートを足せる。カメラが複数ある場合はビューごとに更新する。

```flix
let k = ShaderDoc.Field.Const;
let metal = Surface3d.material({
    albedo = {r = k(0.66), g = k(0.67), b = k(0.69)},
    metallic = k(0.74), roughness = k(0.29),
    probe = room, bounce = 0.54, reflection = 0.72, wear = 0.19,
    light = Vec3.v3(0.38, 0.76, 0.58),
    layer = Surface3d.Layer.Brushed({
        axis = Vec3.v3(0.0, 1.0, 0.0), anisotropy = 0.78
    })
});
let item = Scene3d.meshInstance(mesh, world) |> Scene3d.withMaterial(metal);
Surface3d.view(eye, item)
```

`room` は `Surface3d.Probe`。実際の生成例はデモの probes.mjs と src/LocalProbe.flix にある。反射画像は sRGB で保存し、Texture3d.name で得た名前を texture に、テクスチャをシーンの textures に入れる。画像の中心が +Z、右が +X、下が +Y の八面体マップを使う。単位ベクトルを各成分の絶対値の和で割り、Z が負なら XY を (1−abs(YX)) × sign(XY) に折り返し、0〜1 に写す。符号は 0 を正とする。px、nx、py、ny、pz、nz は各軸に向いた半球上の放射輝度を、余弦と立体角で加重平均した線形 RGB。シェーダは法線の各成分の符号で3面を選び、成分の二乗で補間する。

| 設定 | 効果 |
|---|---|
| Ordinary | 木、塗装、樹脂。既存の金属度・粗さと局所環境光を併用 |
| Brushed | axis を法線に直交する面へ射影し、異方性 GGX 分布と Smith の可視性でハイライトを計算。金属度に応じて反射率を調整。axis はワールド座標、anisotropy は0〜1 |
| Cloth | Charlie 分布と Neubelt の可視性で繊維の光沢を計算。roughness に応じて粗さ0.25、0.5、1.0の分布を補間。斜めから見た起毛の光にはプローブの拡散光も使用。sheen は両方の強度 |
| Glass | ior でフレネル反射率を決め、distortion で背景の UV を揺らす。透過色と反射色を線形空間で合成。スクリーンコピーを用意できる描画経路で使用 |
| wear | UV に沿う汚れで色と粗さを変える。0で無効。傷の位置や時間変化のシミュレーションは行わない |
| light | 面から代表光源に向かうワールド方向。Brushed、Cloth に使用 |
| reflection、bounce | 反射画像と拡散光の寄与。既存の環境反射と併用するときは強さを抑える |

## スクリーンスペース反射との併用

磨いた金属の例では material の結果に `Scene3d.withReflections(Scene3d.Reflections.ScreenSpace, metal)` を適用します。Brushed でも摩耗を含めた roughness をそのまま PBR に渡し、0.3 以下の画素で SSR が有効になります。画面内で反射先が見つからない場合に使う環境マップは Scene3d の正距円筒マップです。室内なら withEnvironmentBox にワールド座標の範囲と撮影位置を渡します。移動する室内では範囲と撮影位置の両方を動かしてください。

Glass は透過と反射を自身で合成します。SSR も使う場合は withMetallicRoughness で金属度0と粗さを指定してから withReflections を適用します。SSR で読めるのは描画済みの不透明物だけです。どちらの材質でも Surface3d の八面体マップは独立した補助反射なので、reflection を小さくして重複を抑えます。完全に PBR の反射だけにする場合は reflection を0にします。

## 適用範囲

- この材質は ShaderDoc の共有式から構成する。カメラ位置を定数にすると毎フレームシェーダの再生成を招くので、view はパラメータだけを更新する。材質名 fge.Surface3d.v1 と surfEyeX、surfEyeY、surfEyeZ はこの用途に使う。
- マップは材質ごとに選ぶ。プローブ位置の自動探索、視差補正、動的な再ベイクは行わない。粗い面は反射を半球平均に寄せる近似を使う。
- 局所光と補助ハイライトは既存の PBR に emission 経由で加算する。代表光源1方向の近似で、各ライトの強度やシャドウマップには連動しない。既存の霧の後に加わるため、距離20から80の間で寄与を減らす。withEmission や withMetallicRoughnessShade で同じ欄を上書きすると、その部分の効果が消える。
- ガラスが参照できるのは不透明物の画面コピー。奥にある別の透明物、画面外、厚みのあるレンズ内部の光路は解かない。

## 連続した反射プローブ

`Surface3d.materialWithAtlas(atlas, settings)` は、settings の probe.texture に並べた八面体マップを2枚ずつ読みます。columns と rows はタイル数、frame は0から始まる小数のインデックスです。左上から横に数え、最終タイルで止めます。各タイル内を線形フィルタで読み、2枚の色を線形光に戻してから混ぜます。inset は各タイルの片側で避ける余白の割合です。タイルの外周を別の画像と混ぜないよう、少なくとも半テクセル分を取ります。

```flix
let atlas = {columns = 8, rows = 8, inset = 0.008,
             frame = ShaderDoc.Field.Param({name = "travelProbe"})};
let m = Surface3d.materialWithAtlas(atlas, settings);
let params = Map.insert("travelProbe", index, Scene3d.materialFieldsOf(m)#params);
let item = Scene3d.meshInstance(mesh, world) |> Scene3d.withMaterial(Scene3d.withParams(params, m));
Surface3d.view(eye, item)
```

m はロード時に作り、移動中はパラメータだけを更新します。補間されるのは反射色で、6方向の拡散光は settings の値を保ちます。走行時の例では、別にサンプリングした窓外のRGBから Scene3d の ambient を更新します。Glass は distortion が0以外のとき、表面と裏面でずれた2回の背景サンプルを合成し、wear を透過光のくもりにも使います。

## 開口部からの散乱光

`LightVolume3d.projector` はロード時に呼びます。返った関数に毎フレーム eye、開口の center、散乱係数 density を渡すと Scene3d.Instance3d を返します。投影元のマスクはシーンの textures に含めてください。

```flix
let projectLight = LightVolume3d.projector({
    right = Vec3.v3(1.0,0.0,0.0), up = Vec3.v3(0.0,1.0,0.0),
    towardLight = Vec3.v3(-0.68,0.685,1.12), width = 9.6, height = 1.8,
    depth = 2.37, range = 7.0, steps = 14, mask = Texture3d.name(mask),
    tint = Color.rgb(1.0,0.893,0.701)
});
projectLight({eye = eye, center = center, density = 0.05})
```

right × up が外側で、towardLight は光源へ向かう方向です。マスクのRは透過率で、上が V=0、外周は黒にします。カメラの近クリップ距離は0.1未満を想定します。視線を不透明物の深度または range までたどり、光源方向に投影したマスクを steps 回読みます。開口面の内側 depth までを積分します。光学的な厚さ τ から α を τ/(1+τ) で近似する薄い霧向けの処理です。窓から見たシルエットの変化はマスクに自動反映されません。画面コピーを使う別のマテリアルや透明物は遮蔽物に含まれません。

## 区間ごとの透過率

等間隔でない開口も扱う場合は `LightVolume3d.projectorWithBands(settings, Vector#{0.25,0.7})` でマスクのU座標を3区間に分けます。返った関数を `draw(frame, Vector#{1.0,0.15,0.7})` のように呼びます。境界は昇順で0〜1、最大7本です。各区間の透過率は0〜1に制限し、省略した区間は1とします。光量だけが変わる場合は区間を固定し、透過率を毎フレーム渡してください。単一の光量なら従来の projector が使えます。
