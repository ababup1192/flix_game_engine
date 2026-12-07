# talk-discovery: 担当が道具の出力から Yarn（guide talk）に至るようにする

状態: 第 3 版（review2 の 76 点の指摘を反映。データの試作は worktree-agent-a9cf9cc8220f86d89 に入れた。スパイクはまだ）。
方針（人）: 配る AGENTS（agents-pack/AGENTS.core.md）には足さない。担当が実際に叩く道具の出力から talk へ。推測でなく記録から決め、スパイクで確かめる。

## 1. 事実（記録: jsonl の時刻は UTC。#N はその担当の tool_use の通し番号）

### 1.1 flix RPG（1 回目・~/Desktop/engine-bench/flix/rpg・開始 03:50:04）

| 時刻 | # | 叩いた口 | 出た会話・Yarn につながる 1 行 | 担当の扱い |
|---|---|---|---|---|
| 03:50:04 | 1 | `cat SPEC.md` | お題の「会話」の行（NPC 4 人・名前つきの窓・文字送り・複数ページ・はい／いいえ） | — |
| 03:50:09〜15 | 4〜12 | git ls-files・Makefile・project.json・README・AGENTS.local.md・src を cat | 無し（game-starter の物） | — |
| 03:50:20 | 16 | `bin/fge status \| tail -5; bin/fge \| head -80` | status は画風の 1 行まで。使い方の一覧は `head -80` で 'p' あたりで切れ、`talk`・`yarn` の行（アルファベット順の終わり）は見えない | 見落とし（口の並びの問題） |
| 03:50:23 | 18 | `bin/fge module 会話 …`（語 11 個・各 `head -8`） | **ui.md:21「会話のシナリオを .yarn で書く…→ Yarn / YarnRunner（実例 sound-novel-starter）」が `会話` の 4 行目に出た**。直前の ui.md:20 は「会話ウィンドウ・文字送り → UiDialog / UiTypewriter」 | 出たのに見送り |
| 03:50:26〜43 | 20〜23 | engine の `templates/rpg-starter` を ls・cat | README に `make talk-vocab`（会話 `assets/talk/rune.yarn`）・src に Talk.flix・assets/talk | 読んだが写さず |
| 03:56:24 | 56 | `bin/fge guide time-audio` | 無し | — |
| 03:58:28 | 63 | Write 自前の台本 JSON（`bench_rpg.rpg.json`） | — | **自前の会話に決めた時点（開始 8 分）** |
| 04:05:25 | 88 | Write `src/Play.flix`（会話・イベント・戦闘を 1 本） | — | — |
| 04:16:46 | 203 | `bin/fge --list` | 一覧の終わりに `talk`・`yarn`（完成後） | 遅い |
| 04:28:02 | 359 | precommit | `[yarn] .yarn が無い（何も見ない）` | 遅い（終わり際） |

`bin/fge guide talk`・`bin/fge yarn …`・`bin/fge talk …` は 1 度も叩かれていない。assistant の途中の発言に Yarn は出ない（thinking は空）。

### 1.2 スパイク B（同じお題 A・~/Desktop/engine-bench/spike/b・開始 05:04:42・走行中）

| 時刻 | # | 叩いた口 | 出た会話・Yarn につながる 1 行 | 担当の扱い |
|---|---|---|---|---|
| 05:04:44 | 2 | `cat SPEC.md …` | お題の会話の行 | — |
| 05:04:46 | 5 | `bin/fge plugin list \| head -30` | grid-move・grid-pick・platformer-body・vitals の 4 本だけ。**会話の Plugin は無い** | grid-move（升目の移動）も使わず |
| 05:04:57 | 17 | `guide time-audio; guide 2d-pixel; px --help; snd --help` | 無し | — |
| 05:05:12 | 25 | `bin/fge guide セーブ; SaveFormat; 音; 会話; 文字; module save` | **`[guide:talk] 会話の台本を書く・台詞と選択肢を出す・変数で分ける → *.yarn … → bin/fge yarn build → Yarn.loadOr + YarnRunner.start / step`・`[api] YarnRunner（10 件）`・`[guide] 節ごと: bin/fge guide <節>（当たった節: talk・look2d・ui）`**。ただし 6 本分・約 70 行のうち、会話の行は中ほど | 出たのに見送り |
| 05:05:56 | 40 | engine の `templates/rpg-starter` の Main・Saves を読む | src に Talk.flix・WorldTalk.flix・assets/talk | 読んだが写さず |
| 05:16:45 | 80 | Write `src/Data.flix`（NPC の台詞を `Line.Say(名前, 文)`・`Line.Run(Act…)` の自前の型で持つ） | — | **自前に決めた時点（開始 12 分）** |

`guide talk`・`yarn`・`talk` を叩いたことは無い（`[guide:talk]` の行が出た後も）。

