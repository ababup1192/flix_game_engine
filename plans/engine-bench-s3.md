# S3 終盤（S2 の後 → テスト・門を通して commit）の測りと打ち手（第 4 版）

読むだけの調べ（記録 jsonl・go/・bin/lint-rules/）。道具は回していない。数字の出し方は plans/engine-bench-s3.notes.md。

## 1. 事実の表

S3 の始まり = 最初に game の flow が `flow run` で通った tool_result（RPG 32.5 分 resp154・PF 18.6 分 resp98）。Godot・Unity は無い代わりに、最初に自動テスト（ヘッドレス）を走らせた結果の後。終わり = 最後の「できた」。

| 回 | S3 の分 | 応答 | cache 読 | 出力 tok | 全体（分・応答） |
|---|---|---|---|---|---|
| flix RPG | 6.8 | 49 | 11.0M | 34k | 39.3・203 |
| flix PF | 8.9 | 39 | 12.7M | 24k | 27.5・137 |
| Godot RPG | 7.2 | 25 | 5.2M | 21k | 22.6・43 |
| Godot PF | 10.9 | 20 | 3.9M | 18k | 29.2・35 |
| Unity RPG | 11.0 | 16 | 4.1M | 18k | 32.7・41 |
| Unity PF | 3.3 | 13 | 2.4M | 10k | 17.5・32 |

- 分は S3 では差が無い（flix は 1 応答が速い）。差は**応答数と cache 読**（flix は Godot の約 2 倍・Unity の 3〜4 倍）。S3 の増分は RPG +24〜33 応答・PF +19〜26 応答。
- Godot・Unity は commit も門も無い（記録に git commit 0 回）。自動テスト＋絵を見る＋DONE.md で終わる。比較は「門ぶん」が丸ごと上乗せ。
- 境目の感度: RPG の flow は最初の 1 本（title・1 フレーム）で境目を切った。全 flow が通った所（36.5 分）で切ると S3 は約 3 分・17 応答に縮み、gate の割合が上がる。

### S3 の応答の内訳（手分類。1 応答 = 1 つに数える）

| 内訳 | RPG（49） | PF（39） |
|---|---|---|
| commit・pre-commit の門 | 11（resp191-201） | 8（128-135） |
| lint-flixlint を commit 前に自分で流して直す | 6（166-171） | 8（106-113） |
| テストを書く・直す | 6 | 3 |
| flow を直す・走らせる | 7 | 0（S2 内） |
| 調べる（api・refactor・docs） | 3 | 0 |
| 後始末の文書（AGENTS.local・README・DONE・NOTES・SPEC） | 7 | 2 |
| 絵を見る | 3 | 4 |
| バランス・ステージ調整 | 4 | 1 |
| コンパイル往復 | 0 | 3 |
| reference 更新・rm の待ち | 0 | 8（119-126） |
| 計画・recap | 2 | 2 |
| 文：計 | 49 | 39 |

門に関わる応答は RPG 17（35%）・PF 16（41%）。S3 の増分（上記 +19〜33）の過半はこれ。

### 往復の上位 3 原因

1. **門を小出しに見た**（RPG 11・PF 8 応答 = 計 19）。precommit は全検査を 1 回で出す作り（途中で止めない）だが、記録では (a) `git add` 抜きで commit（RPG 191）、(b) `tail -15`・`grep|head -40` で自分で絞って、止めた規則の一部しか見えない、が重なり 5〜8 回に分かれた。
   - RPG の止め: jargon（「札」）→ doc-refs（doc の注に呼び手）→ doc-shape（schema.json が無い Doc 2 本）→ list-sort-quadratic → pair-construct。commit 試行 8 回。 jargon-ok: 止めた語そのものを記録している
   - PF の止め: doc-refs → state-shape.bool-fields（Input の Bool 4 個）→ quadratic（List.exists の入れ子）。commit 試行 5 回。
   - 止めない知らせ（sprite の注意 34 件・jargon の注意 81 件・doc-by-hand-or-codec・perf-near-scan）が出力の大半で、止める `!!` が埋もれる。
