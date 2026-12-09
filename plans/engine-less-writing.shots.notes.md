# shots 表（6）メモ
- ①読む: Go が project.json の shots を読むのは cmd_launch.go の `render --list` と使い方表示だけ（JVM を起こさず出す）。Flix から名前を取るには JVM 起動が要るので project.json の shots は残す。
- ②③: 雛形 2 つの Shots.flix を `table()`（名前と World を組む関数の組の List）1 枚にし、names・sceneOf はそこから導く。test/TestShots.flix（名前の重複なし・title あり）を足した。
- ④: 両雛形 check OK・test 全緑（30 / 32）・render --all と reference check は 4 枚・5 枚とも一致（画素差なし）。
