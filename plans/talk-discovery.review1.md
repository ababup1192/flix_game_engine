# talk-discovery レビュー 1（読むだけ・2026-12-07）

対象: plans/talk-discovery.md（＋ .notes.md）の打ち手 A（Plugin `talk`・plugin.json だけ）＋ D（guide/talk.md・docs/modules/ui.md の言い直し）を、engine-bench-cost の S1（最初の `[check] OK`）で測る回（ベンチの 3 本目 = C）。
読んだ物: go/internal/plugins/{plugins,add}.go・go/cmd_plugin.go・go/internal/doclookup/pluginhint.go・go/internal/yarn/run.go・bin/lint-rules/{scopes,docsearch}.json・docs/api-digest/engine_world.md（Yarn・YarnRunner・YarnCommands・UiDialog・UiTypewriter）・docs/novel.md・agents-pack/guide/{talk,novel,test-flow,time-audio,ui}.md・docs/modules/ui.md・plans/plugin.md。

## 1. 点数: 60 / 100

記録から「見えたのに採られなかった」を切り出した調べ（§1）と口の表（§2）は良い（30 点満点で 27）。打ち手の中身（40 点満点で 20）と測り方（30 点満点で 13）が足りない。80〜90 に届かない所:

| # | 届かない所（事実） | 減点 | 直し方 |
|---|---|---|---|
| 1 | **`plugin add talk` は engine 種類だと 1 行で終わり、`usage` も「次」も出ない**。`add.go` の `Lines()` は `CopyChain` が空なら `[plugin] project.json の plugins へ宣言しました: talk（src は写しません。engine に入っています）` だけを返して return する。`plugin list` も name・code・summary の 3 列だけ（`cmd_plugin.go:36`）。計画 §3 A の「`plugin add talk` の「次」の 1 行」は出ない。担当が plugin list → add の 9 秒の動き（プラットフォーマー）をなぞると、add の後に行き先が無い | −10 | (a) summary の 1 行に行き先まで書く（「…→ bin/fge guide talk」で終える）。add の出力には頼らない、と計画に書く。(b) engine 種類にも usage を「次」に出すのは Go の変更（`bin/fge-go` の置き替えが要る）なので次の回へ、と明記 |
| 2 | **お題のイベントは Yarn だけでは書き切れない**（§2 の答え）。engine が自分で扱う命令は `<<wait>>` だけ（Yarn.Command の doc）。`YarnRunner.start` / `step` は「台詞・選択肢・wait」までを 1 回で流すので、`<<walk>>` の Command と次の台詞の Line が**同じ出来事の列で一緒に返る**（命令で止まらない）。ノベルの「命令が待たせる」（`Commands.Out.Wait`・`Timed`・`Stage`）は sound-novel-starter のテンプレートの物で、game-starter には無い。D の下書き「イベントの演出も台本に書ける、と言い切る」をそのまま書くと、担当は guide talk へ来ても歩き・よける・操作止めの書き方が見つからず、自前へ戻る（仮説 c に効かない） | −10 | D の行を「台本に書ける物」と「ゲームが書く物」に分けて正直に書く（§2 の表の 4 行）。歩きの終わりまで次の出来事を出さない書き方（出来事の列をゲームが持つ）を 1 行で示す。行に収まらなければ engine の docs/ に短い節を足し行から指す（`<<wait 秒>>` を歩きの後に置く手もあるが、秒を 2 か所に書く） |
| 3 | **game-starter で `bin/fge yarn build` は初回に落ちる**。vocab.json が無いと `語彙が無い — make talk-vocab で書き出す（語彙を見ずに組むなら --no-vocab）`（`run.go:367`）で exit 1。`make talk-vocab` は game-starter に無い。S1 の往復が 1〜3 回増え、「Yarn は手間」の仮説を担当に裏付けてしまう | −6 | guide/talk.md に「語彙を持たないゲーム（game-starter）の build」の行: `bin/fge yarn build assets/talk --no-vocab`（後で語彙を足す時は vocab.json を手で書く）。エラー文の直し（make talk-vocab を出さない）は Go なので次の回 |
| 4 | **plans/plugin.md の Plugin `talk` と重なる**。plugin.md は `talk` を「Yarn・YarnRunner・YarnCommands・YarnStorage・RichText・UiDialog・UiTypewriter を plugins/talk へ出す（T3・layers の package）」親として決めており、plugin.json の下書き（summary「Yarn の台本と会話の進行」・`uses: ["core"]`）もある。scopes.json の `plannedOrigin.talk` もある。計画 C はこの名前を先に使うのに触れていない | −5 | 計画に「plugin.md の T3 の先取り。plugin.json は T3 でそのまま使う（name・code・uses を plugin.md と同じにし、summary だけ本計画の語に）」と書き、plugin.md の notes にも 1 行。スパイクは worktree だけなので本線への影響は無いが、本線へ入れる時の段取りに要る |
| 5 | **測り方の穴**（§4 に詳しく）: 1 本で決める・rpg-starter を消す差・B の AGENTS.local.md を入れるか未定・「`plugin add talk` を叩いた」を至ったと数える・S1 の時間で Yarn の費用を測り切れない | −9 | §4 の直し |

