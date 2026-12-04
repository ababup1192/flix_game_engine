# tailcall-lint 引き継ぎメモ（段 1 の終わり）

## 作った物
- `go/internal/tailcallloop/`（scan.go・tailcallloop.go・テスト）と `go/cmd_tailcall_loop.go`（`fge-go tailcall-loop`）
- `bin/lint-rules/tailcall-loop.json`（loopCalls・cheapCalls・exempt・scope）
- precommit.json・Makefile へは未配線（段 2）。使い方: `--all --summary`（数）・`--all --list`（除外を無視した全件）・ファイルを名指し

## 検査の形
- lambda: loopCalls へ渡したラムダの末尾（if・match の枝・ブロックの最後）が、自分でない def の呼び出し
- callee: そのラムダが直に呼ぶ同じファイルの def の末尾が、呼び出し
- 追加: 自分自身を末尾で呼ぶ def（再帰のループ）が呼ぶ同じファイルの def の末尾も見る（loop は `recursion(<def>)` と出る）
- 大文字始まりの名前（コンストラクタ）・cheapCalls・keywords は呼び出しに数えない

## 当たりの数（除外なし・--all・lambda / callee）
engine 188/234・engine_tools 160/80・engine_world 345/253・render_gl 268/192・
game-starter 25/7・hd2d-starter 81/44・retro3d-horror-starter 84/41・rpg-starter 162/66・sound-novel-starter 115/73・tidepool-starter 85/34（合計 約 2,540 行）

## §13 の前例を当てられるか（直す前の版を git で出して `fge-go tailcall-loop --list <file>`）
- `SpatialGrid.cellIndexOf`（57291f902^）: 当たる（`recursion(countCells)` 経由の callee）
- `RenderFrame.emitMerged`: emitMerged 自身が再帰のループとして、呼ぶ def 群（emitSprite・emitPoly など）が当たる。emitOne を切り出す前の「1 個ぶん」の形そのものは def 名で照合していない
- `Field.instancesAt`（b6e8a121b^）: 当たる（lambda → movedInstance と callee 4 件）
- `Material.splitByMaterial`: **当たらない**。ラムダの末尾が record で、末尾呼び出しが原因ではない（§13 の 3 行目＝原因不明の形）。この lint の範囲外

## 誤検出の傾向（段 2 で決めること）
1. 末尾が標準ライブラリの小さな関数: `Option.map`・`Option.getWithDefault`・`List.map`・`Array.put`(82)・`Float64.max`・`Map.insert`・`Set.memberOf`・`Vec2.add` など。
   Flix がインライン展開するか未確認なので cheapCalls へ入れる前に実測が要る。cheapCalls の中身（Array.get 等）は「見込み・未確認」と書いた
2. 小さな列（数個〜数十個）しか回らない所。例: `TextLayout.lineCount` の `List.map(... snd)`。型・個数は見ないので全部拾う
3. Java の呼び出し（`gl.scissor`・`gl.uniform1i` など）。Java メソッドは Flix の末尾呼び出しの Thunk にならない可能性が高く、除外候補（未確認）
4. 呼び出しの結果を使った式（`f(x) + 1`）や tuple は拾わない（これは意図どおり）

## 段 2 への申し送り
- 全件 2,540 行は多すぎて precommit の強制には向かない。まず「コミット時は + 行だけ」にし、`--all` は --warn で出すのが現実的
- 絞る案: (a) 標準ライブラリ・Java の呼び出し（`Mod.f`・`gl.f` 形）を既定で外し、同じファイルか自作 mod の def への呼び出しだけにする (b) 1 コマに 1 万個超回るループだけ exempt でなく opt-in（`@PerFrame` のような印は engine 拡張になるので相談）
- ファイルをまたぐ呼び出し（ループが A.flix・呼ばれる def が B.flix。cellIndexOf をゲームのループが呼んだ形）は見ていない。索引（refactor）を使えば引けるが、字の検査のままでは無理
- 実際の効きは `-XX:+PrintCompilation` の `bin/fge osr-skipped` が真実。この lint は候補を出すだけ
