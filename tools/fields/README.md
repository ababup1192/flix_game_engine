# WebGPU で動く背景とマテリアル

River Lens と同じ ComputeGrid2D でシェーダーを実行する。画像や動画の素材は使わない。

| プリセット | 天候に連動する表現 | 主なファイル |
|---|---|---|
| sky | 雲の密度と風による移動、湿度、太陽光と散乱の近似 | sky.wgsl |
| meadow | 草の揺れ、接触による倒れ込み、雲の影、距離別の描画 | meadow.wgsl |
| glass | ガラス球の反射と屈折、吸収、色収差 | glass.wgsl |
| lava | 風と外気による冷却、亀裂と発光、流れ | lava.wgsl、crust.wgsl |
| sparks | 溶岩と共通の熱量、風、湿度、火の粉の軌道と残光 | sparks.wgsl |
| valley | 共通の空を水面とガラスに映す谷。草、溶岩、火の粉も同時に描く | valley.wgsl、valley-sky.wgsl |

## ゲームで使う

エンジンのルートで実行する。出力先の同名の WGSL は上書きされる。旧5種類でオプションを省くと legacy ディレクトリから従来と同じシェーダーを生成する。valley は常に新しい版を使う。

```sh
node tools/fields/build.cjs "$GAME/assets/clouds" sky --weather
```

初期化時に step.wgsl と resolve.wgsl をテキストとして読み、初期テクスチャに設定する。初期画像の寸法が計算解像度になり、非 WebGPU 環境ではその画像を表示する。同じ絵と設定でも別の天候を同時に使う場合は、初期化時に Texture3d.withComputeGridParams で固有の固定値を与えて、別々の格子にする。

```flix
let animated = Texture3d.withComputeGrid({
    hz = 120, step = stepSource, resolve = resolveSource,
    a = 1.0, b = 1.0, c = 1.0
}, initial);
let weather = Weather3d.defaults();
let settings = { style = Weather3d.Style.Cinematic | Weather3d.settings() };
```

各フレームで風が運んだ距離を秒単位で進め、next を次のゲーム状態に保持する。day は一日の進み（0〜1）、heading は東の方向を +X から +Z へ回す角度（ラジアン）。シーンの time は秒で渡す。

```flix
let next = Weather3d.advance(delta, weather) |> Weather3d.withDaylight(day, heading);
let sun = Weather3d.lightOf(next);
let wind = Weather3d.windOf(next, Scene3d.WindWeight.Height(1.0));
let result = Weather3d.withWeather(next, settings, animated);
```

result は Result[String, Texture3d.Texture3d]。Ok のテクスチャをシーンの textures に入れ、材質では Texture3d.name を Field.Tex から参照する。追加 uniform を全置換するので tools/fields の天候対応格子だけに使う。同じ格子の反射パスなどには同じ値を渡す。同じ tick では更新せず、複数 tick がまとめて進む時はその間同じ入力を使う。巻き戻しに備える場合は travel を含む状態を保存する。

### 3D シーンとの連携

- sun は Scene3d の directionalLight に、wind は Scene3d.withWind で草や葉の材質に使う。速度は m/s。2D ベクトルの x、y がワールド X、Z に対応する。無風では風による揺れが止まる。
- Weather3d.waterFor(next, settings, base) は Water3d.Profile に画風、さざ波、直射光の反射を反映する。元の流速と品質は維持する。毎回、変更前の base を渡す。
- Weather3d.glassFor(next, settings, thickness, distortion, base) は Surface3d.Settings と屈折率からメッシュ用の材質を作る。Surface3d.view で視点を設定する。厚みは m で与え、画面内の背景で屈折を近似する。ガラス球用の光線追跡や色収差は任意メッシュには適用しない。
- Weather3d.heatLight は溶岩の近くに置く点光源を返す。Weather3d.advanceEmber は秒、地面の高さ、天候、設定、火の粉を受け取り、寿命か地面に達したとき None を返す。任意の壁や動くメッシュの衝突判定は呼び手が行う。
- これらの API はゲームが明示的に使う。統合デモは固定構図のプロシージャルなショットで、シーンの地形やカメラには自動で追従しない。草の雲影と空の雲は同じ天候を参照するが、影の形は近似。出力は左上原点、RGB は表示用の sRGB、α は 1。照明をかけるなら先に線形に戻す。

### 画風と品質

| STYLE | Weather3d.Style | 内容 |
|---|---|---|
| 0 | Photoreal | 元の陰影 |
| 1 | Cinematic | 暗部を寒色、明部を暖色に寄せる |
| 2 | Anime | 輝度を段階化 |
| 3 | Stylized | 彩度と色調を変更 |
| 4 | Faceted | 立体の面と輪郭を使うローポリ風の描画 |
| 5 | Pixel | 縦180マスで減色 |

