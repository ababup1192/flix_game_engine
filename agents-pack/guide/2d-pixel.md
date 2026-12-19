### 2D ドット絵
summary: 2D のドット絵（sprite-stacking・影・sprite.json・絵の周回）
keywords: モダンドット絵, レトロ, 作画サイズ, 色数, ファミコン, スーファミ, PCエンジン, 初代PS, 潮灯り, 作画例, sprite-stacking, sprite.json, 周回
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| sprite-stacking（輪切り）でカメラを傾ける・縦につぶす | `Render.squashedY(k, Render.turned(t, 絵))`（`Render.scaled` で代わりにしない・回す前に掛かる） |
| 灯りの反対の地面へ倒した影（ドット絵から） | `Shadow.projectedRuns`（`PxSprite.runs` を渡す） |
| ドット絵を描く・直す | `/pixel-art` → pxsrc と write_spec の台本は `bin/fge px build`、JSON を直接出す台本は `bin/fge px gen` |
| レトロ機の作画サイズと色数（ファミコン・スーファミ・PCエンジン・初代PS） | `/pixel-art-retro` で対象を調査。機種の比較は engine の `docs/art-ref/pixel-scale.md` |
| モダンドット絵・フリーサイズ・自由解像度・視差 | `/pixel-art-modern` で表示倍率・光・移動を確認 |
| 作画例「潮灯り」 | `.claude/skills/pixel-art/tide/README.md` で輪郭と動き・光と反射・遠近・材質から選ぶ |
| 絵の周回を残す・戻す | `bin/fge px snap` / `rounds snap`（sprite.json は複数枚を縦に積める）/ `restore` / `rounds note`（r1 の批評の返りを積む。出る案内に従う） |
