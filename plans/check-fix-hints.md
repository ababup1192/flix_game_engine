# check の失敗出力を「原因の分かる絞り」と「行ごとの直し方」に（序盤の打ち手 D）第 3 版

読むだけの設計。実装前に人の承認（go の道具の変更）。engine/ の .flix は触らない。配る AGENTS には足さない。門は弱めない。第 1・2 版は scratchpad の check-fix-hints.v1.md・v2.md。review1 の穴 1〜8 への答えは各節に入れた。

## 1. 事実

- 今の出力は先頭 1 件だけ全文・残りは `file:行 — 種類` の列（連鎖 737 件でも全部）・処方箋は 1 本。担当は落ちの約 7/11 回で check.log を読みに行く。
- 記録の本文（約 155 行）の処方箋の当たり: 具体 73（大半は広い key）・予約語を名指せる 12・当たらない 70。
- Flix は**ファイル名順 → 行順**に出す（Resolution・Type・Parse を混ぜて行の順）。手元の本物の全文ログ 1 本（`.claude/worktrees/agent-a6592460dc3820a64/bench/webgpu_v2/.test-logs/check.log`・1,285 件）は use 漏れではなく**依存が丸ごと読めていない**ログ（E2136 771・E2916 307 のほか E1803 `Undefined Java class` 19・E3138 `Undefined use` 23・E5512 Orphaned module 1 が同時。flix.toml の無い engine の中の bench で、原因は 1 つ）。54 個の Mod が未定義になる。
- **全文ログの残り**: ベンチ 6 本の `.test-logs/check.log` はどれも 6,476 バイト（最後の緑の 1 回）で、落ちた全文は無い。testdata に使える本物の全文は webgpu_v2 の 1 本だけ。RPG の 737 件・B の 98 件は tool_result の要約しか残らない。→ testdata は (a) webgpu_v2 の全文（**「依存が読めない」の見本**）、(b) ゲームの **use 漏れ**（Mod 1〜3 個）と予約語の連鎖は小さな .flix を 1 本ずつ `flix check` へ流して**実装の担当が作って**置く（RPG の `def`・B の `use`・`from`・`run` の 4 本。java 1 本で済む）。記録の要約テキストは「当たる本文の見本」として表の期待にだけ使う。
- hook（`hooks/flixwork.go`・`hooks/flixedit.go`）が `FirstErrorBlock` と `Prescribe` を直に使っている。
- 近い名前の材料: `doclookup.NameTable`（api-digest・ゲームの src・flix.jar の標準ライブラリ）。`Exact(mod, ident)` は pub。`sameIdent` は非 pub（pub にする小改修が要る）。stdlib は `loadStdlibNames` を別に呼ぶ（`loadNames` は入れない）。api-digest は pub だけ・src の走査（flixdecl）は非 pub も読む（実装時に Name に pub の印があるか確かめる。無ければ足す）。

## 2. 出力の形

Report（根の一覧・ファイルごとの件・畳んだ組・処方箋）を作り、描画は最後。E も同じ Report を使う。

```
[check] NG 737 件 — 全文 .test-logs/check.log・1 件だけ全文は bin/fge explain-error --at src/View.flix:84
根 1（src/Battle.flix:80）Parse Error  Expected ')' before 'def'
    → 'def' は予約語。引数名に使えない（→ definition / defn）。 pub def damage(atk: Int32, def: Int32, …
    同じファイルの後続の構文エラー 725 件は連鎖の疑い（数だけ）
根 2（src/Data.flix:12）Parse Error  Expected <declaration> before '}'  → 直前の宣言の閉じ忘れの疑い
use 漏れの疑い（宣言は engine の api にある）:
  Texture3d ×307（use fge::{Texture3d} を mod の頭に。bin/fge engine-uses で足せる）
  Num ×12（use fge::{Num}）
src/View.flix（Resolution 2・Type 2）
  :84  Undefined name 'String.lastIndexOf'  → 近い: String.indexOf（標準）
  :170 Definition 'Float64.clamp' is not accessible  → Num.clamp(lo, hi, x)（engine）
同じ本文: Undefined name 'beatOf' ×9（Battle.flix:102,114,… ほか 2 ファイル）
処方箋: [Expected <declaration> before] … / [Unexpected argument] …
```

