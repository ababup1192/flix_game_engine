# engine-bench-s2 レビュー 2（第 2 版・読むだけ・opus）

対象: plans/engine-bench-s2.md（第 2 版）・.notes.md。突き合わせ: review1・snd-wiring.md・engine-bench-cost.md・engine-bench-s3.md・check-fix-hints.md。
確かめた実物（実行はしていない・Go と文書を読んだだけ）:
- `go/internal/flow/run.go`: `flow run` は `l.Flow` を呼ぶだけで、check を通らない。`flow run` は引数 1 本だけ（`len(args) != 2` で止まる）。
- `go/internal/suggest/suggest.go:95 Stale`: vocab.json より新しい `src/**/*.flix` が 1 つでもあれば「古い」と言う（mtime だけで判定）。
- `go/internal/flow/check.go:271`: saveload の FAIL は vocab.json の `saveLoad` だけを見る。s1end-b の `e2e/vocab.json` は `"saveLoad": false`。
- `go/cmd_launch.go runRender` → `launcher.Render` は `SceneRender.one` を headless で流すだけ。合成の口は無い。`bin/fge images` は「git に入れる絵が増えすぎていないか」の表。
- 合成の部品は既にある: `go/internal/pxlib/sheet.go Sheet`（px の `--sheet` が使う）・snd の `debug/snd/<名前>/sheet.png`。
- `agents-pack/guide/test-flow.md:13` と `3d-walk.md:15` が **engine の `docs/flow.md`** を案内している。docs/flow.md はゲームへ配られない（§3 に .flow の書き方の表がある）。
- s1end-b の `AGENTS.local.md:22` は `templates/`・`engine_world/src` への grep を止めるが、engine の `docs/` は止めていない。

## 点数: 80 / 100（前回 68）

| 軸 | 点 | 一言 |
|---|---|---|
| 事実の取り方 | 22/25 | 前回どおり良い。S3 の数（全 flow 緑 36.5 分）と食い違う（下の 2-5） |
| 根拠の数え方 | 16/20 | 画像はトークンで数え直した。4 の効き（FAIL 直しの半分）の内訳が無い |
| 打ち手の筋 | 14/20 | 3 は筋が通った。4a はそのままだと往復を増やす（2-1）。docs/flow.md への案内という本当の元を拾っていない（2-2） |
| 種類の分け | 9/10 | 正しい。3 の置き場（Go のどこ・どの部品）を 1 行足せば満点 |
| 測り | 14/20 | 起点・A'・ゴール・合否の線が入った。「門の規則の集合」が S2 では測れない・A' を 3 つの計画で別々に取る（2-3・2-4） |
| 決まりとの整合 | 5/5 | AGENTS.core に足さない・rpg-starter を案内しない・engine 拡張なし |

## 1. review1 の指摘は直ったか

| review1 | 第 2 版 | 判定 |
|---|---|---|
| 1-1 s1end-b では音の原因が再現しない | 打ち手 1・2 を snd-wiring へ移し、S2 は 3・4 だけ | 直った |
| 1-2 画像を字数で数えた | 1 枚 約 1.1〜1.9k トークン・cache 読の約 1.5%、推す理由を呼び数へ | 直った |
| 1-3 swap 文言は snd-wiring の案へ・go 2 か所 | 担当範囲の表で snd-wiring §2・§5-6 ① へ | 直った |
| 2 章 担当範囲 | 表あり（heredoc は bench の環境へ） | 直った |
| 4 章 測り（A'・ゴール・合否・java 2 本） | 全部入った | おおむね直った（新しい穴は 2-3・2-4） |
| 6 章 人へ聞く | 3 点・推しつき | 直った |

## 2. 新しい穴（上から重い順）

### 2-1 4a「run の先頭で vocab が古いと言って止める」は誤報で止まる（重い）
`suggest.Stale` は src/ の .flix が vocab.json より 1 つでも新しければ立つ。S2 はゲームの .flix を直し続ける段なので、**ほぼ毎回の run が止まる**。
止まった担当は `make flow-vocab`（JVM 1 回）を挟むので、往復は減らず増える。
直し案（どれか 1 つを計画に書く）:
- run は既に JVM を立てるので、**古ければ run の中で E2e.vocab を先に流して書き直し、その後 check の FAIL（problems）だけで止める**。古さそのもので止めない。
- または run の前の検査は vocab に依らない物（構文・設定の食い違い）だけにし、vocab に依る行（saveload・選択肢）は run の本番の失敗に任せる。

### 2-2 docs/flow.md へ行く元は guide の案内そのもの（打ち手 4b の取りこぼし）
`agents-pack/guide/test-flow.md:13`（saveload の行）と `3d-walk.md:15` が「engine の `docs/flow.md`」を指している。ゲームに無いファイルを案内しているので、担当は engine へ grep しに行く（記録の 2 呼び）。
また `.flow` の動詞の表（tap・wait・expect・mark・saveload…）は docs/flow.md §3 にしか無く、`bin/fge flow --help` にも guide にも無い。
→ 4b を「2 例を足す」から **「engine の docs/ を指す 2 行を外し、要る 1 行をその場に書く」＋「動詞の短い表を `bin/fge flow --help` か test-flow.md に置く」** へ広げる。合否の「docs/flow.md を引く呼び 0」はこれで初めて道具の側で担保できる。
`now=Say の間 wait 2.5＋tap confirm` は RPG の 1 本のゲームの名前と数（`Say`・2.5 秒）なので、配る guide には「選択の前に会話が挟まる時は `expect now=<会話の段>` で待ってから選ぶ」のような一般の形で書く。

