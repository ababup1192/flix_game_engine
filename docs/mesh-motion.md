# mesh-motion

このリポジトリのプラグインを参照するゲームで `bin/fge plugin add mesh-motion` を実行します。

## Morph Target

頂点順と三角形が同じメッシュを用意します。読み込み時に `Plugin.MorphTarget.between(base, smileMesh)` で差分を作り、成功した値を保存します。次の式で複数の差分を合成できます。

```flix
Plugin.MorphTarget.blend(base, (joy, smile) :: (blink, closedEyes) :: Nil)
```

結果は Result です。重みは加算式で、0 なら変化なし、1 なら差分全体を適用します。前のフレームの結果を base に渡すと差分が累積します。スキニング前に適用し、UV、UV2、頂点色、スキンを引き継ぎます。法線は合成後に正規化し、接線は UV から再生成します。ベイク済みの shadowmask は引き継ぎません。

CPU でメッシュを作り直すため、動く顔などの小さいパーツに分け、重みが変わらない間は結果を再利用してください。

## 名前付きモーフとまばたき

このエンジンの `Model3d.loadWithMorphs(loader, path)` はモデルと同じ順序で各 primitive の差分を返します。スキン付きメッシュ 1 個の GLB に対応します。名前は `extras.targetNames`、差分は連続した FLOAT VEC3 の POSITION と任意の NORMAL です。sparse、TANGENT、アニメーションの weights 再生は対象外です。

```flix
let targets = Vector.get(i, bundle#morphs);
let smile = Plugin.MorphMixer.transition(Nil, ("joy", 0.8) :: Nil, t);
let closed = Plugin.Blink.pulse(Plugin.Blink.defaults(), secondsFromClosed);
Plugin.MorphMixer.blend(mesh, targets, ("blink", closed) :: smile)
```

各パーツにない名前は無視します。まばたきは閉じ切る瞬間を 0 秒とし、既定では 75 ms で閉じ、45 ms 保ち、120 ms で開きます。

WebGPU の内部カーネル `Render3d.Internal.Kernels.morphBlend()` は描画用の頂点配列、差分、重み、出力の順にバッファを受け取ります。差分はターゲットごとに全頂点を並べ、位置と法線に各 4 float を使います。出力には STORAGE と VERTEX を指定します。接線は元の値を維持します。プラグインの blend は CPU で動作し、描画時の自動切り替えはありません。

## Spring Bone

初期状態は `Plugin.SpringBone.start(root, offset)` で作ります。root は根元の位置、offset はアニメーションで決まる根元から先端へのベクトルです。両方とも同じ座標系を使います。

```flix
let cfg = { gravity = Vec3.v3(0.0, -2.0, 0.0) | Plugin.SpringBone.defaults() };
let next = Plugin.SpringBone.step(cfg, dt, root, offset, previous);
let rotation = Plugin.SpringBone.rotation(offset, next);
(next, rotation)
```

dt は秒です。rotation は差分の回転で、姿勢と同じ座標系に変換してから適用します。連結する場合は next#tip が子の根元になります。移動の瞬間に揺れを切るには start で初期化します。0.25 秒を超える停止後は自動で初期化します。衝突判定や布のシミュレーションは含みません。

## 髪や草のマテリアル

[Hair Cards](../tools/hair-cards/README.md) で作った色テクスチャのアルファを使う材質に適用します。下の名前はプロジェクトのテクスチャ名に合わせます。

```flix
let detail = { pbr = { metallic = 0.0, roughness = 1.0, texture = Some("lock_metallic_roughness") },
               normal = Some({ texture = "lock_normal", strength = 0.6 }) | Plugin.SurfaceDetail.cards(0.35) };
baseMaterial |> Plugin.SurfaceDetail.applyTo(detail)
```

cards は両面描画とアルファカットアウトを有効にします。布などには matte(0.8) から始めます。既存の PBR シェーダーを使い、粗さはテクスチャの G に係数を掛けます。