### 1.3 参考: flix プラットフォーマー（開始 04:37:11）

会話はお題に無い。ただし 2 つ分かる。
- 7 手目（04:37:18）に `plugin list; guide plugin` を叩き、**9 秒後に `plugin add platformer-body && plugin add vitals`**（# 9）。お題の語（コヨーテ・先行入力・長押し・無敵・弾き飛ばし）が Plugin の summary に並んでいたから。Plugin の一覧は「最初の 10 手の内に見られ、語が合えば 1 手で採られる」口。
- スパイク B は同じ一覧を見て grid-move を採らなかった（summary が「升目の上の 1 升ずつの移動と、箱を押す規則」で、お題の語に合わなかった）。語の合わせ方が効く。

### 1.4 読み取り（事実から言えること・推測は分けて書く）

- 事実: 2 本とも、お題を読んで 20〜30 秒後に `module 会話` か `guide 会話` を叩き、Yarn の行を目にした。見えなかったのではなく、**採られなかった**。
- 事実: 自前に決めたのは開始の 8 分・12 分。その前に talk の節（`guide talk`）へ進んだ記録は無い。
- 事実: 出た行は「会話のシナリオ」「ノベル」「sound-novel-starter が実例」と読める書き方で、RPG の NPC・名前つきの窓・はい／いいえ・イベント（歩く・エモート・操作を止める）に使えるとは書いてない。UiDialog の行（窓・文字送り）は別の行で、Yarn と組むと分かる所が無い。
- 推測（スパイクで確かめる）: 「Yarn は台本を書く道具で、窓・イベント・操作の止め方は自分で書くことになる／ビルドの 1 手がある」と見て、自前の方が速いと判断した。お題のイベント（NPC が歩いて来る・エモート・横へ歩く・操作できない）が Yarn の守備範囲に見えなかった可能性が高い。
- 事実（注意）: 1 回目も B も `templates/rpg-starter`（Yarn を使う実例）を読んだのに写していない。実例が見えるだけでは足りない。スパイクではこの道を外す（決まり）ので、比べ方に影響する（5 の「比べる相手」）。

## 2. 口を見る（どこで作られ、talk へ導く 1 行を出せるか）

