# Examples

## ドット絵のアニメーション

[3作の再生・コマ送り・編集手順](pixel-review/README.md)をまとめています。ソースを読むときは、試したい表現のリンクから始めてください。

| プレビュー | 作例 | 試したい表現とソース |
| --- | --- | --- |
| <img src="../docs/gallery/pixel_runner.png" width="320" alt="朝焼けの石橋を走る配達人"> | **暁の配達人**<br>160×90・16 fps | [足の接地、腕振り、マフラーの揺れ](pixel-review/runner.px.star) ／ [表情と装備の部品](pixel-review/runner.parts.json) |
| <img src="../docs/gallery/pixel_chest.png" width="320" alt="神殿の宝箱から光る結晶が浮かぶ"> | **星をほどく宝箱**<br>192×108・12 fps | [蓋の開閉、結晶の発光、床の照り返し](pixel-review/chest.px.star) ／ [金具と結晶の部品](pixel-review/chest.parts.json) |
| <img src="../docs/gallery/pixel_festival.png" width="320" alt="桜と提灯に照らされた水辺の人物"> | **[花宵の渡し](hanayoi/README.md)**<br>352×198・10 fps | [髪と着物の陰影](hanayoi/portrait.star) ／ [桜と提灯の揺れ](hanayoi/bough.star) ／ [水面の反射](hanayoi/lake.star) ／ [全体の合成](hanayoi/festival.px.star) |

## プラグインのデモ

- [rig2d-demo](rig2d-demo/README.md) で、2D の立ち絵を動かす方法を確認できます。
- [netplay-demo](netplay-demo/README.md) で、サーバーとクライアントがゲームロジックを共有する構成を確認できます。
