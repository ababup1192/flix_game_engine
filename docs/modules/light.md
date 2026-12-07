# 光・影・色・シェーダー・時刻の色

> [docs/module-index.md](../module-index.md) の分野の 1 つ。1 行 = 1 件で、`make module Q=<語>` が行ごとに引く。
> 型と引数は `make api Q=<名前>`、使い方は `engine_world/src/<名前>.flix` 冒頭の doc。

## やりたいこと → モジュール

| やりたいこと | モジュール |
|---|---|
| 面を画素ごとの計算で塗る（動く霧・水面・溶岩・vignette。単色 box の置き換え） | ShaderDoc + Render（shaderFill / shaderFillMasked）→ [書き方](../shader-doc.md)（実例: `templates/tidepool-starter/assets/caustics.shader.json`） |
| シェーダー面を多角形の形に抜く（池・水たまり） | Render（shaderFillMasked） |
| 光らせる・暗く沈める（加算・乗算の重ね方） | Render（blended） |
| 色を作る（0〜1・0〜255・#rrggbb）・2 色を混ぜる・比べる | Color.rgb / rgb8 / hex / mix / channels |
| 色を明るく・暗くする | Color.lighten / Color.darken |
| 縁がふわっと消える光球・煙玉を置く | Render（glowAt）/ fx.json の shape "glow" |
| 放射状の明かり・翳りを 1 枚で置く（松明・スポットライト・vignette。アセット不要） | Render（lightAt / darkAt。組み込みテクスチャは engine の RadialBuiltin） |
| 空・水面・光の帯のグラデを 1 部品で塗る（頂点色つき凸ポリゴン。1px の細い矩形を積まない） | Render（gradPolygon / vgrad） |
| 暗い部屋に光源を置く（穴あきの暗くするオーバーレイ+ハロ） | Light |
| 複数光源＋影（光マップ。Pass に灯りを集めて Multiply で貼る） | Light（lightMapPass / lightMapOverlay）+ App.withPassPlan（Render.passPlan で包む） |
| 光源を JSON で宣言する（light.json） | LightDoc + Light |
| 壁に影を落とす（単一光源のハードシャドウ） | Shadow |
| 夜のガラス・鏡・磨いた床に姿を映す（明るいところは光として返し、暗いところは影として重ねる） | Mirror |
| 時刻で世界の色を変える（朝の青・夕の橙・夜の紺）・影の向きと長さを回す | Daylight |
| 見下ろしの落ち影を置く（接地の暗がり + 時刻で回る日影） | Daylight.groundShadow |
| 光側は暖色・影側は寒色へ近づけて階調を増やす | Color.warm / Color.cool |
| 段々の光（ドット絵調の輪・ディザの光）を面 1 枚で作る | ShaderDoc.bayer4 / bayer8 + Field.Quantize + Field.RectSize（下の手本。専用の部品は無い） |
| 下がる落ち方（中心 1 → 縁 0・縁の傾きが 0）を自分で計算する | Num.smoothFalloff |
| ライト・照明（PointLight2D・Light2D・DirectionalLight・ポイントライト・ライトマップ） | Light / LightDoc / Daylight / Scene3d |
| 昼夜の移り変わり（day night cycle・時間帯・朝夕）・天気 | Daylight / Calendar / Fx |
| 鏡・反射（mirror・reflection） | Mirror / Scene3d |
| 色（Color・HSV・rgb・グラデーション・gradient）を作る・混ぜる | Color |
| ベクトル（Vector2・Vec2・内積・正規化）・角度（atan2） | Vec2 / Rot2 / Num |

## 段々の光の手本

専用の部品は置かない。光の強さの場に Bayer のしきい値を足して `Quantize` で段に切ると、段の境がディザの粒になる。
`ShaderDoc.bayer4(px, py)` の px・py は `Uv × RectSize`（面の左上から数えた design の px）。
面の大きさが違っても、粒の大きさは同じ px になる。模様の原点は面の左上なので、隣り合う 2 つの光の面では目がずれる。
そろえたい時は、面の位置を `Param` で渡して px・py に足す（`Bin(Add, px, Param("originX"))`・`Render.withShaderParams` で面ごとに渡す）。
3D の材質には rect が無いので、`RectSize` を読む Spec は 3D の材質に置けない（置くと材質を組む時に止まる）。

```flix
use ShaderDoc.{Field, Shade, Out, Axis, BinOp, UnOp}

/// steps 段のディザつきの光の輪。Render.shaderFill で置き、Render.blended(Add) で重ねる。
def bandedLight(steps: Int32, color: Color): ShaderDoc.Spec =
    let px = axis -> Field.Bin({ op = BinOp.Mul, a = Field.Uv({ axis = axis }), b = Field.RectSize({ axis = axis }) });
    let glow = Field.Un({ op = UnOp.Sat, of = Field.Bin({ op = BinOp.Sub, a = Field.Const(1.0),
                   b = Field.Bin({ op = BinOp.Mul, a = Field.Const(2.0), b = Field.Radial({ cx = 0.5, cy = 0.5 }) }) }) });
    let nudge = Field.Bin({ op = BinOp.Mul, a = ShaderDoc.bayer4(px(Axis.U), px(Axis.V)), b = Field.Const(1.0 / Int32.toFloat64(steps)) });
    let banded = Field.Quantize({ of = Field.Bin({ op = BinOp.Add, a = glow, b = nudge }), steps = steps });
    { name = "banded_light", cycleRate = 0.0, bindings = Nil, out = Out.Fill({ shade = Shade.Solid(color), alpha = banded }) }
```

## モジュール 1 行紹介

- **Daylight** — 1 日の進み（0〜1）から「空気の色」と「太陽の位置」を決める。色は画面全体に乗算で薄く掛け、太陽からは影の向き・長さ（shadowAt）とドット絵に当てる光の向き（lightStepAt）を導く。暗さ（darkness）を読めば、明かりの点灯と空の色が食い違わない。落ち影は見下ろしが groundShadow（円 1 つ）、横視点が sideShadow（横半径と縦半径を別に取り、足元の高さから左右へだけ伸びる）。
- **Light** — 光源の値（位置・半径・色）から灯りの絵を導く。方式は 2 つで使い分ける:暗くするオーバーレイ方式（items。穴の外は一様な闇。pass 不要で rim・ハロ拡大の質感あり。影は単一光源のみ）と光マップ方式（lightMapPass / lightMapOverlay。環境光のある夜。光源が何個でも光ごとに影が落ちる。App.withPassPlan と組む。光 A の影は光 B の灯りも消す割り切り）。
- **Shadow** — 光と壁の頂点列から影の四角形を導く（当たり判定の形からも作れる）。
- **Mirror** — 面（夜のガラス・鏡・磨いた床）に映る姿を、ドット絵の走り（PxSprite.Run）から組む。映り込み用の絵を別に描かないので、元の絵を直せば映るほうも一緒に直る。映るかどうかと、どのコマをどこへ合わせるかは呼び側の決めごと。
- **LightDoc** — light.json（光源の質感）の宣言層。暗さ・照り返しフチ・ハロの大きさ・環境光・影の濃さ・光源の並びを JSON に書き、Spec へ読み取る。壁の遮蔽形はゲームの World が持つので含まない。ambient / shadowStrength（光マップ方式用）は 0.19 系から — 古いバージョンのエンジンは読み飛ばして既定になる。
