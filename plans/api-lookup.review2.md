# api-lookup レビュー 2（第 2 版）

点: **80 / 100**（レビュー 1 の指摘はほぼ全部入った。ただ、今のまま実装に入るとコンパイルが通らない所が 1 つと、今まで止めていた物が何もせず通るになる所が 1 つある。この 2 つを直せば 88〜90）

確かめた物: `go/cmd_hooks.go`・`go list -deps ./internal/doclookup`（読むだけ。テスト・make は流していない）・`internal/stageengine/seed.go`・`plans/check-watch.md` §4。

## 1. レビュー 1 の指摘の反映

| 指摘 | 第 2 版 |
|---|---|
| cwd で engine の人を決める穴 | 直った（`CLAUDE_PROJECT_DIR` が `docs/api-digest/` を持つか。`c.root` を使わない訳も正しい — `GameRoot` は payload のパスからも根を探す） |
| 1 回の読みで 3 回止まる | 直った（`engineOwner` を持ち主にした）。ただし下の 2-2・2-3 |
| read guard の二重を今決める | 決めた（`continue`）。ただし下の 2-2・2-3 |
| 字数の上限 | 直った（3,000 字・3 段の畳み・複数 Mod は字数を割る） |
| 末尾の一致 | 直った（完全一致） |
| 歯止めの数の食い違い・数え方 | 直った（異なる Mod の数・6・2 回入っても倍にならない） |
| `App.RemoteDebug` と `qualifiedRe` の順 | 直った（節の一致を先に見る・テストあり） |
| 原因 C の sed の記述・manifest・engine 自身の settings | 直った |
| 案 2 を末尾 1 行に | 直った |
| allow を使わない | 直った |

## 2. 残っている穴

### 2-1. `hooks` → `doclookup` の import は循環する（必ず直す）

計画 §2 の「逆向きの依存は無く、循環しない」は違う。`go list -deps ./internal/doclookup` に `internal/hooks` が入っている。
道は `doclookup`（`index.go`）→ `stageengine`（`seed.go` が `hooks.LoadRules` を呼ぶ）→ `hooks`。ここで `hooks` が `doclookup` を import すると、Go は import cycle で止まる。
→ 直し方の候補:
- **(勧める)** digest の読み手を小さな新しいパッケージ `go/internal/apidigest`（`digestEntries`・`digestSections`・`FileMods`・`APISection`。md を読むだけで、標準ライブラリしか import しない）へ移し、`doclookup` と `hooks` の両方がそれを import する。「digest の読み手を 1 つにする」という第 2 版の狙いとも合う。
- `hooks` が `bin/fge api` を子のプロセスで流す（`runRefactor` と同じ作り）。速さと Windows の起動の手間があるので 2 番目の案。
- 計画の「変える物」とテストの置き場（`names_test.go` の `digestEntries` のテスト）もそれに合わせて動かす。

### 2-2. 歯止めを超えた後・記録が読めない時に、大きい engine のファイルが止まらずに通る（直す）

今の read guard は、300 行を超える .flix の丸読みを、engine のファイルでも**毎回**止めている。第 2 版では「digest に節がある engine のファイル」は持ち主が api-first になり、read guard は無条件に `continue` する。すると:
- 異なる Mod が 6 個に達した後の 7 個目の Mod は、**一度も止められずに** `cat Scene3d.flix`（数千行）が通る。
- 記録が読めない時（`markInTranscript` の readable=false）も同じく全部通る。
- lineRead（`sed -n` の最初の 1 回）と、名前の grep の search-first（engine の根で `refactor usages` を流す。engine の根では実は引ける）も、同じ時に何も言わなくなる。

