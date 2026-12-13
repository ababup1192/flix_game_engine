# CROSSING ｜ 渋谷交差点と路地

Apple Silicon Mac 向けの描画サンプル。交差点は駅前をモチーフにした架空の街区。路地では昼の光と近距離の質感を3エンジンで比較する。

## 準備

リポジトリ直下の `make sync-engine-full` でエンジンを同期する。JDK、Node.js、録画には ffmpeg と ffprobe が必要。比較には Godot 4.7.2 と Unity 6000.6.12f1 を使用した。実行ファイルは環境変数 GODOT と UNITY で指定できる。

```sh
cd bench/crossing
./prepare.sh
../../bin/flix build-fatjar
./unity.sh build
```

## FGE で見る

```sh
STREET=play ./fge.sh
CROSSING_SEED=49535 STREET=play ./fge.sh
STREET=alley ./fge.sh
```

play は約60秒で終了。起動時に毎回、別の歩行者の動きを生成する。シードを指定すれば再現できる。生成したルートは次に生成するまで全プレイヤーで共有する。alley は非表示で路地の静止画を debug/alley に書き出す。

## 路地を歩く

```sh
STREET=stroll ./godot.sh
STREET=stroll ./unity.sh
./record.sh alley godot-alley unity-alley
open debug/compare/alley.html
```

stroll は4秒の自動カメラ移動。録画は非表示で、全エンジン共通の120ステップで進める。STREET=alley は1.5秒時点の静止画を出力する。比較ページで左右を切り替え、同じ時刻で停止して細部を確認できる。

高さ1.27 m、垂直画角0.965 rad。カメラを毎秒0.77 m前に動かし、左に0.07 m寄せる。6種類のメッシュ、5個の点光源の位置、太陽の向きと光の筋の形状を共有する。陰影は FGE の GTAO、Godot の SSAO、Unity の深度差を使った簡易的な接触影で表現する。Unity の路地は Built-in の Standard ライティングとシャドウマップを使用する。被写界深度、霧、光量、ブルームはエンジンごとに調整している。

## 交差点の比較と録画

交差点のメッシュ、テクスチャ、カメラ、アニメーションを共通化した。高さ16.8 m、垂直画角1.09 rad。座標系は +Z が前方で Godot では Z を反転する。全プレイヤーが点光源8灯のうち2灯を先頭車に追従させる。静止物の反射には上下を反転したメッシュと半透明の舗装を使う。

- FGE は MultiMesh3d、Dawn / Metal、平行光源と点光源2灯のシャドウマップ、GTAO、FXAA、ブルームを使用。
- Godot は MultiMesh、Forward+ / Metal、平行光源と点光源2灯の影、SSAO、2x MSAA、グローを使用。
- Unity は Built-in / Metal。CommandBuffer.DrawMeshInstanced、8灯を計算する専用シェーダー、GrabPass とブルームを使用。リアルタイムのシャドウマップと SSAO は使わない。

各エンジンの描画内容や照明の強さは一致しないため、結果には実装と画質設定の差が含まれる。

```sh
node city.mjs
for engine in fge godot unity; do
    STREET=run "./$engine.sh" >"debug/$engine-run.log" 2>&1 || exit 1
done
python3 measure.py
./record.sh fge godot unity
open debug/compare/index.html
```

run は垂直同期を維持し、録画せずに1800ステップを実行。1回の更新でシーンが1/30秒進む。先頭120回を除いた更新間隔から平均更新数と95パーセンタイルを集計する。GPU単体の時間や実際にディスプレイに提示された枚数は測らない。Godot と Unity では120fpsを上限に設定。Retina 2倍を前提に FGE の windowScale を0.5にしており、実際の解像度が1920×1080と異なるログは集計を中止する。

録画は非表示で別に実行する。交差点の前半は横断中の12〜16秒、後半は車が走る34〜38秒を切り出す。FGE はキャプチャ枚数の制約から2回に分割する。路地は4秒。いずれも30fps。中間データは debug 以下に数GBできる。比較ページを持ち出す場合は debug/compare ごとコピーする。

## データと動作

