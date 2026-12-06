# 層テストを C1 のみで流す（layer-test-c1）

## 入れた所
- bin/flix: `test` の時だけ `FGE_TEST_C1=1` で `-XX:TieredStopAtLevel=1` を足す（既定は変えない）。
- Makefile の `PKG_TEST`: 層のフォルダが engine_tools・engine_world の時だけ `FGE_TEST_C1=1` を渡す。engine・render_gl・テンプレートは素通し。

## 測り（make 全体 / flix test の Elapsed。各 2 回・sync-layers 除く）
- engine_tools: 前 13・13 s（1.5）/ 後 11・11 s（1.4・1.6）
- engine_world: 前 19・19 s（3.4・3.5）/ 後 15・16 s（3.9・3.9）
- 緑: tools 438 passed・world 2162 passed・Failed 0（前後とも）。
- 効いている確認: test-engine_world 実行中の ps で flix.jar の JVM に TieredStopAtLevel=1 が付く。
- 他の層: PKG_TEST の case が engine_tools・engine_world 以外を通さないので付かない（engine・render_gl は流していない）。
- 前の測り（plans/layer-test-overhead.notes.md）の flix test 単体 6.6→4.3・12.1→9.2 と同じ向き。
