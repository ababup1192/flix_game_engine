# ShaderDoc を式の文字列で書く（計画 第 3 版・2026-12-04）

第 1 版はレビューで 62 点、第 2 版は 72 点。第 3 版で直した所: Blend と Mix の丸めの違い・正規形の抜け（括り出し・既定値・time・saturate・色の形）と往復の比べ方・座標の下ろし方の向きと条件（汎用の下ろし先を G2 の `At` へ）・式の型の節・lint の口（入口の jar と precommit）・version の事実・重さの止める線とブラウザ版。

## なぜ

- エンジンの比べで、Godot・Unity の担当が空・地形・海を 40〜80 行のシェーダーで書けたのは、AI が GLSL / HLSL の書き方を大量に覚えているから。
- Flix_GE の ShaderDoc は同じことを JSON の木で書く。1 行の式が 20 行近くの木になり、トークンが重く、語彙（`kind` の名前）を覚え直す必要がある。
- 生の WGSL を直に書く口は、CPU の描き（ShaderEval）・画面を開かない撮りとテスト・型と lint・保存即反映から外れる。式の文字列なら今の木へ読み替えるだけなので、それらが残る。

## 何を作るか

ShaderDoc の場（Field）と色（Shade）を置ける所に、木の代わりに **GLSL 風の式の文字列**を置ける。

```json
{
  "version": 2,
  "note": "地面。傾きで岩。",
  "properties": { "rockFrom": 0.24, "rockTo": 0.42, "grainScale": 0.004, "grain": 0.2,
                  "grass": "#7aa04a", "rock": "#8a8278" },
  "shared": [
    ["slope", "oneMinus(normal.y) + (fbm(world.xz * grainScale, octaves: 3) - 0.5) * grain"],
    ["rockMask", "smoothstep(rockFrom, rockTo, slope)"]
  ],
  "out": { "kind": "fill", "shade": "mix(grass, rock, rockMask)", "alpha": 1.0 }
}
```

- **今の木の形も読み続ける**（混ぜて書ける）。既存の Doc は 1 字も直さずに同じ絵。
- JSON の数をそのまま場に置ける（`"alpha": 1.0` は `Const`）。

## 置き場所: JSON から JSON への前段

式のパーサーは、**式の字を `kind` の JSON の物へ展開して、今の `ShaderJson.parseWith` へそのまま渡す前段**として置く。

- 既定値（`numOr` / `intAt`）・Ref の前方参照の検査・色票（`@名前`）・欄の範囲の検査を作り直さずに済む。`parseField` の 34 か所の呼び手に文脈を通す改修も要らない。
- `bin/fge shader-expr` も JSON → JSON の道具になる（木で書いた Doc ⇄ 式で書いた Doc）。

## 式の型（数・vec2・色）

式の各部分は 3 つの型のどれかを持つ。式のパーサーは下から型を決め、合わない所は止める。

| 型 | 作る物 |
|---|---|
| 数 | 数の字・`uv.x` などの 1 成分・場を返す関数（`fbm` `worley` `smoothstep` …）・数の properties・shared |
| vec2 | `uv` `world.xz` `world.xy` などの 2 成分・`vec2(a, b)`・properties の `[x, y]`・座標を変える関数（`warp(p, ..)` など）・vec2 どうしの `+ - * /`・vec2 と数の `* /` |
| 色 | `#rrggbb` `@色票` `rgb(..)` `gradient(..)` `cosine(..)` `tex(..).rgb`・色の properties |

- `uv * uv` は成分ごとの掛け算で vec2。`uv * 5` も vec2（数を両方の成分へ）。vec2 + 数は止める（GLSL は通すが、意図と違うことが多い）。
- `mix(a, b, t)` と `*` は a・b の型で決まる。両方が数なら場の `Mix` / `Blend` / `Bin`、両方が色なら色の `Ramp`（「色（Shade）の規則」。色の `Blend` は無い）。数と色を混ぜたら止める。色 × 数は「色（Shade）の規則」の条件の時だけ開く。
- 場を置く欄の答えは数、色を置く欄の答えは色、vec2 は座標の引数（`fbm(p)` の p など）にしか置けない。vec2 が欄に残ったら止める（`.x` を付けるよう案内）。
- 型の誤りの文:
  - 色の properties を場の欄に書いた: `shared "slope" の 9 字目: grass は色。ここは数が要る`。
  - 場を数しか取らない欄に書いた: `smoothstep の lo に場は置けない（数か、数に畳める properties だけ）`。
  - vec2 が残った: `out.alpha: world.xz は vec2。world.x のように 1 成分を選ぶ`。

## 座標の扱い

今の木は座標を値として持たず、`Scaled`・`Tiling`・`Shift`・`Warp`・`Rotate`・`Swirl`・`Snap` が「中の場を読む座標を変える」形。どんな vec2 の座標 p も、次のどちらかで下ろせる。

