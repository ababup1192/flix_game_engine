# check-gate-early レビュー 2（読むだけ）

点数: **80 / 100**（review1 の 66 から上げた。必ず直す点 1・4・5 は直った。2・3 は方向は正しいが、計画に書いた材料では作れない所が残る）

## 段 1 で読んだ物
- 直った計画と notes の末尾。go/internal/checkfp/record.go（Record の欄と WriteRecord の呼び手）・go/internal/hooks/flixtouch.go（touched の印の中身）・
  templates/game-starter/bin/lint-rules/（hooks.json・precommit.json の置き方）。.flix は読んでいない。.flix への grep は 0 回。

## review1 の必ず直す点は直ったか
1. `--diff-base HEAD`: **直った**。HEAD との差と追跡外のファイルの扱いも、門の `--cached` を変えないことも書けている。`precommit --files` の同じ穴を別件にした点も良い。
2. 手で打った check が緑の時: **道は入ったが、印の置き場が穴**（下の A）。
3. 触った .flix への絞り込み: **材料が足りない**（下の B）。
4. 9 回の内訳: **直った**。1a の表は具体的で、見込みを −60〜90 秒に下げたのも筋が通っている。
5. project.json に precommit が無い時は何も流さない: **直った**。engine の根で切る: **書き方が効かない**（下の C）。

## 残りの必ず直す点
A. **earlyShown を共有の check の記録（checkfp.Record）に置くと、並行の担当で取り合いになる**。記録は根ごとに 1 つで、手の check・nudge の check・Stop（hook-flix-work）の 3 か所が書く。
   担当 A が手で check を打って緑にしても、先に hook が来た担当 B が early を見て `true` にすれば、A には一度も出ない。
   Stop の check が記録を書き直すと `false` に戻り、作業していない担当にまで出る。
   → 印は担当ごとの状態 `state-<担当>.json`（nudgeAgent）に `earlyShownSig` として置く。「記録が緑で、記録の Sig が自分の earlyShownSig と違う」時だけ出す。
   こうすると Record の形を変えずに済み、印がいつまで効くかも「記録の Sig が変わるまで」と決まる。テスト ⑤ は 2 担当の形にする。
B. **touched の印からは「触った .flix」が取れない**。印はパッケージごとの空のファイル（touched-<session>）で、どのファイルを触ったかは持っていない（flixtouch.go）。
   nudge の Base との差も「担当が始まってから変わった物」なので、他の担当の変更が入る。どちらを使っても、他人の変更は自分の件から外れない。
   さらにベンチの担当は 58k 字を Bash の heredoc・python で書いている。EditedPaths は Bash の書き込みを拾わないので、Write・Edit だけで数えると肝心のファイルが漏れる。
   → 担当ごとの状態（nudgeAgent）に `Touched []string` を足す。各 hook で Write・Edit の EditedPaths に加え、Bash の後は「前の hook からの fingerprint の差」を自分の物として足す（同じ時間に他人が書いた物が混ざるのは許し、テストに書いておく）。
   計画の「touched の印と Base の差」の文は、どちらも並行の担当を分けられないので消す。
C. **engine の根で切る既定を hooks.json に置くと、ゲームにも効く**。templates/game-starter/bin/lint-rules/hooks.json と precommit.json は engine の物への symlink で、中身は同じファイル。
   engine 側を `early.enabled: false` にすれば、雛形から作ったゲームも切れる。
   → 根の種類をコードで見分ける（例: 根に engine/src/ がある＝engine。status が既に根の種類を見分けているならそれを使う）。hooks.json は `early.enabled`（全体の入り切り）だけにする。テスト ⑥ は「engine は切れ、雛形の写しは出る」の 2 本にする。

## 直すとよい点
- 1a の表を見ると、回 3〜5 の再走と未修正は「出た件を読み切らずにまた commit した」のが原因で、early でも同じ読み方をすれば同じことが起きる。14 行の畳みで「直し方 1 行」を必ず付けることが効き目の中心。指標 ⑤（出た後に直した割合）を必ず取る。
- M2 の JVM（rules.flix の自傷を見る分）は 1a で効くのが 1 回だけ。M1 の測りを見てから決める、と段階の文に書く。
- earlyShownSig の比べには、触った .flix の集合も入れる（同じ記録でも、触った物が増えたら出し直す）。

## この投資に見合うか・案 C との比べ（推奨）
- 案 C（ベンチの AGENTS に「commit 不要／するなら最後に 1 回」と書く）は、手間ほぼ 0 で 1a の 7 回の大半と 26 応答を消しうる。ベンチの数だけを目的にするなら C が先。
- ただし C は門の件を消すのではなく、見ずに終わらせるだけ。作った人が後で commit すると同じ 7 種で止まる。early はゲームを作る人の実際の作業でも効くので、目的が違う。
- 推奨: **① 先に C で測る（engine の拡張なし）**。**② early は M1 だけを入れる**: `--diff-base`（`precommit --files` の穴も塞がるので単独でも値打ちがある）、Go の検査、担当ごとの印（A・B）、engine の見分け（C）。
  **③ JVM（M2）以降は、M1 を入れたベンチで ⑤ の割合と止まった commit の回数を見てから決める**。M1 は Go だけで 1 回 1 秒未満なので、見込みが外れても失う物は少ない。
