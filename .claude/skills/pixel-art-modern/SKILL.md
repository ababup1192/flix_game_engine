---
name: pixel-art-modern
description: "モダンドット絵、自由解像度のピクセルアート、動的な光や視差を組み合わせた2D画面を設計・確認するときに使う。"
sync: 2026-12-19
---

# モダンドット絵

比較対象の作品があれば、同じカメラ距離のプレイ映像と制作者の解説を調べる。画素の大きさ、動き、光のうち今回効く点を選び、観察と実装上の推測を区別する。下の資料は該当する項目だけ開く。

- **画素の大きさ**　主役が画面の何割を占めるか決めてから原寸を選ぶ。背景・人物・道具は基準をそろえる。高解像度の文字や光は別レイヤーへ。実際のウィンドウと全画面で線幅を比べる。[整数倍表示の例](https://docs.godotengine.org/en/stable/tutorials/rendering/multiple_resolutions.html)
- **動き**　座標計算には小数を保つ。格子に合わせる場合はカメラ移動を引いた後に描画位置を丸め、親子の基準点を共有する。低速スクロールで遠景の引っかかりとタイルの継ぎ目を見る。[視差の作例](https://www.slynyrd.com/blog/2019/11/12/pixelblog-23-parallax-scrolling)
- **密度**　大きい絵は骨格と大きな面から組み、描き込みを顔・手・操作対象へ集める。ポーズ数が多ければ立体を下絵にし、原寸で表情とシルエットを直す。[Dead Cells の制作工程](https://www.gamedeveloper.com/production/art-design-deep-dive-using-a-3d-pipeline-for-2d-animation-in-i-dead-cells-i-)
- **光**　発光を切った状態で主役と危険を読めるようにする。光を戻し、材質ごとの照り返しと遮蔽を確認する。火や風がある場面は隣の pixel-art/environment.md を参照する。[光と陰影](https://www.slynyrd.com/blog/2018/6/15/pixelblog-6-light-and-shadow)

最後に一連の操作を録画する。カメラ移動、着地、攻撃の最中も足元や当たり判定の手掛かりが見えるか確かめる。
