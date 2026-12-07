# engine-bench-s3 レビュー 2（読むだけ・opus）

対象: plans/engine-bench-s3.md（第 2 版）・.notes.md。突き合わせ: review1・check-fix-hints.md（D）。
読んだ実物: `bin/lint-rules/precommit.json`（checks 29 本・localGate・referenceDrift）・`go/internal/precommit/precommit.go`（stagedFiles:114・gate:166・runLint:250）・`go/internal/jargon/jargon.go:332`・`bin/lint-rules/{doc-refs,doc-shape,state-shape,record-wrap,quadratic,jargon}.json`・`go/internal/stateshape/codes.go`・`templates/game-starter/{project.json,Makefile,lint/rules.flix}`・`docs/check-results.md`・`docs/check-codes.md`。
`git diff --cached` を読む go は grep で洗った（文字列の検索。.flix ではない）。`lint/rules.flix` は refactor の索引に無い（`outline --cached` で「索引に無い」）ので規則 id の文字列だけ grep した。.flix の名前は引いていない。java・go・make は回していない（最初に `refactor outline` を索引なしで下書き、索引作りが始まる旨が出たので `--cached` に替えた）。

## 点数: 79 / 100（前回 74）

| 軸 | 点 | 一言 |
|---|---|---|
| 事実の取り方 | 22/25 | 変わらず具体。ただ P1・P2 の go の範囲の事実（下の 2-1〜2-3）が実物とずれる |
| 根拠の数え方 | 17/20 | 二重数えは直った。1 つの数（23→約 10・24→約 10）で書けている |
| 打ち手の筋 | 15/20 | 順番 P1→D→P2 は良い。P2 の線引きが実物の規則で成り立たない（2-1） |
| 種類の分け | 7/10 | P1 を「出力の並びだけ・小」としたのは過小（2-3）。既にある結果の形 checkres を使わない |
| 測り | 14/20 | 起点・本数・合否が入った。ただ「止めた規則の集合が同じか多い」は P2 の狙いと矛盾し、門の判定の不変も測れていない（2-4） |
| 決まりとの整合 | 4/5 | AGENTS.core に足さない・rpg-starter を案内しない・game-starter 2 本だけ、は守る。check-fix-hints.md が在るのに「無い間は」と書いたまま |

## 1. review1 の指摘は直ったか

| 指摘 | 状態 |
|---|---|
| 1-1 推し順 P1→D→P2 | 直った |
| 1-2 二重数え | 直った（1 つの数・P1 約 7〜8・P2 上乗せ 3〜5） |
| 1-3 P2 の雑音 | 方針は入った。線引きの中身が実物と合わない（2-1） |
| 1-4 作業ツリーのモード | 書いたが不正確（2-2） |
| 1-5 P3 を E へ・P5 後回し・rm -i は端末側 | 直った |
| 測り（起点・本数・合否） | 入った。合否の 1 本が P2 と矛盾（2-4） |
| 担当範囲の表 | 入った。ただ check-fix-hints.md は既に在る（「無い間は」は古い）。D の Report・P1 の表・既存の checkres の 3 つの形が並ぶ（2-3） |

## 2. 新しい穴

### 2-1 P2 の「書きかけでは立たない規則」の線引きが、実物の規則で成り立たない
P2 は「件数だけ」に pub-no-caller・test-calc・test-branch・view-no-world・未使用 def を置くが、書きかけ（配線前）だから一時的に立つのは **pub-no-caller だけ**。

- `lint/rules.flix` の規則は 7 本: view-no-world・rule-to-view・module-cycle・pub-no-caller・test-shipped-doc・test-calc・test-branch。
  - test-calc・test-branch・test-shipped-doc は、テストを書いた瞬間に正しく立ち、配線しても消えない（期待値を計算で出す・テストに分岐がある・出荷 JSON を読む）。書いた直後に直す方が安い。**「多いから件数だけ」と「書きかけだから件数だけ」が混ざっている。**
  - view-no-world は View の型（World を取る）で、後で直すほど呼び手が増えて高い。「出す」側。
  - rule-to-view・module-cycle・test-shipped-doc（最新 commit で足した規則）はどちらにも分けられていない。
- 未使用 def は門の規則ではなく check（コンパイラ）の出力。D の処方箋（`Unused definition`）の担当範囲で、P2 に置くと D と二重。
- **doc-refs が分けられていない**。RPG・PF の両方で止めた規則なのに、P2 の一覧に無い。実物は code が 4 つ（`docs/check-codes.md`）:
  - `doc-refs.caller`（.flix のコメントに「X が呼ぶ」と書いた数の上限）は書いた時に立ち消えない →「出す」。RPG の止めはこれ。
  - `doc-refs.name`・`doc-refs.file`（.md が指す名前・パスが無い）は、SPEC・NOTES に先に書いて後で作る間は立つ（`plannedMarks` で除ける）→ 書きかけで立ちうる。
- doc-shape（schema.json が無い Doc）は、Doc を作ってから `bin/fge task doc-schema` で schema を書くまでの間は立つ。書きかけで立ちうる側。
- jargon は stage が error と warn に分かれる（`jargon.json`）。P2 で出すのは error だけ、と書かないと warn 81 件が check のたびに出る（S3 の雑音の主因そのもの）。