| 下ろし先 | 木 | いつ |
|---|---|---|
| **`At`（G2 で足した）** | `At{u = p.x, v = p.y, of = 葉}`（JSON の `"at"`。u と v は今の uv で評価し、of をその (u, v) で読む） | 既定（G2 は S0b の着手前に main へ入ったので、S0b から At で下ろす） |
| 汎用 `Shift` | `Shift{dx = p.x − uv.x, dy = p.y − uv.y, of = 葉}` | 使わない（G2 の前に考えていた案。Shift の段は飛ばした） |

- `At` の方が素直で、`x + (p.x − x)` の足し引きによる浮動小数の丸めの差も出ない。`atWorld` は今の絵を変えないため Shift のまま残る（G2 の担当の判断）。
- だから `world.xz` も `uv * uv` も書ける。

**向き**: 式で uv に近い（内側の）変換ほど、木では外側になる。`worley(warp(uv) * 5)` は「uv を warp してから 5 倍」なので `Warp{Scaled{factor 5, Worley}}`。`fbm(warp(uv * 5))` は「uv を 5 倍してから warp」なので `Scaled{5, Warp{Fbm}}`。

座標の引数 p の下ろし方（上から順に当て、最初に当たった行で決める）:

| p の形 | 木 | 条件 |
|---|---|---|
| `uv` | 葉をそのまま | — |
| `q * k + time * vec2(a, b)` | q を下ろした物の内側に `Scaled{factor k, scroll (a, b)}`（scroll に factor は掛からない。`+ time * vec2(..)` の項は省いてよく、省くと scroll (0, 0)） | k が数か、数に畳める properties。k が場なら「それ以外」の行へ |
| `fract(q * vec2(a, b))` | q を下ろした物の内側に `Tiling{tiles (a, b)}` | a・b が数か数に畳める properties |
| `q + vec2(a, b)` | q を下ろした物の内側に `Shift{dx = a, dy = b}`（定数の Shift） | a・b が数か数に畳める properties |
| `warp(q, ..)` `rotate(q, ..)` `swirl(q, ..)` `snap(q, ..)` | **q を下ろした物を一番外側**に、その内側に変換の段を置く | — |
| それ以外 | 汎用の下ろし先 1 つ（`At{u = p.x, v = p.y}`） | — |

- 下ろし方は p の一番外側の形から 1 段ずつ当てる。例: `worley(warp(uv) * 5)` は `* 5` の行で `Scaled{5, Worley}` を作り、残りの `warp(uv)` を下ろした `Warp{..}` の内側に置く → `Warp{Scaled{5, Worley}}`。`fbm(warp(uv * 5))` は warp の行で `Warp{Fbm}` を作り、残りの `uv * 5` を下ろした `Scaled{5, ..}` の内側に置く → `Scaled{5, Warp{Fbm}}`。
- 変換の外で uv を読む `warp(uv) + uv`・`warp(uv) * uv.x` は、どの行にも当たらない（`+` の右が定数の vec2 でない・`*` の右が数でない）ので「それ以外」の At になる。

- 汎用の下ろし先の u / v（Shift なら dx / dy）の中では、座標の値を場として作る。uv そのものは `Uv`、変換を通った座標は **変換で包んだ Uv**（`warp(uv).x` は `Warp{of = Uv U}`）。これで `fbm(warp(uv) + uv)` は `At{u = Warp{Uv U} + Uv U, ..}` となり、Uv が warp の後の座標を読む誤りが起きない。
- world の倍率は u / v（dx / dy）の中へ入れる（`Scaled` の内側に `At(world)` や `Shift(world − uv)` を置くと、world は変換を受けないので拡大が消える）。
- 汎用の下ろし先は Scaled などの内側に置いても形が崩れない（u / v の中の Uv も変換の後の uv を読むため）。上の表の「変換の段」の後ろに「それ以外」の行が続いてもよい。
- 木の `Shift`（今の Doc と `atWorld` が作る物）は式の形で `shift(x, dx: .., dy: ..)` と書き、読み手は `Shift` のまま残す（At へ寄せない。丸めの差で画素が変わりうるため）。正規形の表にもこの行を置く。
- 表の行は**字の形**で当てる。書き手は `At` を `vec2(u, v)` の形で出し、読み手は `vec2(uv.x * 5, uv.y * 5)` を `uv * 5` と同じとみなさない（Scaled に寄せず At のまま）。これで At の往復が崩れない。

G2（plans/engine-parity-gaps.md）への依存は **`At` と `triplanar` の語彙**。どちらも S0b の着手前に main へ入った（`Field.At({ u, v, of })`・`Field.Triplanar({ scale, sharpness, of })`）。なので S1 の「At へ切り替え」は S0b に寄せた。

