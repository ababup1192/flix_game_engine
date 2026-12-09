# M1 実装レビュー（読むだけ。go test は 5 パッケージ緑・.flix は読んでいない）
必ず直す:
1. HEAD の無い新しいリポジトリ: `git diff HEAD` が失敗する（実測）。diffadded/diffadded.go:Lines と precommit/early.go:changedFiles。quadratic・view-perf が err → early.go の runLint の err が「stop 1 件」（hint に git のエラー文）として出る。空の木（4b825dc…）へ落とすか、base が引けない時は diff を飛ばして追跡外だけ見る。テストも足す。
2. view-perf の JVM: cmd_viewperf.go:16 の viewperf.Refresh が init で常に入るので、early の in-process 実行でも viewperf.go:ensureSpans（583）が索引を作り直しうる（数秒）。maxSec 8 で timeout の文が出て、EarlyShownSig は済みなので再走もしない。early では Refresh を使わず古い索引のまま読むか、古ければ view-perf だけ飛ばす（Options か引数で渡す）。
3. Touched の混入: checknudge.go の trackTouched Bash 分岐。Last が nil の最初の Bash は ref=Base（セッション開始）との差を全部「自分が触った」にする。並行の担当・人の変更を拾う。SessionStart --start で Last=Base を入れる（または Last nil の時は足さずに Last だけ入れる）。Bash 中に他者が書いた分は原理的に混ざる（報告に残す）。
直すとよい:
- 緑の [check] 行 + early は最大 15 行になる（checkearly.go の MaxLines は early 単体）。上限を「全部の道で 14」とするなら green 行を数に入れる。
- 実物 `precommit --early --json` を通す hooks 側の結合テストが無い（nudgeEarlyCmd を fake に差し替えている）。JSON の形が変わると黙って gate-error（出力 0）になる。early.go の JSON を hooks のテストで 1 回読ませる。
- relOf が quadratic と viewperf に同じ物で 2 つ。pxlib か diffadded へ。quadratic.diffHits と viewperf の only 絞りも重複。
- Touched が増え続け state を毎 hook 書く（変わった時だけ書く作りは済み）。上限か、commit 後に掃除。
- 名前: runEarly が hooks と precommit に同名（別物）。hooks 側は composeEarly などへ。`earlyOthers` は `countOthers` 寄り。他は表に合う。コメントは WhyNot 中心で良好（early.go 冒頭は OK）。
4 の 5 つへの推奨:
 ① flix-reserved を足す: 賛成（Go で速く、既定 id の計画どおり）。
 ② steps を流さない: 賛成（M2 で測ってから）。ただし JVM を呼ぶ道が view-perf に残るのが矛盾なので上の 2 を直す。
 ③ Touched が .flix だけ: 賛成（doc-refs は .md の変更も見るので、.md を担当が触っても出ない穴は報告に 1 行残す。M1 では許容）。
 ④ view-perf の JVM: 上の 2 のとおり直す（early では JVM を起こさない）。
 ⑤ doc-refs の出力を実物で確かめていない: 必ず 1 回確かめる。earlyStopsOf は siteLine（path:行）が前提で、doc-refs の出力が別形式だと count=1・hint=見出しに崩れる。実物の出力で early_test に 1 件足す。
抜けているテスト: HEAD 無し・rename・消したファイル（touchedFiles が isFile で飛ばすが未テスト）・view-perf の Refresh 抑止・green 行込みの行数上限。
