# 層のテストの重い所を直す 引き継ぎメモ（12-06・テストだけ変更）

## 直した（実時間の sleep を仮想の時計へ）
- render_gl/test/TestStaticRows.flix: `Thread.sleep` を `virtualClock` / `advanceMs` / `clockedCache` / `slowSteps` に替えた。
  `countingSteps` の pause 引数は無くし、遅い作り手は `slowSteps`（形 1 つごとに 4 ms 進める）。assert の中身は同じ。
  - testSlowEndlessRemakesStillWarn 0.681 → 0.007 s・testDeclaredNewValueShowsPreviousUntilBuilt 0.234 → 0.003 s・testEndlessRemakesBuildInOneFrame 0.090 → 0.002 s
- engine/test/TestLoadProgress.flix: 順に回す handler の harness の sleepMs / nowMs を仮想の時計（AtomicLong）に。
  - testPollingCheckCatchesAnInOrderHandler 0.309 → 0.000 s・testInOrderHandlerKeepsTheOrderRules 0.097 → 0.001 s
  - testFailureCheckCatchesAHandlerThatLeavesTheRestRunning（別スレッドの残りが眠り続けることを見る）は実時間のまま（元の 1/10 の時計）。
- 測り: test-render_gl 1,276 本 Elapsed 14.0 → 13.5 s（Failed 0）・test-engine 1,731 本 3.4 → 2.8 s（Failed 0）。

## 替えなかった
- TestLwjglLoad.testReportsWhileNothingFinishes（0.31 s）: 本物の handler が実時間 50 ms ごとに知らせるかを見る＝時間の経過そのもの。時計を偽にすると見たい事が消える。
  同じ理由で LwjglLoad の他の 2 本（各 0.03 s）も、並列の pool が実際に眠る事に依るので触っていない。

## 全版のシェーダーの字の共有（やめた）
- 試した: 材質の frag の「部品の所が空いた字」（materialFragmentTemplate）を RenderGlTestCorpus.memo で TestShaderDump と TestShaderLibrary で共有。
  結果は遅くなった（Dump の handle 表 0.91 → 1.40 s・MaterialPart 0.82 → 1.10 s）。memo の表（System.getProperties）の同期と、字を JVM 全体に保持する分が、省ける印字より重い。戻した。
- 重なりが小さい: TestGlslEsKeywords は solidGlsl の材質 × 全部の形（約 4,000 本）で、Dump の材質（part つき・glow つき）や MaterialPart（直に print した字との比較）と
  同じ字を組むのは default の変種の形の template だけ。ES 予約語 2.3 s は組み立てと走査の両方で、共有できる分がほぼ無い。
- 残る案: ES 予約語の 2.3 s は字を作る所（materialFragmentSource の AST 組み立て）が主。速くするなら src 側（AST の部品の使い回し）か、確かめる範囲を変える話になるので、このメモの範囲外。
- shader-dump の `diff -r`（変更前 before・後 after）は空。