計画 7-3 は「印のある Mod の 2 回目」の何もせず通っか書いていない。
→ 持ち主の判定を「api-first が**この呼びで止める**か、この Mod を**もう止めた**（印がある）時だけ」に絞る。歯止め超え・記録が読めない・payload が壊れている時は持ち主なしにして、今まで通りの止め（lineRead・search-first・read guard）へ返す。テストに「7 個目の Mod の 300 行超の cat は read guard が止める」「記録が読めない時は read guard が止める」を足す。
7-3（印のある Mod の 2 回目も read guard を外す）は、Read の既定が 2,000 行なので量は大きくなりうる。少なくとも `cat`・`head -n 大` など Bash で画面へ全部出す形だけは read guard を残す、を勧める（Read の offset/limit の 2 回目は通す）。決めないなら測りの項目に「印の後の丸読みの行数」を足す。

### 2-3. read guard にも `projectDir` を渡す（書き漏れ）

§4 で `RunReadGuard` が同じ `engineOwner` を使うとあるのに、§5 の重なりの節では「`cmd_hooks.go` の変更は `cmdHookSearchFirst` が `projectDir` を渡す 1 か所だけ」とある。read guard は別の hook のプロセス（`cmdHookReadGuard`）なので、こちらにも `CLAUDE_PROJECT_DIR` を渡さないと、engine のセッションかどうかを決められない。`cmd_hooks.go` の変更は 2 か所と書き直す（check-watch の register の行とは隣り合わないので、重なりの判断は変わらない）。
また 2 つの hook は同じ呼びに並んで走る。両方が同じ `engineOwner`（記録を読む所まで含めて同じ関数）を呼ぶ、と書いておくと、片方だけ印を見て食い違うことを防げる。

### 2-4. 細かい所

- engine 自身の `.claude/settings.json` の matcher に `Read` を足すのは、engine のセッションのすべての Read で hook のプロセスが 1 本増えるだけで、api-first は何もしない。配りの検査をそろえるためだけなら、足さずに検査の側で engine の settings を外す方が安い。どちらでもよいが、増える分（Read ごとに数十 ms）を書いておく。
- 名前の grep が engine のファイルを名指す時、今は engine の根で `refactor usages` が流れ、呼び手まで返っていた。api の節（宣言だけ）に替わると呼び手の情報は消える。ゲームの担当には宣言で足りるはずなので構わないが、失う物として 1 行書く。
- `RunSearchFirst` のシグネチャが `(out, root, projectDir, fallback, in)` に変わるので、`searchfirst_test.go` の既存の呼びも全部直る、と書く（テストの担当が迷わない）。

## 3. 段 0（`additionalContext` の確認）

書き方は良い。「確かめられなければ deny のまま」が §4 の方針と §5 の段 0 の両方に書いてあり、確かめた結果をメモに残す、もある。
足すなら 1 点: 確かめられた場合も、**段 0 では方針を変えず deny で実装する**、と書く。`additionalContext` へ弱めるのは測り 3（止めた後に同じ読みを流した率が 5 割超）の後、と既に 7-2 と測り 3 にあるので、段 0 の結果で計画を作り直さないことを一言そろえれば、実装の担当が段 0 で止まらない。

## 4. check-watch との重なり

`plans/check-watch.md` §4 と順番がそろっている（api-lookup が先・check-watch の settings・`rules.go`・`cmd_hooks.go` の段は後）。`hooks.json`・`rules.go` が末尾の追加どうし・register を増やさない、も合っている。穴は 2 つだけ:
- 2-3 で `cmd_hooks.go` の変更が 2 か所になる（`cmdHookReadGuard` も）。check-watch の §4 の表の「api-lookup の触る所」もそれに合わせる。
- 2-1 で新しいパッケージ（`internal/apidigest`）を作るなら、check-watch の新しいパッケージ（`internal/checkwatch`）とは別なので重ならない。ただ check-watch の hook（`hooks/checkwatch.go`）が今後 `doclookup` を使いたくなっても、同じ循環に当たる、と check-watch 側のメモにも残す価値がある。

## 80 点から上げるには

2-1（循環を解く置き場を決める）・2-2（歯止め超えと記録が読めない時は今まで通りの止めへ返す）・2-3（read guard にも `projectDir`）を入れれば 88 前後。2-4 と段 0 の一言で 90。
