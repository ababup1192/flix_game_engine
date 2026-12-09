# check-gate-early レビュー 1（読むだけ）

点数: **66 / 100**（方向は良い。入口を 1 本にして判定を二重に書かない形も良い。ただし 7 種のうち 2 種は計画の作りのままでは何も拾わず、もう 1 つの大きな道で early が一度も出ない）

## 段 1 で読んだ・測った物
- go/internal/hooks/checknudge.go（全部）・go/internal/precommit/{precommit,project,report,rules}.go・go/cmd_precommit.go の lints 表・
  go/internal/{quadratic,viewperf,valuediscard,docrefs,forbid} の Run と差分の読み方・go/internal/launcher/flixlint.go・
  bin/lint-rules/precommit.json（templates/game-starter の物と同じ中身）・hooks.json の checkNudge・plans/bench-td-time.notes.md の門の節。
- 測り: `bin/fge quadratic --all`（engine 全体・最悪の場合）0.54 秒。Go の 5 種は名指しで流しても 1 秒を大きく割る。速さの予算は Go については本当。
- .flix は読んでいない（Go と JSON だけ）。.flix へ grep は 0 回。

## 必ず直す点
1. **quadratic と view-perf は「変えた .flix」を渡しても計画どおりに動かない**。どちらも pass none の時は `git diff --cached -U0`（ステージした足した行）だけを見る
   （quadratic.go の stagedHits・viewperf.go の addedLines）。early はステージしないので **0 件で必ず緑**になる。
   名指し（`quadratic a.flix`・`view-perf <パッケージ>`）にするとファイル全体を見るので、雛形から写した古い行まで出て門と判定がずれる。
   → 両方に「比べる相手」の口を足す（例 `--diff-base HEAD`: `git diff HEAD -U0` ＋ 追跡外の .flix は全行を足した行とする）。precommit の `--early` はこれを渡す。
   表の「全体を流し、出力を変えた行へ絞る」は誤りなので書き直す。notes の 0.02s も、ステージが空のまま測った値の可能性が高い（測り直す）。
   ついでに、今ある `precommit --files` も同じ理由でこの 2 本をスキップしている（別件として notes に残す）。
2. **手で打った `bin/fge check` が緑の時に early が出ない**。nudge は「最後の check の記録との差」で動くので、担当が自分で check を打って緑にすると差 0 で hook は流れない。
   ベンチの担当は check を自分でも打っており、「直した → check → commit」の道では early は一度も出ず、門で止まる回数は変わらない。
   → early の結果を `bin/fge check` の緑の出力（launcher.Check の後ろ）にも 1 塊で足す、か、check の緑の記録に「early をまだ見せていない」印を残して次の hook で出す。どちらか 1 つを M1 に入れる。
3. **「commit の門が見るのと同じ範囲」は誤り**。門はステージした物だけ、early は `git diff HEAD` ＋ 追跡外 = 作業ツリー全部。並行の担当・人が汚したファイルまで自分の件として出る。
   → 範囲は「この担当が触った .flix」（nudge が持っている担当ごとの Base との差）を先に、残りは件数 1 行に畳む。少なくとも計画の文を直し、テストに「他人の変更は出さない／畳む」を足す。
4. **9 回の内訳が無いまま −2.0 分を見込んでいる**。門は今でも止めた検査を全部 1 回で並べる（gate は 1 本落ちても残りを流す）。それでも 9 回かかったのは
   「直した所から次の件が出る」（pub を消す → 別の pub-no-caller・テストを直す → test-calc）往復の可能性が高く、early へ移しても往復の数は同じで、変わるのは commit 1 回の手間（51 秒/9 回）だけかもしれない。
   → ベンチのログから 9 回それぞれの「止めた検査・前回にも出ていたか」を表にして、early で減る回数を先に数える（読むだけで出せる）。目標 9→≤2 はその表から立て直す。
5. **project.json に precommit が無い時の道を書く**。runLocal は無ければ Makefile の precommit-local を make で流す。early は make を起こしてはいけない（JVM・make の同時 1 人の決まり）。
   「early は project.json の precommit だけを見て、無ければ何も流さない」を計画に明記し、テストにする。
