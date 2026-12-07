# spike-map-miss 引き継ぎメモ（読むだけの調べ）

## 段 1: 調べる
- 出どころは両方とも同じ: `bin/fge api Grid | grep -E 'Cell|…' | head` の出力にある `pub def cellsOfRows(rows: List[String]): List[(Cell, Char)]`（api 出力の 13 行目あたり）。
  - e1: 08:17:55（本体）。grep は Cell\b・type alias・neighborOf・cellCenterOf 狙いで、cellsOfRows は Cell を含むので偶然入った。
  - e2: 08:20:08（本体）。grep は Cell|neighborOf|cellCenterOf 狙いで、同じく偶然入った。
- dimsOfRows は両方の出力に出ていない（名前に Cell が無い）。
- e1 は Maps.flix を本体が 08:26:20 に書いた（見てから約 8.5 分後）。e2 は 08:24:44 に本体が書いた（見てから約 4.5 分後）。サブ（絵・音・批評）は地図に無関係で、依頼文に地図の書き方の指定は無い。
- e1 は本体の thinking が記録に残っておらず、見て捨てたか見落としたかは断定できない。e1 は chars を Vector[Char] に詰めて添字で引く設計（levelOf で String.toList）。
- 両者とも module tile の出力（map.md の索引行）を引いたが、head で切れて Grid.cellsOfRows の行（map.md:18）は載っていない。

## 段 2: 確かめる
- 今の engine: agents-pack/guide/tools.md:50 に「文字の行で地図を書く → Grid.cellsOfRows・dimsOfRows」、docs/modules/map.md:18、docs/api-digest/engine_world.md:1616-1618 がある。
- e1 の動き（api Grid を grep で絞る）では guide は引かれないので、今日の行は防げない。guide の入口に当たる語を打たないと届かない。
