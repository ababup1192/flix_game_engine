# grid-level

マス目の間取りを自動で作り、歩けるかを調べます。迷宮、洞窟、村、ローグライク、タワーディフェンスに使います。2D でも 3D でも使えます。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add grid-level --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [サンプル](example.flix) · [テスト](test/)

## API

部屋と通路

- `GridLevel.placeRooms(settings)` は、重ならない部屋を置きます。大きい部屋から順に `kinds` へ並べます。
- `GridLevel.linksOf(loops, points)` は、どの部屋とどの部屋をつなぐかを返します。近い所から全部をつなぎ、近道を `loops` 本足します。
- `GridLevel.corridorOf(width, horizontalFirst, a, b)` は、直角に曲がる通路を 2 つの長方形で返します。
- `GridLevel.cellsOf(rect)`・`GridLevel.centerOf(rect)` は、長方形の中のマスと真ん中のマスを返します。

洞窟

- `GridLevel.buildCave(GridLevel.caveSettings(columns, rows, seed))` は、床が 1 つにつながった洞窟を返します。設定は `{ roughness = 0.5 | GridLevel.caveSettings(…) }` のように変えられます。
- `GridLevel.isOpen(cell, cave)` は、床かどうかを返します。
- `GridLevel.hallsOf(cave)` は、広間の中心と半径を返します。始点、宝、敵の置き場に使います。
- `GridLevel.signedDistanceAt(x, y, cave)` は、壁までのおよその距離を返します。壁ぎわの色や高さ、小物を壁から離すのに使います。
- `GridLevel.outlineOf(divisions, cave)` は、上から見た形を返します。`floor` と `rock` は床と岩の多角形、`walls` は壁の線です。線には岩の側の向き `outward` が付きます。

経路と検査

- `GridLevel.exploreFrom(steps, start)` は、歩ける所を 1 回で全部調べます。結果から `distanceTo`・`pathTo`・`farthestOf` で距離、道、一番遠いマスを引きます。
- `GridLevel.check(steps, start, required)` は、着けない場所と、戻れない場所を返します。空なら遊べます。飛び降りた先が出口の時は、`needsReturn = false` にします。

## 経路の使い分け

| 場面 | 使う物 |
|---|---|
| 入れるマスかどうかだけで決まる | コアの `GridSearch`、`grid-pick` の `pathTo` |
| 段差、階段、一方通行がある | `grid-level` |

## 洞窟の壁を作る

`let outline = GridLevel.outlineOf(2, cave)` を 1 回だけ呼びます。

- 2D では、`rock` と `floor` をそのまま塗ります。
- 3D では、`floor` を床、`walls` を立てて壁の面、`rock` を持ち上げて岩の上の面にします。隣り合う線の端の点は同じ値です。点ごとに高さやゆがみを決めれば、面の間にすき間は出ません。
- 3D の当たりは、サンプルの `GridLevelExample.wallBoxes` を使います。

## 注意点

- 間取りを作るのは、初期化の時の 1 回だけにします。毎フレーム作りません。
- 盤が狭いと、部屋や広間は頼んだ数より少なくなります。数を確かめ、足りなければ `seed` に大きい数を足して作り直します。1 つ進めるだけでは、隣の `seed` と同じ間取りになります。例は `example.flix` にあります。
- 同じ `seed` と設定なら、デスクトップでもブラウザでも同じ結果になります。プラグインを更新すると結果が変わることがあるので、遊びの途中をセーブするゲームでは間取りも保存します。
- 洞窟の壁を四角いマスのまま描くと、角の並んだ壁に見えます。`outlineOf` を使って、なめらかな壁にします。
- `farthestOf` は、行き止まりの角のマスを返すことがあります。宝箱や出口は、一番遠い広間に置きます。
- 返すのは床の場所だけです。水、草、壁の見た目と当たりはゲームで決めます。
