# S1 を縮める小さな 3 つの打ち手の実装計画（計画だけ・未着手）

2026-12-07。材料: plans/spike-nudges.md（A・C）・plans/write-volume.md（打ち手 1）・記録（e1・e2・d2）。引き継ぎは plans/s1-small-three.notes.md。
触らない物: engine の .flix・agents-pack/AGENTS.core.md・layers.json・Mod の名前。機能は道具の出力（hook の返す文）から届ける。

| # | 打ち手 | 触る所 | 規模 | 見込み（時間 / cache read） |
|---|---|---|---|---|
| 1 | 雛形の丸読みを 1 回だけ止めて宣言の一覧を返す | Go（hooks）+ hooks.json | 小〜中（Go 150 行 + テスト） | −0〜0.5 分 / **−0〜4%**（従う率 0〜50%・全部従えば −6〜8%・再送なら +0.3% 程度の損） |
| 2 | 名前検索の誤爆を直す（知らせ・拒否） | Go（hooks）数十行 | 小 | −0.3〜0.5 分 / −0.2% |
| 3 | スターターのコメントを WhyNot だけにする | templates/game-starter・game-starter-3d の src | 小（コメントだけ） | −0.7 分 / −2〜3% |

3 つは**ファイルが重ならない**（1 = 新規 `starterread.go` と `searchfirst.go` の呼び 1 行・2 = `searchnudge.go` と `searchfirst.go`・3 = templates）。ただし 1 と 2 はどちらも `searchfirst.go` を触るので 1 人に持たせる（下の「順と分け方」）。**Codex には 1・2 とも届かない**（codex-hooks.json に search-first が無い）。ベンチは Claude だけで測る。

---

## 1. 最初の読み: 雛形の丸読みを 1 回だけ止める

### 分かっていること
- スパイクの最初の 20 秒に、書き直す予定の雛形を `cat` で並べて読んでいる（e1: Game・Main・World・Controls・Res の 5 本 13.9k 字と View・ZOrder・GameDoc の 3 本 14.1k 字・e2: 6 本 14.9k 字と `src/doc/*.flix src/dev/*.flix …` の glob）。
- 今の read guard は**ファイルごとに 300 行超**だけ止めるので、雛形（最大 View 219 行）の束は全部通る。search-first の sed の行読み（`lineReadReason`）は `sed -n` だけ。
- 読んだ後の担当は `refactor show` で必要な本体だけ引いている（e2）。先に宣言の一覧を見せれば、その形へ寄る見込み。

### 何を変えるか
- **新規 `go/internal/hooks/starterread.go`**（search-first の中の 1 関数。新しい hook の口・settings は足さない。既存ゲームの settings を直さずに届く）。
  - `starterReadReason(p Payload, cfg *StarterRead) string`: 止めない時は空。`RunSearchFirst` の `engineOwner` の後・`lineReadReason` の前で 1 行呼び、空でなければ `denyWith`。
  - 対象: Bash の `WholeCatTargets`＋`BroadReadTargets`（read guard と同じ拾い方）。cwd から相対を解き、`*` を含む引数は `filepath.Glob` で展開する（e2 の `src/doc/*.flix`）。
  - 止める条件（全部）:
    1. 展開後の `.flix` が `projectRootOf` の根の `src/`・`test/` の下の物で、**2 本以上かつ合計 150 行以上**（`starterRead.minFiles` / `minLines`）。
    2. 対象のファイルが**根の commit**（`git rev-list --max-parents=0 HEAD`＝`new-game` が作った雛形）に入っていて、そこから変わっていない（`git diff --quiet <根の commit> -- <ファイル>` が 0 で、`git status --porcelain -- <ファイル>` が空）。**commit の数は見ない**: ベンチの d2・e1・e2 は根の上にベンチの台の commit（AGENTS.md・SPEC.md・bin/fge-go）が 1 つ積まれて `rev-list --count` が 2 で、数で見ると一度も効かない（レビュー 1）。git が無い・読めない時は止めない。
    3. 記録に `[fge 骨組みの一覧]` がまだ無い（担当ごとに 1 回。`markInTranscript`・`agentTranscript`）。
  - 宣言の一覧は**索引を使わず**ファイルを行で走査して拾う（`mod X {` の名前・`pub def|def`・`pub enum`・`pub type alias`・`pub eff` の頭）。出す名前は `Mod.名前`（`show` へそのまま渡せる）。**宣言の直前に `///` があれば、その 1 行を名前に添える**（3 が入口だけ `///` を残すので、一覧は名前 + 入口の 1 行説明になる）。1 ファイル 14 名・全体 3,000 字で切る。
  - 同じ応答に並んだ cat（e1 は 2 本を並べる。印が記録に入る前に両方が来る）は**見分けない**: 並べた手は別の処理でほぼ同時に走り、「同じ応答の前の手」を知る確かな道が無い（印のファイルを置かない決まり）。**両方に一覧を返す**。両方を再送した時の損は +1 応答・一覧 2 つ（5k 字前後）で +0.3% 程度。
