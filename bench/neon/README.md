# 霧雨 / KIRISAME

Apple Silicon Mac 用の3D描画比較。Flix_GE（Dawn / Metal）、Godot 4.7.2（Forward+ / Metal）、Unity 6000.6.12f1（Built-in / Metal）で、雨の交差点を同じカメラから描く。エンジンごとに仕上げを変え、同じ構図で質感の違いを見られるようにした。

- 1920×1080、垂直画角 1.225 rad（約70°）、視点の高さ 1.76 m。+Z が進行方向で、Godot では Z の符号を反転する。
- Node で街、飛行車、高架の列車、屋台、駅、自販機、植栽、信号、雨などの頂点と三角形を生成する。Java2D で看板、木目、金属、石材、濡れた舗装を生成する。バイナリは頂点数とインデックス数の uint32、頂点ごとに位置・法線・線形RGB・UV の float32 各3・3・3・2成分、末尾に uint32 のインデックス列。すべてリトルエンディアン。
- 動きは1ステップ1/60秒。提灯は風と重力を受ける減衰振り子、ボールは重力加速度9.81 m/s²、反発係数0.76の床衝突を数値積分する。飛行車2台と列車は軌道を指定した。汎用物理エンジンの比較や車同士の衝突は含まない。
- 共通の反射用メッシュを路面の下に反転配置する。FGE はバンプ、点光源、透明度の分布と PostStack、Godot は影、SSAO、ボリュームフォグ、クリアコート、Glow、Unity は専用シェーダーで光沢、路面の屈折、Bloom とトーンマッピングを調整した。
- 静的な形状はあらかじめ素材別にまとめている。見える物とポストエフェクトが混在する画質比較用の小規模なシーン。10万個の独立オブジェクト、自動バッチングや最大FPSの検証は別途必要。

## 準備

JDK 25、日本語フォント、Node、Python 3、Godot、Unity Editor が必要。録画には libx264 を含む ffmpeg も使う。Godot と Unity のパスは GODOT と UNITY で指定できる。エンジンのパッケージを同期していない場合は、先にリポジトリ直下で `make sync-engine-full` を実行する。

```sh
cd bench/neon
./prepare.sh
../../bin/flix build-fatjar
./unity.sh build
```

## 実行

引数なしなら静止画を出して終了する。STREET=run は録画せずに240ステップを進める。画面の更新ごとに1ステップ進むので、120 Hz なら約2秒で終わる。macOS の垂直同期は有効のままにする。

```sh
for engine in fge godot unity; do
    STREET=run "./$engine.sh" >"debug/$engine-run.log" 2>&1
done
python3 measure.py
```

各アプリが更新を開始した時刻から先頭60ステップを除いた179区間を集計する。ログ出力の費用も含む。画面に提示された数やGPUの処理時間は測っていない。Godot は Engine.max_fps=120、Unity は vSyncCount=1、FGE は通常の同期設定。ディスプレイの上限付近では処理の余力を比較できない。

## 比較ページ

```sh
./record.sh fge godot unity
open debug/compare/index.html
```

各4秒、60fpsの動画と静止画ができる。境界線を動かして左右を比較する。録画は実時間と独立している。FGE は128枚の上限でプロセスを分けて状態を再計算する。Godot は最小化して SubViewport から RGBA を読み出す。Unity はバッチモードで RenderTexture を使う。中間ファイルを含めて約4 GBの空き容量を見込む。比較ページを移動するときは debug/compare フォルダごとコピーする。
