# budget-guide 引き継ぎメモ
- 段1: check の NG の文は renderbudget.go の Run に直書き。status は NG の「  」始まりの行を 3 行まで写すだけなので同じ文が出る（直し済み）。
- 起動の値: `fge run/debug/headless K=V` は launcher.headless が cmd.Env へ積む。fge headless Probe.probe FISH_N=5000 で System.getenv が 5000 を返すのを確認（Probe は消した）。
- 段2: 文を bin/lint-rules/check-render-budget.json の advice.check / advice.gate へ。Rules に AdviceCheck/AdviceGate。advice 欠落は規約エラー。
- 段3: agents-pack/guide/input-platform.md に行を足した。