決め:
- **根はファイルごと**（§3）。出すのは最大 3 ファイルで、残りは「ほか n ファイルに構文エラー」の 1 行。
- 本文つきの件はファイルごとに最初の 3 件・全体 12 件まで。1 件 1 行（`:行  本文の最初の 1 文 → 直し`）。本文は 160 字で切る。
- 同じ本文の畳みは、引用符の中を `_` に潰した文字列で同定する。ただし Mod 付きの名前（`'Texture3d.fromArgb'`）は Mod で畳む（下の use 漏れ）。
- 処方箋は当たった全部を重複なしで最大 5 本。上限の 120 字に既存の tip が収まるよう、JSON 側を 120 字以内に直す（`Undefined name 'Math.` など）。切って出すことはしない。
- 上限は **rune で 2,500 字**。日本語は 1 字が約 1 トークンなので、トークンは 2,500 前後と見込む（第 1 版の「1,500 トークン」は取り消し）。超えたら本文つきの件を減らし「ほか n 件は --at か全文」。
- **全文へ戻る安い口**: `bin/fge explain-error --at <file:行>`（保存済みのログから、その行を含む 1 ブロックだけ全文。JVM を起こさない）。`--at <file>` はそのファイルの全部を連鎖の畳みなしで。QUIET=0 は check を流し直すので代わりにならない。測り 1 は `--at` を「自分で読みに行った」に数えない（それが道具の口）。
- 成功は今のまま 1 行。

## 3. 根の選び方（ファイルごと・ファイルをまたぐ連鎖・use 漏れ）

1. 各ファイルについて、そのファイルの Parse Error の**行が最小の 1 件**をそのファイルの根にする（Flix は行順に出すので、ファイルの中では最初の物が連鎖の元になりやすい）。根は複数ファイルにありうる。ファイル名順の最初のファイルを「全体の根」とは言わない。
2. 根のファイルで、同じファイルの**根より後の行**の Parse Error は連鎖として数だけにする。Resolution・Type は**根より前の行の物は本文つきで残す**（本物の別の誤りがありうる）。根より後の物は数だけ。
3. **ファイルをまたぐ連鎖**: 根のファイルの Mod 名（`mod X` を行から読む。読めなければ file 名）を `Undefined name 'X.…'`・`Undefined type 'X.…'` の Mod と突き合わせ、一致した件は「根のファイルの宣言が読めていない」と 1 行に畳み、近い名前を出さない（的外れになる）。
4. **use 漏れの連鎖**（E2916・E2136）: 本文の Mod 名（`'Texture3d.fromArgb'` の `Texture3d`）で畳み、Mod ごとに 1 行 `Mod ×n`。畳む条件は、その Mod が api-digest の Mod 名に**ある**こと（= `use fge::{Mod}` の漏れ）。api に無い Mod は畳まず通常の近い名前へ。**2 段目（依存が読めない）**: 未定義の api の Mod が **5 個以上**、または E1803（Java のクラスが無い）・E3138（use 先が無い）が 1 件でも同時に出るなら、Mod ごとの行を出さず 1 行に畳む:「依存（engine の package・lib）が読めていない疑い。flix.toml の依存・`use` の先を確かめる」＋件数上位 3 Mod。webgpu_v2（54 Mod・E1803・E3138 あり）はこの段に入り、本体は 10 行前後に収まる（実装時に再生で確かめる）。`use fge::{Mod}` の文は 1 段目（Mod が 1〜4 個・E1803・E3138 なし）だけ。
5. **engine の中では `use fge::` と言わない**: engine 自身の `make check`（Makefile:128 も explain-error を呼ぶ）では engine の根か（`isEngineRepo`）を見て、use 漏れの文を出さず「mod の `use`・パッケージの置き場」を確かめる文に替える。
6. 先頭の並び: 予約語が名指せる根 → その他の根（行の早い順）→ use 漏れの畳み → 根が無いファイルの本文つき。E6405（予約語の名前に Flix が出す「Expected at least one <Ident>」）が先に来ても、予約語が名指せる根を先に出す（現行の leadIndex の方針を残す）。

## 4. 予約語の名指し（名前の位置だけ・誤報 0 件）

第 1 版の「括弧・カンマ・`=` の隣」は式の頭の語（`= if`・`(match`・`, true`・`(not x)`・`= new`・`= region`・`= forM`）を誤報するので取り下げ。