**包む形（3 回目のレビューの直し 3 の決め）**: 座標を変える関数は、第 1 引数の型で 2 つの形を持つ。第 1 引数が **vec2 なら座標の形**（`warp(uv, ..)`）、**数なら包む形**（`warp(smoothstep(..), ..)` は `Warp{of = smoothstep の木}`）。`scaled(x, factor:, scroll:)`・`tiling(x, tiles:)`・`shift(x, dx:, dy:)`・`at(x, u:, v:)`・`triplanar(x, ..)` は包む形だけ。
- 決めた理由: 書き手が「式で書けない木」と言って止める案だと、変換が複合の部分木を包む木（G2 の例・`atWorld` で包んだ shared）を to-expr で移せない。型で分ければ語を増やさずに全部の木を書ける。
- 書き手は、変換の鎖が座標を読む葉（`fbm` `worley` `tex` `uv` …）で終わる時だけ座標の形で書き、それ以外は包む形で書く。`At` は鎖の一番外側の時だけ座標の形（`fbm(vec2(u, v))`）で書く（内側の At の u / v は変換の後の座標で評価されるので、`vec2(u, v)` と書くと意味が変わる）。

## 正規形と往復

1 つの木に式の書き方が複数ある。往復の約束は次の 2 つ（S0b の済んだ印もこの 2 つ）:

- **`read(write(t)) == canon(t)`**（JSON で比べる。ShaderGen の字も canon(t) と read(write(t)) で一致する）
- **t と canon(t) の CPU の画素の差 0**（ShaderGen の字は一致しなくてよい。括り出しで Ref が増えるため）

canon は「下の表の正規形へ寄せる → 括り出し」の順の 2 段。括り出しは 2 回当てても変わらない（冪等）ことをテストする。

| 木の形 | 書き手が出す式 | 読み手が作る木（正規形） |
|---|---|---|
| `Mix{t 数}` | `mix(a, b, 0.25)` | `Mix`（t を丸めない。GLSL と同じ） |
| `Blend{by 場}`（by が定数でも） | `blend(a, b, by)` | `Blend`（by を 0..1 に丸める） |
| — | `mix(a, b, 場)`（t が数でない） | `Blend`（GLSL と違って t を 0..1 に丸める） |
| 葉の `scale`（`Fbm{scale 5}`） | `fbm(uv, scale: 5)` | 葉の scale |
| `Scaled{factor k, scroll s, 葉}` | `fbm(uv * k + time * s)`（k = 1・s = (0, 0) でも出す: `fbm(uv * 1.0)`） | `Scaled`（1 倍も消さない） |
| `Un{OneMinus}` | `oneMinus(x)` | `Un{OneMinus}`（`1.0 - x` は `Bin{Sub}`） |
| `Un{Sat}` | `saturate(x)` | `Un{Sat}`。`clamp(x, 0, 1)` と `clamp(x, 0.0, 1.0)` も `Un{Sat}` |
| — | `clamp(x, lo, hi)`（0..1 以外） | `Bin{Max, Bin{Min, x, hi}, lo}` |
| 負の数 | `-0.008` | `Const(-0.008)`（`Un{Neg, Const}` は `-(0.008)`） |
| `Time{scale 1, offset Const 0}` | `time` | `Time{1, Const 0}` |
| `Time{scale, offset}` | `time(scale: k, offset: f)` | `Time`（`time * k + f` は `Bin`） |
| `Rgb{Const×3}` / `Solid` | `rgb(...)` / `#rrggbb` | 書いた方 |
| 色の `{r, g, b}` の形・`@名前` | `#rrggbb`・`@名前` のまま | JSON の字を残す（`{r,g,b}` は `#rrggbb` に寄せる。8 bit に丸まらない値だけ `rgb(...)`） |
| `Sampler{filter, of}` | `nearest(of)` / `linear(of)` | `Sampler` を外側に置いたまま |
| `Shift{dx, dy, of}` | `shift(of, dx: .., dy: ..)` | `Shift`（At へ寄せない） |
| `At{u, v, of}`（鎖の一番外側で、of が座標を読む葉の鎖） | `fbm(vec2(u, v))` のように座標の引数で書く | `At` |
| `At{u, v, of}`（それ以外） | `at(of, u: .., v: ..)` | `At` |
| `Triplanar{scale, sharpness, of}` | `triplanar(of, scale:, sharpness:)` | `Triplanar` |
| 変換が複合の部分木を包む（`Scaled{Smoothstep{..}}`・`Warp{Bin{..}}` など） | `scaled(smoothstep(..), factor: k)`・`warp(x, ..)`・`rotate(x, ..)`・`swirl(x, ..)`・`snap(x, ..)`・`tiling(x, tiles: ..)`（第 1 引数が数の包む形） | 包んだ形のまま（葉へ押し込まない） |
| 色の `{r, g, b}` が 8 bit に丸まらない `Solid` | 書き手が止める（`rgb(..)` と書くと `Rgb` に読まれ、`Rgb` は代表色と cycleRate の扱いが Solid と違う） | — |