Faceted はプリセットごとに形を組み立てる。谷と草原では三角形の地形をカメラからのレイで調べ、面の法線で陰影を付ける。草と木は地形上に置く。山と針葉樹の遠景には輪郭を描いたレイヤーを使う。ガラスと雲は正二十面体、溶岩はひびの入った多角形の岩、火の粉は風で動く発光片。任意のモデルのポリゴン数を削減する機能は含まない。

谷のローポリ風では、川の幅、曲がり、岩の位置から流速を近似する。下流は −Z 方向。水面の三角形は流れとともに動き、屈折した視線が川底に届くまでの距離で色が変わる。岩の周りに生じた泡は空の計算に使うテクスチャの α に保持する。左上の 1 セルを時刻用に予約し、最大 768 × 352 セルで手前 12 m を計算する。60 Hz または 120 Hz を推奨。画風の切り替え、巻き戻し、0.15 秒を超える更新間隔では泡を初期化する。谷の流速は専用の近似で、渓流の流体シミュレーション全体は実行しない。

Faceted では雲の面をぼかさないよう両品質で全画素を計算する。ガラスの Fast では内部反射の上限を下げる。ほかの画風では High で全画素を使う。Fast では雲の計算を縦横半分にし、前フレームの同じ位置の色を制限して混ぜる。カメラ移動の再投影ではないため、急変時に短い残像が生じうる。草の層数、火の粉の層数、発光のサンプル数、ガラスの反射回数も減らし、ガラスの色収差を省く。デフォルトは High。

### uniform の順序

binding 2 は先頭の vec4f(time,a,b,c) を含め 7 個の vec4f。Weather3d.inputsOf が以下の24値を順に作る。

| ブロック | x | y | z | w |
|---|---|---|---|---|
| display | バージョン 1 | 画風 | Fast は 1 | 表示色の倍率 |
| wind | X 風速 | Z 風速 | X 移動距離 | Z 移動距離 |
| sun | 太陽への X | Y | Z | 強度 0〜2 |
| air | 雲量 0〜1 | 湿度 0〜1 | 気温 ℃ | 予約 |
| contact | X | Z | 半径 m | 強度 0〜1 |
| material | 熱量 0〜1 | 粘性 0〜1 | 屈折率 1〜2.4 | 色分散 0〜0.08 |

## 撮影と計測

エンジンのルートで make gl-jar を実行する。JDK 21 以上、Dawn、Node.js、FFmpeg（libx264）、日本語フォントが必要。従来の撮影は引数なしで build/field-film に出力する。FAST と STYLE を使うときは WEATHER=1 を指定する。

```sh
OUT=build/weather/film WEATHER=1 FPS=120 bash bench/field_film/run.sh sky meadow glass lava sparks valley
OUT=build/weather/styles WEATHER=1 STYLE_REEL=1 FPS=120 bash bench/field_film/run.sh valley
OUT=build/weather/check CHECK=1 bash bench/field_film/run.sh sky meadow glass lava sparks valley
OUT=build/weather MEASURE=1 WIDTH=1280 FRAMES=120 bash bench/field_film/run.sh lava sky glass meadow sparks valley
```

1本目は各4秒の映像と結合した Fields.mp4、2本目は2秒ごとに画風を切り替える valley.mp4 を作る。動画は各フレームを読み戻して符号化する。動画の fps は実ゲームの実測値ではない。

CHECK は Photoreal と Faceted の両方で時刻を固定して天候か材質を1項目変え、画像が変わることと巻き戻し後の一致を調べる。valley では泡が下流に届くこと、整数秒をまたぐ連続性、画風切り替え時のリセット、60 Hz と 120 Hz での分布の差も検査する。MEASURE は STYLE で対象を選べる。GPU の timestamp-query を使い、16フレームのウォームアップ後に1フレームごとに完了を待つ。step と resolve の重複時間を除いた中央値と95パーセンタイルを ms で表示する。ごく短いパスはタイマーの分解能で 0 になることがある。字幕、画面の表示、読み戻し、ゲーム本体の負荷は含まない。

ローポリ風の撮影と GPU 計測は次のコマンドで再現できる。単体の動画では環境変数 CAPTIONS=0 で字幕を外せる。

```sh
OUT=build/weather/poly WEATHER=1 STYLE=4 FPS=120 bash bench/field_film/run.sh valley
OUT=build/weather/poly MEASURE=1 STYLE=4 WIDTH=1280 FRAMES=120 bash bench/field_film/run.sh valley
```
