# engine-bench-s3 レビュー 3（読むだけ・opus）

対象: plans/engine-bench-s3.md（第 3 版）・.notes.md。突き合わせ: review2・check-fix-hints.md（D）。
読んだ実物: `bin/lint-rules/precommit.json`（checks 29 本・referenceDrift・docsSync・localGate）・`go/internal/precommit/precommit.go`（stagedFiles:114・gate:166・runLint:250・runLocal）・`go/internal/precommit/refdrift.go`・`go/internal/docrefs/{codes.go,docrefs.go:577}`・flixlint の `checkres/result.go`（モジュールキャッシュの v0.10.0）・`templates/game-starter/{project.json,lint/rules.flix}`・`docs/check-codes.md`・`bin/lint-rules/jargon.json`。
`--cached` を読む go は文字列で grep（.flix ではない）。`lint/rules.flix` は規則 id とメッセージの文字列だけ grep。refactor は 0 回（.flix の名前は引いていない）。java・go・make は回していない。

## 点数: 84 / 100（前回 79）

| 軸 | 点 | 一言 |
|---|---|---|
| 事実の取り方 | 23/25 | review2 の 3 点は実物どおり。ただ checkres の形の中身（3-1）と gate の検査以外の止め（3-2）を見ていない |
| 根拠の数え方 | 17/20 | 数は 1 本。ただ原因 2（flixlint 14 応答）を誰が減らすかが弱く、約 10 の見込みがそこに寄りかかる（3-3） |
| 打ち手の筋 | 17/20 | P1→D→P2 と 3 分けの線は通る。P1 にもっと安い最初の段がある（3-2） |
| 種類の分け | 8/10 | P1 を中にしたのは正しい。ただ checkres を外のリポで広げる必要を書いていない |
| 測り | 15/20 | 新旧を同じ入力で比べる形は入った。古い bin/fge から「止めた規則」をどう取るかが無い（3-4） |
| 決まりとの整合 | 4/5 | AGENTS.core に足さない・rpg-starter を案内しない、は守る。計画の本文に jargon の error 語「担当範囲」（2.1 の見出し） |

## 1. review2 の上位 3 つは直ったか

| 指摘 | 状態 | 実物で確かめたこと |
|---|---|---|
| 2-1 規則の 3 分けが実物に合うか | **直った** | precommit.json の 29 本は①②③のどれかに全部入る（漏れ 0）。flixlint 7 本・doc-refs の code 4 つ（name・file・line・caller。`docrefs/codes.go`）もそろう。jargon の error/warn の分け（`jargon.json` の stage）も入った。f32・max-lines・enum-catch-all は engine の場所にしか当たらない（ゲームでは立たない）と一言あると読み違えない |
| 2-2 作業ツリーのモード（未追跡と 6 本） | **直った** | `--cached` を自分で読むのは jargon.go:334・quadratic.go:189・viewperf.go:472・fallback.go:262・hoist.go:226・tailcallloop.go:220/429 の 6 本で計画どおり。hoist・tailcall-loop は `--name-only`（ファイル選び）も自前で読む。未追跡は `ls-files --others --exclude-standard`（forbid.go:463・lintconf.go:115 の形）で正しい |
| 2-3 P1 を checkres に寄せ、新旧 precommit を同じ入力で比べる | **方針は直った・中身に穴** | 3-1・3-4 |

## 2. 前回の小さな点
- 「check-fix-hints.md が無い間は」: 消えた。
- 合否の「集合が同じか多い」: 外れた。「取り直した回」に替わった。
- P2 の費用（flixlint）: 書いたが未決のまま（3-3）。

## 3. 新しい穴

### 3-1 checkres はコードの位置（path:行）を持たない。しかも外のリポ
- checkres は flixlint のリポ（`github.com/ababup1192/flixlint/go/checkres`・go.mod は v0.10.0）。`Where` の欄は sprite・frame・x・y・cells・ms・channel だけで、**file・line が無い**（絵と音のための形）。1 件は「測った数（got）と基準（want）」の形。
- docrefs は 1 か所を `Got: 1, Want ≤ 0` の 1 件にし、`path:行` を **`Cause.Script`（「台本の行」の欄）に入れて**代用している（docrefs.go:577-580）。
- `checkres.New` は表に `Register` した code だけを受ける（無いと panic）。docs/check-codes.md も表から書き出す。P1 で jargon・quadratic・forbid（規則ごとに code にするか）・doc-shape を返すには、code の登録と check-codes.md の更新が要る。
- D の Report（check-fix-hints.md 16・93 行）は「根の一覧・ファイルごと・畳んだ組・処方箋」の入れ子で、D の第 2 版の notes は checkres に触れていない。「D の Report も checkres の 1 件の並び」は**相手が受けていない決め**で、形も合わない（畳んだ組を 1 件の並びで持てない）。
- 直し: 次のどちらかを人へ聞く点に足す。(a) docrefs の前例どおり `Cause.Script` に path:行を入れる決まりを書く（版上げ不要・欄の意味がずれる）。(b) flixlint の checkres の `Where` に `File`・`Line` を足して版を上げる（外のリポの release が先に要る）。D とは「Report は D の中の形のまま、外へ出す口（--json）だけ checkres の並び」に下げると噛み合う。