名指す条件（すべて**名前を置く位置**。語を W とする）:
- W の**後ろ**が `:`（引数・型注釈の名前）、または前が `{` か `,` で後ろが `=`（record の欄）、または前が `#`（欄の読み）、または前が `let`・`def`・`case X(` の直後（束縛する名前）。
- 前の記号だけで決めない。上のどれにも当たらなければ名指さない（名指さない側へ倒す）。
- 本文の `before 'W'`・`'W' is a keyword`（既存の reservedPatterns）は、今まで通り語を信じて名指す（Flix 自身が語を指しているため）。新しいのは「本文に語が無い構文エラー」を行から拾う部分だけで、そこに上の位置条件を使う。
- 読む行: パーサが止まった行（`N |`）に加えて**その前 2 行**（複数行の引数・record のため）。根の行から語が 1 つに絞れない（候補が 2 つ以上）なら名指さない。
- 文字列 `"…"`・行コメント `//` は行の中で除く。**行をまたぐコメント `/* */` の中にある行**は名指さない（行単位で状態を持たない）。
- **規則の段階で外す形**（行の字を見る前に、語の周りの字で落とす。後から例外を足さない）: `::`（cons。`x :: rest` の語）・`==`・`=>`・`<=`・`>=`・`!=`（演算子の隣は名前の位置ではない）・リテラルの語（`true`・`false`・`case Some(true)` のように case の括弧の中の `true`/`false`/数・文字列）。`case X(` の直後は「束縛する名前」だが、括弧の中がリテラル語なら外す。
- 言い換えは flix-reserved.json の words。連鎖側には付けず根にだけ。

合否に入れる誤報 0 件の測り（実行前に決定的に出せる）: engine の `engine*/src`・`templates/*/src`・`test` の正しい .flix の**全行**に、同じ「名前の位置」判定（本文に語が無い版）を当てて、語が名指される行が 0 件。テストとして Go に置く（`TestNoReservedFalsePositive`。.flix を読むだけで java は要らない）。ゲーム側の予約語の正しい使用（`pub def`・`use`・`mod`・`match … with`）が名前の位置に来ないことの確認。1 件でも出たら、その形を除く規則を足すか、その位置の名指しをやめる。

## 5. 近い名前（先に完全一致で分ける）

対象は `Undefined name 'A.b'`・`Undefined name 'b'`・`Undefined type 'T'`・`Definition 'A.b' is not accessible`。explainerror は表を知らず、cmd 層が `NearFn` を注入する。

分け方（上から。当たった最初で止める）:
1. **完全一致が api-digest にある**（`Exact(A, b)`）→ 近い名前ではなく「`use fge::{A}` の漏れ」（既存の E2916 の処方箋と同じ。Mod ごとの畳み §3-4）。
2. **完全一致が src（ゲーム）にある**かつ、その宣言のファイルが根のファイル → 「宣言は有るが構文エラーで読めていない。根を直す」（§3-3）。根のファイルでなければ非 pub か use 漏れ（3 へ）。
3. **完全一致が非 pub の宣言** → 「pub が要る」か、engine の同名の pub を案内（`Float64.clamp` → `Num.clamp`）。**NameTable は今 pub の宣言しか持たない**（names.go:99 の `declIdentRe` が `^pub`）ので、この分岐を立てるには改修が要る（§9）: `Name.Pub bool` を足し、非 pub も表へ入れ、**今の使い手（`fge guide`・lookup・api）は pub だけに絞る**（既定は今と同じ結果。names_test・realnames_test・recall_test が不変の確かめ）。非 pub を入れる対象はゲームの src と標準ライブラリ（jar の `src/library` の走査。`Float64.clamp` が accessible でない正体）だけで、api-digest は pub だけなので非 pub は無い。改修を見送る縮小版: 表に非 pub を入れず、本文の `is not accessible` の字だけで判定して「pub でない。engine の同名（sameIdent の別 Mod）を案内」とする。
4. 完全一致なし → 近い名前:
   - Mod 付き: (a) 同じ ident が別の Mod にある（`sameIdent` を pub にして使う）を先に。(b) 同じ Mod の中で近い名前。(c) Mod が表に無ければ Mod 名の近い 2 件（`Maths` → `Num`）。
   - **Mod なし**（`Undefined name 'beatOf'`）は多くがローカル変数・同じファイルの未定義。見るのは**このゲームの src だけ**（別 Mod の同名を出して誤誘導しない）。
   - 型（`Undefined type`）は enum・type alias・struct だけを見る。無ければ「まだ書いていない型か use の漏れ」と 1 行。
