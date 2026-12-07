# api-lookup レビュー 3（第 3 版）

点: **88 / 100**（レビュー 2 の 5 点はどれも直った。残りは本文の中の書き残しの食い違いだけで、実装の担当が迷わないように 3 か所をそろえれば 90）

## 1. レビュー 2 の指摘の反映

| 指摘 | 第 3 版 | 判定 |
|---|---|---|
| hooks → doclookup の循環 | digest の読み手を `go/internal/apidigest`（標準ライブラリだけ）へ移し、doclookup と hooks が使う。hooks は doclookup を import しない | 直った。`apidigest` が葉なので循環しない。check-watch 側のメモへの 1 行もある |
| 歯止め超え・記録が読めない時の何もせず通る | 持ち主を「この呼びで止める・印のある Mod」だけに絞り、それ以外は今までの止めへ返す。テストに 7 個目の Mod の cat・記録が読めない時の cat を足した | 直った |
| read guard への projectDir | `RunReadGuard(errOut, root, projectDir, fallback, in)`・`cmd_hooks.go` は 2 か所・両方が同じ `engineOwner` を呼ぶ | 直った |
| 段 0 の一言 | 確かめられても deny で実装し、弱めるのは測り 3 の後 | 直った |
| engine の settings の Read | 足さない・配りの検査の対象から外す | 直った |

## 2. 実装の前にそろえる所（書き残し）

1. **read guard の `continue` の範囲が 2 か所で違う**。§4 の表は「印のある Mod の 2 回目でも、Bash で全部を画面へ出す形（`BroadReadTargets`・`WholeCatTargets`）は read guard が止める」。すぐ下の `RunReadGuard` の箇条は「同じ `engineOwner` に入る物を `continue`（Read の file_path・cat など）」で、cat も外すように読める。
   → 箇条を「この呼びで api-first が止める時は全部 `continue`。印のある Mod の 2 回目は Read だけ `continue`（Bash の形は今まで通り）」に直す。`ownerVerdict` に「止める」「印あり」の 2 つを持たせる、と書くと実装がそのまま決まる。
2. **sed の 2 回目**: テスト（§4「印のある Mod の 2 回目」）は「`sed -n` は通る」、表は「長い `sed -n` の範囲は read guard が止める」。`maxRangeLines`（150 行）以下の sed は通り、それより長い範囲は止まる、とテストの行に書き分ける。
3. **名前の残り**: §2 の頭は `go/internal/doclookup/names.go` の `digestEntries` を直すと書き、すぐ下で `apidigest` へ移す。§4 の判定の 4 は `doclookup.FileMods` のまま。`apidigest.Entries`・`apidigest.FileMods` にそろえる（「移してから直す」の順でよい）。

## 3. 気になるが点を引かない所

- 止める回は、read guard と search-first が別のプロセスで並んで走り、どちらも記録に印がまだ無い状態で `engineOwner` を呼ぶ。両方が「この呼びで止める」と同じに判定するので食い違わない。同じ関数を呼ぶ決まりで足りる。
- 印のある Mod の Read の丸読み（2,000 行まで）を通す件は、測り（印の後の丸読みの行数）に入っていて、戻し方も書いてある。
- `additionalContext` が PreToolUse で使えるかは、私にはまだ確かでない（段 0 の確認に任せる）。

## 4. check-watch との重なり

第 2 版から変わらず穴は無い。`cmd_hooks.go` が 2 か所になったことも、check-watch.md の表に合わせて直した、と notes にある。
