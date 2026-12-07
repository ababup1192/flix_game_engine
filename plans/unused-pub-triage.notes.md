# unused-pub-triage 引き継ぎ
- 段 1: 369 本を `Mod.名前`・use 取り込みの字で、templates・bench・engine_full/src/full・engine_web・go・docs・agents-pack・外のリポジトリ 15 本から grep（索引が java を起こすので使わず）。
- 段 2: 自動で U（外 55 本・計 118 本）、docs 言及 P、規則で D・?。T は 0。
- 結果: U 118 / P 75 / T 0 / D 116 / ? 60。表は plans/unused-pub-triage.md。
- 注意: D の A 塊（render2d ノード風 API）は型を使う物と混ざる。人の判断が要る。