ほか小さな所（減点なし・直すとよい）:
- summary に語を並べすぎると `guide <語>` の末尾の案内が会話と関係の無い問い（`guide イベント`・`guide 窓`・`guide 分岐`）でも出る（`writePluginHint` は 2 文字以上の語の部分一致）。お題の語のうち会話に固有の物（会話・セリフ・台詞・NPC・選択肢・はい／いいえ・文字送り・Yarn）に絞り、「イベント」は「会話中のイベント」のように会話と組で書く。
- pluginhint_test は合成の plugins/ を使うので、本物の plugins/talk を足しても go のテストは動かない（確認済み）。docsearch の索引は実行時に engine の md から作るので、D は ENGINE を向けるだけで効く（確認済み）。recall floor は guide の行の順位を見るので、D で行の字を変えたら floor の確認は本線へ入れる時に 1 回要る。
- 実行時: `Yarn.loadOr` は `Fs.FileRead`。ブラウザ版で dialogue.json が読めるか（game-starter の web の素材の扱い）は S1 では出ないが、本線へ入れる前に確かめる（S3 で落ちると Yarn の印象が悪くなる）。

## 2. 「見たのに採らなかった」仮説と、打ち手が効く筋

記録から言えるのは「出た行が `会話のシナリオを .yarn で…（実例 sound-novel-starter）`・`Yarn.loadOr + YarnRunner.start / step` で、RPG の NPC・窓・選択肢・イベントへの言及が無かった」まで。採らなかった理由の候補を分けると:

| 仮説 | A（Plugin talk）が効くか | D が効くか |
|---|---|---|
| (a) ノベル用に見えた（実例が sound-novel-starter） | 効く（summary に RPG の語。plugin list は 2/2 で最初の 10 手に見られる） | 効く（ui.md:20・21 と talk.md の 1 行目） |
| (b) 手間が増える（build・vocab・窓は UiDialog と別・選択肢の窓は無い） | 効かない | 行を足せば一部効く（`--no-vocab`・Line→UiDialog・Choices→UiMenu）。ただし本当に手間は増える（下） |
| (c) イベント（歩く・！・よける・操作止め）が守備範囲に見えない | 効かない | 正直に書けば「台本に命令を書き、ゲームが順に流す」まで。**ゲームが書く量は自前と大差ない** |

筋の通り方の評価: (a) には強く効く。(b)(c) は「見落とし」でなく**担当の判断がある程度正しい**可能性がある。自前の `Line.Say(名前, 文)`・`Line.Run(Act)`（B の Data.flix）は、YarnRunner の `Event.Line`・`Event.Command` の列とほぼ同じ形で、Yarn に替えて減るのは「台詞を .flix に書く分」だけ、増えるのは build・dialogue.json の読み込み・命令の引数の読み（YarnCommands.parse）。S1 の分・応答で Yarn が勝つ見込みは薄い。

