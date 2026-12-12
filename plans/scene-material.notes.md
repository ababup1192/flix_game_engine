# Scene3d の材質・ライティング API 移行

## 設定を読む関数

以下の 6 件は公開済みのレコードから同じ型の値を読める。閉じた材質・環境マップの変更には引き続き `with*` を使う。

| 旧関数 | 移行先 |
|---|---|
| `cutoutThresholdOf(m)` | `Scene3d.materialFieldsOf(m)#cutoutThreshold` |
| `metallicRoughnessOf(m)` | `Scene3d.materialFieldsOf(m)#metallicRoughness` |
| `occlusionOf(m)` | `Scene3d.materialFieldsOf(m)#occlusion` |
| `clearcoatOf(m)` | `Scene3d.materialFieldsOf(m)#clearcoat` |
| `skyContributionOf(e)` | `Scene3d.environmentMapFieldsOf(e)#skyContribution` |
| `irradianceOf(e)` | `Scene3d.environmentMapFieldsOf(e)#irradiance` |

`hasBumpField(f)` も `Option.nonEmpty(f#bumpField)` と同じ。引数はすでに MaterialFields。既存の説明と例は docs/scene3d.md の金属と粗さ、AO、クリアコート、アルファの節にある。

## 描画用の値と設定値の違い

- `cutoutUniformOf` は無効時に 0 を返す。`hasMaterialOcclusion` と `hasClearcoat` は他の材質設定も検査する。`wavesOf` と `windOf` は同じ列挙型から別々のケースを取り出す。
- `environmentIntensityOf` と `skyCurveOf` は範囲外の入力を補正する。`directionalLightOf` は光源の有効性と向きの正規化を扱う。
- `pointLightBudgetFor` は画面サイズごとの目安、`effectiveMaxPointLights` はシーンの実効上限。`pickLights` は描画時に自動適用される。ゲームでは `pointLights` に全灯を渡す。診断は単独のシーンと複数のシーンで対象が異なる。

## 影とスポットライト

| 旧関数 | 移行先 |
|---|---|
| `Scene3d.maxShadowedPointLights()` | `Scene3d.shadowLimits()#pointLights` |
| `Scene3d.maxShadowMapSize()` | `Scene3d.shadowLimits()#mapSize` |
| `Scene3d.maxShadowPcfRadius()` | `Scene3d.shadowLimits()#pcfRadius` |
| `Scene3d.spotInnerRatio()` | 既定の比率は 0.8。内角を変えるときは `innerFovY` を指定する。`Scene3d.spotConeOf(spot)` は描画用の cos を返す |

## PBR の設定

`pbrParamMetallic`、`pbrParamRoughness`、`pbrParamOcclusion` は内部シェーダーのパラメータ名を返していた。文字列を返す公開関数は廃止した。金属度・粗さは `Scene3d.withMetallicRoughness(metallic, roughness, material)`、AO は `Scene3d.withOcclusionTexture(texture, strength, material)` で設定する。独自の値は `Scene3d.withParams` で渡せる。

## 互換性

ゲームが旧関数を直接使っている場合は移行が必要。`bin/fge api Scene3d.occlusionOf` のように旧名で検索できる。内部モジュールの MaterialBuild から直接呼んでいた場合も Scene3d の関数を使う。旧版の描画キャッシュは点光源の上限設定によって再生成される場合がある。
