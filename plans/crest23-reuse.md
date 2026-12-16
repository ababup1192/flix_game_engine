# Crest WebGL2 の前フレーム再利用

2026-12-16。M5 Pro、Chrome 159、1780×1001、crest17/final の診断用コピー。6秒待機して各12秒、静止722フレーム、移動721フレーム（W6秒 S6秒）。各条件1走行。計測負荷を含むため時間やFPSの比較には使わない。12・48フレーム目はオリジナルの PNG とバイト一致。集計は crest23-reuse.jsonl に保存。

|対象|静止|移動|
|---|---:|---:|
|SceneList.putRow 回/フレーム|186|185.0|
|うち材質行 / bindingOf|156 / 156|155.0 / 155.0|
|newBinding / compileRow の観測回数|0 / 0|0 / 0|
|numberMultiMesh 回/フレーム|77|76.0|
|うち packOrCarry に進んだ数|10|38.50|
|群れ単位でコピーも再計算も省略|87.01%|49.35%|
|packBlock 回/フレーム|10|41.28|
|うち packMultiFrom 回/フレーム|10|11.44|
|処理対象ブロックのうち既存データをコピー|0%|72.30%|
|draw の指定が前フレーム同順と一致|98.44%|97.55%|
|uniform の指定と値が前フレーム同順と一致|88.66%|62.19%|
|RGBA32F で転送されたインスタンス行/フレーム|153|396.98|
|同じ転送先の直近の値と128バイト一致|0 / 110004|101769 / 284015|

群れ数・ブロック数・行数の分母が異なるので割合を合算しない。診断コピーの classes.names から対象の staticApply 入口にカウンタを挿入。インライン化された処理は数えられない。numberMultiMesh の count が正の経路で packOrCarry に進まない場合は既存行を維持。packBlock で packMultiFrom に進まなければ保持値をコピー。材質は bindingOf の結果を再利用しても putRow で行を書き直す。

draw は framebuffer、program、VAO、APIと引数を比較。uniform は描画先・program・location・APIと引数を比較。初回を除き、当該フレームの同種呼び出しの順番で比較する。テクスチャ内容や全状態を含まず、画面の一致や draw を省ける割合を示さない。転送は Crest の RGBA32F texSubImage2D、8 texel/行、詰めた矩形を前提とする。輪番の転送先テクスチャごとに同じ mip と座標の最終書き込みを記録。初出を分母から外す。移動時に一致した約141行/フレームは約17.6KiB。部分転送の細分化で API 呼び出しが増える可能性がある。これは削減できる CPU 時間の割合ではない。

次の検証候補は、描画順や構成が同じ区間だけ SceneList の不変部分を再利用すること。毎回変わる行番号・可視性・時刻・姿勢・描画先・テクスチャ・世代は別途検証が必要。既存の材質キャッシュの追加より先に、照合のコストを含めた試験で判断する。

## 再現
新しい出力先を使う。ローカル専用。診断版には元ビルドへのシンボリックリンクがあるため配布しない。

```sh
d=build/crest23
python3 -B tools/complexity/crest_reuse.py prepare build/crest17/final "$d/diagnostic"
for mode in still walk; do
  input=''
  if [ "$mode" = walk ]; then input='W:6 S:6'; fi
  bin/fge web-perf "$d/diagnostic" --query 'fge=webgl2,autostart,nosw' --size 1780x1001 --settle 6 --sample 12 --inputs "$input" --pagejs 'window.reuseReport()' --out "$d/$mode.json"
done
python3 -B tools/complexity/crest_reuse.py "$d/still.json" "$d/walk.json"
```
