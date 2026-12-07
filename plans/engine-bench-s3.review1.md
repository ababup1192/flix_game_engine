# engine-bench-s3 レビュー 1（読むだけ・opus）

対象: plans/engine-bench-s3.md・.notes.md。突き合わせ: engine-bench-cost.md「区切りで進める」以降（D・E）・snd-wiring.md・engine-bench-s2.md。check-fix-hints.md は未作成。
確かめた事実: jargon（`go/internal/jargon/jargon.go:334`）と precommit（`go/internal/precommit/precommit.go:122`）は `git diff --cached` を見る。`refactor remove-dead`・`make-private` は在る（`go/cmd_refactor.go`・`agents-pack/guide/tools.md:53`）。S2 の終わりの写しは `~/Desktop/engine-bench/spike/` に無い（a・b・c1・c2・s1end-b のみ）。

## 点数: 74 / 100

| 軸 | 点 | 一言 |
|---|---|---|
| 事実の取り方 | 22/25 | 手分類の内訳・止めた規則の順・commit 試行の数が具体的。境目の感度にも触れている |
| 根拠の数え方 | 13/20 | P1 と P2 の消える分が重なって数えられている。P2 の副作用（S1・S2 での雑音）を数えていない |
| 打ち手の筋 | 17/20 | 「担当が絞る」を「道具が絞る」へ、は筋が良い。順番は P1 先の方が良い（下の 1-1） |
| 種類の分け | 9/10 | go・データの分けは正しい。P2 の jargon・doc-refs の作業ツリー対応が go の中身として抜け気味 |
| 測り | 8/20 | 起点（S2 の終わりの写し）が無い。A の本数が矛盾（1 回 と 2 回ずつ）。合否の線が無い |
| 決まりとの整合 | 5/5 | 門の判定を変えない・AGENTS.core に足さない・game-starter 2 本だけ、を守る |

## 1. 直すべき点

### 1-1 推し順は P1 → P2（P2 → P1 ではなく）
- P1 は「止めた規則の表（規則 id・件数・path:行・直し方 1 行）」の形を作る作業。P2 はその表を check の後に出すだけで、表の形と直し方の文言は P1 と同じ物を使う。先に P1 を作れば P2 は「同じ表を作業ツリーへ流す」の差分になる。
- P1 は commit の時だけ出るので、S1・S2 の応答に雑音を足さない。P2 は check のたびに出るので副作用を測る必要がある（1-3）。まず P1 で門の 19 応答のうち 7〜8 を確かめてから P2 へ進む方が、1 回のスパイクで原因を分けられる。
- 同じ表の形は D（check の行ごとの直し方）・E（problems.md）とも共通にする（2 章）。

### 1-2 消える分の数え方が重なっている
P1「commit 側の再取得 7〜8」と P2「先取りの lint 約 8 ＋ commit 側の約 4」は、commit 側を両方で数えている。B に P1＋P2 を両方入れる設計なので、見込みは足し算ではなく「門と先取り lint の 33 応答（RPG 17＋lint 6 ほか）→ 何応答」の 1 つの数で書く。
目安: 先取り lint 1〜2 回・commit 試行 1〜2 回・直す応答は残る（直す手間そのものは消えない、と E の節に書いてある通り）。RPG 17＋6 → 約 10、PF 16＋8 → 約 10 程度が上限の見込み。

### 1-3 P2 の副作用（check のたびの雑音）を数えていない
- `pub-no-caller`・`test-calc` などは、S1・S2 の書きかけの間は大量に立つ（配線前の pub は呼び手が無い）。check が緑になるたびに「いま commit したら止まる物 21 件」が出ると、S2 で直しに走り、応答が増える恐れがある。
- 案: P2 は「規則ごとの件数 1 行＋全文は build/ のファイル」に留め、直し方つきの表は commit の前（P1）か、`bin/fge check --gate` を頼み文で引かせる時だけ出す。出す規則も「書きかけでは立たない物」（forbid・jargon・doc-shape・state-shape）と「最後に一括で直す物」（pub-no-caller・未使用 def）に分ける。
- 測りに「S2 の応答数が P2 で増えていない」を入れる。

### 1-4 P2 の go の中身: jargon・doc-refs を作業ツリーで動かす
jargon は `git diff --cached` の「新しく書いた行」だけを見る。check の後（未ステージ）では何も見えない。P2 には `git diff HEAD`（作業ツリー＋未追跡）で同じ判定を出すモードが要り、それは jargon・doc-refs の go に手を入れる。**commit の時の判定は今と同じ（--cached）のまま**にし、知らせのモードを足すだけ、と計画に書く（門を弱めない担保）。