- **`bin/lint-rules/hooks.json` に `starterRead`**（`Rules` に欄を足す・`LoadGuardRules` の want は nil 許容）: `minFiles`・`minLines`・`maxNames`・`maxChars`・`message`。文は規約に置く（コードに書かない）。
- engine のリポ（engine を直す人）には何もしない（`projectDir` が `docs/api-digest` を持つなら黙る。api-first と同じ持ち主の決め）。

### 返す文の案（deny の理由）
```
[fge 骨組みの一覧] 新しいゲームの雛形（まだ git で未変更の src/・test/ の {n} 本・{lines} 行）を丸ごと読もうとしています。
書き直す前提なら全文は要りません。宣言の一覧:
  src/World.flix（162 行）: World.step · World.begin · World.Screen · …
  src/View.flix（219 行）: View.frame · View.hero · …
次の 1 手: 直す所の本文だけ bin/fge refactor show <Mod.名前>・使う所は usages <Mod.名前>・全体の流れは README.md の「1 フレームの流れ」「読む順」。
全文が本当に要るなら、同じ cat をもう一度流せば通ります（止めるのはこの担当の最初の 1 回だけ）。
```

### テスト（`starterread_test.go`・実例の再生）
- 土台: `templates/game-starter/src` を temp へ写して `git init` + 根の commit、**その上にベンチの台と同じ形の commit（SPEC.md・AGENTS.md だけを足す）を 1 つ積む**（`rev-list --count` が 2。ここが無いとテストは緑でも実物で効かない）。git が無い機械は `t.Skip`。
- 再生（実例どおりの command を Payload に入れる）: e1 の 5 本 cat → 止める・e1 の 3 本 cat → 止める（印を入れた記録では通す）・e2 の `cat src/View.flix src/doc/*.flix src/dev/*.flix`（glob）→ 止める・理由に `World.step` など `show` に渡せる名前が入る。
- 通す形（誤爆 0）: `cat src/World.flix` 1 本・`sed -n 40,219p src/View.flix`（lineRead の担当・この関数は空）・`cat src/*.flix | grep step`（パイプ）・`ls`・World.flix を 1 字書き換えた後の 5 本 cat（未変更でない）・**根の後の commit で World.flix を変えた形**（根から変わっているので通す）・engine の .flix（持ち主は api-first）・`cat SPEC.md AGENTS.local.md`（.flix でない）。
- 規約: hooks.json に `starterRead` が無い古いゲームでは何もしない 1 本。
- 手で 1 回: 2D・3D のテンプレートから `make new-game` し、**ベンチの台と同じ 2 commit の形にして**（new-game の直後でなく）、上の 2 つの cat を流して理由の字数（目安 2〜3k 字）と show の名前が通ることを見る（担当 1 人・java を回すのは 1 人）。

### 効きの見込み
- 時間: 止めた 1 手 + 再送がある（従わなければ +1 応答・数秒）。従えば最初の 3 分の読み応答が 2 本減る。S1 で −0〜0.5 分。主効果は時間でなく文脈。
- cache read: 雛形の丸読みは 28〜37k 字 ≈ 15〜19k トークン（日本語のコメントが多く 1.5〜2 字/トークン）。以後約 90 応答で読み直されるので 1.3〜1.7M ＝ S1 窓（16.7〜23.0M）の **6〜8%**。従う率は**根拠が無い**（近い記録の api-first は 4/4 が再送・search-first の本物 2/2 は「名前を 1 つ探す」手で、雛形を見たい手とは違う。雛形は書き方の手本でもあり、読まずに書くと S1 の赤が増える失敗もある）ので、**従う率 0〜50% → −0〜4%**で書く。e1 のように 2 本を同じ応答に並べて両方再送すると +1 応答・一覧 2 つ（5k 字前後）で **+0.3% 程度の損**。plans/spike-nudges.md の「−3M（−15%）」は 36k トークンを置いた値で、実際の字数からは大きすぎるので、この計画ではこの値を使う。
- 3 と重なる: 雛形のコメントが減れば、従わなかった時の丸読みも 2〜3 割軽い。