- **既定値と同じ欄**: 書き手は `numOr` / `intAt` の既定と同じ値の名前つき引数を出さない。canon の JSON も既定と同じ欄を落としてから比べる。
- **括り出し**: 読み手が `_s1` … を差し込む。書き手は `_s数字` の shared を使う所へ戻して（埋め込んで）出し、読み手がもう一度括り出す。だから `_s数字` で始まる名前は利用者に使わせない（木の形の Doc でも止める。S0b でテンプレと bench の Doc に無いことを確かめる）。
- **比べから外す欄**: `version`・`note`・`title`（式に関係しない。title は parseWith も読まない）。トップの `name`・`cycleRate` は Spec に入るので比べる（3 回目のレビューの直し 4）。数は `JNumber(BigDecimal)` の字のまま運び、比べる時は値で比べる（`4.0` と `4.00` を同じとする）。
- **往復は木でなく JSON で比べる。** Field / Shade は `Eq` を持たず、40 余りの case の再帰 enum に Eq を足すと型検査が重い。Spec から出すと `@名前` の色・`#rrggbb` の字・note などが消えるので、「JSON → 式 → JSON」で比べる。
- テンプレの 4 本は変換がどれも葉を直に包むので通る（レビューで確かめ済み）。

## 色（Shade）の規則

- `shared` は場（Field）だけ。色に名前を付けるのは `properties` だけ。色の properties は `#rrggbb` と `@色票の名前` の両方を書ける（色票の検査は今の `ShaderJson` に任せる）。
- 開いてよい形はこれだけ: 色の定数の畳み込み・`mix(色, 色, t)`（`Ramp`）・`rgb(場, 場, 場)`・`tex(..).rgb`・`gradient(t, [...])`・`cosine(t, a, b, c, d)`（b / c / d は 1 を超える・負になるので `rgb(数, 数, 数)` で書く）。
- 色の `Blend` は無い（Shade は Solid・Ramp・Gradient・Cosine・Rgb）。`Ramp` は t をいつも 0..1 に丸め、cycleRate>0 で三角波の位相が回る（GLSL の mix と同じではない）。`Ramp` の lo / hi は定数の色だけ。
- **定数でない色を混ぜる `mix(tex(..).rgb, #fff, t)`（3 回目のレビューの直し 1 の決め）**: cycleRate が 0 なら `Rgb{r = Blend(a.r, b.r, t), g = .., b = ..}` に開く。cycleRate>0 なら止める。
  - 決めた理由: cycleRate 0 の `Ramp` は t を 0..1 に丸めて混ぜるだけで、`Blend` の丸めと同じ意味になる（絵が変わらない）。「色 × 場を Rgb へ開くのは cycleRate 0 の時だけ」と同じ線なので、規則が 1 つ増えない。cycleRate>0 の位相の回りは Rgb に移せないので止める。
- 色 × 場を `Rgb` へ開くのは `cycleRate` が 0 の時だけ（`Rgb` には cycleRate が掛からない）。`Gradient`・`Cosine` に場を掛ける形は止める。

## 同じ部分式の括り出し

- 括り出すのは、座標を変える段（`Scaled` `Tiling` `Shift` `At` `Warp` `Rotate` `Swirl` `Snap` `Triplanar`）の内側でない部分木だけ（Ref は面の基準の uv で 1 回だけ評価される）。At と Shift の of の中も括り出さない。
- 括り出さない物: `Sampler` の内側・`blur(..)`（TexBlur）と `texSize(..)` を含む部分木（tex の読み方が use の中まで届かない）。
- 葉（uv・定数・param・Ref）と小さな部分木は括り出さない（節の数の下限を決める）。
- 名前は決まった付け方（`_s1` `_s2` …）。利用者の名前に `_s数字` を使わせないので、ぶつからない。使う所より前へ差し込む。
- **利用者の shared の本文と同じ部分木（3 回目のレビューの直し 5 の決め）**: その shared より後ろ（後ろの shared と out）に出た同じ部分木は、`_s数字` を作らずに**その名前の Ref に寄せる**。前に出た物は寄せない（前方参照になる）。
  - 決めた理由: 名前を付けた物と同じ計算が `_s1` として 2 回目に出るのは、GLSL の読み手にもシェーダーの重さにも無駄。寄せる段は括り出しの前に決まった順で 1 回だけ当てるので、2 回当てても変わらない（冪等のテストを置く）。寄せる下限は `_s数字` と同じ節の数。
- ShaderGen の読みの括り出し（`hoistRead`）とは段が違う（あちらは GLSL の中の読み）。重ならない所を S0b で確かめる。

## properties（Doc を保存して変える値）

- 値は数と色と vec2（`[x, y]`）。vec2 の properties は座標の引数と `vec2` を取る名前つき引数（`scroll:` `cells:`）にだけ置ける。int を取る引数（octaves）に渡す時は丸めずに止める（整数を書かせる）。
- 名前の規則は `paramNameOk` にそろえる。shared・組み込み（`uv` `time` `world` と関数の名前）とぶつかったら止める。`_s数字` で始まる名前も止める。`param.<名前>` は前置きで分かれるのでぶつからない。
- 数しか取らない欄（`smoothstep` の lo / hi など）で properties を使った式（`rockFrom + 0.1`）だけ定数に畳む。それ以外では畳まない（往復を守る）。
- 値を変えると定数が変わり GPU のプログラムを作り直す。保存して変える用途なら問題ない。毎コマ動かす値は `param.<名前>`（コードが渡す）にする。
- 名前: Unity の Properties にそろえて `properties`（第 1 版の `knobs` は造語なのでやめる）。

