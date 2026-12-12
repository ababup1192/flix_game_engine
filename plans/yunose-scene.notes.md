# 湯ノ瀬の固定配置と API 整理

## ゲームから使う入口

- 同じ種類の固定物をまとめて配置する場合は、読み込み時に `Scene3d.placeMany(prototype, rows)` を一度評価し、返った関数を View でシーンに適用する。半透明は区画分割の前に分け、元の順で描く。部品ごとの削除や独立した回転が必要な場合は [Scene3d のガイド](../docs/scene3d.md) を参照。
- `Scene3d.withParent` は親と子の行列を合成する。親の拡大と子の移動を組み合わせて行列の積の順をテストした。
- 描画は `App.make` → `App.addSystem` → `App.withView` → `App.withPostStackParams` → `App.launch`。ベンチマークも同じ App を通す。旧版の手動ループとはフレームの計測位置が異なる。
- 点光源の上限を超えるとエンジンがライトを選ぶ。18 灯を同時登録すると 8 灯への選択で駅と空撮の照明が変わったため、湯ノ瀬ではシーン別に灯りを登録する。
- `bin/fge api Scene3d` は最初に基本の 7 関数を案内する。全宣言は `--all` で見る。Scene3d 直下の公開宣言は 226 件から 227 件に変わった。内訳は関数 177 件、型エイリアス 42 件、列挙型 8 件。サブモジュールを含めた変更は 5 関数を非公開化、2 関数を追加。
- `bin/fge view-perf` は View 内で `placeMany` の準備を繰り返すと警告する。警告だけではビルドを止めない。

## 描画方法の選択

最初の実装は配置を一辺 16 単位の区画に分けた。湯ノ瀬の 3,004 個は個別 4 個、StaticGroup 6 組、MultiMesh 12 組となり、平均 69.55 fps。個別で標準バッチを使った場合の 85.97 fps を下回った。このため、狭い範囲では同種の部品を区画で分断せず標準バッチを選べるようにした。分岐条件は実装上の目安。広い範囲の疎なシーンと WebGPU は追加計測が必要。

調整後の自動配置は 3,004 個すべてで標準バッチを使用し、平均 93.38 fps、P95 13.33 ms。個別との RGB 比較は 9 視点中 6 視点が完全一致、最大 90 画素の差。ネイティブ OpenGL で各方式 2,160 フレームを計測した。

## 非公開化した関数の移行


解決済みの呼び出しを調べた範囲では、下の関数はそれぞれ同じモジュールでしか使われていない。別リポジトリから直接呼んだ場合は移行が必要。

| 旧 API | 移行先 |
|---|---|
| `Scene3d.windOfFields` | 材質を保持して `Scene3d.windOf(material)` |
| `Scene3d.StaticBatch.keysOf` | 通常は `Scene3d.placeMany`。レンダラーからキーを読む場合は `keysWith({vertexTints = false, sharedShapes = false}, item)` |
| `Scene3d.StaticBatch.planFromKeys` | 通常は `Scene3d.placeMany`。キーを用意済みなら同じ mode で `planFromKeysWith(mode, keys, items)` |
| `Scene3d.Internal.PointLights.pickPointLights` と `nearest` | 点光源とスポットライトを登録すれば描画時に自動選択。選択後のシーンを検査する場合は `Scene3d.pickLights(scene)` |
