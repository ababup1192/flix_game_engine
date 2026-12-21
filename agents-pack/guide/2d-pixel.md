### 2D ドット絵
summary: 2D のドット絵（sprite-stacking・影・sprite.json・絵の周回）
keywords: parts.json, 部品, アトラス, 花宵, モダンドット絵, レトロ, 作画サイズ, 色数, ファミコン, スーファミ, PCエンジン, 初代PS, 潮灯り, 作画例, sprite-stacking, sprite.json, 周回, compose, PNG, レイヤー合成
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| sprite-stacking（輪切り）でカメラを傾ける・縦につぶす | `Render.squashedY(k, Render.turned(t, 絵))`（`Render.scaled` で代わりにしない・回す前に掛かる） |
| 灯りの反対の地面へ倒した影（ドット絵から） | `Shadow.projectedRuns`（`PxSprite.runs` を渡す） |
| ドット絵の歩行を sprite.json に描く（歩きの方向とコマ割り） | `/pixel-art` の `walk.md` を読み、着地と踏み替えを描く。足が滑るときはコマ間の歩幅と移動速度を合わせる |
| ドット絵を描く・直す | `/pixel-art` → pxsrc と write_spec の台本は `bin/fge px build`、JSON を直接出す台本は `bin/fge px gen` |
| 複数のスプライトや矩形列を重ねて PNG と sprite.json に保存 | `bin/fge px compose demo.scene.json`（例は `bin/fge px help compose`）。パレット・legend・整数倍の拡大は自動。出力は `debug/px/compose/` |
| 服や毛の面に陰影を付ける | `px compose` のシーンに `"materials":{"coat":["#92e2cb","#218686","#143c49","#102337"]},"light":[-1,-1,1]`、レイヤーに `"regions":[{"material":"coat","points":[[1,1],[9,2],[6,11],[1,8]],"cast":[1,2]}]`。同じレイヤーの奥から順に重ねる。顔の面は `"volume":0` で基本色に固定し、次のレイヤーで目や口を描ける。シーンの `"flat":true` で陰影を切って形を確認。歩行では全コマに同じ素材と光源を使い、輪郭・接地・影のちらつきを原寸で確認 |
| 小物全体や目・鼻を1ドットずつ調整 | `px compose` のレイヤーに `"rows":[".aa.","abba"],"colors":{"a":"#152335","b":"#76cce8"}` を指定。大きな絵では下地の上に小さなグリッドを `x,y` で重ねる。ドット記号は下地を残す。そばかす等の独立した点はシーンに `"merge":true` を指定し、合成後の `result/idle` で検査・保存する |
| レトロ機の作画サイズと色数（ファミコン・スーファミ・PCエンジン・初代PS） | `/pixel-art-retro` で対象を調査。機種の比較は engine の `docs/art-ref/pixel-scale.md` |
| モダンドット絵・フリーサイズ・自由解像度・視差 | `/pixel-art-modern` で表示倍率・光・移動を確認 |
| 作画例「潮灯り」 | `.claude/skills/pixel-art/tide/README.md` で輪郭と動き・光と反射・遠近・材質から選ぶ |
| 絵の周回を残す・戻す | `bin/fge px snap` / `rounds snap`（sprite.json は複数枚を縦に積める）/ `restore` / `rounds note`（r1 の批評の返りを積む。出る案内に従う） |
| 名前付き部品の編集（parts.json） | `bin/fge px tree` → `inspect` → `edit` → `gen`。1回戻すには `undo` |
| 絵の座標から元の部品へ | `bin/fge px locate 台本.px.star sprite frame x y`（px.parts の frame） |
| コマと差分の確認 | `bin/fge px preview 絵.sprite.json 名前 --clip idle`、`bin/fge px sprite-diff 旧.sprite.json 新.sprite.json` |
| PNGアトラスと作例 | `bin/fge px atlas 絵.sprite.json`。作例「花宵の渡し」は engine の `examples/hanayoi/README.md` |