## 1 本の字に詰め込ませない（lint）

`bin/fge check` は `flix check` の型検査だけで Flix のコードを走らせない（go/internal/launcher/launcher.go の `Check`）。なので lint の口は新しく作る。

| 決める事 | 決め |
|---|---|
| 何を足すか | 入口の main を持つ道具 `tools/shader-expr/`（`ShaderExpr.main`）と、その jar。前例は tools/shader-bake の `ShaderBake.main` と `shader-bake-<版>.jar`（export-web が engine の `build/web-jar/` か配布の置き場から引く。go/exportweb_paths.go） |
| 中身 | 1 つの jar に 3 つの口: `lint <ファイル…>`・`to-expr <ファイル>`・`to-tree <ファイル>`。Go で読み手をもう 1 つ作らない |
| ゲームからの呼び方 | ゲームの `bin/fge shader-expr lint|to-expr|to-tree` が engine の java でその jar を起こす（texture-fetch と同じく `register` で名乗ってゲームの bin/fge に入れる） |
| いつ走るか | precommit.json の checks に `shader-expr` を足し、when は `{"suffixes": [".shader.json"]}`。`.shader.json` をステージした時だけ JVM を起こす |
| JVM の時間 | 1 回のコミットで 1 回だけ起こし、ステージした全部の `.shader.json` を渡す。S2 で時間を測り、2 秒を超えたら止める前に相談 |
| 手で全量 | `bin/fge shader-expr lint assets/**/*.shader.json`（engine では make lint からも呼ぶ） |

- **止める線**: 1 本の式が 120 字超・関数の入れ子が 4 段超（`vec2` `rgb` は段に数えない）→「shared に名前で出す」。式の中の数 →「properties に名前で出す」。
- **数に数えない物**: 0・1・0.5・2・-1、名前つきの引数（`octaves:` `seed:` `scale:` `out:`）、`#rrggbb`、vec2 の中の 0 と 1。
- **移行**: `bin/fge shader-expr to-expr` は木の数を properties に出す（名前は `<shared の名前>_<引数>`、shared の外は `<出力>_<引数>`）。移した後に人か担当が名前を直す。lint は外さない。

## 誤りの扱い

- `ShaderJson.loadOr` は今でも読めない時に 1 行言う（`Log.fellBackThen`）。docs/shader-doc.md の冒頭は `ShaderJson.load` を `Result.getWithDefault` で受ける書き方を勧めており、こちらは今でも黙って落ちる。S2 で「`loadOr` を使う」に直す。テンプレの `assets/shader.schema.json` の "//" の「エラーは出ず」も同じく直す。
- この計画で足すのは、**行と字の位置・近い名前**: `rock.shader.json: shared "slope" の 14 字目: fmb という関数は無い（近い名前: fbm）`。
- 誤りの型は `JsonError` の Decode に入れる（新しい型は作らない。docs/error-handling.md）。誤りは Doc 全体を既定に落とす（人の決め 3）。
- **version**: 今の `ShaderJson` は `"version"` を読まない（engine/src/shader に読む所が無い）。なので今の engine が式の Doc を読むと、版の文ではなく `field must be an object` のような文で既定に落ちる。版を見て「version 2 は新しい engine が要る」と言うのは、この計画で入れる engine から先だけ。版を見る処理は S0a に入れる。テンプレを式へ移す時は engine の版の下限を上げる（flix.toml の版）。

## 式の言葉（語彙）

| 種類 | 書き方 |
|---|---|
| 数・演算 | `1.0` `-x` `a + b` `a - b` `a * b` `a / b`（0 で割ると 0）・括弧 |
| 入力 | `uv` `uv.x` `world.xz` `normal.y` `vertexColor.r` `time` `rectSize.x` `param.<名前>`・properties と shared の名前 |
| GLSL と同じ | `sin` `cos` `abs` `fract` `floor` `sqrt` `log2` `pow` `min` `max` `step` `smoothstep` `mix` `clamp` `saturate` `vec2` |
| Shader Graph と同じ | `oneMinus` |
| 丸める混ぜ | `blend(a, b, by)`（by を 0..1 に丸める。木の `Blend`） |
| 雑音 | `fbm(p, octaves:, seed:, scale:)` `fbmTile(p, ..)` `worley(p, out: "f2-f1")` `hash(p)` `hash2(p).x`（`bucket:`） |
| 座標を変える | `warp(p, amount:, scale:, seed:)` `rotate(p, ..)` `swirl(p, ..)` `snap(p, cells:)` `scaled(x, factor:, scroll:)` `shift(x, dx:, dy:)`・G2 の後 `triplanar(x, scale:, sharpness:)` |
| 形 | `disk(..)` `radial(..)` `radialAspect(..)` `angle(..)` `scales(..)` `glints(..)` `ripples(..)` `sparkle(..)` `quantize(x, steps:)` |
| テクスチャ | `tex("名前", p).r` `texSize("名前").x` `blur("名前", chan, radius:, taps:, amount:)` `nearest(..)` `linear(..)` |
| 3D | `sceneColor(chan, refraction:, offset:)` `sceneDepthDifference()` |
| 色 | `#rrggbb` `@色票の名前` `rgb(r, g, b)` `mix(色, 色, t)` `gradient(t, [0.0: #..., 0.5: #...])` `cosine(t, a, b, c, d)` |

