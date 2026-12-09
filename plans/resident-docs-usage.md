# 常駐文書（AGENTS.md・AGENTS.local.md）の使われ方 — ベンチ 7 回目の記録から

読むだけの調査（java・go・make は未実行）。数え方と再現の置き場は `plans/resident-docs-usage.notes.md`。

## 結論

- **AGENTS.local.md は別に読み込まれていない。** `CLAUDE.md` は `@AGENTS.md` だけで、local の中身（約 2.3k tok）は AGENTS.md の 58〜92 行と 132〜161 行へ inline 済み。常駐は AGENTS.md の約 7.8k tok（記録の instructions 添付で 7.9k）。local を削る = AGENTS.md を削ること（`make sync-agents` で反映）。
- 常駐文書の損: f1 105 応答 × 7.9k = 約 830k tok、f2 140 応答 × 7.9k = 約 1.1M tok（200 応答なら約 1.6M tok）。
- **削ってよいと記録が言える物 4,345 tok**（常駐の約 55%・200 応答で約 869k tok）。推測だけで削る物がさらに 918 tok（合計 5,263 tok・約 67%）。
- うち強い証拠のある 7 つ（A04・A19・A21・A24・A26・A31・A38）だけで 2,998 tok（常駐の 38%・200 応答で約 600k tok）。
- 上位: ① guide の節 15 行（1,490 tok）② 地図（311）③ スキル一覧（300・skill_listing と重複）④ メタ行（239）⑤ `.flix` 表の未使用 8 行（370）⑥ View の決まり（237）⑦ 画風・固有原則の仮置き（約 340）⑧ よく使う口（約 250）。
- **「防いだ」と言える行は 1 つだけ**: 雛形の test を最初の check の前に `git rm`（L145・166 tok）。行の無い 5 回目 f2 に `test/TestDocRow.flix` 由来の NG 83 件（12:03:16）があり、行のある 6・7 回目は 0 件。
- **判定できなかった行 7 行**（A06・A08・A09・A12・A33・A35・A36。計 659 tok）。
- 文書以外の大物: 開始 20 秒の `cat src/*.flix` → Read 全文（10k tok）は 1 本で文書全体と同じ損（f1 906k・f2 851k）。地図の行はこれを止められていない（A19・D 節）。

## 前提と数え方

- 対象: 7 回目 f1 `6c15501a`（完成・105 応答・DONE.md あり）と f2 `8572cef5`（14:13:43Z にユーザー中断・140 応答・DONE.md なし）。開始時点の文書は f1・f2 で同一（AGENTS.md 25,127 B・AGENTS.local.md 7,454 B。出発点コミットで確認）。
- 重さ: 和文 1 字 = 1 tok・ASCII 3.5 字 = 1 tok。全体の概算 7,854 が記録の instructions 添付の概算 7,926 とほぼ一致。損 = 重さ × 応答数（f1 ×105・f2 ×140・予定 ×200）。
- 文書の版は記録の instructions 添付から復元できる。**行の有る無しの見比べ（A/B）に使った**: 4 回目 6,050 tok（書き方の決まり無し）→ 5 回目 6,453（+書き方）→ 6 回目 6,619（+git rm）→ 7 回目 7,796（+地図・Doc の欄・View の決まり・よく使う口）。
- 分類: 使われた / 機会はあったが従われなかった / 機会が無かった / 防いだ / 判定できない。f1 と f2 で割れた時は両方書いた。「防いだ」は、行の無い（古い）版で起きた失敗が行のある版で起きていない時だけ。
- 推しの根拠は「証拠」（記録の時刻・回数があるか、行なしの版との比較がある）と「推測」（記録から数えられない）を分けた。

## A. 行ごとの表（AGENTS.md の全行を 43 のまとまりに分けた）

