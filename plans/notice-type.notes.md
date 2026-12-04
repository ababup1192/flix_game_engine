
## ① 3 つの直し（notice-fix1）
- 赤: testSurfaceNoticesWarnThroughAPureTypedWarnOnce（面 1 枚＋同じ z の箱・Param 未渡し・World 読み）を純粋な型の warn で流すと 3 件の想定が 0 件（3 つとも黙っていた。件数は合計でしか見ていない）。
- 直し: Paint.notedAll(note, lines, value)（1 行ずつ match で受けて value を返す再帰）に noteSurfaceZ・noteMissingParams・noteWorld3dOnSurface・群れ（slowGroupLine）を寄せた。warnedSlowGroups は廃止。
- テスト: make test-engine_world 2106 本緑（直す前は 2105 緑 + 赤 1）。make check OK。