- **GLSL と違う所**: `mix(a, b, t)` は t が場の時に t を 0..1 に丸める（木の `Blend` の決まり）。t が数の時は丸めない。`a / 0` は 0。
- if・ループ・代入は無い。足りない物は語彙の方へ足す（木と式の両方に出る）。
- 数しか取らない欄に場を書いたら止める。止める代わりに `Bin` で開く案（`smoothstep` を `saturate((x − lo) / (hi − lo))` の 3 次式に）は別の相談として残す。

## 段

| 段 | 中身 | 済んだ印 |
|---|---|---|
| S0a | 字の区切り・式の木・型（数・vec2・色）・誤りの文（位置・近い名前）・version を見る処理 | 誤りの文のテスト・型の誤りのテスト（3 種）・version 2 を読んだ時の文のテスト |
| S0b | JSON への前段・正規形・括り出し・properties・テンプレ 4 本の往復・`_s数字` が既存の Doc に無いことの確認・web-size-check の前後 | `read(write(t)) == canon(t)`（JSON と ShaderGen の字）・t と canon(t) の CPU の画素の差 0・括り出しの冪等・ブラウザ版の増えが +3% 以内 |
| S1 | （At への切り替えは S0b に寄せた）`triplanar` を式に載せる・G2 の例の地面を式で書く | G2 の木の Doc と式の Doc の CPU の画素の差が 0 |
| S2 | lint（`tools/shader-expr` の jar・ゲームの bin/fge・precommit.json の when）・`to-expr` / `to-tree`・docs/shader-doc.md の先頭を式の表に（`loadOr` の行も）・shader.schema.json の properties / shared と "//"・agents-pack/guide・テンプレ 4 本を式へ・engine の版の下限 | テンプレの絵の基準が一致・字数の前後・precommit の JVM が 2 秒以内 |
| S3 | 空の ShaderDoc（G4）と材質の層（G3）も式で書ける | 海と空の担当の結果の後 |

## テスト

表の 1 行ごとに 1 テスト 1 アサート・型の誤りの文・lint の 3 本・properties のぶつかり（`_s数字` も）・座標の下ろし方（`worley(warp(uv) * 5)`・`fbm(warp(uv) + uv)`・`fbm(uv * uv)`・`fbm(uv * param.k)`。G2 の前は Shift、後は At で）・括り出しが Sampler / blur / texSize と Ref の決まりを壊さない・括り出しの冪等・ShaderGen が出す字の一致（既存の `testJsonRoundTripGlslIdentical` の形で canon(t) と read(write(t))）・ShaderEval の CPU の画素の差 0（t と canon(t)）。

## 重さ（人の決め: 型検査と実行の両方）

- 実行: 読み込みの 1 回だけ。木と WGSL は木で書いた時と同じ（括り出しで Ref が増える分を除く）。
- 字の区切りは添字で読み進め、`List.append` を積まない。
- 括り出しは部分木の鍵を下から 1 巡で作って Map で引く（部分木ごとに toJson し直すと O(N·深さ)、総当たりだと O(N²)）。
- shared が増えるので `checkRefsDefined` と `checkOutRefs` の `List.memberOf`（二乗）を Set に替える。
- 関数の名前の表は類（雑音・座標・数・tex・3D）ごとに def を分ける（`parseFieldOfKind` / `parseFieldMore` と同じ割り方）。大きなラムダの表を 1 つの式にしない。
- 型検査の止める線: 着手前と各段の後で `flix check --top` を取る。**上位 10 に式のパーサーの def が入らない・check 全体の時間の増えが 5% 以内**。超えたら def を割ってから先へ進む。
- ブラウザ版: 式のパーサーは `loadWith` の中で動くので wasm に入る。S0b で web-size-check（門は +3%）の前後を測る。超えたら、export-web の時に式を木の JSON へ開いて式のパーサーを wasm から外す案を相談する（保存即反映はデスクトップだけなので、ブラウザ版は木でも困らない）。
- トークン: テンプレの 4 本（計 8,881 字）を S2 で測る。見込みは 1/3〜1/4。

## 人の決め（2026-12-03）