- city.mjs と alley.mjs は geometry.mjs の形状生成を共有する。頂点数とインデックス数が uint32、各頂点は位置・法線・線形RGB・UV の float32 計11要素、その後に uint32 インデックス。すべてリトルエンディアン。
- crowd.mjs が736人のうち480人を横断歩道へ、256人を歩道へ配置する。近傍グリッドを使い、前方の人に応じて速度と横方向の進路を調整する。信号に間に合うよう最低速度を設ける。厳密な衝突判定や障害物の経路探索はなく、人や物が重なる場合がある。
- .route は uint32 の件数と、各ルートの始点XZ、変位XZ、向き、縮尺、歩行者ID、開始秒、所要秒の float32 計9要素。walk.track は毎秒30回、各人の X、Z、向き、手足の振りを float32 で格納する。準備時に計算するため、群衆の経路計算は描画ベンチに含まれない。84台の車は各エンジンで発進時刻と加速度から位置を計算する。
- assets 内の atlas.png、facade.png、lane.png は生成した素材。Crossing.java は書体、路面、光の筋の透過率を生成する。路地はひさし、看板、配管、室外機、自転車などを立体化。窓の内側はテクスチャで、光の筋は半透明の面による近似。路地に群衆は登場しない。

## 昼の路地 ｜ FGE 静止画

同じ路地を、配達バイクの後ろと、店先まで進んだ位置から描く。比較版の `alley` と `walk` は従来のデータを使う。この2カットの画質設定は静止画用で、3エンジンの速度比較には使わない。

エンジンを同期後、`bench/crossing` で実行する。Blender 5.2.3 の CPU 版 Cycles と JDK を使用。Blender が PATH にない場合は `BLENDER` に実行ファイルのパスを指定する。

```sh
./prepare-noon.sh
../../bin/fge check
../../bin/flix build-fatjar
STREET=noon ./fge.sh
STREET=noon-wide ./fge.sh
```

- 出力は `debug/noon/frame-8.png` と `debug/noon-wide/frame-8.png`。非表示の FGE で各8フレーム描画し、TAA の履歴が入った最後のフレームを使う。解像度は 1920×1080。
- `noon/street.py` が建物、小物、配線を組む。`noon/mesh.py` が Blender の Z-up から FGE の Y-up へ変換する。`assets/noon.png` は生成した素材で、壁や路面、ポスター、店内の奥の背景に使用。`noon/Type.java` が看板、塗装の擦れ、metallic と roughness のマップを生成する。
- `noon/bake.py` が壁と路面に2組目の UV を割り当て、日光と空の直接光・間接光を HDR にベイクする。金属と塗装の映り込みには路地の中央の HDR プローブを使う。小物には頂点ごとの遮蔽を加える。`debug/noon.blend` はベイク用のシーン。カメラは反射用のパノラマ撮影位置にある。
- `noon/volume.py` は太陽方向へのレイで遮蔽物を判定する。静止した埃と湯気を奥行き方向に64層に分け、FGE で奥から深度テスト付きで重ねる。カメラは路地の長手方向を向く想定で、任意の視点に対応する動的な霧ではない。
- 形状、マテリアルの素材、太陽の向きや湯気の位置を変えたら `./prepare-noon.sh` を再実行する。試作は `ATLAS_SIZE=1024 SAMPLES=12 ./prepare-noon.sh` で短縮できる。既定は 2048×2048、96サンプル。FGE のカメラ、点光源、AgX の設定は `src/Noon.flix` にあり、こちらだけの変更は再ビルドで反映される。

## 昼の路地 ｜ FGE 動画

上の静止画の手順で `./prepare-noon.sh` とビルドを済ませてから、次を実行する。Python 3 と、libx264 が使える FFmpeg が必要。`--preview` は各カットの先頭・中間・末尾を `debug/noon-film/shots.jpg` に並べる。画角やフォーカスだけを直す場合は `noon/record.py` の `camera` を編集し、Python のコマンドだけを再実行する。

```sh
"${BLENDER:-blender}" -b --factory-startup -t 4 --python-exit-code 1 -P noon/film.py
python3 noon/record.py --preview
python3 noon/record.py --measure
python3 noon/record.py
```

