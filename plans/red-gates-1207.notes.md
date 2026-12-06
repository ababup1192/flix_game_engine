# 赤い検査を消す（2026-12-07）

- 1 agentdocs: game-starter は web/WebMain.flix を持つ（93c167a7f）ので目印 web が正。テストの期待を {"web"} へ。済み。
- 2 anim: flower.f の f0→f1 が 50%（上限 45%）。案 G = f1 を
  `["...A.","..AkA","...A.","...a.","..aa.","..a.."]` へ（根元だけ固定で上が 1 マス右へ傾く。測り 20%）。
  前後: debug/flower/{before,after}.sprite.json・{before,after}-main.png。main の描き出しで差 640 px / 576000 px。
  **未適用（画素の差が出るので人の了承待ち）**。上限・例外は触らない。
- 2b mk/game.mk:118 の `$$port）` を `$${port}）` へ（shellvars 系のテストは go/internal/headlessrun）。済み。
- 3 jargon: engine・go・plans の 10 行を直した。go/cmd_precommit.go:145（素通り）は別担当の領分で未着手。
  templates/rpg-starter（9 件）・tidepool-starter（1 件）は今触らない決まりで未着手。
