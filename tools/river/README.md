# 渓流の GPU 計算用アセットを作る

Node.js 24 で動作確認済み。追加の npm パッケージは不要。エンジンのルートから次を実行する。

```sh
node tools/river/build.cjs /tmp/stream tools/river/examples/stream.cjs
node tools/river/build.cjs /tmp/flat
node --test tools/river/build.test.cjs
```

最初の例は浅瀬と岩3つの水路、次は水深1.4 m の平面。生成先の同名ファイルは上書きする。設定ファイルは Node.js で実行するため、自分で内容を確認したものを使う。ゲーム側のスクリプトからは `require('./build.cjs').build(outDir, options)` を呼べる。

移流の補間、重力波、泡のセル形状は、それぞれ `advection.wgsl`、`packet.wgsl`、`foamCells.wgsl` にある。`tools/fields` の谷のローポリ風もこの 3 ファイルを使う。変更時には `node --test tools/river/build.test.cjs tools/fields/build.test.cjs` で両方を確認できる。

## 水路を変更する

`examples/stream.cjs` をコピーして設定する。距離は m で、ローカル座標の +Y が上、+Z が下流。地形のコールバックにはセル中心の XZ を渡す。地形と障害物は流れの計算用で、見える岩や川底のメッシュはゲーム側で用意する。

| 設定 | 既定値 | 意味 |
|---|---|---|
| origin | [-4, -6] | XZ の最小値 |
| size | [8, 12] | XZ の範囲の幅と長さ |
| density | 32 | 1 m あたりのセル数。8〜128 の整数。size との積を整数にする |
| hz | 90 以上 | 1 秒あたりの更新回数。既定は 90 と ceil(150 × density / 64) の大きい方 |
| sun | [0.17, -0.92] | 水面から太陽への方向を [X, 1, Z] とした時の [X, Z] |
| elevation(x,z) | 0 | 基準水位の Y。−2 から 2 − 1/16384 m まで |
| bed(x,z) | 水位 − 1.4 | 川底の Y。水位との差を −1.45 から +0.2 m に制限して格納 |
| shade(x,z) | 0 | 直射光の遮蔽率。0 で日なた、1 で日陰 |
| obstacles | [] | 水を通さない円の配列。要素は `{x, z, radius}` |
| seed | 未指定 | 指定すると [X, Z] と上下左右でつながる水域だけを残す |
| compactDispatch | false | 4 枚のアトラスのうち先頭 1 枚分だけ GPU の計算を起動する |
| resolveCulling | false | `{y:[最小Y,最大Y], margin:0.32}` を渡すと両カメラから見えない部分の白波と集光の計算を省く。独自の `motion.force` が必要 |

## 出力と GPU の入力

`manifest.json` の `cells` が計算格子の [幅, 高さ]。格子は最小 8 × 8、最大 2048 × 8192。実用上の上限は GPU のメモリとデバイスの制限による。水路の範囲、解像度、太陽、固定時間刻みはゲームとベイクでそろえる。

- `channel.png` は格子4枚を横に並べた RGB8 データ。左から地形と後流、日照と樹冠、水路の狭さと基準水位、反射用の環境光。色変換をせずに読む。
- `capillaries.png` は微細波の法線を格納した 512 × 512 の繰り返しテクスチャ。描画で使う。
- `step.wgsl` は各ステップで前の状態を読み、流速、水位、泡、気泡、砕波を更新する。最初の時刻は 0 にする。
- `resolve.wgsl` は最後の状態から描画用の高さ、泡、3つの深さの集光、日照、環境光を出力する。

どちらのシェーダーも workgroup は 8 × 8。格子1枚分の領域を切り上げて dispatch する。group 0 の binding 0 と 1 は格子4枚分の RGBA16Float の読み取り元と書き込み先、2 は uniform、3 は channel。更新のたびに状態の読み書きを交代させ、resolve の出力は別に確保する。

uniform の先頭 4 値は時刻（秒）、流速（m/s）、波と泡の強さ、外力の倍率。通常は続けて最大15組の `[x, z, radius, strength]` を渡す。未使用分をゼロで埋める。半径が正で強度がゼロでない組だけが水面に作用する。既定の resolve は先頭4値だけを使う。

## GPU の計算範囲

両オプションは個別に設定できる。`compactDispatch: true` では両シェーダーの先頭に `// fge:dispatch-columns=4` を付ける。各セルが横 4 枚に書くので、起動する workgroup は格子 1 枚分で足りる。コメントを認識しないランタイムでも、範囲外のグループは書き込まずに終了する。

```js
const options = {
  compactDispatch: true,
  resolveCulling: {y:[-3,1.5], margin:0.32},
  motion: {force:'vec3f(0.)'} // 動的な波源を使わない例
}
```

`resolveCulling` を使うときは以下をそろえる。

- Y の範囲には水面の波、川底、魚など集光を受ける物体をすべて含める。8 × 8 セル単位で判定し、XZ の各辺を `margin` m（既定 0.32 m、最低 4 セル）広げる。屈折やサンプル位置のずれが大きければ余白も増やす。格子の端は常に計算する。
- `wakeSlots` は 0。動的な波源と行列は同じ領域を使うため、生成時に `motion.force` が必須。先頭 4 値の後に `Texture3d.withGridInputs` で 32 値を追加する。先に直接のカメラ、次に鏡像カメラのワールド座標からクリップ座標への変換行列を、それぞれ列優先で 16 値ずつ渡す。反射を描かない場合は直接の行列を 2 回渡す。いずれかの行列が全て 0 なら全域を計算する。
- 各ステップで全域の水流を更新する。表示用の変換時だけ、直接の視界と反射の両方から外れるグループで白波と集光を省く。高さ・流れ・環境光は保つ。複数のビューで格子を共有する場合や、時刻を止めてカメラだけを動かす場合は全域を計算する。同一ステップ内の入力変更は反映されない。

`clip.wgsl` の `intersectsClipXY` は水に依存しない。カメラの変換行列、ワールド座標の中心、各方向の半径を渡す。左右上下のクリップ面の外側にボックス全体があるときだけ除外する。

## ゲーム独自の動きと地形

`examples/river-lens.cjs` は River Lens のゲームディレクトリから使う例。ゲーム側の `tools/river/reach.cjs` と `assets/stream.glb` が必要になる。

```sh
# エンジンのルートから実行
tool="$PWD/tools/river"
cd ~/flix-games/river-lens
node "$tool/build.cjs" /tmp/river-lens-output "$tool/examples/river-lens.cjs"
```

`motion.axis` と `motion.tangent` に流路の中心 X とその傾き dX/dZ の WGSL 式を渡せる。`motion.functions` で補助関数を追加できる。`motion.force` は位置 `p` と時刻 `t` から XZ の加速と水位に使う `vec3f` を返す式。これを指定すると `wakeSlots` は 0 になり、uniform は先頭4値だけで動作する。

`glb` は FGE の X 反転を前提とする専用のインポート。指定ノードの三角形を川底、影、反射に投影する。座標変換を適用済みで、インデックスなし、POSITION と COLOR_0 が各々連続した float32 VEC3 の GLB 2.0 を使う。`glb.probe` は反射用の視点の XZ。