### 2-3 4 の効き「FAIL 直し約 7 呼びの半分」の内訳が無い
7 呼びの中身は shop（`now=Say`＝flow の書き方）・inn の宣言抜け・読み直しで y が 8.0 → 7.0 にずれた件。最後の 1 つは **saveRoundTrip の門が本物の不具合を見つけた**往復で、減らすべき物ではない。
また inn の宣言抜けは run の FAIL でも同じ文が出ていたはずで、4a が消すのは run 1 回分だけ。
→ 7 呼びを原因別（書き方・宣言・本物の不具合）に分けて書き、合否は「書き方・宣言の FAIL の件数が 0」のように**類で数える**。本物の不具合の直しは数から外す。
A' で FAIL がそもそも 0〜2 呼びしか起きなければ「半分以下」は揺れだけで決まるので、その時の扱いも書く。

### 2-4 測り: 「門の止めた規則の集合が A' と同じ」は S2 の中で取れない
S2 の終わりは flow 緑で、pre-commit の門はまだ走らない（S3 の持ち物）。何を「門」として比べるかを決める: 例えば **S2 の終わりの写しに後から同じ `make lint`（or pre-commit の検査だけ）を 1 回流し、止めた規則の集合を比べる**。そうしないと測れない線が合否に入っている。

### 2-5 A' を 3 つの計画で別々に取ろうとしている・S3 の頼みが抜けている
- snd-wiring §4 も「今の main をそのまま s1end-b から S2 まで（RPG・PF 各 2 本）」を基準にしている（s1end-b は RPG だけなので PF は取れない。S2 計画と同じ判断を snd-wiring 側にも）。
- S3 計画 §起点は「A' を流す時に、最初の flow 緑と全 flow 緑の 2 か所で写しを取る」を頼み文に書くよう求めている。S2 の測りの節にこれが無い。
→ **A' は 1 組（RPG 2 本）を 3 つの計画で共用**し、engine の commit を固定して書く（間に D・P1 が入ったら取り直し）。頼み文に S3 の写し 2 か所を書く。
- 数の食い違い: S2 は「全 flow 緑まで 33.5 分」、S3 の 20 行目は「全 flow が通った所（36.5 分）」。どちらかを直し、同じ定義（9 本の最後の ok）で書きそろえる。

### 2-6 3 と 4 を別の jar で 2 本ずつ回す必要は薄い
3 の見る値（画像 Read・合成の自作）と 4 の見る値（docs/flow.md・FAIL の類）は重ならない。1 つの jar に 3＋4 を入れて 2 本流せば 6 本 → 4 本になる。分けるのは、片方の合否が落ちた時の原因分けにだけ要る（その時に足す）。

### 2-7 3 の作りが 1 行足りない
- 置き場: `launcher.Render` が headless から戻った後、Go で `debug/<場面>.png` を読み並べる（Flix の SceneRender に足さない）。部品は `pxlib.Sheet`（今は整数倍の拡大だけなので、縮小と場面名のラベルを足すか別の小関数）。
- 大きさ: 1 枚の長辺をモデルが縮めない大きさ（約 1,500px 以下）に収め、1 こまの大きさを書く。縮めすぎると表紙の文言が読めず、結局 1 枚ずつ Read に戻る（合否の「絵の直しの数が A' と同じ」が守るが、作る前に決めておく）。
- 「画像 Read」の数え方（debug/*.png だけか、px の sheet・自作の png も入れるか）を測りの節に 1 行。

### 2-8 小さな点
- 「回数の上位 3 つ」の表の順（描き出しが 1 位）と下の注（RPG は flow が 1 位）が逆に読める。表を RPG・PF 別に並べ直すか注を消す。
- ゴールの 9 本に title・walk が入っているが、s1end-b に同名の flow が既にある。既存を直すのか別名で足すのかを頼み文で決めておく（既存が緑のまま残ると 0 手で立つ）。
- `flow run` は 1 本ずつ JVM を立てる。9 本を回す時の手間が気になるなら「`flow run` に複数・全部（e2e/*.flow）を 1 つの JVM で」という案はあり得るが、今回の測りには入れなくてよい（人へ聞く点に 1 行でも可）。

## 3. 決まりの点検
- 配る AGENTS.core に足していない: 可。4b は agents-pack/guide（データ）。ただし 2-2 のとおり game 固有の名前を guide に書かない。
- engine の templates/rpg-starter を案内していない: 可（事実の記述だけ）。
- engine/・engine_world の拡張なし: 可。3・4a は go の道具。
- 門を弱めない: 4a を「古さで止めない」に変えても門は弱まらない（vocab を書き直してから同じ検査をする）。

## 4. 直したら何点か
2-1・2-2・2-3・2-4・2-5 を直せば 90 点前後。2-1 と 2-2 だけでも 85 点。