→ 計画の成功の目安を「S1 で至る・採る・遅くならない」に置くなら、効き目の主張は (a) に絞り、「Yarn にした方が速い」とは言わない。Yarn の得（台本を Doc として直せる・`bin/fge talk shot`・`yarn graph`・`yarn script`・分岐の検査・台詞が型の往復に混ざらない）は S2・S3（直し・e2e・precommit）で出る物なので、そこで測る。

(c) の本当の穴は「game-starter に会話中のイベントを順に流す部品が無い」こと。データだけの回の後の候補として、**copy 種類の Plugin（例: `talk-event`・`requires: ["talk"]`）**に「YarnRunner の出来事を 1 つずつ出し、命令はゲームが終わりを知らせるまで次を出さない・その間 `isBusy`」だけの小さな部品を置く手がある。plugin.md の「novel と将来の rpg は talk の子」に沿い、copy 種類なので `plugin add` の「次」に usage が出る（#1 の穴も避ける）。plugins/ は engine/ ではないが、Flix のコードとテストが要る（java の担当 1 人）。

### お題のイベントは Yarn のコマンドと engine の道具で書けるか

| お題の場面 | 台本（Yarn）で書ける | engine の道具 | ゲームが書く物 |
|---|---|---|---|
| 名前つきの窓・文字送り | `村長: こんにちは`（`Yarn.Line` の speaker） | UiDialog（speaker・body・UiTypewriter）。`openWith` は行の列を取るので、Yarn の 1 行ごとに開き直す | Line → UiDialog.Line の詰め替え |
| セリフ 4 ページ | 4 行 | 同上（`advance`）・`YarnRunner.step(Advance)` | 送りのキーを両方へ渡す |
| はい／いいえ | `-> はい` / `-> いいえ`・`<<if>>`・`$変数` | `Event.Choices`・`step(Choose(i))`・`choicesFollow` | 選択肢の窓（UiDialog には無い。UiMenu で） |
| NPC が画面外から歩いて来る・横へよける | `<<walk npc x=… >>` と書けるが中身は無い | `Event.Command`・`YarnCommands.spec` / `parse`（型付きの引数・vocab.json に書けば build が止める） | 動き・終わるまで次の出来事を出さない列 |
| 「！」 | `<<emote npc ! >>` | 同上 | 絵と出す秒 |
| その間操作できない | — | `YarnRunner.isOpen`（UiDialog.isOpen の doc も「入力を止める判定に使う」） | 列が空でない間も止める（会話の前の歩きは runner が開く前かもしれない） |

結論: **台詞・ページ・選択肢・分岐は Yarn と engine で書ける。歩き・！・よける・待ちは名前を台本に書けるだけで、動かすのも待つのもゲーム**。欠けているのは「命令で止まる」仕組み（novel のテンプレートの Commands.Out.Wait に当たる物）が game-starter から使える形で無いこと。D に「書ける」と書く時はこの分け方で書く。

## 3. S1 の残りの往復（engine へ 15 回）に同梱できるデータだけの手