2. **lint-flixlint を commit の前に流して直す**（RPG 6・PF 8 = 計 14）。pub-no-caller（RPG 21 か所・PF 4）・test-calc・test-branch（RPG 13・PF 十数）・view-no-world（PF 4）。1 件 3 行の出力を `tail`・`grep`・for ループで 4〜6 応答かけて読み、`pub` を外す perl で直し、それで出た「未使用 def」を check で見つけて消す、と二段で直している（RPG 168→169→170→171）。flixlint は compile 1.7 秒＋走査 0.4 秒で、check と同じ型検査の上に乗る安い検査。
3. **reference と後始末**（PF 8・RPG 7）。PF は starter 由来の古い reference（main.png・walk.png）を消すのに `rm` が `rm -i` の別名で 120 秒止まり 5 応答・約 3 分（121-125）。これは bench の端末の別名のせいだが、`reference update` が消えた場面の png を片付けない穴でもある。後始末の文書は RPG 7 応答（AGENTS.local・README・DONE・NOTES を別々に）。

その他: .flix の直しは **Edit 0 回・Write 3/2 回・Bash の python/perl 置換 11/9 回**。PostToolUse の hook-art-edit は matcher が `Write|Edit` なので、書き込みの約 8 割を見逃す。

### 出力の大きさ（人の追加の問い）

tool_result の字数（S3 内）:

| 回 | 合計 | 上位 | 以後の応答ごとに残る分（字数 × 残りの応答数） |
|---|---|---|---|
| RPG | 35k 字 | lint-flixlint の tail 3.2k（resp166・以後 37 応答）、README 2.6k、SPEC 2.6k、for loc 2.1k、test 1.8k、precommit 1.7k | 全部で約 924k 字・上位 6 本で約 401k 字 |
| PF | 22k 字 | lint-flixlint 2.9k・2.9k・1.4k（resp106-108）、check.log 1.5k | 全部で約 455k 字・上位 6 本で約 290k 字 |

- flix の担当は出力を自分で `tail`・`grep`・`head` で絞るので、S3 の tool_result は小さい（11M の cache 読に対し残留は数 %）。**S3 で効くのは出力の大きさより、絞った結果見えなかった物を取りに行く往復**。スパイク B の commit のように絞らずに出ると約 1 万字（jargon 81 件・sprite 注意 34 件が大半）。それは大きく見えるが、絞りで往復が増える方が高い。
- 結論: 出力を絞る案は入れる。ただし「担当が自分で絞る」ではなく**道具が絞る**（止める物だけ全部・知らせは数だけ・全文はファイル）。担当が grep で絞る動機を消す。

## 2. 打ち手の候補

門は弱めない（判定は変えない。出す時期を早める・まとめる・直し方を 1 本にするだけ）。

### 2.1 結果の形（責務の分け）

| 物 | S3 | 他 | 責任を持つ所 |
|---|---|---|---|
| 結果の形 | P1b | 既にある checkres（外のリポ flixlint v0.10.0・docs/check-results.md）・D の Report（plans/check-fix-hints.md） | **D の Report は D の中の形のまま。外へ出す口（--json）だけ checkres の並びにそろえる**（D の Report は「根・ファイルごと・畳んだ組・処方箋」の入れ子で、1 件の並びでは持てない）。checkres の Where は file・line を持たない（3 章の人へ聞く点 2） |
| check の後に門を知らせる | P2 | E（裏で check・lint が走り problems.md に貯まる） | P2 は E の一部。出し方（いつ・どこへ）は E が決める |
| Bash 置換を拾う hook | — | E（mtime 方式） | E |
| 止まりやすい形の正解（P4） | P4 | snd-wiring の雛形 | 同じ回にまとめて雛形の門（reference・render）を 1 回で通す。文言は 2.2 の表から作り 1 か所にする |
| 未使用 def（check で出る） | — | D の処方箋（`Unused definition`） | D。P2 には置かない |

### 2.2 規則の 3 分け（P2 の線は「書きかけで一時的に立つか」1 本）

対象 = precommit.json の checks 29 本＋lint/rules.flix の 7 本＋doc-refs の code 4 つ。