### 危険と戻し方
- 従わず再送するだけ（api-first の例: 4/4 が再送）: 損は 1 手。**外す判定を先に決める**: 次のスパイク 1 本で「止めた後に同じ cat を再送した」なら外す。止めの後に Read を並べる回り道（readtargets.go の WhyNot どおり、道を 1 本塞ぐと別の道が開く）も数える。S1 の最初の check の赤の件数が d2・e1・e2 より増えたら外す。
- 担当が必要な情報を読まずに後で戻る: 理由の文で show と README を指す。S1 の応答数が増えたら外す。
- 戻し方: hooks.json から `starterRead` を消せば止まる（Go は欄が無ければ何もしない）。
- 誤爆の穴: 担当が自分で書いた複数ファイルを cat した時（根から変わっているので通る）・雛形を直して commit した後（同じく変わっているので通る）。
- WhyNot（コードに書く）: 索引を使わない（開始 20 秒は索引がまだ間に合わず、待つと止めが空振りする）・Read の 1 本ずつは数えない（1 本は安い）・deny を additionalContext にしない（結果が文脈へ入った後では遅い）。

---

## 2. 名前検索の誤爆

### 原因（実例で確認済み）
1. 探す字が**ファイル名**（`X.flix`）なのに `nudgeQual`（`Mod.名前`）と取り違える。
2. 探す先を書かない grep（パイプの先＝標準入力を読む）でも、`flixTarget` へ渡す `seg` に**探す字自身の `.flix`** が入り「探す先が .flix」と見る。
- 11 件中 7 件は 1・2 の組（`bin/fge check 2>&1 | grep -A6 'Maps.flix'`・heredoc の末尾の check | grep 4 手・`… | grep -v View.flix | head`・`… | grep -v View.flix | grep -A3 -E 'Maps|Rng|Party'`）。拒否の誤爆（e1 17:23:47 の `grep -v 'View.flix\|World.flix'`）も同じ。
- 別の損: 複合コマンドの deny が書き込み（python heredoc・`sed -i`）ごと捨てる（e2 は 1,985 トークンを捨てた）。

### 何を変えるか
- **`searchnudge.go`**（知らせも拒否もここを通る）:
  - **直し ①** `nameLike`・`nameSearchOf`: 探す字の各候補（`|` で分けた）が `fileExt`（`.flix`・`.json`・`.md` など）で終わる物は名前と見ない（`strongName` が既にやっている形をそろえる）。`'View.flix\|World.flix'` は全部ファイル名で名前なし。
    - ①だけでは `-E 'Maps|Rng|Party'` や `grep -A8 'Battle|SaveData|PanelView|TitleView.flix'`（Battle などが名前の形のまま）は消えない。
  - **直し ②** `nameSearchOf`: `flixTarget` へ渡す字から**探す字（pat）を除く**（`strings.Replace(seg, pat, "", 1)`）。探す先の引数が無い非再帰の grep（標準入力）は、`--include`・`--glob` が `.flix` の時以外は対象にならない。`rg`・`git grep`・`grep -r`（今のフォルダを探す）は今のまま。
- **`searchfirst.go`**: 複合コマンドの扱い。名前検索の段に**書き込みの段が混ざる時は deny しない**。
  - 書き込みの見分け: heredoc（`<<`）・ファイルへのリダイレクト（`/dev/null`・`2>&1` を除く）・`sed -i`・`tee`・`cp`・`mv`・`rm`・`python*`・`node`・`perl`・`make`。**`BashWriteTargets` は AssetGuard の設定（BashInPlace・BashCopy）に依存し、空の設定では tee・cp を拾わない**ので、そのままは使わない。heredoc は `splitHeredocs` の結果で別に見る。上の語の一覧は規約（hooks.json）に置く。
  - 混ざる時の返し: `permissionDecision` は付けず、`hookSpecificOutput.additionalContext` に索引の答え（今の deny の理由と同じ文）を載せて通す。**実装の最初に小さな確かめを 1 回**: `claude -p` の scratch で PreToolUse の additionalContext が記録に残り担当へ届くか。**届かなければ、混ざる時は黙って通す**（PostToolUse の知らせは別に残る）。
  - 印 `[fge 索引の答え]` は additionalContext に入れる（記録に残れば「最初の 1 回」は使い切り、残らなければ次の純粋な grep で 1 回止まる。どちらでも害は無い）。