1〜7 すべておすすめで了承（第 1 版の番号）:
1. 関数の名前は GLSL にそろえる（第 3 版: `mix` は t が場の時だけ GLSL と違って 0..1 に丸める。丸める混ぜを定数で書く時のために `blend` を足す）。
2. 木の形は消さない。テンプレの 4 本は S2 で式へ移す。
3. 誤りは Doc 全体を既定に落として 1 行言う。
4. 同じ部分式は式のパーサーが自動で括り出す（第 3 版: 括り出しも正規形に含め、`_s数字` の名前は利用者に使わせない）。
5. 座標を絡める所は G2 の後（第 2 版: 汎用 Shift で G2 を待たずに書けると分かったので、G2 に残る依存は triplanar の語彙だけ。第 3 版: G2 が `At` を足したので、汎用の下ろし先は G2 の後は At・入る前の段だけ Shift。G2 への依存は At と triplanar の語彙）。
6. 着手前にレビュー役と壁打ち。
7. 調整する値と途中の値を名前で出し、長い式・入れ子・式の中の数は lint で止める（第 2 版: 名前を `knobs` から Unity の `properties` へ。第 3 版: lint は `bin/fge check` でなく、新しい jar を precommit と `bin/fge shader-expr lint` から呼ぶ）。

## S0a・S0b の実装で決めた所（2026-12-04）

- **置き場所**: 式の前段は `ShaderJson.Internal.Expr*`（ExprParser・ExprLower・ExprCall・ExprMember・ExprColor・ExprVocab・ExprRead・ExprCanon・ExprHoist・ExprWriter）。ゲームから見える pub は足していない（S2 の `to-expr` / `to-tree` の口を作る時に `ShaderExpr` を決める）。木だけを読む `ShaderJson.Internal.parseTreeWith` は、`_s数字` の shared を持つ canon(t) を読むために置いた（式の前段は利用者の `_s数字` を止めるので、canon(t) は前段を通せない）。
- **名前つき引数の表は 1 つ**（ExprVocab.paramsOf）。読み手・書き手・正規形が同じ表を引く。木で要る欄は式でも要る（式だけの既定値は作らない）。例外は木で要るが式では省ける 4 つ: `time` の scale（1）と offset（0）・`scaled` の scroll（(0, 0)）・`sceneDepthDifference` の vertical（false）。
- **chan は成分で書く**: `blur('名前', ..).r`・`sceneColor(..).r`（計画の第 3 版の `blur("名前", chan, ..)` から変えた。`tex(..).r` と同じ形にそろえるため）。
- **文字列は `'..'` で書き出す**（読みは `'..'` と `".."` の両方）。JSON の中で `\"` に化けないため。
- **version**: この engine が読めるのは 2 まで（`ShaderJson.parseWith` の最初）。1・省略・2 はどれも式を読む（混ぜて書ける）。
- **木の文書は前段で 1 字も変えない**: 式（場の欄の字と数・色の欄の字）も properties も無い文書は、`_s数字` の名前の検査だけをして元の JSON を返す（括り出しもしない）。
- **括り出しの下限**: 節が 4 つ以上の部分木。
- **ブラウザ版の大きさ（wasm で式を開いていた時）**: shader.json を読む tidepool-starter の写し（ブラウザ版の入口を足した物・テンプレは直していない）で、前段をつなぐ前（5ae3fc011 の ShaderJson.flix）と後を比べた。classes.wasm 5,736,907 → 6,161,653 B、brotli 873,976 → 934,926 B（**+60,950 B・+7.0%**）。門の +3% を超えたので、下の「書き出しの時に木へ開く」案で外す（人の決めを待つ）。前段の中の内訳（wasm-size の割り戻し）: ExprLower 14.7 KB・ExprHoist 7.5 KB・ExprRead 7.2 KB・ExprCall 6.7 KB ほか。retro3d は ShaderJson を呼ばないので前後とも同じ（+3 B）。
- **書き出しの時に木へ開く案の見積もり**: export-web が束へ入れる前に、ゲームの `*.shader.json` を S2 の jar（`to-tree`）で木の JSON に開いて束へ入れる。wasm からは前段を外す: `fge.teavmfix.Rewrite`（② バイトコードの付け替え）に、`ShaderJson.Internal.ExprRead.expand` を「受けた JSON を Ok で返す」へ替える規則を 1 つ足し、`bin/web-shader-tree-check.sh` と同じ形の門（wasm に `ShaderJson.Internal.Expr` の関数が 0 本）を足す。保存即反映はデスクトップだけなので、ブラウザ版が木を読んでも困らない。手間は、S2 の jar がある前提で約 2〜3 時間（付け替えの規則とテスト・export-web の Go の段とテスト・門の 1 本）。jar を先に作るなら +1〜2 時間。見込みの大きさは wasm の brotli がほぼ前に戻り（+1 KB 未満）、束の shader.json が木の分だけ増える（テンプレの 4 本で brotli 約 +2 KB）。
- **書き出しの時に木へ開く（人が了承・2026-12-04 に入れた）**。見積もりから 2 つ変えた:
  - **木に開く口は shader-bake の jar に足した**（`FGE_SHADER_TREE_LIST` / `_IN` / `_OUT`）。S2 の `tools/shader-expr` の jar を今作らない理由: 書き出しが引く jar を 1 本増やすと、置き場のエントリ・配る一式・道の検査（exportweb_paths）が増えるだけで、中身は同じ engine の木。S2 の lint・`to-expr` / `to-tree` の手で打つ口は、デスクトップの道具として残り（下の「S2 の残り」）。
  - **wasm から前段を外すのは付け替え（Rewrite）でなく、ソースの 1 ファイルの差し替え**。`ShaderJson.parseWith` は `ShaderJson.Internal.ExprStage.expand` だけを呼び、`make sync-engine-full-web` が engine の `ExprStage.flix` を外して `engine_web/src/ShaderJson/Internal/ExprStage.flix`（素通し）を入れる。Flix は入口から辿れない前段を jar に入れない。付け替えにしない理由: Flix は小さな関数を呼ぶ所へ展開するので、付け替える呼び出しの形が組むたびに変わり、規則が黙って外れる。
  - export-web の段は「①' 式で書いた shader.json を木の JSON に開く」。写しは作業フォルダの `shader-tree/` に置き、束への写し・wasm への埋め込み（web.embed）・値として読むテクスチャの見分け（loadWebShaderTextures）の 3 か所がゲームの物の代わりに写しを読む。木だけの文書は写さない。
  - 門は `bin/web-shader-expr-check.sh`（wasm に `ShaderJson.Internal.Expr*` の関数が 0 本）。web-load-check と webgpu-v1-check-web で web-shader-tree-check の隣に流す。
  - 結果（tidepool-starter の写し・brotli）: 前段なし 873,976 B → 木のまま 874,651 B（+0.08%）・water を式で書いた写し 874,351 B（+0.04%。①' で 1 本を木に開き、WebGPU と WebGL2 の 10 コマ目の絵が木のままの写しと 1 画素も違わない）。retro3d は main の engine と比べ classes.wasm 11,982,418 → 11,982,415 B（brotli は 1,690,000 → 1,692,168 B。wasm に ShaderJson の関数は前後とも 0 本で、brotli の差は同じ wasm でも出る揺れ）。S0b の済んだ印（+3% 以内）はこれで満たした。