| # | 行（短く） | 行番号 | 重さ tok | 損 f1 / f2 / ×200 (k tok) | 分類 | 証拠 | 推し | 根拠 |
|---|---|---|---:|---|---|---|---|---|
| A01 | 生成コメント（編集しないで） | 1 | 66 | 7 / 9 / 13 | 機会が無かった | 担当が参照する行ではない（2 本とも触れず） | 削る | 推測 |
| A02 | 共通部の説明・lint の注意・AGENTS.local.md に書く | 3,5-7 | 167 | 18 / 23 / 33 | 機会が無かった / 判定できない | L5 の「AGENTS.local.md に書く」は読ませる誘導になっている（下の B 節: 2/2 が冒頭で `cat AGENTS.local.md | head -50`・各 1,770 tok・常駐と同じ中身）。他は 0 参照 | 削る（L5 は「下半分がそのまま AGENTS.local.md」と 1 行に） | 推測 |
| A03 | `.flix` 表: show（本文）・outline（目次）・usages --label（欄） | 9,11-12,14,15,18 | 199 | 21 / 28 / 40 | f1 従われず / f2 使われた | 7 回目 refactor: f1 show 1 のみ・f2 show 8・usages 5・outline 1。ゲーム側の .flix を grep/cat/sed -n/head で読んだ手は f1 約 25・f2 約 28（開始 20 秒の全文 cat 2〜3 本を含む）。hook の拒否・案内（B 節）が同じ道具を教えている | 残す | 証拠 |
| A04 | `.flix` 表: search・context・usages <Mod>・pattern・--unused・--numbered・--cached と L24 の注 | 13,16,17,19-22,24 | 370 | 39 / 52 / 74 | 機会はあったが従われなかった（7 回目 0 回） | 7 回目 search・context・usages <Mod>・--unused・--numbered・--cached は f1/f2 とも 0 回（5 回目 f1 の search 2 回のみ）。PreToolUse の拒否が「refactor outline/show」を出す（f1 3・f2 3） | 削る（拒否 hook に任せる） | 証拠 |
| A05 | 文書の引き方（guide・module・api・src・見出し grep） | 26-30 | 183 | 19 / 26 / 37 | 使われた | guide f1 4・f2 8、api f1 26・f2 24、`grep -n '^#'` f2 3・f1 0、module 0/0・src 0/0 | 残す（module・src の言及は 0 回） | 証拠 |
| A06 | エンジンにある物を自前で書かない・templates が正 | 32,34-36 | 175 | 18 / 24 / 35 | 判定できない | plugin list/add は 2/2 が実行（下の A07）。メニュー・当たりを自前で書いたかは記録から数えられない | 残す | 推測 |
| A07 | `.flix` を書く前に `bin/fge plugin list` | 37 | 43 | 5 / 6 / 9 | 使われた | f1 13:41:46・f2 13:41:45（開始 15 秒）に実行。`plugin add save` 2/2・`grid-move` f2 | 残す | 証拠 |
| A08 | 言葉は業界の語・名前の動詞（load/build/with/to/as） | 38-40 | 147 | 15 / 21 / 29 | 判定できない | 命名の失敗は記録に出ない。is/get は lint が止めると L40 自身が書く。会話ポリシーは engine を直す人向け | 削る | 推測 |
| A09 | 取り違えは型で止める（pub mod の非 pub enum・Sfx[Shot]） | 41-42 | 91 | 10 / 13 / 18 | 判定できない | f2 が `Cue.Sfx` の enum・f1 が `Pad.Dir` を書くが、行が理由かは区別できない | 削る | 推測 |
| A10 | データは Doc・振る舞いはコード | 43-44 | 95 | 10 / 13 / 19 | 使われた（行の効果は判定できない） | f1 Doc 4 本＋JSON・f2 Doc 2 本＋JSON を作る。SPEC と Doc の欄の節も同じ方向 | 残す | 推測 |
| A11 | テストはルール・進行・収支だけ・期待値は Doc から | 45 | 52 | 5 / 7 / 10 | 機会はあったが従われなかった | pre-commit の lint が 2/2 で止めた: f1 test-calc・test-branch（14:07:25・14:09〜10）、f2 test-calc・test-branch・test-shipped-doc（14:07〜14:09）。行はあったが予防にならず、lint の hint が直し方を出す | 削る（quality-assurance スキルと lint に任せる） | 証拠 |
| A12 | 生成コードは初学者が読める形に | 46 | 50 | 5 / 7 / 10 | 判定できない | 記録から数えられない | 削る | 推測 |
| A13 | NOTES.md を書く・広い探索はサブエージェントへ | 47 | 59 | 6 / 8 / 12 | f1 使われた / f2 機会はあったが従われなかった（未完） | f1 NOTES.md を作り（git A）・批評のサブエージェント 1 本。f2 は NOTES.md 無し・サブ 0 本（14:13Z に中断） | 残す | 証拠 |
| A14 | 絵を描く前に drawing.md・pixel-art・敵を図形と乱数で作らない・別担当が批評 | 48-50 | 140 | 15 / 20 / 28 | 使われた（hook と重複） | f1 drawing.md 全文 cat 13:42:14・f2 見出し grep 13:42:24、pixel-art 配下（SKILL.md・character.md など）を開いた手 f1 3（批評依頼文の名指し 1 を含む）・f2 6、rounds snap f1 2・f2 1、別担当の批評は f1 1 本・f2 0。PostToolUse の「絵を描く View を書きました。drawing.md を先に読め」が同じ内容を 1 回だけ出す（2/2 で既読後に出た） | 書き直す（1 行へ） | 証拠 |
| A15 | 作業前に当たるスキルを読む・サブには名指しで | 51-52 | 91 | 10 / 13 / 18 | 使われた | SKILL.md を開いた手: pixel-art f1 3・f2 6、flix-docs f1 1、quality-assurance 1/1。f1 の批評依頼文に「まず .claude/skills/pixel-art/SKILL.md を読む」と名指し | 残す | 証拠 |
| A16 | フックの無いエージェントは手で（status・check・make hooks） | 53 | 65 | 7 / 9 / 13 | 機会が無かった | hook が動く環境。SessionStart・PostToolUse の自動 check が 2 本で 20 回超発火。担当が手で打った `bin/fge status` は f2 の 1 回のみ | 削る（フックの無い側向けの文書へ） | 証拠 |
| A17 | java -jar を叩かない・mvn-cache-share・スキルの実体 | 54-55 | 105 | 11 / 15 / 21 | 機会が無かった | `java -jar` 0 回・status に mvn の行は出ず `mvn-cache-share` 0 回 | 削る | 推測 |
| A18 | engine の docs/ は Makefile の ENGINE | 56 | 29 | 3 / 4 / 6 | 使われた（弱） | f2 は `ENGINE=…` で docs/px-ops.md・docs/novel.md の見出しを読む 3 回。f1 は `make -p | grep ENGINE` を hook が止め、hook が場所を返した | 残す | 証拠 |
| A19 | 雛形のファイルの地図（全文は読まず outline・show） | 58-62 | 311 | 33 / 44 / 62 | 機会はあったが従われなかった | 2/2 が開始 13〜20 秒で `cat src/*.flix src/doc/…`（31〜33KB）→ Read で全文再読み（10k tok）。行の無い 5・6 回目も同じ手順で、書き始め前の src 読みは 5 回目 4/4・6 回目 8/7・7 回目 5/3 と減らず。f1 は開始 `ls`、f2 は `ls src src/* assets`・`wc -l src/*.flix` でファイル一覧を取り直している | 削る | 証拠 |
| A20 | Doc の欄: DocField の例・種類・Doc を足す手順 | 64,66-69 | 257 | 27 / 36 / 51 | f1 使われた / f2 従われず（doc-schema） | 形（Rec + Doc + spec）は 2/2 が踏襲。ただし手本の GameDoc.flix を開始 20 秒で全文 cat 済み＝重複。f1 は DocField を `fge api` で引き直し（13:45:12）、`///` の誤配置で 3 件の根（13:47:35）。`bin/fge task doc-schema` は f1 2 回・f2 0 回（手書きの schema → 14:06:17 に TestDocs が止めた） | 書き直す（L64・L69 の 2 行へ） | 証拠 |
| A21 | View の決まり（View は World を取らない・規則は View を呼ばない） | 71-76 | 237 | 25 / 33 / 47 | 機会が無かった / 判定できない | lint view-no-world・rule-to-view が違反を出した記録は 5〜7 回目の 6 セッションで 0 件（行の無い 5・6 回目も 0）。さらに雛形の View.flix 自身が「部品から World を読まない（view-no-world）。読むのはこの In だけ」とコメントで持ち、6/6 が開始 20 秒で全文 cat 済み＝同じ内容が手元に 2 重 | 削る（lint の hint に任せる） | 証拠 |
| A22 | よく使う口（List/Option/Map/String/Int32/Color/Render/TextDraw/PxSprite の書き方） | 78-84 | 370 | 39 / 52 / 74 | 機会はあったが従われなかった（部分） | 載っている TextDraw・PxSprite.drawQuad を 2/2 が `fge api` で引き直す。載っていない Int32.modulo/remainder（f1 13:49:44）・List.mapWithIndex・Map.update（f2 13:52:06 で標準の .flix を grep）を調べる。`fge api` の回数・使った API の数は行の無い 5・6 回目と同じ。7 回目の Undefined name に載っている名前は 0 件（Char.toInt32・World.begin・Saving） | 書き直す（引き直された名前だけ 1 行へ） | 証拠 |
| A23 | このゲームの画風（雛形の仮置き「画風 B: 4 色・液晶の濃緑」） | 86-91 | 260 | 27 / 36 / 52 | f1 使われた（遅い）/ f2 従われず | f1 は全部描いた後の 14:06:13 に書き換え（style-interview は呼ばず）。f2 は最後まで仮置きのまま＝24 色の絵に「ThemeDoc の 4 色だけ」が居座る。SessionStart の「[画風] 未定 → /style-interview」に従った担当は 0/2 | 書き直す（仮置きは「未定。描く前に決めて書く」の 1 行） | 証拠 |
| A24 | 配られているスキルの一覧（11 行） | 93-105 | 300 | 32 / 42 / 60 | 使われた（重複） | 同じ 11 本が skill_listing の添付（約 7.5k tok）に説明つきで常駐（添付の中身を確認済み）。スキルは cat SKILL.md で開かれている | 削る | 証拠 |
| A25 | 早見表の引き方の説明・分野の変え方 | 107-110,130 | 181 | 19 / 25 / 36 | 使われた | guide 4/8 回。節の一覧は f2 が `bin/fge guide`（引数なし）で取得（13:41:45） | 書き直す（「一覧は bin/fge guide」の 1 行へ） | 証拠 |
| A26 | guide の節 15 行（ui・look2d・input-platform・test-flow・perf2d・check・3d×5・web・novel・web-publish・tools） | 111-129 のうち 15 行 | 1490 | 156 / 209 / 298 | 機会が無かった / 使われず | 7 回目に引かれた節は talk・plugin・time-audio・2d-pixel の 4 つだけ（f2 は list・core・語 1 回）。語で引いたのは f2 1 回（mapWithIndex）だけ。行の約 3 割が 3D・web・ノベルの語 | 削る（一覧は `bin/fge guide` で引ける） | 証拠 |
| A27 | guide の節 4 行（talk・plugin・time-audio・2d-pixel） | 113,117,119,127 | 268 | 28 / 38 / 54 | 使われた | 2/2 が開始 10 秒前後（f2 13:41:47・f1 13:41:53）に 4 節とも引く | 残す（または A25 の 1 行へ統合） | 証拠 |
| A28 | このゲーム固有の設計原則（仮置き・例 2 行） | 132-140 | 156 | 16 / 22 / 31 | f1 使われた / f2 従われず | f1 14:06:13 に書き換え・f2 は仮置きのまま。例の「画面に文字を出さない」「プレイヤーは死なない」は RPG の SPEC と衝突 | 書き直す（仮置きは 1 行） | 証拠 |
| A29 | 書き方: 1 モジュール 1 Write・書き終えるまで check しない | 142,144 | 96 | 10 / 13 / 19 | 使われた（効果は判定できない） | 担当が打った最初の `bin/fge check` は f1 13:58:02・f2 14:01:41＝モジュールを書き終えた後。ただし PostToolUse の自動 check が Write ごとに走り、NG 153・191 件の赤は 2/2 で出た（f1 6・f2 5 回）。hook が出した NG の最大件数は 4 回目 124 → 5 回目 201 → 6 回目 180 → 7 回目 191 で減っていない | 残す | 推測 |
| A30 | 書き方: 雛形の test を最初の check の前に git rm | 145 | 166 | 17 / 23 / 33 | 防いだ | 5 回目（行なし）f2 12:03:16 NG 83 件 `test/TestDocRow.flix`。行のある 6・7 回目は雛形 test 由来の赤が 0 件。7 回目は f1 13:45:27（最初の Write 前）・f2 13:53:12 に実行 | 残す | 証拠 |
| A31 | 書き方: check が落ちたら check.log の全部を見て 1 回で直す | 146 | 51 | 5 / 7 / 10 | 使われた（hook と同文） | NG 案内（6 回目以降）が「次の check の前に全部直す（全文 .test-logs/check.log。1 件直すたびに打ち直さない）」と同じ文を毎回出す（f1 6・f2 5 回）。check.log を読んだのは f1 0・f2 4 | 削る | 証拠 |
| A32 | 書き方: 落とし穴の見出しと予約語の列 | 147-148 | 75 | 8 / 10 / 15 | 機会はあったが従われなかった | 列にある def・run を書いた: f1 def（自力で 4 秒後に直す）・run 13:58、f2 def 13:53・run 13:57。行の無い 4 回目も def・from。予約語 1 個あたりの回数は 1.5 → 1.0 で差は小さい。check の出力が「'def' は予約語 → definition / defn」と代案まで出す | 削る | 証拠 |
| A33 | 書き方: Option.isSome/orElse・Math/Float64.sqrt の無いこと | 149-150 | 90 | 9 / 13 / 18 | 判定できない | 7・6 回目は 0 件。5 回目 f1 は行があって Option.orElse・Float64.sin/cos を書いた。行の無い 4 回目 f2 の check 出力に同じ内容の hint（「標準の Option に isSome・orElse は無い…」）が出ている | 削る（hint 側にある） | 推測 |
| A34 | 書き方: Array.fill・engine-uses・use 漏れ | 151 | 45 | 5 / 6 / 9 | 機会が無かった / 従われなかった | Array.fill・Array.repeat 0/0 回。use 漏れは f2 が 2 回（Yarn・Vec2/Curve）起こし、hook が `bin/fge engine-uses` を案内したが 0 回使い、sed で手直し | 削る | 証拠 |
| A35 | 書き方: record の更新 `{ 欄 = 値 | r }`・Eq を持てない | 152 | 46 | 5 / 6 / 9 | 機会はあったが失敗なし | `{ 欄 = 値 | r }` は 7 回目で f1 100・f2 98 回、`with` 形は 0 回。行の無い 4 回目（f1 54・f2 109 回）も `with` 形 0＝行が防いだ証拠は無い。Eq の誤りも 0 件 | 削る | 証拠 |
| A36 | 状態の置き場（場面の値は Screen の payload・Doc は Res） | 154-156 | 60 | 6 / 8 / 12 | 使われた（雛形が既にその形） | 2/2 が Screen の enum に payload を持つ形。雛形の World が手本で行の効果は区別できない | 残す | 推測 |
| A37 | 骨組みの形（表紙 → Play・終了確認 quit.flow） | 158-161 | 88 | 9 / 12 / 18 | 使われた | e2e/quit.flow を f1・f2 とも実行。Title → Play の形も維持 | 残す | 証拠 |
| A38 | 早見表のメタ（1 行 1 件 80 字・make ↔ fge・agent-eval を足す） | 163,165-169 | 262 | 28 / 37 / 52 | 機会が無かった | agent-eval 0 回・sync-agents は f1 1 回（画風を書いた後）。ゲームを作る担当向けではない（文書を保守する人向けの行） | 削る（L163 の見出しだけ残す） | 証拠 |
| A39 | 表: `guide <節>`・`agentDocs.topics` を直す | 175-176 | 126 | 13 / 18 / 25 | f1 機会が無かった / f2 使われた（L175） | f2 は `bin/fge guide` で一覧を引いた。`agentDocs.topics` を直した担当は 0 | 書き直す（L176 を削る） | 証拠 |
| A40 | 表: ZStack・withHudView・画面を足す・Resources・DocJson.loadOr | 177-181 | 231 | 24 / 32 / 46 | 使われた（部分） | ZStack / SortingLayer.compose・Resources.With/system・Screen enum は 2/2（雛形の形と同じ）。withHudView・DocJson.loadOr は 0/0 | 残す（L178・L181 の 59 は削ってよい） | 推測 |
| A41 | 表: render・render-all・reference・make run RUN_SECONDS | 182,184-186 | 322 | 34 / 45 / 64 | 使われた | render f1 12・f2 7 回、render-all 3/2、reference check/update 計 f1 2・f2 2、RUN_SECONDS f1 1・f2 0 | 残す | 証拠 |
| A42 | 表: 絵の差を digest で先に数える（PNG を何度も読まない） | 183 | 148 | 16 / 21 / 30 | f1 従われず / f2 使われた | f1 digest 0 回で sheet.png を 3 回 Read（14:01:49・14:01:56・14:06:50）。f2 14:12:45 に 1 回使う | 書き直す（半分へ） | 推測 |
| A43 | 表: bin/fge src・3D の形を shape で作る | 187-188 | 73 | 8 / 10 / 15 | 機会が無かった | `bin/fge src` 0/0・shape 0/0（2D の RPG） | 削る | 推測 |
| 合計 | | | 7836 | 823 / 1097 / 1567 | | 表に載らない空行・見出しの 18 tok を除く | | |

