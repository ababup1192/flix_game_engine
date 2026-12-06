# テストを速くする（code-audit.perf.md C 表の 2・3）引き継ぎメモ

## 段 1: 測り直し（2026-12-07・make test-render_gl / test-engine）
12-06 の数は古かった。`RenderGlTestCorpus`（parMap と memo）が入った後で、4 本は次まで下がっている。

| テスト | 12-06 | 今 |
|---|---|---|
| Render3d.TestGlslEsKeywords.testNoShaderUsesWordsReservedInGlslEs300 | 8.3 s | 2.2〜2.7 s |
| TestWgslDawn.testEveryGeneratedWgslCompilesOnDawn | 3.0 s | 2.3 s |
| Render3d.TestShaderLibrary.testMaterialPartInTemplateEqualsDirectPrint | 4.1 s | 1.3 s |
| TestShaderDump.testEveryGlslUniformIsInTheHandleTable | 3.7 s | 1.0 s |

- 4 本の合計 19.1 s → 約 7.3 s。render_gl の `flix test` の実行は 14.6〜17.9 s（12-06 は 27.2 s）。件数 1276。
- engine: `TestFrameAllocBits.testPenetrationBits` は 0.53 s（1.7 s は最初の 1 本の暖機）。engine の実行は 3.0 s・1749 本。

## 段 2: 試して捨てた案
- TestGlslEsKeywords の舐めを「版どうしで同じ行は 1 回だけ」にしてみた（行は語を跨がないので検出は同じ）。
  遅くなった（2.2 s → 3.2 s）。字の約 86 MB の正規表現の走査は支配的でなく、時間は字を組む側。
- ES の字の集まり（`sources`）は Dump・Wgsl の集まりと中身が違う（材質の stub・組の範囲）。
  共有すると舐める版が減るので共有しない。組む側は parMap で CPU 数まで並列済み。
- 結論: テスト側でこれ以上削れる所は小さい。残りは字を組む src 側（対象外）。
