# S2-4 flow run の vocab 自動書き直し・guide の動詞の表

- ① 再現: 新しいゲームの flow に `saveload` を足して src を touch すると、`flow run` は古い vocab のまま JVM を立て、E2e.play で初めて落ちていた（check は run の前に走らない）。
- ② 実装: go/internal/flow/run.go の run に `refreshVocab`（無い・古い時だけ E2e.vocab → vocab.json の時刻を更新）と `checkBeforeRun`（check の FAIL だけで止める）。動詞の表は `bin/fge flow --help`、guide は test-flow.md・3d-walk.md から docs/flow.md の案内を外した。
- ③ 確認: 古い vocab で run が書き直して通る・2 回目は書き直さない・saveload の FAIL で JVM を立てずに止まる・`make check-docs-sync` 緑・go test ./internal/flow 緑。