### 1-5 P3・P5 の扱い
- P3: P2 と同じ物を hook で出す案。Bash 置換を拾うなら E（IDE 方式・mtime を見る）と同じ作りになる。P3 は S3 から外し、E の中で持つ。
- P5: PF の `rm -i` の 120 秒待ちは bench の端末の別名で、engine の穴は「reference update が消えた場面の png を残す」の方だけ。後者は小さい go だが S3 の応答の主因ではないので後回しでよい。S2 の heredoc の 2 分止まりと合わせて、bench の環境の直し（別名を外す）を測りの前提に 1 行足す。

## 2. 他の計画との重なりと担当範囲

| 物 | S3 | 他 | 持つ所 |
|---|---|---|---|
| 「規則 id・path:行・直し方 1 行」の表の形 | P1・P2 | D（check のエラー行ごとの処方箋）・S2 の 4a（flow の FAIL） | 形は 1 つにそろえる。持ち主は **D の計画（check-fix-hints.md）**にして、P1 はその形を precommit に使う、と書く。check-fix-hints.md がまだ無いので、無い間は S3 の P1 が形を決め、D が後から合わせる |
| check の後に門を知らせる | P2 | E（裏で check と lint が走り problems.md に貯まる） | P2 は E の「中身の一部（門の規則）」。出し方（いつ・どこへ）は E が持つ。順番は cost.md の「D → E」に P1 を前置きし、**P1 → D → P2（＝E の第一歩）** |
| PostToolUse の Bash 拾い | P3 | E の「Bash の後に .flix の mtime を見る」 | **E** |
| 止まりやすい形の正解（test の例・schema.json・Bool→enum） | P4 | snd-wiring の雛形（game-starter に art/ と SoundNames） | どちらも game-starter・-3d を直すので、同じ回にまとめて雛形の門（reference・render）を 1 回で通す。中身はそれぞれの計画が持つ |
| 音の文言 | — | snd-wiring | S3 は関係なし |

## 3. 打ち手ごとの種類

| # | 種類 | 承認 |
|---|---|---|
| P1 | **go**（internal/precommit の出力の並び。判定は変えない） | 人の承認 |
| P2 | **go**（cmd_check.go・launcher・jargon と doc-refs の作業ツリーモード） | 人の承認 |
| P3 | データ（hooks.json）＋ go 小 | E へ移す |
| P4 | データ（game-starter・-3d の src/test、agents-pack/guide に gate 節） | 不要。ただし雛形の絵の門は通す |
| P5 | go 小（internal/reference） | 後回し |

engine/・engine_world の拡張は無し、で正しい。

## 4. 測り（成り立たせるための直し）

- 起点が無い: S2 の終わりの写しはまだ無い。S2 の A'（打ち手なし、s1end-b から）を流す時に、**最初の flow 緑の所と、全 flow 緑の所の 2 つで写しを取る**と頼み文に書く。S3 の起点は「全 flow 緑」の方にする（最初の 1 本で切ると flow 直し 7 応答が S3 に混じる。本文の「境目の感度」の通り）。
- 本数: 「A は 1 回」と「2 回ずつ」が矛盾。A・B とも 2 本（計 4 本）。java は 2 本までなので A を 2 本並べ、その後 B を 2 本。
- 終わり: commit が通った tool_result で切る（本文どおり）。後始末の文書は別に数える。
- 合否（案）:
  - commit の試行 ≤ 2 回（A は 8・5）。
  - 担当が自分で lint-flixlint や precommit の出力を `tail`・`grep` で絞った呼び ≤ 1。
  - 門と先取り lint の応答の合計が A の半分以下。
  - **同じ規則が同じ数だけ止めている**（B で止めた規則の集合が A と同じか多い。少なければ門が弱まったと見て不合格）。
  - P2 を入れた場合は、S2 の起点から流して S2 の応答が A' を上回らない（1-3 の雑音の確かめ）。
- 絵は触らない担当にする、は良い。

## 5. 決まりの点検
- 門を弱めない: P1 は出力の並び・P2 は知らせで、判定は変えない。合否に「止めた規則の集合が同じ」を入れて担保する（4 章）。
- 配る AGENTS.core に足さない: P4 は雛形と guide。可。
- layers.json の例外・Mod 名の変更: 無し。
- テンプレは game-starter・-3d だけ: 可。

## 6. 人へ聞く点
1. 順番を P1 → D → P2（E の第一歩）にしてよいか。P1 と P2 を 1 回で入れる案（本文）は、効き目の切り分けができない。
2. P2 で出す規則を「書きかけでは立たない物」に絞るか、全部を件数だけで出すか。
