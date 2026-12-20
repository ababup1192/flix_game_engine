# 水の画風と水中の描画比較

`game-starter-3d` の作業用コピーで、同じ川の地形、ライト、時刻 1.85 秒を使って比較する。River Lens の魚、カメラ、地形は使わない。テンプレート本体を編集しないこと。

1. エンジンのルートで `GAME` に作業用コピーの絶対パスを設定する。コピーに WaterKit を追加し、開発版のエンジンを参照する。
2. 次のコマンドでコピーの描き出し用エントリーポイントだけ差し替え、ベンチの川床と岩に合わせて格子を作る。

```sh
cp bench/water_styles/src/dev/render/SceneRender.flix "$GAME/src/dev/render/SceneRender.flix"
node tools/river/build.cjs "$GAME/assets/water" tools/river/examples/stream.cjs
(cd "$GAME" && FGE_PNG_PAINTER=webgpu FLIX_GE_SHADER_VARIANTS="$PWD/web/shader-variants.json" bin/fge render --all && bin/fge test)
```

`build/shots/` に水上の `main`、`cinematic`、`stylized`、`toon`、`pixel`、`lowpoly`、`fantasy`、`lava`、`mist` と、水際の `line`、水中の `underwater` ができる。水上の 9 枚は画風だけを変更する。水際と水中では `main` と同じ画風でカメラの高さと角度を変える。水を描くゲーム本編の起動や更新ループはこのベンチの対象外。

追加の 4 枚で、格子なしの `low`、格子のみの `medium`、125 秒先へ飛ぶ `longseek`、波源を 1 個置いた `wake` を確認する。`main` と `wake` を比較すると岩の手前に波源の影響が出る。

格子は X が −4〜4 m、Z が −6〜6 m、+Z が下流。川床と岩のメッシュは格子の地形に合わせた近似で、砂利や岩の面取りは描画専用。カメラの遠端は 24 m にして、別の場面での深度変換も確認する。

## 日本語字幕付きの動画

静止画の手順を確認した作業用コピーで実行する。macOS のヒラギノ角ゴシックと SF Mono、drawtext と libx264 を備えた FFmpeg が必要。出力は 1440×900、24 fps、41 秒。984 枚の連番 PNG に約 3.8 GB を使う。

```sh
node bench/water_styles/movie.cjs "$GAME"
(cd "$GAME" && FGE_PNG_PAINTER=webgpu bin/fge render --all)
node bench/water_styles/encode.cjs "$GAME" build/WaterKit.mp4
cp bench/water_styles/src/dev/render/SceneRender.flix "$GAME/src/dev/render/SceneRender.flix"
```