### 推しを実行した時に減る量（常駐 tok）

| 区分 | 減る量 | 200 応答での損の減り |
|---|---:|---:|
| 証拠のある削り・書き直し | 4,345 | 約 869k |
| 推測だけの削り | 918 | 約 184k |
| 合計 | 5,263 | 約 1,053k |

1 応答あたりの常駐は 7.9k → 証拠分だけで約 3.6k、推測分も削ると約 2.7k tok になる。

### 注意（削る前に）

- A26 の 15 行を消すと「このゲームの分野は 全部」という project.json の設定（`agentDocs.topics: ["all"]`）と早見表の対応が外れる。`bin/fge guide`（引数なし）が一覧を返すので、AGENTS.md には 1 行だけ残す形が安全。
- A29（書き方の 1 行）は効果を判定できなかったので残した。PostToolUse の自動 check が Write ごとに走るため、担当の自制では NG の洪水を止められていない（NG の最大は 4 回目 124 → 7 回目 191 で減っていない）。止めるなら hook 側（書きかけの間は NG を出さない）の話。
- A22（よく使う口）は「載っている名前を引き直した」が、行の無い版と回数は同じ＝削っても増えない見込み。ただし引き直された名前（Int32.modulo・List.mapWithIndex・Map.update）を 1 行で足す案は未検証。

