# starter-trim 引き継ぎメモ
## 調べ（段 1）
- 9 手は 1 回目の calls.txt #23-24・#30-33・#71・#73。#32・#33 は見本でなく担当の World の形が変わった直し。
- 依存は templates/game-starter の src・test・project.json を読んで確認（refactor の索引が無く --cached は作りに行かないため cat で読んだ）。
- 外部の参照: docs/modules/input.md が KeysDoc.flix を実例に挙げる。go/exportweb_touch.go の keysDoc は project.json の web 欄で、テンプレートの KeysDoc とは別。
## 比べ（段 2）
- scaffold は AGENTS.local.md を書き換える口を既に持つ（WithStyleNote）。案内の追加先はここの近く。
- bin/with-sample-tests に「テンプレートだけの見本テストを貼る」仕組みがあるが、ゲームへ写る test/ には効かないので今回は使わない。
## 計画（段 3）
- 推奨は a+。人の決め 3 つは plans/starter-trim.md §5。