| 往復 | データだけで打てるか | 置き場 |
|---|---|---|
| セーブの書き方 | 打てる。test-flow.md に SaveFormat の行はあるが「ゲームのセーブを 1 本書く（どこへ・何を）」の行が無い | guide/test-flow.md か ui.md に 1 行（SaveFormat.make → save / load・置き場の口） |
| `.snd.star` の書き方 | 打てる。time-audio.md は「台本 `*.snd.star` を `bin/fge snd build`」だけで書式が無い。docs/snd-ops.md はある | time-audio.md の行から docs/snd-ops.md の節を指す・最小の 3 行の例 |
| TextDraw・App の引数 | 半分。`bin/fge api` が形 1 行で record の欄を出さない（cost の notes の穴）のが元で、これは Go | docs/modules/*.md に「よく使う欄」の行を足すのは出来るが、根本は api の出力（Go・次の回） |
| rpg-starter を読む | スパイクでは worktree から消すので**打ち手とは別に消える**（下の交絡） | — |
| 予約語 def・use | データでは効かない（B で表を書いても出た）。check の初回に全部出す・書く前に止めるのは Go か hook | 次の回（Go） |

同梱の可否: **セーブと .snd.star の 2 行だけは同梱してよい**。理由: talk の判定は「どの出力の行を見た次の手」で事象ごとに取るので、別の口（`guide セーブ`・`guide 音`）の行が増えても切り分けは崩れない。S1 の分・応答の合計は、1 本ではどのみち打ち手ごとに割れない（§4）ので、同梱で失う物は小さい。
ただし次は同梱しない:
- 会話の問いの出力に混ざる物（docsearch-synonyms.json・`会話` に当たる語を持つ行の追加）。B の 25 手目は 6 本の問いを 1 回で流し約 70 行を見ているので、行の順と量が変わると「出たのに見送った」の比べが崩れる。
- Go の変更（ENGINE だけでは効かず、`bin/fge-go` の置き替えで道具全体の版が変わる）。
- 同梱した行には「出た回・次の手」を talk と同じ書式で記録する（engine へ行った回数を分類ごとに 15 回と比べる）。

## 4. 測り方の穴

1. **1 本では決めない**。B（19.6 分・65）と A（24.0 分・97）の差は打ち手の差と同じ大きさで、同じ設定の振れ幅を測っていない。決めてよいのは**事象の有無**（会話のコードを書く前に `guide talk` を叩いたか・`*.yarn` を書いたか）だけ。時間・応答は「大きく悪化していない」の確認に留める。事象が 1 本で出なければ、同じ設定で 2 本目（java 2 本まで）を走らせてから B・C の手へ進む。
2. **rpg-starter を消すのは別の差**。基準の 2 本は rpg-starter を読めた（1 回目は 12 回読んだ）。消すと (i) S1 の分・応答が下がる方へ、(ii) Yarn の実例が無いので採る方へは不利に動く。Yarn を採れば保守的な証拠になるが、採らなかった時は「行が効かない」か「実例が無い」か分からない。結果の書き方にこの向きを書く。余力があれば 2 本目を「rpg-starter を消すだけ・A+D なし」の対照にする。
3. **B の AGENTS.local.md（速く作る決まり）を入れるか決める**。比べる相手は B なので入れる方が筋（差を talk の打ち手だけにする）。計画 §4「同じ物」に書く。engine の版（止血後の e5bb58088 以降）も B と合わせる。
4. **「至った」の数え方**。`plugin add talk` は宣言だけで何も起きないので、至った証拠にしない。数えるのは (1) 会話のコードの最初の Write より前に `guide talk`（か `guide` の出力の talk 節）を読んだ、(2) `*.yarn` を Write した、(3) src に `YarnRunner.start` が入った、の 3 段。`plugin add talk` は (0) の途中の印として記録だけする。
5. **採った後の詰まりも測る**。Yarn に倒れた担当は `yarn build` の語彙エラー（#3）・命令の順の作り（#2）で往復が増える。S1 の表に「Yarn に倒れてから `[check] OK` までの往復と、その内 yarn build・YarnRunner・YarnCommands の往復」を足す。ここが多ければ次の手は copy 種類の部品（§2）。
6. **S1 で止めると Yarn の得が測れない**。Yarn の得は S2（e2e で会話を通す・`talk shot`）と S3（precommit の `[yarn]`）に出る。C の回は S1 で判定し、Yarn に倒れた写しから S2 を 1 回だけ走らせる（基準 s1end-b と比べる）までを計画に入れる。
7. 応答数の数え方を基準と同じに出し直す（計画 §4 に書いてある通り。cost の表の 97・65 が assistant の応答か tool_use かを notes に 1 行で固定）。

## 5. 直す順（上位 3 つ）

1. D の文面を「台本で書ける／ゲームが書く」に分け、`--no-vocab` の行・Line→UiDialog・Choices→UiMenu・`isOpen` の行を足す（#2・#3）。「イベントも台本に書ける」とは書かない。
2. summary を「会話に固有の語＋行き先 `bin/fge guide talk`」の 1 行にする。engine 種類の `plugin add` は何も案内しないことを計画に書く（#1）。plugin.md の talk と name・code・uses を合わせる（#4）。
3. 測り方: 事象の 3 段で判定・1 本で決めない・B の AGENTS.local.md を入れる・rpg-starter を消す差の向きを結果に書く・Yarn に倒れた後の往復を数える（#5）。