直し: 線を「書きかけで一時的に立つか」1 本にする。表で全規則（precommit.json の checks 29 本＋flixlint 7 本＋doc-refs の code 4 つ）を 3 つに分ける: ①出す（書いた時に立ち消えない・後で直すほど高い）②件数だけ（配線・後の作業で消えうる: pub-no-caller・doc-refs.name/file・doc-shape の schema）③出さない（warn・知らせ）。test-calc・test-branch は①、件数の多さは①の中で「上位 N 件＋ほか n 件」で抑える。

### 2-2 作業ツリーのモードの go の中身が足りない
- `git diff HEAD` は**未追跡のファイルを含まない**。ベンチのゲームは S1・S2 で書いた src/*.flix の多くが新しいファイルで、`git add` するまで未追跡。計画の「作業ツリー＋未追跡（`git diff HEAD`）」は字の通りだと新しいファイルを丸ごと見落とす。`git ls-files --others --exclude-standard` を足して全行を + 行として扱う（forbid・lintconf は既にこの形で取っている: `forbid.go:463`・`lintconf.go:115`）。`git add -N` は index を変えるので使わない、と書く。
- ステージの差分を自分で読む検査は jargon だけではない: **quadratic（`quadratic.go:189`。PF の止め）・hoist・viewperf・fallback・tailcall-loop** も `--cached` を読む。計画の「jargon と doc-refs・precommit」は不正確で、doc-refs は差分を読まない（渡されたファイルを見るだけ。ステージに絞るのは precommit の `stagedFiles`）。直す所は「precommit の対象の選び方（stagedFiles）＋差分を読む 6 本」。
- 未ステージでは `+` 行の取り方が要るので、「差分の取り方」を 1 か所（例: precommit が diff を取り、各検査へ渡す）にまとめる案を書く方が、6 本に別々のモードを足すより小さい。

### 2-3 P1 は「出力の並びだけ・小」ではない。既にある checkres を使う
- precommit の各検査は `runLint` が本文をそのまま流す（`precommit.go:250`）。止めたかどうかは検査ごとの終了コード 1 つだけで、`path:行`・件数・止め/知らせの区別を precommit は持っていない。1 本の検査が止めと注意を混ぜて出す（sprite・jargon）。「止めた規則の表」を作るには、各検査が構造化した結果を返す必要がある。
- その形は既に在る: **checkres**（`docs/check-results.md`。code・level（gate/lint/advice）・status・where・fix.hint・msg）。返しているのは docrefs・stateshape・px・snd・tickets だけ（go/internal で import しているのはこの 5 つ）。
- 計画の「形の持ち主は D」と、D の Report（check-fix-hints.md 2 章）と、checkres の 3 つが並ぶ。**形は checkres に寄せ、D の Report も checkres の 1 件の並びとして持つ**、と担当範囲の表に書く。P1 の範囲は「S3 で止めた規則（jargon・doc-refs・doc-shape・quadratic・forbid・state-shape・flixlint）を checkres で返す＋precommit が集めて並べる」で、中くらい。止めた 7 本以外は今の本文を「その他の検査」として後ろへ流す、で段を切れる。
- flixlint はゲームの `project.json` の `precommit: ["lint-flixlint"]`（runLocal）で別の道から流れ、出力の形は flixlint 側（別のリポ）。P1 の表へ入れるなら flixlint の出力の形も要る。計画に書かれていない。
- pub-no-caller の直し方 1 行は「呼び手が中にも無ければ `remove-dead`、中にあれば `make-private`」と分ける。RPG 168→171 の二段直し（pub を外す → 未使用 def が出る）はこの分けが無いため。

### 2-4 合否の線: 門の判定の不変は別に測る
- 「B で止めた規則の集合が A と同じか多い」は、P2（C）の狙い（先に知らせて commit で止まらない）が効くほど集合が小さくなり、効いた回を不合格にする。B（P1 だけ）でも、担当が書いたコードで集合は揺れる（n=2）。
- 門を弱めていないことは実走でなく**決まった入力で**測る: A の各 commit 試行の時点の写し（記録から復元できる差分）か、precommit の testdata に、古い bin/fge と新しい bin/fge を当てて**終了コードと止めた規則が一致**すること。これは実走の前に合否が出る（D の「オフラインの予行」と同じ考え）。
- 実走の合否には代わりに「C の最後の commit は古い precommit でも通る」を置く。
- 「担当が自分で絞った呼び ≤ 1」は、担当が癖で `| tail` を付ける分も数えてしまう。「絞った結果、同じ検査を取り直した回」を数える方が狙いに合う。

### 2-5 小さな点
- P2 の費用: 件数だけの規則（pub-no-caller）は flixlint を流さないと出ない。check のたびに flixlint（compile 1.7 秒＋走査 0.4 秒）を足すか、check の型検査の結果を使い回すかを書く。
- P4 の「止まる規則 10 本と 1 行の正解」は 2-1 の表から作ると、P1・P2・P4 の文言が 1 か所になる（checkres の fix.hint から guide を指す）。

## 3. 人へ聞く点（足す物）
1. 結果の形を checkres にそろえ、D の Report もその並びにしてよいか（推し: はい。3 つ目の形を作らない）。
2. P1 の範囲を「S3 で止めた 7 本を checkres で返す」に広げてよいか（小→中）。

## 4. 80〜90 点へ
2-1 の全規則の 3 分けの表・2-2 の未追跡と 6 本・2-3 の checkres と P1 の範囲・2-4 の決まった入力での不変の測り、を入れれば 88 前後。