5. 近さの閾値は**名前の長さで変える**（暴れる短い名前を守る）: 長さ 4 以下は編集距離 1 まで、5〜8 は 2 まで、9 以上は 3 まで。部分一致は 4 字以上の時だけ。`min`↔`max`・`get`↔`set`・`add`↔`and` のような短い対は 1 の閾値でも当たるので、長さ 3 以下は**距離 0（大小の違い）しか許さない**。
6. 並べ方: 完全一致（別 Mod）→ 同じ Mod の距離の小さい順 → Mod 名の近さ。同点は engine → このゲーム → 標準。上位 3 件。無ければ何も出さない。

費用と置き方: 表の構築は落ちた時だけ（api-digest の md 読み＋jar の 338 ファイルの zip 読み）。目標 300ms 以下。explain-error は launcher から別プロセスで毎回起きるので、超えるなら `build/near-names.<flix の版>.tsv`（鍵は jar のパスと mtime か flix.toml の版。版が変われば作り直し＝版のずれが出ない）に 1 回作って使い回す。事前に配る表は作らない。引き先: engine の根は `lookupEngine`（ゲームの根からは lint-rules と同じく engine を引く）で、api-digest は engine の `docs/api-digest/*.md`、jar は engine の flix.jar。ゲームの src は cwd。

## 6. 処方箋の表（7 本）と並び

足す 7 本は第 1 版のとおり（`Expected <declaration> before`・`Expected <parameter> before`・`Expected <match-rule> before`・`Undefined type`・`expected '{ `/`Unexpected argument`・`Unused definition`・`ToString is not defined`）。並びの決め: 具体的な key（番号・長い言い回し）を先、広い key を後。新しい広い物のうち `Undefined type` は既存の `Undefined name`（広い）の**直前**・`Unexpected argument` は `Unexpected type` の**前**・`Expected <…> before` 3 本は既存の `Unexpected token` の前に置く。**S3 から渡された 2 件**（plans/engine-bench-s3.md）: (1) `Unused definition` の tip は「使われていない def は **`bin/fge refactor remove-dead`** で消す（pub にするのは公開する時だけ）」に直す。(2) pub-no-caller（flixlint の規則）の fix.hint は 2 つに分ける: 呼び手が中にも無ければ `bin/fge refactor remove-dead`、同じ mod の中にあれば `make-private`（RPG の 168→171 の二段直しがこの分けが無かったため）。(2) は flixlint 側の出力の変更（§9）で、D の JSON の表には見本 1 行だけ置く。
hook の `Prescribe` も同じ表を読むので、置く位置の変更で既存の当たりが変わらないことを、既存テスト（explainerror_test）と記録の本文 155 行の再生で確かめる。

## 7. hook（hook-flix-work・hook-flix-edit）

- 今回: 7 本の処方箋は同じ JSON なので hook にも効く。**根・予約語の行読み・近い名前は hook に出さない**（`FirstErrorBlock` は最初の 1 ブロックだけで、Report を持たない）。次の版で `Prescribe` を `Summarize` の Report から引く形に寄せる（E と同時）と、ここに明記して見送る。
- 編集直後こそ予約語の名指しが効く所なので、次の版の最初の候補。

## 8. D と E の分け目

- **checkres との線（S3 の計画と同じ線）**: Report の内部の形は D が決めてよい。**`--json` の出口だけ checkres の 1 件の並び**（code・level・status・where・fix.hint・msg。docs/check-results.md）にそろえる。S3 の P1・E はこの JSON を読む。Report の内部まで checkres に縛るかは人へ聞く点（S3 の第 4 版）にあるので、D は「口だけ揃える」で作り、縛る決定が出たら Report の型を寄せる（口が同じなので呼び手は変わらない）。
- D = `Summarize(log) → Report` の純関数・描画・`--json`・`--at`。decltip は Report の**根の位置**から引く（launcher が `explain-error --json` の根を読み、最初の位置でなく根のファイル:行を declTip に渡す。根が無ければ従来どおり最初の位置）。
- E = 裏で流す・Report の hash の比較・`.fge/problems.md`・1 行の通知・hook への Report の配り。D は E の入口（JSON）を先に作るだけ。

## 9. go の道具の変更（承認が要る）

