---
name: scene3d-look
description: "3D の場面（Scene3d・glb・一人称・見下ろし・ボクセル）の見た目を決める・直す手順（カメラ・粗さ・形・光・露出・材質・3D の上の HUD）。3D の View を書く前、3D の場面が暗い・白い・のっぺりする・浮いて見えるときに使う。2D の絵には使わない。"
sync: 2026-12-02
---

# 3D の場面の見た目

手順の表はここに置かない。engine の文書を順に引く:

1. engine の `docs/art-ref/visual-dict.md` の共通の手順 1〜6（題材・色 3 つ・やらないこと・光の色と影の色・色ラフ）を埋める。
2. 手順 7 で 3d を選び、engine の `docs/art-ref/visual-dict/3d.md` のチェックリスト（カメラ・解像度と粗さ・形・光・露出と後がけ・材質・
   5 性質・3D の上の 2D・確かめ方）を回答にコピーして埋める。**埋め終わるまで 3D の View を書かない。**
3. 値は engine の `docs/art-ref/visual-dict/reference-3d.md` から節だけ引く:
   - 光・空・かすみの値 → 「見た目の名前 → 値の組」の「光と空気」
   - 露出・bloom・ビネット → 同じ節の「post process」
   - API の名前 → 「したい事 → API」
   - 暗い・白い・にじむ → 「途中の Pass の絵を見る」「見た目が悪い時の切り分け」
4. 形の置き方は engine の `docs/performance.md` の「3D の View を書く前の表（速い手法）」、細かい決まりは engine の `docs/scene3d.md` の節（3d.md が節の名前を挙げる）。

3D の場面を `/smooth-render` や `/pixel-art` の手で直さない（見た目は光・露出・かすみ・材質の値で決まる）。
3D の上の HUD・持ち物のパネルと、3D に立てるドット絵の板の絵だけは 2D の描き方を 1 つ選ぶ（3d.md の手順 8）。
