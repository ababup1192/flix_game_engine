# engine-bench (flix RPG) 止血の調べ

## 段1 調べる（2026-12-07）
- 03:50→04:29 = 39 分・Bash 192・Write 7・Read 6。書いた物の量が支配的（コード書き 03:58→04:10 の 12 分が最大）。
- 箱の手数: コンパイル往復 ~20・API 引き ~36（engine へ cd して grep/sed）・フロー ~20・絵 ~20・音 ~21（採用の迷い 9 含む）・precommit/lint 往復 ~16・雛形把握 ~14。
## 段2 確かめる
- 予約語（def/from/run）: lint は precommit のみ。check の落ち方（E6629 91 件）に hint 無し・compile-fix skill を一度も開かず。
- atelier→assets: 直書きが hook で止まり、採用口 `adopt` を探し回った（check.md は「人の判断」と書くだけで口を示さない）。
- bin/fge refactor search JsonCodec が空振り → find+grep（索引が mod 名で当たらない）。
- 絵: PIL/magick 無し → 手書き montage.py。AGENTS.local.md の画風は書いたが style-interview・批評役は使わず。