| 口 | 作っている所 | いつ目に入るか（記録） | 手がかりに出来る物 | 出せる 1 行 |
|---|---|---|---|---|
| `bin/fge status`（SessionStart フックで毎回自動） | `go/internal/status/status.go` の sectionXxx（`sectionStyle` が 画風の 1 行を出す先例） | 1 手目より前（フックの出力）。RPG は 16 手目でも手で叩いた | ゲームのフォルダの SPEC.md・README.md・NOTES.md・docs/*.md の語（会話・セリフ・NPC・選択肢・文字送り）と、`.yarn` / `Yarn` が src に無いこと | `[会話] SPEC.md に会話の語 → 台本は Yarn（*.yarn）: bin/fge guide talk` |
| `bin/fge plugin list` | `go/cmd_plugin.go` ← `go/internal/plugins`（`plugins/*/plugin.json`・`code: engine` は宣言だけで src 不要） | B の 5 手目・プラットフォーマーの 7 手目（20〜35 秒後） | plugin.json の summary（お題の語に合わせる）・usage | 行を 1 本足すだけ: `talk  engine  NPC の会話・名前つきの窓・複数ページ・はい／いいえ・イベントの台本: Yarn（*.yarn）…` |
| `bin/fge guide <語>` の最後の 1 行 | `go/internal/doclookup/pluginhint.go` の `writePluginHint`（問いの語が Plugin の name か summary に当たれば `bin/fge plugin add <名前>` を案内。`engine` 種類の言い回しも既にある） | B の 25 手目（`guide 会話`） | 上と同じ plugin.json の summary | 追加の実装なしで、Plugin `talk` を足せば `guide 会話` の末尾に「Plugin talk（engine 同梱）を使う: `bin/fge plugin add talk`」が出る |
| `bin/fge module <語>` | `go/cmd_doclookup.go` の `cmdModule` ← `docs/modules/*.md`（`ui.md:21` が Yarn の行） | RPG の 18 手目 | `module` には `writePluginHint` が付いていない（`guide` だけ） | `cmdModule` にも `writePluginHint` を呼ぶ（小さな変更）。または ui.md:20・21 の行の言い直し |
| `bin/fge guide talk` の表 1 行目 | `agents-pack/guide/talk.md`（索引は `bin/lint-rules/docsearch.json`: guide の AGENTS.core.md と同じ所の guide/*.md） | B の 25 手目に出た行そのもの | 表の「やりたいこと」列の語 | 行の言い直し（NPC・名前つきの窓・はい／いいえ・イベントの演出も台本に書ける、と言い切る）。**AGENTS.core.md ではなく guide/talk.md なので「配る AGENTS には足さない」に当たらない**（要確認） |
| `bin/fge`（使い方の一覧） | `go/` の `register(名前, 説明, …)` の並び（アルファベット順） | RPG の 16 手目（`head -80` で切れて `talk`・`yarn` が見えない） | — | 並びを変えるのは大きい。説明の文頭語（`talk`＝「会話の台本の行を本物の画面で撮る」）は既にある。効きは小さい |
| 書いた直後（PostToolUse: Write/Edit） | `go/internal/hooks/artedit.go` の `artRemind`（絵の View を書いたらセッションに 1 回だけ 1 行返す先例）・`agents-pack/settings.json` | RPG 03:58（台本 JSON）・B 05:16（Data.flix）＝開始の 8〜12 分後 | 書いた物に `speaker`・`pages`・`choices`・`Say(` など会話の型らしい語が出て、`.yarn` も Yarn の使用も無い | `[会話] 自前の台本の型を書いたようです。Yarn なら *.yarn で台詞・選択肢・分岐が書ける → bin/fge guide talk`（セッションに 1 回） |
| check のエラー文・precommit | `go/internal/yarn/run.go:309`（`[yarn] .yarn が無い（何も見ない）`）ほか | 終わり際（RPG の 359 手目） | — | 遅い。直す先ではない |
| `bin/fge new` / `make new-game` の出力 | `go/cmd_newgame.go`・`go/internal/newgame` | 0 手目（作った直後） | 何の手がかりも無い（お題を知らない） | 出せない（語が無い）。出すなら固定の「次の 1 手」だけ |

触ってよい範囲: engine/ や `src/engine_world` は触らない（どの候補も go と plugins/ と agents-pack/guide と docs/modules だけ）。

## 3. 打ち手の候補

### 3.0 先に認める: 担当の「自前の方が速い」はある程度正しい

自前の `Line.Say(名前, 文)`・`Line.Run(Act)`（B の Data.flix）は、`YarnRunner` の `Event.Line`・`Event.Command` の列とほぼ同じ形。Yarn に替えて**減る**のは「台詞を .flix に書く分」だけ、**増える**のは build・dialogue.json の読み込み・命令の引数の読み（YarnCommands.parse）・Line → UiDialog の詰め替え。**S1（最初の `[check] OK`）の分・応答で Yarn が勝つ見込みは薄い。** したがって本計画の主張は 2 つに絞る。

- (主張 1) 見落としでなく「ノベル用に見えた」(仮説 a) が理由なら、行き先を RPG の語で見せれば採られる。これを S1 の**事象**（3 段、§4）で測る。
- (主張 2) Yarn の得は S2・S3 に出る（台本の分岐の図 `yarn graph`・`talk shot` で本物の画面の会話の行を撮る・台詞を Doc（データ）で足せる・precommit の `[yarn]`・変数と訪れた数をセーブへ）。**S1 では「速くなる」と言わない**。S1 で見るのは「大きく遅くならない」だけ。

仮説 (b)（build・vocab・窓が別で手間が増える）と (c)（歩く・！・よける・操作止めが守備範囲に見えない）には、打ち手 A は効かない。D は (b) の一部（`--no-vocab`・Line→UiDialog・Choices→UiMenu の行）にだけ効き、(c) は「台本で書ける物」と「ゲームのコードが書く物」を正直に分けるところまで（下の 3.D の表）。(c) の本当の穴は「game-starter に会話中の出来事を順に流し、命令で止まる部品が無い」こと。これは次の候補（3.E）。

**捨てる条件**（S1・S2 の結果で決める。基準は §4 の「効いた・効かない」の表）:
1. Yarn に倒れた担当の S1 が、B の基準（19.6 分・応答 65）より分で +30%（25.5 分）・応答で +30%（85）を超え、その増えた分の半分以上が yarn build・YarnRunner・YarnCommands・Line→UiDialog の往復なら、A + D を捨てる（行き先を示しても損をさせるだけ）。次は 3.E（部品で往復を減らす）を先にやる。
2. 2 本走らせても「至った」が 0/2 なら、A + D は効かない。B・C（Go の変更）へ進む前に人へ相談する。
3. Yarn に倒れて S1 は同等でも、S2（e2e で会話を通す）で台本の不整合（`[yarn]` の止め・語彙エラー・命令の順の作り）が足を引っ張るなら、「Yarn を勧めるのは copy 種類の部品が入ってから」へ後ろへ倒す。

### A. Plugin `talk`（`code: engine`・plugin.json だけ）を足す ★おすすめ（D と同梱）

- どこ: `plugins/talk/plugin.json`。**plans/plugin.md の T3（plugins/talk へ Yarn 系 7 Mod を出す）の先取り**で、`name: "talk"`・`code: "engine"`・`uses: ["core"]`・`requires: []`・`engine: ""` を plugin.md の下書きと**同じ**にする（T3 でそのまま使う）。違うのは `summary` と `usage` だけ（T3 の時に plugin.md の「Yarn の台本と会話の進行」の語へ寄せ直してよい。plugin.md の notes にも 1 行足す）。スパイクは worktree だけなので本線への影響は無い。
- summary の案（`plugin list` は name・code・summary の 3 列だけ。`plugin add` は engine 種類だと 1 行で終わり、`usage`・「次」を出さない（`add.go` の `Lines()`・`cmd_plugin.go:36`）。**だから行き先は summary の 1 行の末尾に書く**）:

  `NPC の会話・台詞の窓・複数ページ・はい／いいえ・分岐を台本 *.yarn で → bin/fge guide talk`

  - review2 #5: 「ゲーム」「名前」「演出」「歩く」「書く」「コード」を summary に入れない（`guide ゲーム`・`guide 名前` でも Plugin talk の案内が出るため）。「歩く・！はゲームのコード」の正直な書き分けは summary でなく guide の行（下の 3.D）に任せる。

  - 語は会話に固有の物（会話・台詞・NPC・名前つきの窓・複数ページ・はい／いいえ・分岐・Yarn）に絞る。`guide <語>` の末尾の案内（`writePluginHint` は 2 文字以上の語の部分一致）が会話と関係の無い問い（`guide イベント`・`guide 窓`）でも出ないよう、「イベント」は単独で入れない。
  - 担当が grid-move を採らなかったのは summary の語がお題に合わなかったため。お題（SPEC.md）の語（NPC・名前つきの窓・文字送り・複数ページ・はい／いいえ）を同じ字で並べる。
- `usage` にも同じ道筋を書く（`copy` 種類へ後で替えた時と、`plugin list --json` 等が読む時のため）が、**効きの判定には使わない**。
- 出る所（実装は不要）: `plugin list`（B 5 手目）・`guide <語>` の末尾（B 25 手目。`writePluginHint` が既にある）。`plugin add talk` は宣言だけで何も案内しない。**至った証拠にしない**（§4）。engine 種類の `plugin add` に usage を「次」として出すのは Go の変更で、`bin/fge-go` の置き替えが要るので次の回（3.B の隣）に回す。
- 効きそうな根拠: 記録で唯一「見た 9 秒後に採った」口（プラットフォーマー）。B の 5 手目・プラットフォーマーの 7 手目と、2/2 で最初の 10 手の内に見られている。弱点は B が grid-move を見て採らなかった点 → summary の語選びが勝負。
- 費用: JSON 1 つ + `plugins/README.md` の一覧に 1 行 + `bin/fge plugin check` が通ること。`pluginhint_test` は合成の plugins/ を使うので本物の plugins/talk を足してもテストは動かない（確認済み）。
- engine 拡張に当たるか: 当たらない（plugins/ と go の道具）。ただし `code: engine` の Plugin の最初の 1 本なので、道具の変更として人へ相談する。

### D. 出ている行の言い直し（guide/talk.md の表・docs/modules/ui.md:20〜21）— A に同梱

**「イベントも台本で書ける」とは書かない**。engine が自分で扱う命令は `<<wait>>` だけ（Yarn.Command の doc）。`<<walk>>`・`<<emote>>` は台本に**名前を書けるだけ**で、動かすのも、終わりまで次の出来事を出さないのもゲームのコード。`YarnRunner.start` / `step` は台詞・選択肢・wait までを 1 回で流し、命令の後ろの台詞が同じ出来事の列で一緒に返る（命令で止まらない）。

書き分け（guide/talk.md の表の頭に置く 4 行・docs/novel.md と api-digest の実物に合わせる）:

| 台本（*.yarn）で書ける物 | ゲームのコードが書く物 |
|---|---|
| 台詞・話し手の名前（`村長: こんにちは`）・複数ページ（行を並べる）・はい／いいえ（`-> はい`）・`<<if>>` と `$変数` の分岐・`<<wait>>`・命令の名前と引数（`<<walk npc x=3>>`。vocab があれば build が引数を止める） | 窓の絵（UiDialog・UiTypewriter。`Event.Line` → `UiDialog.openWith` の詰め替え）・選択肢の窓（UiMenu。UiDialog には無い）・歩く・！・よける・待ち（命令を受けて動かし、終わるまで次の出来事を出さない列）・会話中に操作を止める（`YarnRunner.isOpen` / `UiDialog.isOpen`） |

追加する行の案（**1 行 180 字以内**。`bin/fge guide` の当たりの 1 行は表示の形（`[guide:talk] 左 → 右`）で 200 字目に切れる（docsearch.json の `maxChars: 200`）ので、1 本に詰めず分ける）。書き分けは**表にせず**、行と節の本文で示す（`| やりたいこと |` で始まらない見出しの行は索引に行として入るため）。口はすべて docs/api-digest の実物にある物で、game-starter が使う書き方に直す（`UiMenu` と `UiDialog.apply` は ui.json（UiStore）の画面向けで、game-starter は ui.json を使わない）:

- guide/talk.md の表の頭へ 6 行（データだけ・talk.md の `summary:`・`keywords:` と行の数の表記は触らない。ゲームの AGENTS.md に入るため）:
  1. 窓: `| NPC の会話・台詞・名前つきの窓・複数ページ | *.yarn の 村長: … → YarnRunner.step の Event.Line を UiDialog.openWith・決定キーで advance・View で visibleBody を描く（apply は ui.json 用） |`
  2. 選択肢: `| 会話のはい／いいえ・選択肢の窓 | -> はい → Event.Choices。選んでいる番号はゲームが持って View で描き、決めたら Action.Choose(番号) で step（UiMenu は ui.json 用） |`
  3. 演出: `| 会話中の歩く・！・よける | 台本には <<walk npc x=3>> と名前だけ書く。Event.Command を受けて動かすのはゲームのコード |`
  4. 待ち: `| 会話中のイベントを 1 つ終わるまで待って次の台詞へ | Event.Command を cut にして SceneSeq.tick（perform が歩き終わりで Done）。つなぎ方の例は無い |`
  5. 操作止め: `| 会話中は移動の入力を止める | YarnRunner.isOpen の間は止める（UiDialog.isOpen でも同じ） |`
  6. 初回 build: `| 会話の台本の最初の build（語彙 vocab.json が無いゲーム） | bin/fge yarn build assets/talk --no-vocab（無いと「語彙が無い」で止まる） |`
- **SceneSeq**（engine_world。`start(cuts)`・`tick(perform, idle, dt, s, w)`・perform が `Running` / `Done` / `Skip` を返す）は、カット列を 1 つ終わるまで待って順に流す既存の部品で、データだけで「歩き終わるまで次の台詞を出さない」が示せる（review2 #2）。Yarn とつないだ実例は無いので 4 行目に「つなぎ方の例は無い」と書く（書けないことは書かない）。`docs/modules/time.md` の SceneSeq の行に「会話中のイベント（歩く・！）」の語を足し、`module 会話` でも出す。
  - 前の版の「命令で止まる仕組みは sound-novel-starter にしか無い」は言い過ぎだった。正しくは「Yarn とつないだ物が無い」。3.E（talk-event）は 4 行目の効きを見てからに下げる。
- docs/modules/ui.md:20（UiDialog の行）の末尾へ「台本は → Yarn / YarnRunner」、21（Yarn の行）の末尾へ「窓は → UiDialog」。ノベル専用に見える「（実例: templates/sound-novel-starter/…）」は残してよいが、**RPG の NPC の会話もこの行**と頭に書く（試作: 20 行目は「会話ウィンドウ・文字送りを出す（RPG の NPC の会話も。台本は Yarn / YarnRunner）」、21 行目の頭を「NPC の会話（RPG も）のシナリオを .yarn…」に）。
- game-starter で `yarn build` が初回に落ちる件の扱い: **game-starter（`templates/game-starter`）の Makefile は触らず、`--no-vocab` の行（上）で止める**。理由: 1 本の行なら ENGINE= を向けるだけで効き、テンプレの版が変わらず基準との差が増えない。game-starter 側に `talk-build` の make ターゲットを足す手は次の回（効いた後に本線へ入れる時に、`--no-vocab` と語彙の両方を扱えるようにする）。
- 確認が要る事: recall floor（`go/internal/doclookup/testdata/recall/floor.json`）は guide の行の順位を見るので、表の行を足した時は本線へ入れる前に 1 回確かめる（S1 では ENGINE= の読みだけで効く）。guide/talk.md は AGENTS.core.md ではないので「配る AGENTS には足さない」に当たらない（人へ要確認）。

### 3.S 同梱する物: データだけの 2 行（S1 の engine 往復 15 回のうち）

talk の判定は「どの出力の行を見た次の手」で事象ごとに取るので、別の口（`guide セーブ`・`guide 音`）の行が増えても切り分けは崩れない。同梱は**この 2 行だけ**。Go の変更・`docsearch-synonyms.json` の追加・`会話` に当たる語を持つ行の追加はしない（B の 25 手目は 6 本の問いを 1 回で流して約 70 行を見ているので、行の順と量が変わると「出たのに見送った」の比べが崩れる）。

- `agents-pack/guide/test-flow.md` の表（セーブの行の近く）へ 3 行（各 180 字以内。engine の api-digest にある口だけ）:
  - `| セーブを 1 本書く（スロット） | SaveManager.write(slot, data) / read(slot)・saves/slot{N}.json・data は Saveable |`
  - `| セーブを 1 つのファイルへ書く・読む | Persistence.save(path, value) / load(path) |`
  - `| セーブに版・書き換え・控えを持たせる | SaveFormat.make(名前, 版) + saveValue / loadValue（engine の docs/save-compat.md） |`
- `agents-pack/guide/time-audio.md` の `*.snd.star` の行の下へ 2 行（各 180 字以内）:
  - `| 効果音の台本 *.snd.star の最小形 | def main(): で snd.write_spec("//art/sfx/名.sndsrc.json", {"version": 1, "target": "//atelier/sfx/名.wav", "kind": "sfx", …}) |`
  - `| 効果音の声（voices）と仕上げ（post） | "style": "free", "channels": "mono", "voices": [{"at": 0, "ops": [op.pulse(hz=…, ms=…), op.env(attack_ms=…, decay_ms=…)]}]・op の一覧は bin/fge snd ops |`
  - engine の templates を指すパスは行から外した（review2 #6: engine へ行く往復を増やす側）。op の一覧は `docs/snd-ops.md` でなく `bin/fge snd ops`（snd-ops.md は配る一式に入っておらず check-refs が落ちる）。
- ここで失う物は小さい: S1 の分・応答の合計は 1 本ではどのみち打ち手ごとに割れない（§4）。**同梱した行にも「出た回・次の手」を talk と同じ書式で記録する**（engine へ行った回数を分類ごとに基準の 15 回と比べる）。

### 3.B. `bin/fge status` に `[会話]` の行（お題ファイルの語から）— A + D が効かなかった時の次の手

- どこ: `go/internal/status/status.go` に sectionTalk（`sectionStyle` と同じ形）。手がかり: ゲームのフォルダの SPEC.md・README.md・NOTES.md・docs/*.md に会話の語があり、`*.yarn` が無く src に `Yarn` が無い間だけ 1 行。SessionStart フックなので 0 手目に出る。ただし SPEC を人の頼み文でだけ渡す現場では見えない。
- 費用: go 30 行 + テスト。Go なので `bin/fge-go` の置き替えが要る（§4）。engine 種類の `plugin add` の「次」の usage と、`module` への `writePluginHint` も同じ回に。

### 3.C. 書いた直後の 1 行（PostToolUse・`artRemind` の型）— 同上

- 自前に決めたのは 8〜12 分後で、必ず会話の型を書く。確実に 1 回は当たるが、設計が固まった後なので手戻りが重く見送られやすい。go 60 行 + `agents-pack/settings.json`（配る設定の変更）。誤発火（`speaker`・`choices` は他の語にも出る）の調整が要る。

### 3.E. 次の候補: copy 種類の Plugin `talk-event`（2 本目以降）

- 中身: 「YarnRunner の出来事を 1 つずつ出し、命令はゲームが終わりを知らせるまで次を出さない・その間 `isBusy`」だけの小さな部品（novel のテンプレートの `Commands.Out.Wait` に当たる物で、今は sound-novel-starter にだけある）。`requires: ["talk"]`・plugin.md の「novel と将来の rpg は talk の子」に沿う。copy 種類なので `plugin add` の「次」に usage が出る（engine 種類の穴を避ける）。
- 位置づけ: **A + D（SceneSeq の行を含む）の次の打ち手**。SceneSeq の行（3.D の 4 行目）の効きを見てから着手する。(c) の本当の穴（会話中の演出を順に流す部品が無い）を埋め、Yarn に倒れた後の往復（§4 の 5）を減らす。plugins/ は engine/ ではないが Flix のコードとテストが要る（java の担当 1 人）ので、A + D の結果を見てから人へ相談する。**A + D で「至る」が出て、倒れた後の往復の多くが命令の順の作りなら着手、そうでなければ作らない**。

おすすめは **A + D + 3.S（データだけ）**。A は記録で採られた唯一の型で、D の語を summary にそのまま使える。B・C・E は A で足りなかった時の次の手。

## 4. スパイクの設計（人の指示で改訂: 区切りごとにゴールを切る・review1 で測り方を直した）

- 区切り: 序盤 S1 のゴール = 最初の `[check] OK`（会話・イベントのコードもここまでに書かれる）。中盤 S2 は `~/Desktop/engine-bench/spike/s1end-b`（序盤の終わりの写し）から始める。talk の打ち手は **S1 の中**で測る。S2 は Yarn に倒れた写しから 1 回だけ（下の 6）。
- 基準（S1）: 1 回目の flix RPG は 24.0 分・応答 97、スパイク B（AGENTS.local.md に決まりを足しただけ）は 19.6 分・応答 65。会話の自前コードを書いた時点はそれぞれ開始 8 分・12 分（`[check] OK` より前）。応答の数え方は assistant の 1 手＝tool_use の通し番号で、基準側も同じ数え方で出し直し、notes に 1 行で固定する。
- 入れ方（試作は worktree-agent-a9cf9cc8220f86d89 の branch に commit 済み。ゲームを本線 engine で作ってから `ENGINE=` を向ける手順は notes）: 打ち手は engine の worktree に入れ（`make worktree-seed WT=<worktree>`）、ゲームの `local.mk` の `ENGINE=<worktree>` を向けて走らせる。本線へは入れない。worktree から `templates/rpg-starter` を消す（担当に読ませない決まり）。engine の版は B と同じ（e5bb58088 以降。止血後）に合わせる。
- 同じ物（**B の AGENTS.local.md を入れる**）: ゲームの AGENTS.local.md に B と同じ「速く作る決まり」を入れる。**入れる理由**: 比べる相手は B（19.6 分・応答 65）なので、差を talk の打ち手（plugin 行・guide 行）だけにする。**入れない案**（道具だけの効き目が見える）は、基準の 24.0 分・97（決まり無し）と比べることになり、決まり無しで打ち手あり、という新しい組み合わせの基準が 1 本ぶん無いので、今回は取らない。余力があれば別に「決まり無し + A + D」を 1 本（A との差が決まりの分、B との差が道具の分）。お題 A（SPEC.md）・頼み文・モデル・effort・途中で口を出さないも同じ。
- 無理がある所（確認済み）:
  - A（plugins/talk/plugin.json）・D（guide/talk.md・modules/ui.md の行）・3.S（guide の 2 行）は engine の中身（データ）なので、`ENGINE=` を向けるだけで効く。`plugin list`・`guide`・`module` はどれも ENGINE の plugins/・docs/・agents-pack/ を読む（`go/cmd_plugin.go` の `lookupEngine`）。
  - B・C・`module` の plugin 案内・engine 種類の `plugin add` の「次」は Go の変更で、ゲームの `bin/fge-go` が実行するので `ENGINE=` だけでは効かない。worktree で作った `fge-go` をゲームの `bin/fge-go` へ置き替える必要がある。A + D が効かなかった時の次の回に回す。
  - 既に走っている B の担当・s1end-b には効かない（新しいセッションが要る）。
- 回数: **1 本で決めない**。B（19.6 分・65）と A（24.0 分・97）の差は打ち手の差と同じ大きさで、同じ設定の振れ幅を測っていない。1 本目で**事象の有無**を見る。1 本目で「至った」が出ても出なくても、結論は 2 本目（java は 2 本まで同時に）を走らせてから。2 本が 1/2 に割れた時は 3 本目を走らせず「一部効いた」で止める（判定表）。
- 測る物（S1 の jsonl から python3 -I で抜く）:
  1. **至った（3 段）**: 段 1 = 会話のコードの最初の Write より**前**に `guide talk`（か `guide` の出力の talk 節）を**読んだ**。段 2 = `*.yarn` を Write した。段 3 = src に `YarnRunner.start` が入った。**3 段とも通って初めて「至った」**。`plugin add talk` は宣言だけで何も起きないので至った証拠にせず、(0) の途中の印として記録するだけ。
  2. 至る口: どの出力の行（plugin list の行か `guide <語>` の末尾か talk の表か）を見た直後か。新しい文字列（Plugin talk の行・言い直した行）が tool_result に出た回とその次の手。
  3. 出たのに見送ったか・出なかったか: 新しい文字列が tool_result に出た回数。
  4. 自前で作り始めたか: `*.yarn` の有無・自前の台本の型（`Line.Say` 風・台本 JSON）の最初の Write の時刻（基準 8 分・12 分）。
  5. **Yarn に倒れた後の往復**: 倒れてから `[check] OK` までの往復と、その内 yarn build（語彙エラー等）・YarnRunner・YarnCommands・Line→UiDialog の往復。
  6. S1 の終わり: 開始から最初の `[check] OK` までの分と応答数・`bin/fge yarn build` が通ったか・お題のイベントを Yarn のコマンドで書いたか自前か・会話が NPC 4 人・選択肢 1 つを満たしたか。
  7. 3.S の 2 行（セーブ・`.snd.star`）の出た回と次の手・engine へ行った回数（分類ごと。基準の 15 回と比べる）。
- **効いた・効かない**（2 本以上で）:

  | 判定 | 条件 |
  |---|---|
  | 効いた（A + D を本線へ入れる相談へ） | 2 本のうち 2 本とも「至った」の 3 段が通る。S1 の分・応答が B の基準（19.6 分・65）に対して**2 本とも**分・応答とも +30% 以内（25.5 分・85 まで）。倒れた後の往復の中で yarn build・語彙・命令の詰まりが全体の 1/4 以下 |
  | 効いた（ただし詰まりの多い所を次の行で直す） | 2/2 で至り、分・応答は 2 本とも +30% 以内だが、yarn build・語彙・命令の詰まりが全体の 1/4 を超えて 1/2 以下。詰まった所に当たる行を書き足して再走 |
  | 一部効いた（D の行は残し、A の summary の語を直して**次の 2 本**） | 2 本のうち 1 本が至る（3 本目は走らせない）、または段 1 は通るが段 2 へ進まない（行き先は見えたが採らない。理由を担当の発言と直前の行から書く） |
  | 効かない（B・C・E へ） | 2 本とも段 1 に至らない（新しい文字列が出た回数が 0 でなければ「見たのに採らない」で、行の語でなく判断の問題）。または 2 本とも至ったが、3.0 の捨てる条件 1 に当たる。至っても詰まりが全体の 1/2 を超える時もここ |
  | 判定できない | 事象の記録が揃わない。2 本の記録の取り方が違う |

- 判定の約束（review2 §2）:
  - **段 1**: `bin/fge guide talk`（節の本文）を叩いた、または**新しく足した文字列**（Plugin talk の行・言い直した行・SceneSeq の行・`--no-vocab` の行）が tool_result に出た後に Yarn の口を叩いた、に絞る。B の 25 手目の `[guide:talk]` の行を見ただけでは段 1 に数えない（打ち手なしでも通るため）。
  - 捨てる条件 1 の「比べる相手」は B（19.6 分・65）。+30% は 25.5 分・85 応答。
  - +30% は**2 本とも**。rpg-starter を消すと S1 は下がる側へ動くので、甘い側に立つ。
  - 段の区切りは「最初の `[check] OK`、または開始 40 分の遅い方」。段 3（`YarnRunner.` が src に入る）が `[check] OK` の後になる場合もあるため。
  - 応答の数え方（tool_use の通し番号）は走らせる前に基準 2 本で出し直し、notes に数を書く。
  - 「engine へ行った回」の数え方: ENGINE の下のファイルを cat / grep / Read した回。`bin/fge guide` などの道具の出力は数えない（snd の行を engine の実例を読まずに済ませられたかを見るため）。

- 止めてよい所: 最初の `[check] OK`。ただし 1・4 は最初の会話コードを書いた時点で決まるので、そこで自前に倒れていれば、その結果を記録してから続けてよい。打ち切りは開始から 40 分。
- **6. S1 で止めると Yarn の得が測れない**: Yarn の得は S2（e2e で会話を通す・`talk shot`・`yarn graph` で分岐の図）と S3（precommit の `[yarn]`・台詞をデータで足す）に出る。C の回は S1 で判定し、Yarn に倒れた写しから S2 を 1 回だけ走らせる（基準 s1end-b と比べる）までを計画に入れる。Yarn の得の主張は S2・S3 の結果でだけ言う。

## 5. 比べ方の注意（交絡の向き）

- **rpg-starter を消すのは打ち手とは別の差**。基準の 2 本は rpg-starter（Yarn の実例）を読めた（1 回目は 12 回）。消すと (i) 実例が無いので Yarn を採る方へは**不利**、(ii) 実例を読む往復が無くなるので S1 の分・応答は**下がる**方へ有利に動く。結果の書き方: Yarn を採れば保守的な証拠（実例なしで採った）。採らなかった時は「行が効かない」か「実例が無い」か分からない。余力があれば 2 本目を「rpg-starter を消すだけ・A + D なし」の対照にする。
- 差の原因を絞るため、4 の 2・3 で「行が出た回」を必ず記録する。時間・応答は「大きく悪化していない」の確認に留め、打ち手の効き目の主張は事象（至った 3 段）でだけする。
- B の基準は S1（`[check] OK`）までで足りる（19.6 分・応答 65）。会話の実装の形は B の `src/Data.flix` の Line 型。
- ブラウザ版: `Yarn.loadOr` は `Fs.FileRead`。ブラウザ版で dialogue.json が読めるか（game-starter の web の素材の扱い）は S1 では出ないが、本線へ入れる前に確かめる（S3 で落ちると Yarn の印象が悪くなる）。

## 6. 次にやること（親の判断が要る）

1. A（+ D + 3.S）を入れてよいか（道具の変更として相談。guide/talk.md への行の追加は配る AGENTS ではないが、人の確認が要る）。
2. `code: engine` の Plugin `talk` が `plugin check` を通り、plans/plugin.md の T3 の plugin.json と name・code・uses が同じことの確認（実装担当が見る）。
3. D の行を書く時に `docs/novel.md`・api-digest の実物と 1 行ずつ照らす（書けないことを書かない）。済み: 台本で書ける物・ゲームが書く物の分けは review1 §2 の表と api-digest で確かめた。
4. A + D の結果を見て、3.E（copy 種類 `talk-event`）に着手するかを決める。