## B. hook の案内（同じ尺度の表）

損 = hook 出力の tok × その後の応答数（圧縮までで打ち切り。記録 hook_additional_context・hook_blocking_error・PreToolUse 拒否・SessionStart）。「従った」は spikestat の定義でなく次の手を見た（check の案内は hook が check を自分で流すので、spikestat の「従った 0」は当てはまらない）。

| hook の案内 | 回数 f1 / f2 | 重さ tok f1 / f2 | 損 k tok f1 / f2 | 従った（次の手） | 推し | 根拠 |
|---|---|---|---|---|---|---|
| PostToolUse:Bash `[check] NG n 件 … 次の check の前に全部直す（全文 .test-logs/check.log）` | 6 / 5 | 734 / 686 | 40 / 22 | ほぼ全回（f1 6 中 4 が直しの手・2 は先に engine の API を調べた。f2 5 中 5 が直しの手）。check.log を読んだ手は f1 0・f2 4 | 残す（A31 を文書から削る） | 証拠 |
| PostToolUse:Bash `[check] OK（前の check から … 流した）` | 5 / 3 | 151 / 90 | 3.5 / 4.8 | 案内ではなく状況の知らせ（従う対象なし）。1 回 30 tok | 残す | 証拠 |
| PostToolUse 名前検索の案内（字で探すより索引で引く） | 2 / 2 | 362 / 362 | 10.7 / 16.7 | f1 1/2・f2 2/2（次の手が refactor へ移った）。f2 は 17 回使い、f1 は 1 回 | 残す | 証拠 |
| PostToolUse 絵の案内（`rounds snap` を流せ・r2 は批評の BLOCKING を直してから） | 2 / 2 | 218 / 280 | 5.8 / 9.9 | f1 2/2・f2 1/2 | 残す | 証拠 |
| PostToolUse:Write 絵を描く View を書きました → drawing.md を先に読め（1 回だけ） | 1 / 1 | 184 / 199 | 7.7 / 3.9 | 2/2 が既に読み終えた後に出た（f1 cat 13:42:14・f2 見出し grep 13:42:24）＝効果なし | 残す（A14 側を削る） | 証拠 |
| PreToolUse 拒否・索引の答え（[fge 宣言の一覧]・[fge 索引の答え]・[fge api: X]・`make -p`） | 4 / 3 | 76〜533 / 247〜324（計 1,037 / 873） | 約 61 / 38 | f1 0/3（拒否後は python の再実行・cd 付きの grep 再実行）・f2 0/2。`make -p` の拒否は ENGINE の場所を返し、f1 は以後 `make -p` を使わず（1/1）。asset-guard（f2 1）は atelier/ へ回った | 書き直す（拒否後の次の手を 1 つに絞る） | 証拠 |
| SessionStart status（`[画風] 未定 → /style-interview`・`NOTES.md なし`） | 1 / 1 | 280 / 280 | 26 / 24 | 画風 0/2（style-interview を呼んだ担当なし）・NOTES.md f1 1/1・f2 0/1（中断） | 書き直す（画風の行は従われていない） | 証拠 |
| SessionStart:compact 後の再注入（status 368/322 + 別セッション由来の指示 1,057 tok） | 1 / 1 | 1,425 / 1,379 | 17.1 / 75.8 | —（Claude Code・ベンチ側の注入。engine の文書ではない） | 対象外（f2 は圧縮が 85 応答目で、後ろ 55 応答ぶん 76k） | 証拠 |
| PostToolUse:Edit（f2 のみ） | 0 / 1 | — / 146 | — / 3.2 | — | 残す | 証拠 |