- `go/internal/explainerror/`: Report・ファイルごとの根・use 漏れの畳み・同本文の畳み・全処方箋・予約語の位置読み・`--at`・描画の上限。
- `go/internal/doclookup/`: `sameIdent` を pub に（`NearIdents` など）・Name に pub の印（無ければ）。
- `go/cmd_explainerror.go`・launcher.Check: NearFn の注入・decltip へ根の位置・失敗ログの保存。
- **checkres に code を足す（別リポ flixlint・go/checkres）**: checkres は表に無い code を出せない（`checkres.All`・`Text`・`Markdown` が表から作る）。D の `--json` が出す code（`check.parse-root`・`check.use-missing`・`check.deps-unreadable`・`check.undefined-name`・`check.undefined-type`・`check.unused-def` など。既存の `px.`・`snd.`・`doc-refs.` に並べて `check.` 前置き）を表に足す変更が要る。順: (1) flixlint 側で code と level・metric・unit・want の向きを足し版を上げる、(2) engine の go.mod の flixlint の版を上げ `bin/fge check codes --md` で docs/check-codes.md を作り直す（`--check` が門）、(3) その後に D の `--json` を実装。pub-no-caller の 2 分け（§6）も同じ版上げに載せる。**(1) は別リポの変更なので人の承認が要る**。間に合わない時の縮小: `--json` の code を `check.error` 1 本だけにして、種類は where・msg に入れる（表に 1 行足すだけ）。
- `go/internal/doclookup/`: `Name.Pub` を足し非 pub も表へ入れ、今の使い手は pub だけ（§5-3）。
- `bin/lint-rules/explain-error.json`: 処方箋 7 本・既存 tip を 120 字以内へ・上限（件・字数）。
- 失敗ログの連番保存 `.test-logs/check.<連番>.log` は**最新 20 本まで**（古い順に消す）。ベンチで落ちた全文を残してオフライン再生に使う。
- engine/ の .flix は触らない。java・make は実装の担当 1 本（worktree）。

## 10. 測り（段 3）

**合否は決定的な 3 つで決め、実走は参考**（n=2 の揺れは大きい。B と C の差が 30%）。

決定的（実走の前・Go のテスト）:
1. **予約語の誤報 0 件**: engine と templates の正しい .flix 全行に当てる（§4）。
2. **上限**: 保存した全文ログ（webgpu_v2 1,285 件＝依存が読めない見本・実装担当が作る use 漏れ 1〜3 Mod の 1 本と予約語の連鎖 4 本・記録の要約の再生）で本体が 2,500 rune 以下（外れ 0 回）。
3. **当たりの正しさ**: 記録の check の落ち（約 11 回）それぞれについて、道具が出す「近い名前・予約語・use 漏れ」の直しが、担当が次にした実際の直し（次の Edit・perl・sed の置換）と一致した割合 80% 以上。「付いた行の割合」だけでは出しさえすれば上がるので使わない。一致の数え方: 道具の直しの語（`Num.clamp` など）が置換の後の文字列に出る・または根の行が置換で直る。**具体の処方箋**の定義は key の一覧で決め、`Undefined name`・`Unable to unify`・`Unexpected type`・`Unresolved type`・`Unexpected token` の広い key は「具体」に数えない。

実走（参考。2 本以上 S1。始まりは `make new-game` 直後・C1・C2 と同じ依頼文と AGENTS.local.md。違いは D の入った engine だけ）:
- check.log を自分で読みに行った回と字数（`--at` は数えない）・落ち→次の check の応答数・型の往復の応答・S1 の分・応答・cache 読。
- 見たい向き: 読みに行く回が C（3〜4 回）より減る・型の往復の応答が C の平均より減る。2 本とも同じ向きの時だけ「効いた」と書き、1 本が逆なら「未確定」と書く。合否には使わない。

## 11. 決めきれない点

- 同じファイルの Parse Error の最小行が本当に連鎖の元か（行順に出るので最小行が最初に壊れた所のはず。実装の予約語 4 本のログで確かめる）。
- use 漏れの畳みで、api にある Mod だけ畳む条件が広すぎないか（同名の Mod がゲームの src にもある時は §5-2 を先に）。
- 失敗ログを `.test-logs` へ 20 本残す費用（1 本が数百 KB になりうる。上限を字数でも持つか）。
- `--at` の口の名前（`--at` か `show`）。

## 人の決め（2026-12-07）
- 次の S1 に入れる（go の変更を承認）。S3 とは --json の口だけ checkres にそろえる。flixlint へ code を足す変更も推しどおり。