| 分け | 規則 | 理由 |
|---|---|---|
| ① 出す（書いた時に立ち、配線しても消えない・後で直すほど高い） | forbid（list-sort-quadratic・pair-construct・java-regex・view-text-literal ほか）・quadratic・state-shape（bool-fields ほか）・record-wrap・verb-names・hoist・fallback・tailcall-loop・view-perf・flix-reserved・value-discard・view・f32・z-table・enum-catch-all・max-lines・jargon（**error のみ。warn は③**）・doc-refs.caller・doc-refs.line・flixlint の view-no-world・rule-to-view・module-cycle・test-calc・test-branch・test-shipped-doc | test-calc・test-branch・test-shipped-doc は書いた瞬間に正しく立つ（期待値を計算で出す・分岐・出荷 JSON を読む）。直す方が安いのは書いた直後。view-no-world は後で直すほど呼び手が増える。多い時は「上位 N 件＋ほか n 件」で抑える |
| ② 件数だけ（配線・後の作業で消えうる。直し方つきの表は commit の前 = P1） | pub-no-caller・doc-refs.name・doc-refs.file（SPEC・NOTES に先に書いて後で作る間は立つ。`plannedMarks` で除ける）・doc-shape の schema.json 無し（Doc を作ってから `bin/fge task doc-schema` までの間） | 書きかけの間だけ一時的に立つ |
| ③ 出さない | jargon の warn（81 件・S3 の雑音の主因）・sprite の注意・perf-near-scan・lint-forbid の知らせ（`??`）。palette・ui-overflow・sprite・anim は hook-art-edit が書いた直後に担当済み。layers・shape-stale・web-check は索引か JVM が要り重いので commit のみ。makefile-dup・notes-rotate・yarn は S3 で止めていない | 止めない・別の道・重い |

gate には lint の本文以外の止めもある（precommit.go の gate）。表に入れる:

| 分け | 物 | 理由 |
|---|---|---|
| ① 出す | referenceDrift（絵の差。stat と時刻だけの安い検査。PF の reference 8 応答の近く）・use-engine の toml・ステージした画像 | 書いた物に立ち、後で直すほど戻りが大きい |
| ② 件数だけ | docsSync（`make -q check-docs-sync`。書きかけの文書で一時的に立つ） | 文書を直せば消える |
| ① 出す（本文を規則 id で数える） | project.json の precommit = lint-flixlint（runLocal） | 3-3 のとおり P1a と同じ扱い |

注: f32・max-lines・enum-catch-all は engine の場所にしか当たらない（ゲームでは立たない）。

pub-no-caller の直し方 1 行は分ける: 呼び手が中にも無ければ `bin/fge refactor remove-dead`、中にあれば `make-private`（RPG 168→171 の二段直しはこの分けが無かった）。

### P1a. precommit が止めた検査の本文だけを末尾にまとめる（go・小・checkres は使わない・人の承認）
- precommit は各検査の `c.ID` と終了コードを持ち、本文は `runLint`（precommit.go:250）が一度貯めてから書く。だから: **終了コード ≠ 0 の検査の本文を末尾にまとめて全部出し、止めなかった検査の本文は build/precommit.log へ回して「N 本・M 行・全文 build/precommit.log」の 1 行にする**。止めと知らせを混ぜて出すのは jargon（error と warn）だけなので、そこだけ分ける（sprite は門の止めでなく雑音側）。
- gate の検査以外の止め（referenceDrift・docsSync・runLocal）も同じ末尾の塊に入れる。runLocal の lint-flixlint は、bin/fge が受けた本文を規則 id で数え（1 件 3 行の形は決まっている）、止めたら全文・規則ごとに 1 行の件数。flixlint 側の形は待たない。
- 往復の原因 1（小出し 19 応答）は「止めた物が雑音に埋もれる」と「担当が tail で切る」で、P1a でほぼ届く。**B の実走は P1a で先に回す**。判定は変えない。engine/・engine_world の拡張ではない。

### P1b. 止めた規則を checkres で返す（go・中・P1a の後・人の承認）
- 形は checkres（docrefs・stateshape・px・snd・tickets が返している）。jargon・quadratic・forbid・doc-shape を返すには code の登録（`checkres.New` は登録した code だけ。無いと panic）と docs/check-codes.md の更新が要る。
- **位置の持ち方**: checkres の Where は sprite・frame・x・y・cells・ms・channel だけで file・line が無い。docrefs は `path:行` を `Cause.Script` に入れて代用している（docrefs.go:577-580）。選ぶ: (a) その前例に従う（版上げ不要・欄の意味がずれる）、(b) flixlint の Where に File・Line を足して版を上げる（外のリポの release が先に要る）。推しは (b)。P1b の前でよい。
- P1b の目的は D・E と同じ --json の口にそろえること。S3 の往復を減らすのは P1a で足りる。