hook 全体は f1 約 3.7k tok・損 142k、f2 約 3.5k tok・損 153k。**文書（f1 830k・f2 1.1M）の約 1/6**。hook を削る優先度は低く、先に文書側の重複（A14・A31）を削る。

## C. 版ごとの見比べ（行の有無が結果に出たか）

| 回 | 文書 tok | S1 f1 / f2 | 応答 f1 / f2 | 文書の損 f1 / f2 (k tok) | 最初の .flix Write 前に src を cat/Read した手 f1 / f2 | NG の最大（hook） |
|---|---:|---|---|---|---|---|
| 4 回目（11:12Z） | 6,050 | 未達（NG 57 で終了）/ 5.1 分（以後 NG に戻り安定せず） | 62 / 55 | 375 / 333 | — | 57 / 124 |
| 5 回目（11:47Z） | 6,453 | 18.6 / 17.8 分 | 91 / 92 | 587 / 594 | 4 / 4 | 201 / 150 |
| 6 回目（12:12Z） | 6,619 | 18.8 / 23.1 分 | 93 / 70 | 616 / 463 | 8 / 7 | 109 / 180 |
| 7 回目（13:41Z） | 7,796 | 16.7 / 20.4 分 | 105 / 140（中断） | 819 / 1,091 | 5 / 3 | 153 / 191 |