### 3-2 P1 にもっと安い最初の段がある。gate の検査以外の止めが 3 分けに無い
- precommit は今でも各検査の `c.ID` と終了コードを持ち、本文は `runLint` が `strings.Builder` に一度貯めてから書く（precommit.go:250-262）。だから checkres 無しでも **P1a**「止めた検査（終了コード ≠ 0）の本文だけを末尾にまとめて全部出す・止めなかった検査の本文は build/precommit.log へ・行数だけ 1 行」ができる。混ぜて出すのは jargon（error と warn）だけで、そこだけ分ければよい（sprite は門の止めでなく S3 の雑音側）。go の小。
- 往復の原因 1（小出し 19 応答）は「止めた物が雑音に埋もれる」と「担当が tail で切る」。P1a でほぼ届く。checkres で返す（P1b）は D・E と同じ形にするための後の段にすると、B の実走を早く回せる。
- 3 分けと P1 の表に無い止め: `gate()` は checks の前に **use-engine の toml・ステージした画像・referenceDrift（絵の差）**、後に **docsSync（make -q check-docs-sync）・runLocal（project.json の precommit = lint-flixlint）**を見る。referenceDrift は stat と時刻だけの安い検査で、PF の reference 8 応答の近くにある。①か③かを決めて表に入れる。

### 3-3 原因 2（flixlint 14 応答）を減らす手が弱い
- P1 は flixlint を「別枠の 1 行・全文 build/」、P2 は `--gate` を明示した時だけ。これだと担当は build/ の全文を tail・grep で読みに行き、記録の RPG 166-171・PF 106-113 と同じ往復が残る。見込みの RPG 23→約 10 はこの 14 応答の半分ほどが消える前提に見える。
- 安い手が計画の外にある: flixlint のメッセージと直し方の文は**ゲームの `lint/rules.flix` に書いてある**（game-starter の rules.flix:168 の pub-no-caller・:179 の test-calc）。pub-no-caller の文は今「make-private・remove-dead」を並べるだけで、どちらを使うかの分け（呼び手が中にも無い→remove-dead）が無い。ここを 2.2 の文に直すのはテンプレのデータだけ（P4 に入る・承認不要）。
- runLocal の lint-flixlint の出力も P1a と同じ扱い（止めたら全文・件数を規則ごとに 1 行）にできる。flixlint 側の形を待たず、bin/fge が受けた本文を規則 id で数えるだけで済む（1 件 3 行の形は決まっている）。

### 3-4 新旧を同じ入力で比べる手順の穴
- 古い bin/fge は「止めた規則」を出さない（本文を流して最後に「止めました」だけ）。比べられるのは終了コードだけ。止めた検査の集合を古い方から取るには、**precommit.json の checks を 1 本ずつ古い bin/fge の各サブコマンドで流し、終了コードを並べる**小さな手順が要る。書く。
- 「A の各 commit 試行の時点の差分を記録から復元」は難しい: .flix の直しの 8 割が perl・python の置換で、置換前の全文が記録に無い所がある。referenceDrift は HEAD の時刻とファイルの mtime を見るので、写しで再現しない。現実の入力は **precommit の testdata＋ベンチの最後の commit の写し（git の中に在る）**。記録からの復元は「取れた物だけ」に下げる。
- P2 で差分の取り方を 1 か所にまとめると、**commit の道も書き換わる**（6 本が自分で `--cached` を読まなくなる）。だから P2 こそ新旧比べが要る、と明記する。6 本を precommit の外から呼ぶ道（`make lint ONLY=quadratic`・単体の `bin/fge quadratic`）は今の `--cached` を既定のまま残す、も書く。

### 3-5 小さな点
- 2.1 の見出し「（担当範囲）」・「持つ所」: 「担当範囲」は jargon.json の error 語。plans/ を commit すると門で止まる。「責務」へ。
- 見込みの内訳「P2 の上乗せ約 3〜5」は flixlint を check の後に流せる時の数。`--gate` の時だけなら上乗せはほぼ 0、と条件を付ける。

## 4. 人へ聞く点（足す物）
1. P1 を P1a（止めた検査の本文だけを末尾に・残りは log へ・checkres 無し）と P1b（checkres で返す）に分け、P1a から入れてよいか（推し: はい）。
2. checkres でコードの位置をどう持つか: `Cause.Script` の代用か、flixlint の `Where` に File・Line を足して版を上げるか（推し: 後者。ただ P1b の前でよい）。
3. D の Report は D の中の形のまま、--json の口だけ checkres の並び、で D と合意するか。

## 5. 90 点へ
3-1 の位置の持ち方と D との合意の線・3-2 の P1a と gate 全体の表・3-3 の rules.flix の文の直しと flixlint の本文の扱い・3-4 の古い方の止めた集合の取り方、を入れれば 90 前後。
