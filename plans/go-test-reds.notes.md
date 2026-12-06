# go テストの赤（結論）
- testselect 2 件: 期待が古い。tape-check は engine_web の gates（13a3e2fbe 2026-12-06）、game-starter-3d は packages の test: true（1e2644caf 同日）を足した時に期待を直し忘れ。実装（gates.json の配線）は意図どおり。
- precommit TestChecksRunInRulesOrder: enum-catch-all の検査が規約の並びに入った（642fff192）のにテストの並びが古い。
- apidigest TestRepoDigestIsUpToDate: .flix の変更に docs/api-digest が追いついていなかった。make api-digest で再生成（差は AtomicFile 節の消えと文言・件数のみ）。