- `fge api` が同じ手に混ざる拒否（e1 17:25:25）は直さない: api-first の理由が同じ Mod の節を返していて、落ちた `fge api` と中身が重なる。

### テスト（実例を再生・誤爆 0・当たり維持）
- **`go/internal/hooks/testdata/spike_search_commands.json`**（新規）: 記録から取った 11 手の command（heredoc の本文は 2 行に縮めて構造は残す）と、拒否の 2 手に `{cmd, nudge: bool, firstDeny: bool}` を付ける。取り出しは scratchpad の s13/nudged.py。
  - 誤爆（nudge false・deny しない）。**各手にどちらの直しで消えるかを `fix: 1|2|both` で書く**（片方だけ入れた時の取りこぼしが見える）: e1 の Maps.flix 絞り込み（①②どちらでも）・e1 の Battle・SaveData・PanelView・TitleView の heredoc 末尾（名前の形のまま残る語もあるので**②**）・e2 の `grep -v View.flix | head`（①②どちらでも）・e2 の `-E 'Maps|Rng|Party'`（②）・拒否 e1 17:23:47（`'View.flix\|World.flix'` は①。書き込みも混ざるので deny 側の直しも）。
  - 当たり（nudge true を維持）: e1 `grep -n 'rule\|name' lint/rules.flix`・e1 `grep -n "emote\|isEmoting" src/MapView.flix src/View.flix`・d2 の `grep -rln "YarnRunner" --include=*.flix …`・d2 の `grep -n "pub def of" …/ZStack.flix`。
  - 拒否の確かめ: e2 17:18:24 の python heredoc ＋ 末尾 `grep -rn '#accent' src test --include=*.flix` は deny でなく通る（additionalContext が付く）。同じ grep だけなら今まで通り 1 回止まる。
- 既存の `TestNameSearchOnFlixCatchesNameGrepsOnly`・`searchfirst_test.go` が通ること。
- 次のスパイクで spikestat に「search の知らせの誤爆率」（check | grep の手に付いた数）を足す（測りの担当・plans/spike-nudges.md の D）。

### 効きの見込み
- 時間: 1 本あたり応答 −1〜2・20〜30 秒（e2 の書き込み捨て 17 秒・e1 の直す手の拒否）。cache read は −0.2% 程度で、効きの本体は**本物の知らせだけが残って読まれること**（今は 7/11 が誤爆で従った率 1/11）。

### 危険と戻し方
- 本物の名前検索を落とす: 当たり 4 手のテストで守る。`X.flix` を探す字にした本物の検索（ファイル名を探す）は元から名前でない。
- 書き込みの見分けの取りこぼし: 取りこぼしは今まで通り deny するだけ（悪化しない）。
- 戻し方: Go の差分を戻すだけ（規約・settings は変えない）。

---

## 3. スターターのコメントを WhyNot だけにする

### 前提（担当 A の starter-sound は dbfbb3df3 でマージ済み）
- **今の main に当てる**。2D・3D に `src/Sound.flix`（各 50 行）と `test/TestSound.flix` が入っている。`Sound.flix` も同じ基準で削る（`test/` は触らない）。`Game.flix` の音の行も同じ基準。下の「今の量」は Sound.flix が入る前の数なので、**3-a で測り直す**。
- 担当 A の依頼文へ足す案は不要（マージ済み）。Sound.flix・Game.flix の削りは 3-a の量の測り直しに含める。