6. **engine 自身で動くかを決める**。engine の根にも flix.toml があり checkNudge は有効なので、engine を直す担当にも early が出る（engine の precommit.json の forbid・doc-refs が engine の .flix 全部の差に対して走る）。
   hooks.json の `early.enabled` を根ごとに持たせ、engine では既定で切るか、出す理由を書く。

## 直すとよい点
- **doc-refs を .flix だけに絞らない**。ベンチの「doc に呼び手を書いた」は .md 側の可能性がある。各検査の `when`（precommit.json）を変えた全ファイルに当てれば、.md も同じ規則で拾え、ゲームが足した検査も自動で当たる（汎用性の 7 節とも合う）。
- **pub-no-caller は early に入れない（M1〜M3）か、件数が減った時だけ 1 行**。作りかけは 20 件超が普通で、件数が変わるたびに sig が変わり毎回出る。「前と同じなら 1 行・減った時だけ残り」の抑止は、増えた時（作りかけの普通の状態）に毎回出てしまう。
  出すなら「pub-no-caller N 件（commit の時に止まる）」の 1 行だけ。test-calc が呼ぶ側にある時に pub-no-caller を先に出す順の決まりは、判定の材料が無い（flixlint の出力に呼び手の情報が無い）ので外す。
- **新しい整形を precommit に書かない**。`precommit --json` が既に止めた検査の配列を出す（report.go の jsonStops・findingsOf・ruleCountsLine）。hook は `precommit --early --json` を受けて hooks 側で 14 行に畳めば、precommit は判定だけ・hook は見せ方だけに分かれる。
- **配る道**: ゲームは自分の bin/lint-rules/precommit.json の写しを読む。`early` 欄が無い古いゲームでは early が何も流さず黙る。欄が無い時の既定（コードに持つ id の一覧）か、engine-upgrade で写しが更新されることを書く。
- **時間の 1 回の上限**: early の Go と JVM は check と別の時計にする（runSyncCheck を 2 回）。check が 15 秒かかった時に early の JVM を起こさない条件（残りが early.maxSec 未満なら JVM を飛ばし Go だけ）を書く。
- **M4 の省略の鍵**: 「検査 id ＋ .flix の中身のハッシュ」では lint/rules.flix・flixlint の版・engine の版の変更を見落とす。checkfp.Sig（flix の版まで入る）を土台にして、rules.flix と flixlint の版を足す。
- **比べる相手の案（参考）**: notes にある通りお題は commit を求めていない。ベンチの担当向け AGENTS に「commit はしなくてよい／するなら最後に 1 回」を書くだけで 200 秒の大半が消える可能性がある。early と並べて、効き目の比べに入れる（engine の拡張なしで済む）。

## 迷った点 3 つへの推奨
1. 赤い時に Go の検査を出すか → **出さない（計画どおり）**。根の表示が先。Go の件は緑になった次の回で出れば十分。
2. JVM を check と並べるか → **並べない（計画どおり）**。CPU を奪い合うのと、check が赤なら JVM は無駄。加えて「check が緑・`lint/rules.flix` があり・test/ か src/ の pub を変えた時だけ JVM」にすると回数が減る。
3. pub-no-caller を入れるか → **M1〜M3 は 1 行の件数だけ**（上記）。中身は commit の門で見せる。作りかけの誤報を毎回 5 行出すと、応答が増えて目的と逆になる。

## テストと測り
- テストの置き方（nudgeEarlyCmd の差し替え・JVM を流さない）は妥当。足す: ①ステージが空で作業ツリーにだけある quadratic・view-perf の当たりを early が拾う ②追跡外の .flix ③他の担当の変更を自分の件にしない ④project.json に precommit が無い時に make を起こさない ⑤手の check が緑の時の道（必ず直す点 2）。
- ベンチの指標 ①〜④は良い。足す: ⑤early が出た回数と、そのうち出た後に担当が直した件の割合（出しても読まれない物を見分ける）⑥pub-no-caller の 1 行が出た回数。
- 前の値は 1 回の走りだけなので、前後の比べは同じお題で前も 2 回にそろえる（ゆらぎの幅を知るため）。