- 6 → 7 回目で文書は +1,177 tok（地図・Doc の欄・View・よく使う口）。S1 は f1 −2.1 分・f2 −2.7 分だが、5 回目と並べると f2 は +2.6 分で、回ごとのばらつき（f1 16.7〜18.8・f2 17.8〜23.1）の内側。追加 4 節が効いたとは言えない（A19・A20・A21・A22）。
- 5 回目に足した「書き方の決まり」のうち、効いたと言えるのは git rm の行（6 回目で足した A30）だけ。残りは hook の同文・hint と重なる（A31・A32・A33・A34・A35）。

## D. 文書以外で常駐に近い物（参考）

| 物 | 重さ | 損 | 見立て |
|---|---:|---|---|
| 開始 20 秒の `cat src/*.flix src/doc/…`（31〜33KB）を Read で全文再読み | f1 10.1k・f2 10.6k tok | f1 906k・f2 851k（圧縮まで） | 地図の「全文は読まず」が効いていない。persisted-output の Read を挟まず `cat` の要約で済ませる手は文書側では止められない（Read の範囲指定か、地図を削って雛形側の outline を勧める） |
| `cat SPEC.md && … cat AGENTS.local.md | head -50`（2/2 の最初の手） | 約 1,770 tok（local の前半） | 各 約 165k | 同じ中身が常駐済み。A02 の L5 が読ませている（推測） |
| 配られているスキルの説明（skill_listing 添付） | 約 7.5k tok | 全応答 | AGENTS.md の A24 と重複。AGENTS.md の側を削る |
| rules の自動読み（flix.md 1.1k・error-handling 1.3k・drawing.md 2.3k） | 約 4.7k tok | 読まれてから圧縮まで | 初めて .flix を書いた時（f1 13:49:30・f2 13:53:06）と絵を描いた時に載る。A14 の drawing.md 読みはこの自動読みと別に cat される（f1 13:42:14） |

## E. 判定できなかった行の理由

A06（自前で書かない）・A08（名前）・A09（型で止める）・A12（読める形）: 失敗が記録に出ない種類の行（設計の質）。A33（isSome・Math）: 7・6 回目 0 件・5 回目は行があっても起きた・4 回目の check hint と重なる。A35（record 更新）: 行の無い 4 回目でも失敗 0（防いだとは言えない・行は要らない側）。A36（状態の置き場）: 雛形が既にその形。