### 何を変えるか
- `templates/game-starter/src/**/*.flix`・`templates/game-starter-3d/src/**/*.flix` のコメントだけ。**コードは 1 字も変えない**。
- 今の量（字数）: 2D は 12.9k／43.2k 字（約 30%・行で 28.9%）・3D は 14.5k／69.4k 字（約 21%・行で 22.9%）。WhyNot を含む行は 2D で 9・3D で 10 だけ。
- 残す基準（コメントを消すと読む人が壊す物だけ）:
  1. 固定値にしない理由・やってはいけない形（既存の `WhyNot:` 行）
  2. 別のファイルと値がそろっていないと壊れる結び（`盤の寸法は project.json の designWidth と同じ値`・`絵は右向きで描いてあり、左向きは反転`）
  3. 型や名前から読み取れない不変の約束（`t と quit はどの画面でも使うので Screen の外に置く` のような置き場の理由）
- 消す物: 何をする関数かの説明（What）・どう動くかの説明（How）・ファイルの頭の「X — 〜」の役の説明（README の「読む順」が持つ）・`/// この項目は何`・節の見出しだけのコメント。
- **例外（索引の答えになる 1 行）**: `refactor search・outline・show` と 1 の一覧は `///` を宣言の説明に使う（flixdecl・cmd_refactor_cached.go）。README の「読む順」が名指す入口（World.step・View.frame・Game の入口など 10 個前後）の `///` は **1 行だけ残す**（What だが索引の答えになる）。2D・3D で同じ削り方にする。
- 書き方: 残す理由は `// WhyNot: …` の形にそろえる（grep と lint の対象が 1 つになる）。`///` は `refactor show` が本文の頭に使うので、**残す理由は `///` でなく `//` の WhyNot** にして show の出力を短く保つ。
- 目標: `//` の What は 0・`///` は入口 1 行だけ。字の比の数字（5% 以下の見込み）は削った後に測った値で書き直す。

### テスト（動かしていない証明）
- **コメントを除いた字が前後で同じ**: 前（main）と後の各 .flix について、行コメント（`//`・`///`）を除いて空白をそろえた字が一致することを、使い捨ての python（コミットしない）で全ファイル確かめる。一致しない行があれば実装者が止めて報告。
- `make lint ONLY=docrow-copy`（`src/doc/DocRow.flix` は 2D と 3D でバイト一致が要る。Makefile 960 行）が緑。
- **Studio のフォームの label の出どころを実装者が最初に確かめる**（Doc の欄の説明を `///` から取るなら、その `///` は消さない）。
- `bin/fge check`（2 つのスターター）が OK・`make test-…`（2 つのスターターのテスト）が緑。画素は変わらないはずなので `make reference-check` が一致（差が出たら入れる前に止めて報告）。
- `bin/fge refactor show` が主要な関数で今まで通り本文を返す（`///` が消えた分の短い出力）こと。`make check-docs-sync`・doc-refs（文書が指す名前）が緑。
- 次のスパイクで新規 .flix のコメント字の比が 3% 以下（今 8.6〜9.9%）。AI の真似の効きは測るまで分からない。

### 効きの見込み
- 時間: 書く量の 約 9%（出力トークンの 12〜16%）が減る見込みで **−0.7 分**（plans/write-volume.md の見積り）。
- cache read: ①最初の読み 28〜37k 字が 2D で約 25%・3D で約 18% 軽くなる（約 4〜6k 字 ≈ 3k トークン × 90 応答 ≈ 0.3M）②書く量 6.5k 字が減る（≈ 2.5k トークン × 残り 50 応答 ≈ 0.13M）。合わせて **S1 窓の 2〜3%**。

### 危険と戻し方
- 消しすぎて AI が不変の約束を壊す: 基準 2・3 で残す。check・test・reference が守る範囲外（結びの約束）は人が 1 回目を通す。
- AI が README・AGENTS の決まりに戻って自分でコメントを書き戻す: 次のスパイクの比で見る。
- 戻し方: テンプレの git revert 1 本（コードの差分が無いので安全）。
- `bin/fge check` の要約へ「新しい .flix のコメント比」を出す案（write-volume.md の打ち手 1 後半）は、check-watch の出力に触るので**この計画には入れない**。比はスパイクの測り（spikestat）で見る。

---