- **S2 の残り**: `tools/shader-expr`（または shader-bake の口）の `lint`・`to-expr`・手で打つ `to-tree`・ゲームの `bin/fge shader-expr`・precommit.json の when・`bin/fge web-image-diff` が式の shader.json の tex を拾う事（今は Go の JSON の読みなので式の字の tex を見ない。書き出しは写しから拾う）。
- **Flix 0.80 の落とし穴**: タプルの match に `_` の case があり、その本文で `Result.map` を呼ぶと、コード生成（Reducer）が「Already assigned offset to 'matchVar…' (Result.flix:129)」で落ちる（`flix check` は通る）。ExprWriter では本文を別の def に出して避けた。

## 実装の前に入れる直し（3 回目のレビュー・82 点・2026-12-04）

**6 つとも本文へ入れた（2026-12-04・S0a の着手前）**: 1 は「色（Shade）の規則」・2 は「座標の扱い」の下ろし方の表・3 は「座標の扱い」の包む形と正規形の表・4 は「正規形と往復」の比べから外す欄・5 は「同じ部分式の括り出し」・6 は段の表の S1。G2 が先に main へ入ったので、S1 の At への切り替えは S0b に寄せた（Shift の段は飛ばした）。

S0b の前に計画へ入れる:
1. 色の `Blend` は無い（Shade は Solid・Ramp・Gradient・Cosine・Rgb）。「色の Ramp / Blend」は Ramp だけに。Ramp は t をいつも 0..1 に丸め、cycleRate>0 で三角波の位相が回る（GLSL の mix と同じではない）。Ramp の lo/hi は定数の色だけ — 定数でない色を混ぜる `mix(tex(..).rgb, #fff, t)` は、cycleRate 0 なら Rgb の 3 本を Blend で開くか止めるかを決める。
2. 座標の下ろし方の表の 78 行目あたりの向きを直す: q を下ろした物を一番外側、その内側に変換の段、さらに内側に変換の後に続く `* 数`。テスト `fbm(warp(uv * 5))` → `Scaled{5, Warp{Fbm}}`。`time * vec2` の項は省いてよいと書く。
3. 包む形の正規形が scaled と shift にしか無い。`warp` `rotate` `swirl` `snap` `tiling` にも包む形を持たせる（第 1 引数が数なら包む形・vec2 なら座標の形）か、書き手が「式で書けない木」と言って止めるかを決める。テンプレの外の Doc（G2 の例）で往復のテストを 1 本。
4. 比べる欄に Spec の `name`・`cycleRate` を足す（title は parseWith が読まない）。
5. 利用者の shared の本文と同じ部分木が出た時、括り出しで `_s1` を作るか、その名前の Ref に寄せるかを決める（冪等性のテスト）。
6. S1 の済んだ印を「G2 の木の Doc と式の Doc の CPU の画素の差が 0」に。
