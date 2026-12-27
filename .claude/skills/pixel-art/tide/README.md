# 潮灯り — 480×300 の作画例

月明かりを背にした白狐が、提灯で光の鯉を呼ぶ。作品の世界観や配色はその作品用に決める。必要な行のファイルだけを開く。

| 知りたいこと | 読む場所 | 見るポイント |
|---|---|---|
| キャラの描き分け | keeper.star の head と coat | 耳と鼻が輪郭を破る。白い面に目の暗色を残す |
| 待機モーション | keeper.star の keeper | 足を固定し、頭、手首と灯り、布の端の振幅を変える |
| 生き物の動き | spirit.star の fish | 顔は手描き。胴から尾へ位相を遅らせ、先ほど振幅を大きくする |
| 反射光 | spirit.star の reflection | 鯉の水平移動と反射に同じ周期を使い、短い光を水平方向に散らす |
| 雲・空気遠近・水面 | night.star の sky と lake | 遠景の明暗差を抑え、月の下だけ明るい波を増やす |
| 木材と花 | pier.star の wood と twig | 木目は長軸に沿わせ、花は数画素のまとまりで置く |
| 色と合成 | draw.star、tide.px.star、Tide.flix.txt | 共有色、静止画と動く帯の分離、Flix での重ね順と粒子 |

## 試す

ゲームのルートで実行。配布元と本番素材には書き込まない。専用パレットはこの作例だけに適用する。

```sh
mkdir -p debug/tide
cp .claude/skills/pixel-art/tide/*.star debug/tide/
bin/fge px gen debug/tide/tide.px.star
bin/fge px check --gate debug/tide/tide.colorgate.json debug/tide/tide.sprite.json
```

水紋、光の粒、枝は離れた領域が多数ある。個体のつながりや直線の注意はレイヤーごとに画像で確認する。

## エンジンで再生する

描画を差し替えられる新しい game-starter の検証用コピーでのみ試す。編集前にゲームの AGENTS.md に従ってプラグインを選定する。この例は標準描画だけで動く。

1. `debug/tide/tide.sprite.json` を `assets/tide.sprite.json` にコピーし、`Res.spritePath` の戻り値をそのパスにする。
2. `.claude/skills/pixel-art/tide/Tide.flix.txt` を `<ゲーム>/src/Tide.flix` にコピーし、`<ゲーム>/src/View.flix` の `sceneParts` の中身を `(NamedItems.unnamed("桟橋の夜"), Tide.scene(ctx, res, w)) :: Nil` に変更する。使わなくなった `<ゲーム>/src/StarterPreview.flix` は消し、`<ゲーム>/src/ScreenPart.flix` と `<ゲーム>/src/dev/catalog/ScreenCatalog.flix` の `Hero`・`Title` も消す。
3. `bin/fge render main` で静止画を確認し、ゲームを起動して動きを見る。演出専用なので入力で主人公は移動しない。