## レビュー 1 の「3 を先に入れて測ってから 1 の要否を決める」案の扱い
- **部分的に採る**。順は 2（止血）→ 1-a（Go）→ 3 → 1-b と 1 本の列にし、**1 を有効にして出荷するのは測りの後**にする: 1-a のコード・テストまでは入れるが、hooks.json の `starterRead` は置かない（欄が無ければ何もしない作り）。**入れる線**: 3 を入れた後のスパイクで、最初の 3 分の雛形の丸読み（src/・test/ の .flix を cat した結果の字）が **20k 字を超えたら** `starterRead` を hooks.json に足す。超えなければ入れない。
- 理由: 1 は効きの不確かさが一番大きい（従う率 0〜50%）。3 だけで丸読みは 2〜3 割軽くなり危険がほぼ無いので、3 の後の実測の字数で 1 の見込みを決め直せる。全部を後回しにしない理由: Go は 3 を待たずに進められ（担当 A のマージ待ちの間に済む）、実測で要ると決まった時に規約 1 つで入る。

## 順と分け方
- **1 本の列に固定: 2 → 1-a → 3 → 1-b**。3 は 1-a の後に着手する（A はマージ済み）。java は 1 人（3 の検証が終わってから 1-b の new-game を 2 回）。
- 1 人目（Go・hooks）: **2 → 1**。同じ `searchfirst.go` を触り、テストの土台（Payload の作り）が共通なので 1 人にする。2 は 1 日より短い小物で先に入れる（誤爆の止血・1 の「止める」が増える前に直す）。go のテストを回すのはこの担当だけ。
  - 段: 2-a 確かめ（PreToolUse の additionalContext が届くか）→ 2-b 修正とテスト → 1-a `starterReadReason` とテスト → 1-b **手元の hooks.json に一時的に `starterRead` を足して**、実物の new-game 2D・3D（ベンチの台と同じ 2 commit の形）で 1 回ずつ確かめるだけ。**hooks.json の変更はコミットしない**。引き継ぎは plans/s1-small-three.notes.md。
- 2 人目（templates）: **3**。今の main（A のマージ済み）に別 worktree（`make worktree-seed` を最初に）。Go を触らないので 1-a までは並べてよい。check・test・reference は 2 人目が回し、1-b の new-game は 3 の検証が終わった後。
  - 段: 3-a 前の字の保存（コメントを除いた字の写し）→ 2D の削り → 検証（上の 4 つ）→ 3D の削り → 検証。絵に触るので「**画素の差が出たら入れる前に止めて報告**」を依頼文に書く。
- 1 と 3 は片方だけでも入る。効果の測りは次のスパイク（e3 以降）で 1 本ずつ: 最初の 3 分の tool_result の字数・S1 窓の cache read・新規 .flix のコメント比・search の知らせの誤爆率。**判定は打ち手ごと**（cache read −5% は 3 本の合計の値で、3 だけ −2〜3% では届かない）: 3 = 新規 .flix のコメント比 3% 以下・最初の読みの字数 −2 割。2 = search の知らせの誤爆率 0。1 = 外す判定（再送・赤の件数）と、入れる線（3 の後も丸読み 20k 字超）。全体の見方: S1 が d2 並み（19 分）以下・cache read の合計 −5% 以上は参考。

## 自己点検（穴と直し）
1. **PreToolUse の additionalContext が担当に届かない可能性**（2 の「混ざる時の返し」の前提）。直し: 実装の最初に `claude -p` の scratch で 1 回確かめる段 2-a を置き、届かなければ「黙って通す」へ落とす（上に書いた）。コードの分岐は 1 つ。
2. **1 は雛形が未変更の間しか効かない**ので、書き換え始めた後の cat は止まらない。意図どおり（止めたいのは最初の 3 分）。根の commit から変わった物・根の後にベンチの台の commit が積まれた形は条件に入れてある（commit 数は見ない）。`new-game` が最初の commit を作らない機械（git の user 未設定。Makefile 1865 行は「作らず 1 行言う」）では git が無い扱いで**何も止めない**。直し: 1-b に「user 未設定の機械では止めない」ことの確かめを入れた。止めたい時の別の見分け（project.json の雛形印）は、効果が出てから足す。
3. **3 は A の Sound.flix・TestSound.flix が入った今の main に当たる**（マージ済みで衝突は無い）。穴は、削った後も A の Sound.flix の基準が抜けること。直し: 3-a で Sound.flix・Game.flix を含めて量を測り直し、削った後の字が前後で一致する証明（コメント以外）を Sound.flix にも当てる。

## 報告に入れる数
- 計画の担当が引いた回数: `bin/fge refactor` 0 回。.flix への grep 2 回（テンプレの World.flix の `//` 行の目視・コメント比の python 集計。名前探しではなくコメントの字を数えるため）。