- `python3 noon/record.py --measure-twice` で同じ JVM 内で 2 周し、初回と、商店街から食堂に戻るときの更新間隔を比較できる。ウォームアップは最初の 1 回だけ。各周の平均更新回数/秒、p95、p99、最大時間を表示する。
- `--measure` は垂直同期オンでウィンドウを開き、録画を切って全7カットを再生する。最初の120フレームで食堂・横道・商店街を準備し、本編の1,241回の更新間隔から全体とカット別の平均更新回数/秒、p95、p99、最大時間を出す。ログは `debug/noon-film/run.log`。1回の更新でカメラは1コマ進む。GPU単体の時間や画面に表示された枚数は測らない。実解像度がフルHD以外なら集計を中止する。
- `debug/noon-film/noon.mp4` は全7カット、1,241フレーム（約20.68秒）。`noon-market.mp4` は配達バイクから商店街に進む最後の2カット、414フレーム（6.90秒）。どちらも 1920×1080、60fps、音声なし。非表示で1フレームずつ撮影するため、動画のフレームレートから実行速度は測れない。
- 動画と計測は同じシーンを使う。`noon/film.py` は食堂の小物、配達バイクのライト、銭湯の格子戸やのれんも含めて、商店街と横道をそれぞれマテリアルごとにまとめる。金属、塗装、つや消しの小物には頂点ごとに遮蔽を焼き込む。通常は背景を読み込み時に部品に分け、動く湯気や霧と同じ `instances` に渡す。比較用の手動版だけ `Scene3d.staticGroup` を使う。
- 動画用の霧は `noon/volume.py` で64層の光の透過率を12層にまとめ、湯気の周囲だけ細かく残す。静止画は従来の64層で描く。どちらも深度テストで手前の物体に隠れる。
- `App.withPostStack` でピント、絞り、TAA を設定する。各カットのフレーム番号を `PostStack.TemporalFrame.Index` に渡し、連番が途切れたときは履歴を切る。前フレームのカメラと描画サイズの管理、シェーダーの再利用はエンジンが行う。
- `noon/record.py` がカメラの位置、回転、垂直画角、ピント、絞り、カット番号、カット内のフレーム番号を `take.bin` に書き、`STREET=noon-film` で FGE を起動する。1回の撮影は128枚まで。120枚ずつ出力し、2回目からは直前の8枚も再描画して TAA の履歴を作る。カットが変わるときは履歴をリセットする。

### 昼の路地で配置方法を比較する

動画用のアセットとビルドを準備した後、ここで次を順番に実行する。既定では A・B・C を比較する。各コマンドの末尾に `D` などを付けると、その方式だけ実行する。`compare D` は先に `frames A D` で両方の画像を用意する。混在の比較も同様に、`frames A E F` の後に `compare E F` を実行する。

```sh
python3 noon/placement.py measure
python3 noon/placement.py diag
python3 noon/placement.py summary
python3 noon/placement.py frames
python3 noon/placement.py compare
```

| 方式 | 読み込み後の背景（商店街 / 横道） | 描画 |
| --- | --- | --- |
| A | 8 / 8 | マテリアル別の結合済みメッシュを明示的にグループ化 |
| B | 1,475 / 1,263 | 通常配置。比較のため `FLIX_GE_NO_AUTO_STATIC=1` で自動の静的バッチ処理を停止 |
| C | 1,475 / 1,263 | B と同じ配置。既定の自動最適化 |
| D | 1,475 / 1,263 | 毎フレーム同じ色でインスタンスを作り直し、湯気や霧をリストの中央に挿入。メッシュと材質を共有し、自動最適化を有効にする |
| E | 1,475 / 1,263 | 先頭の外壁メッシュだけを明示グループに入れ、残りを通常配置。自動の静的バッチ処理を停止 |
| F | 1,475 / 1,263 | E と同じ配置で自動最適化を有効にする。混在時の比較は各コマンドの末尾に `E F` を付ける |

元データには物体ごとの境界が残っていない。B〜F は 96 頂点を目安に、共有頂点のつながりが切れる四角形の境界で分け直す。物体数は分割後の個数。法線・色・UV・三角形順、カメラ、照明、霧とポストエフェクトは共通。グループの自動選択と静的メッシュ結合の比較で、同一メッシュを大量複製するテストは含まない。

出力は `debug/placement/{A,B,C,D,E,F}`。通常計測の更新間隔と子プロセスのピーク RSS（起動を含む）を記録する。診断時は本編の 3D CPU 区間と影を含む 3D draw calls の平均、GPU タイマーの最後の 600 フレーム区間中のサンプル中央値を使う。GPU タイマーが無効なら n/a。表示枚数や VRAM 使用量は測らない。画像比較は各カットで直前の 15 枚も描いてから 1 枚を選び、A の PNG ファイルと比較する。

### 明示グループと通常配置を混ぜた結果

2026-12-14、Apple M5 Pro、Dawn Metal、1920×1080、垂直同期オン。本編 1,241 フレームを各方式で 1 回ずつ計測した。E・F とも全 7 カットの比較用 PNG が A とバイト単位で一致した。

| 方式 | 更新回数/秒 | フレーム時間 p95 | 3D CPU 平均 | GPU 中央値 | 3D draw calls 平均 |
|---|---:|---:|---:|---:|---:|
| E 自動バッチなし | 63.7 | 19.64 ms | 6.97 ms | 5.96 ms | 2,202.7 |
| F 自動バッチあり | 119.4 | 9.25 ms | 1.21 ms | 5.18 ms | 53.5 |

更新回数と p95 は通常計測、CPU・GPU・draw calls は別の診断実行から取得した。E の診断実行では 1 フレームだけ約 1.16 秒かかった。通常計測の最大フレーム時間は E が 27.72 ms、F が 14.58 ms。
