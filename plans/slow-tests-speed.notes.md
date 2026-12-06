# 遅いテストの高速化 引き継ぎメモ

- 段 1（測る・前の数）: make test-render_gl 44 s（flix 実行 27.9 s）・test-engine 11 s。対象 5 本は 8.4 / 4.3 / 3.7 / 3.1 / 1.8 s。
- 分かったこと: flix test は 1 本ずつ流す（合計 = 実行時間）。時間の大半は字の組み立て（ES 版 4313 本・86 MB で 6.7 s・Library 3.6 s・Dump 3.5 s）で、正規表現の走査・handlesOf は軽い。
- 直し方: 組み立てを RenderGlTestCorpus.parMap（LwjglLoad の pool）で並列にする。確かめる中身は変えない。
- 段 2 済: 後の数 make test-render_gl 30 s（flix 実行 14.2 s）・対象は ES 2.6 s・Library 0.86 s・Dump 0.80 s・Dawn 1.7 s・test-engine 9 s（実行 3.3 s・testPenetrationBits 0.49 s）。engine の層は pool が見えないので region + spawn の parMapEach を TestFrameAllocBits に置いた。
- 段 3: shader-dump の前後 diff と precommit を確かめる。