### D. check のエラー行ごとの処方箋（plans/check-fix-hints.md・別の計画）
- Report は D の中の形のまま持ち、--json の口だけ checkres にそろえる（2.1）。S3 では PF のコンパイル往復 3 応答・未使用 def に効く。持ち主は D。

### P2. check が通った後に、②③を除く出す物と②の件数を知らせる（go・中・E の第一歩・人の承認）
- 出す = 2.2 の①（直し方 1 行つき）＋②（件数 1 行）。③は出さない。
- 作業ツリーのモードの go（抜けやすい点）:
  - jargon（go/internal/jargon/jargon.go:334）・quadratic（quadratic.go:189）・hoist（hoist.go:226）・viewperf・fallback（fallback.go:262）・tailcall-loop は **自分で `git diff --cached` を読む**。doc-refs は差分を読まず、渡されたファイルを見るだけ（ステージに絞るのは precommit の `stagedFiles` :114）。
  - 直す所 = 「precommit の対象の選び方（stagedFiles）」＋「差分を読む 6 本」。6 本に別々のモードを足さず、**差分の取り方を 1 か所**（precommit が diff を取り、各検査へ渡す）にまとめる方が小さい。
  - `git diff HEAD` は**未追跡のファイルを含まない**。ベンチのゲームは S1・S2 で書いた src/*.flix の多くが新規で、`git add` するまで未追跡。`git ls-files --others --exclude-standard` を足し、未追跡は全行を + 行として扱う（forbid.go:463・lintconf.go:115 が既にこの形）。`git add -N` は index を変えるので使わない。
  - **commit の時の判定は今のまま（--cached）**。知らせのモードを足すだけで、門は弱めない。
- **P2 は commit の道も書き換える**（差分の取り方を 1 か所にまとめると、6 本が自分で `--cached` を読まなくなる）。だから新旧比べが要る（3 章）。6 本を precommit の外から呼ぶ道（`make lint ONLY=quadratic`・単体の `bin/fge quadratic`）は今の `--cached` を既定のまま残す。
- 費用: pub-no-caller・test-calc・test-branch などは flixlint を流さないと出ない。check のたびに足すと compile 1.7 秒＋走査 0.4 秒。check の型検査の結果を使い回せるかは実装者が確かめる。使い回せない間は、flixlint 系は `bin/fge check --gate` を明示した時だけにする。
- 副作用の確かめ: S2 の応答数が打ち手なしを上回らないこと。

### P4. game-starter・game-starter-3d の雛形と guide に、止まりやすい形の正解を置く（データのみ・承認不要）
- **flixlint（14 応答）を減らすデータだけの手**: 直し方の文は game-starter の lint/rules.flix（pub-no-caller :168・test-calc :179 ほか）にある。pub-no-caller の文を 2.2 の分け（呼び手が中にも無ければ remove-dead・中にあれば make-private）に直し、test-calc・test-branch の文に「期待値は Doc の既定値か直の値で書き、本体が返す値をそのまま assertEq で比べる」の正解の例を足す。game-starter・-3d の 2 本だけ。承認不要。
- test/ に test-calc・test-branch を通す形の例 1 本、`pub` を外す書き方、`bin/fge task doc-schema`、Resources.mapWorld・Sort.sortStableBy・Bool 欄は enum の例。`bin/fge guide gate` に 2.2 の表から作る「止まる規則と 1 行の正解」。配る AGENTS には足さない。雛形の絵の門を通す。

### P5. `reference update` が消えた場面の png を片付ける（go・小・後回し）／ベンチ端末の直し
- engine の穴は png が残ることだけ。`alias rm='rm -i'` の 120 秒待ち（PF 5 応答・約 3 分）と S2 の heredoc の 2 分止まりは端末側で直す（測りの前提）。

### 見込みの数え方
- 門と先取り lint の合計: RPG 17＋6＝23、PF 16＋8＝24（重なりなし）。
- P1 と P2 は同じ commit 側の再取得（約 7〜8 応答）を狙う。足し算にしない。直す応答そのものは残る。先取り lint 1〜2 回・commit 試行 1〜2 回（A は RPG 8・PF 5）。**上限の見込み: RPG 23→約 10、PF 24→約 10（消える分は各 約 13〜14）**。内訳は P1 で約 7〜8、P2 の上乗せ約 3〜5（flixlint を check の後に流せる時の数。`--gate` を明示した時だけなら上乗せはほぼ 0）。P2 の雑音で S2 が増えれば差し引く。
- P4 の分は上の数と一部重なる。別枠にせず「B で止める規則の数が減る」を結果として見る。

### 推し順
**P1 → D → P2（E の第一歩）**。P1 は commit の時だけ出るので S1・S2 に雑音を足さず、checkres の並びを作る。D が同じ形で check に出し、P2 は同じ表を作業ツリーへ流す差分。P4 は並行してよい。

## 3. 測り方（S3 スパイク）

- 起点: S2 の終わりの写しは spike/ に無い（a・b・c1・c2・s1end-b のみ）。S2 の打ち手なしの回（A'、s1end-b から）を流す時に、**最初の flow 緑と全 flow 緑の 2 か所で写しを取る**よう頼み文に書く。S3 の起点は「全 flow 緑」の写し。
- 同じ頼み文（「テストと門を通して commit まで」）。終わり = commit が通った tool_result。後始末の文書は別に数える。
- 本数: A（打ち手なし）2・B（P1 入り）2 の計 4 本。java は 2 本までなので A を 2 本並べてから B を 2 本。次に P2 を入れた C を 2 本。
- 数える物: 分・応答・cache 読・commit/precommit の試行・lint-flixlint の取りに行き回数・「絞った結果、同じ検査を取り直した回」・上の内訳表の項目。
- **古い bin/fge は止めた規則を出さない**（本文を流して最後に「止めました」だけ）。比べられるのは終了コードだけなので、**precommit.json の checks を 1 本ずつ、古い bin/fge の各サブコマンドで同じ入力へ流し、終了コードを並べて止めた検査の集合を取る**。新しい方は止めた規則の表（P1a の塊）と突き合わせる。
- **門の判定の不変は実走でなく決まった入力で測る（実走の前に出せる）**: precommit の testdata と、ベンチの最後の commit の写し（git の中に在る）に（記録から各試行の時点の差分を復元するのは、置換前の全文が記録に無い所があるので「取れた物だけ」。referenceDrift は mtime を見るので写しで再現しない）、**古い bin/fge と新しい bin/fge の precommit を同じ入力で当て、終了コードと止めた規則が一致**すること（P1 は並びだけなので完全一致、P2 は --cached の時に一致）。D の「オフラインの予行」と同じ考え。
- 実走の合否:
  - commit の試行 ≤ 2 回（A は 8・5）。
  - 絞った結果、同じ検査を取り直した回 ≤ 1。
  - 門と先取り lint の応答の合計が A の半分以下。
  - C の最後の commit は古い precommit でも通る（知らせで先に直しただけで、門を迂回していない）。
  - P2 入りは S2 の応答数が A' を上回らない。
- 「止めた規則の集合が同じか多い」は実走の合否に使わない（P2 が効くほど小さくなる矛盾）。
- 前提: 端末の `rm -i` を外す。絵は触らない担当にする。

## 4. 人へ聞く点

1. P1 を P1a（止めた検査の本文を末尾に・残りは log へ・checkres 無し）と P1b（checkres で返す）に分け、P1a から入れてよいか。推し: はい（S3 の往復は P1a で足りる。B の実走を早く回せる）。
2. checkres で位置（path:行）をどう持つか。推し: flixlint の Where に File・Line を足して版を上げる（P1b の前でよい）。代案は docrefs の前例どおり `Cause.Script` に入れる。
3. D とは「Report は D の中の形のまま、--json の口だけ checkres にそろえる」で合意するか。推し: はい。
4. 順番 P1a → D → P2（P1b は後）と、P2 の出す規則を 2.2 の線にするか。推し: はい。
5. P1a・P2 は go の変更（人の承認）。P1a から入れてよいか（判定は変えない）。推し: はい。

## 人の決め（2026-12-07）
- 推しどおり: P1a → D → P2（P1b は後）。位置は flixlint の Where に File・Line。D とは --json の口だけそろえる。go の変更を承認。
