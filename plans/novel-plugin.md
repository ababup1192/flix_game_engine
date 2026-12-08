# 会話・ノベル向けの汎用 Plugin の計画（第 4.2 版・2026-12-08）

第 3.1 版（`git show e9801c356:plans/novel-plugin.md`。控え `debug/handoff/novel-plugin.v3.1.md`）からの作り直し。第 3.1 版の §1.4（当て直しの契約）・§1.5（道具 T1・T2）・§1.6（見た目を入れない線）と、§6.5 の人の決めのうち S9 以外を引き継ぐ。根拠は `plans/novel-plugin.notes.md` の「12-08 考え直しの根拠」と `plans/save-ui-spike.notes.md`（枝 `worktree-agent-a24d0dbeadf5961e3`）。レビュー: `plans/novel-plugin.review3.md`（第 4 版 72 点）・`review4.md`（第 4.1 版 84 点。必須 3 を第 4.2 版で直した）。

行数はすべて空行とコメントを除いて数える。

## 第 4 版の直しの対応（review3）

| 指摘 | 直した所 |
|---|---|
| 必須 1 目標が game-starter の 577 行を含んで緩い・比べる相手が無い | §5 を「starter からの差」に・配線／規則／描くコードに割る・Plugin 無しと比べる |
| 必須 2 save-slots が conversation に縛られている | §2・S2: 枠の中身を `payload = Json` にして requires から conversation を外す |
| 必須 3 tape の受け持ちが宙に浮く | 案 a を採り S2 に入れる（+1 h） |
| 必須 4 S5 で結論が出ない | S5 を S3・S4 の前へ・あり／無し × 各 2 人・agent-eval の試験中のお題で回す |
| 必須 5 足りない口が kankan 由来・在る口を数えた | §2 を「在る」「足りない」に分け、kankan だけの物は §8 へ |
| 推奨 1〜10 | §7（テンプレートと寄せない）・§1 の数え方・backlog の主張・門（S1）・§5 #4 の割り方・S5 の表の欄・3D の数え方・見積・`settings` へ改名 |
| review4 必須 1 agent-eval は形が合わない | §5: 小さい台本で回す・打ち切り 2 h か 150 往復・未完は比べから外す |
| review4 必須 2 手本が答えに近い・分け方が人の判断 | §5: お題に「歩きを残す」・①②③ をファイルで分け台本で数える・傾向を出して人へ戻す |
| review4 必須 3 payload = Json に要る口 | §2 の S2 の 1 に Mark の Json の口・Meta の見出し・セーブの版 2 |
| review4 推奨 1〜5 | §7 tape の test・§2 の S2 の 5（選択を越えた変数）・見積の 1 行・notes の出どころ・§8 settings の requires |

## 0. 結論

- **Plugin は「どのゲームにも機能を 1 つ足す部品」**。仕組み（状態と規則）だけを持ち、見た目のコードと矩形の計算を持たない（12-08 の人の決めのまま）。
- **ノベルの完成品は Plugin で作らない**。examples リポの `games/sound-novel-starter` を写して使う形のまま残す（12-08 人の了承「その形で進めて」）。
- **物差しを替える**: 「既存のノベルが何行減るか」をやめ、「starter に機能を足す時、Plugin がある時と無い時で、ゲームが書く配線と規則の行数・担当の往復がどれだけ違うか」で測る。
- まず今ある 3 つ（`conversation`・`backlog`・`save-slots`）で測り、その結果で `portrait-cast`・`settings` を作るか決める。`screen-fx` は外した（S0b で 28 行）。
- engine の pub は足さない。UI の部品の直し 4 件は別に相談する（§3）。
- 見積は **約 28 h**（S3・S4 とも無し 23・片方 28・両方 33。見込みは片方で 28）。

## 1. なぜ形を変えたか（測った数）

| 測った物 | 数 | 読み方 |
|---|---|---|
| kankan を conversation＋backlog で書き直す | ゲーム側 4,709 → 4,681 行（−0.6%。Plugin の写し 331 行は引いた） | 中間の conversation だけの時は 4,721（notes の数） |
| 既存 3 本でテンプレートと同じ行 | kankan 95%（自作 250）・haioku 89%（自作 1,041）・calamity 97%（自作 256） | 既存のノベルは「テンプレートそのもの＋hook と Doc」。自作は `GameCommands`・`GameView`・`GameRes`・`GameBoot` と新しいファイルに集まる |
| テンプレート 8,758 行の内訳 | 画面（描く・入力・状態を読む関数）44%・仕組み 23%・Doc の読み込み 17%・道具 15%・入口と hook 1% | Plugin が置き換えられるのは仕組みの 23% が上限。今の 3 つ（274＋57＋121 = 452 行）で約 5% |
| セーブ画面を engine の UI 部品で書き直す（スパイク） | 172 行 → +6 行（減らない） | 当たり判定と矢印移動は吸えるが、行の大半はカードの中身と 3 種の画面の配置 |
| 0 から組む（`bench/dialogue_sample`・枝） | game-starter（577 行）から足した・変えた行 約 316（うち View 123） | Plugin が効くのはこの場面 |

テンプレート並みのノベルを Plugin だけで作るには画面の 44% を Plugin に入れるしかなく、「軽い・汎用・見た目なし」と同時に成り立たない。Ren'Py や Dialogic が既定の画面を配っているのと同じ所で、そこはテンプレート（examples）の役にする。

## 2. Plugin の線

| Plugin | 持つ物 | 今（行） | 使い道 |
|---|---|---|---|
| `conversation` | 台詞の流し・選択肢・待ち 3 種・コマンドの受け口（`Live/Silent`）・`Hooks`・`restoreTo`・行を `Tape.Marker` へ写す関数（S2） | 枝に 274・test 11 | ノベル・RPG の NPC・チュートリアル・ショップ |
| `backlog` | 会話の履歴（上限）・既読の集合・そこへ戻る・1 つ前へ戻す。行は `Yarn.Line` と `Conversation.Mark` なので会話の一部として持つ | 枝に 57・test 12 | ノベル・RPG の会話ログ（クエストログ・チャット風 UI には使わない） |
| `save-slots` | 枠・ページ・クイック・オートの状態と規則・上書き/削除の確認の要求。枠の中身は `payload = Json`（ゲームが入れる）で、requires は `save` だけにする（S2） | 枝に 121・test 15（今は requires に conversation） | ノベル・RPG のセーブ・中断セーブ・ステージの記録 |
| `portrait-cast` | 立ち絵の枠の状態・出す/消す・表情・位置・話し手を明るく | 未。S5 の後に決める。150 行未満なら作らない（dialogue_sample は `cast = List[String]` とコマンド 2 行で足りている） | RPG の顔絵・対戦相手の絵 |
| `settings`（旧名 options-menu） | 設定値の一覧と範囲（DocSpec）・初期に戻す・保存（`save` の上）。窓・カーソルは持たない（`plugins/README.md` の「決めなかった候補 menu」と同じ理由） | 未。S5 の後に決める。150 行未満なら作らない | どのゲームのオプションにも |

**口: 枝に在る物**（足りない側に数えない）: `openAt`・`pointCursor`・`revealAll`・`release`・`Hooks.line`・`Hooks.chose`・`takeCommands`・`interact`（`Consumed`）。

**口: S2 で足す物**（dialogue_sample と S5 のお題で要る物と、汎用な物だけ）:
1. `save-slots` を conversation から外す（`payload = Json`）。要る口は 3 つ: ① `conversation` に Mark と Json を行き来する口（名前は `xOf` の決まりに合わせて S2 で決める。ゲームは 1 行で呼ぶ。ゲーム側に置くとどのゲームにも約 15 行増える）② 枠の見出し（今は `Conversation.view(w)#line` から取る `excerpt`）はゲームが `Meta` で渡す ③ 枠の Json の形が変わるので `SaveFormat.make("save-slot", 1)` を版 2 にし、古い枠が `save` の決まりで読むだけになる事を test で見る。ノードへ入る時のオートセーブは「オートセーブを取る」口だけを残し、いつ取るかはゲームの hook が決める）。枠の数とページの数は引数（今もそう）。
2. `conversation` の行・話し手・選択肢を `Tape.Marker` へ写す関数（約 50 行）と、Marker になる test を dialogue_sample に置く（第 3.1 版の決め 10 案 a・12-06 の人の決め「セリフの注釈はどのゲームでも」）。
3. 既読: 集合は `backlog` が持つ（今のまま。`backlog` → `conversation` の requires の向きを崩さない）。`conversation` は既読を知らない。
4. `backlog` の上限を引数に。
5. 選択を越えて戻した時に、選択肢で入った Yarn の変数も戻る事の test を 1 本（旧の `testRollbackOverAChoiceUndoesItsVariables` と同じ主張。今の `backlog` の test は履歴の行が消えるまでしか見ていない）。

## 3. engine の UI 部品（この計画の外・別に相談）

セーブ画面のスパイクで出た 4 件。どれも数行ずつしか減らないので急がない。S5 の「詰まった所」の表にこの 4 件の欄を先に置き、同じ所に詰まった回数を相談の根拠にする。
1. `UiFocusNav` に端で回り込む指定（今は端で止まり、テンプレートの動きと違う）
2. `UiButton.Style` に角丸と選択中の指定
3. 格子の i 番目の矩形を返す純関数
4. `UiFocusNav.hitTest` を複数の列へ一度に当てる口

## 4. 段

運用は第 3.1 版 §5 の 3 つ（段・`plans/novel-plugin.notes.md`・親が引いた名前）。担当は sonnet、java・go・make は同時に 2 人まで（12-08）。

| 段 | 何を | 緑の門 | 見積 |
|---|---|---|---|
| S1 取り込み | 枝 `worktree-agent-aee9b4f5df7f5c2fa`（conversation の hook・backlog・save-slots・dialogue_sample の 3 画面）を main へ（人の OK の後）。門を 1 つ足す: dialogue_sample の `src/Plugin/**` が `plugins/*/src` とバイト一致か（`bin/fge plugin check` の中か bench の門。どちらかは S1 で決める） | `plugin check`・dialogue_sample の check・test・flow・バイト一致の門 | 2 h |
| S2 口 | §2 の 1〜5。dialogue_sample の test を足す | Plugin の test・dialogue_sample の test・tape の test・セーブの版 2 の test | 7 h |
| S6 道具（S5 の前へ） | 第 3.1 版 §1.5 の T1（assets は無ければ置く・`projectFields` は 2 回流して不変）・T2（見た目の語の検査・「次」の案内）。道具の穴で S5 の往復が増えないように先に | go テスト・`plugin add` の 2 回流し | 3 h |
| S5 測る | §5 のとおり。台本を作り（1〜2 h）、2D 4 回・3D 2 回を 2 並びで 3 巡 | 表ができた。**人へ戻す**（S3・S4 をやるか・§3 を相談するか） | 11 h |
| S3 portrait-cast（条件つき） | S5 で要ると出た時だけ | Plugin の test・見本の flow・描き出しを人が見る | 0〜5 h |
| S4 settings（条件つき） | 同上 | Plugin の test・設定の flow | 0〜5 h |
| レビュー | S5 の結果に 1 回 | — | 1 h |

計: S1 2・S2 7・S6 3・S5 11・レビュー 1 = 24 h に、S3・S4 が 0〜10 h。S3・S4 とも無し 23〜24・片方 28・両方 33（S2 は review4 必須 3 で +1 h）。S1〜S2 の実時間で S5 以降を直す。

## 5. 測り方（S5）

**回し方**: agent-eval（答えの文を正規表現で照らす仕組み）には乗せず、小さい台本で回す。台本は ① starter を一時の場所へ写す（`debug/`・`plans/`・dialogue_sample の答えになる所を除く）② 固定のお題の文で担当を起こす ③ 終わったら starter との差を数える ④ transcript から往復を数える。engine の拡張ではなく道具。**打ち切り**は 1 回 2 h か 150 往復。上限で終わった回は「未完」として表に残し、行数の比べから外す（未完の数そのものも結果）。java・make を回す担当は同時に 2 人まで。

**お題**: 固定の文。「game-starter の歩きを残したまま、近づいた相手に話しかけると会話が流れ・選択肢で分かれ・履歴を開けて・3 枠にセーブとロードができる物を足す。緑の基準は与える flow 1 本が通る事」。3D 版は「game-starter-3d で NPC に話しかけると会話が流れる（選択肢 1 つ）」。

**条件**: 「Plugin あり」（`bin/fge plugin add` を使ってよい・dialogue_sample を手本に見せる）と「Plugin 無し」（engine の部品だけで自分で書く。examples のテンプレートは見せない）。各 2 人・計 4 回（3D は各 1 人・計 2 回）。毎回、前の結果を知らない新しい担当。

**数える物**（starter から足した・変えた行。台本が数える。写した Plugin のコードは数えない。分け方はファイルで決める: ③ = View と描く関数のファイル・①＋② = それ以外の src・数えない = `test/`・`e2e/`・`src/dev/`・台本（`.yarn`）・assets の JSON。① は「あり」の時だけ、Plugin の名前を呼ぶ行と hooks の record を数える）:

| # | 数 | 目標 |
|---|---|---|
| 1 | ① Plugin へ繋ぐ配線（hooks・Controls の取り合い・World の欄）＋② ゲームが書く規則（コマンドの処理・snapshot/reset） | **Plugin 無しの半分以下**。参考に dialogue_sample の実測を S1 で割って載せる |
| 2 | ① だけ | 60 行以内（第 3.1 版から据え置き） |
| 3 | ③ 描くコード | 報告だけ（Plugin が意図して持たない物。あり／無しで差が無いはず） |
| 4 | 会話を 1 つ足すのに触るファイル | 話し手が増えない会話は 2 つ以内（台本と、要ればコマンド）。話し手が増える会話は数えて `portrait-cast` の判断に使う |
| 5 | 往復（transcript から: check・test・flow の赤・`plugin add` で止まった回数） | Plugin 無しより少ない |
| 6 | 3D: ① ＋ ②（近づく判定と 3D の上の窓は ③ に入れて別に数える） | 80 行以内（2D の ① の目標 60 に、3D の入力の繋ぎ 20 を足した見込み） |
| 7 | 使われなかった Plugin の口・詰まった所（§3 の 4 件の欄つき） | 一覧 |

**判定**: S5 は合否でなく傾向を出して人へ戻す。目標の欄は「傾向の向き」を見る目安。各条件 2 回の結果が目標の両側に割れた時は、その条件だけ 3 回目を足す（+2 h まで）。

## 6. 人に決めてほしい事（おすすめを先に）

| # | 決め | おすすめ | 代わりの案 |
|---|---|---|---|
| 1 | 枝 aee9 の取り込み（S1） | **取り込む**（check OK・test 92 本緑を確かめ済み） | S2 まで枝で進めてからまとめて取り込む |
| 2 | 既存 3 本の S9（第 3.1 版 §6.5 の決め） | **やめる**。kankan の試しの枝は控えとして残し push しない | haioku の hook（GameCommands）だけ Plugin へ寄せられるか 2 h で見る |
| 3 | S5 の「Plugin 無し」の条件 | **engine の部品だけで自分で書く**（Plugin の価値そのものを測る） | examples のテンプレートから写してよい（実際の作り方に近いが、写す量を測る事になる） |
| 4 | §3 の UI 部品の 4 件 | **今はやらない**。S5 で同じ所に詰まったら相談 | 1（回り込み）だけ先に入れる |
| 5 | `options-menu` を `settings` に改名 | **改名する**（窓を持たないので中身に合う・Unity・Godot と同じ呼び方） | 据え置き |
| 6 | `bench/novel_plugin/baseline`（旧ノベルの控え） | **残す**（templates-out 段 6b の後に旧と比べる時の材料） | 消す（examples に旧が残るため） |

## 7. やらない事

- ノベルの完成品を Plugin で作ること・既存のノベルを Plugin へ移すこと。
- **テンプレートと Plugin を寄せること**: examples の sound-novel-starter は自前の `WorldRead`・`Saves` を持ち続け、Plugin と別々に直る事を受け入れる。テンプレートの直しは examples 側の受け持ち。
- tape の test を engine に残すこと: TestTape・TestFlowVideo・tape の 3 flow（`tape`・`tape_own_pace`・`tape_thanks`）は旧テンプレートと一緒に examples へ出る（見本 ② はもう無い）。engine に残るのは dialogue_sample の Marker の test だけ。templates-out §2.5 の表へ 1 行足す。
- Plugin が矩形や絵を持つこと。Plugin ごとの長い README。`screen-fx`。
- engine の pub を足すこと（§3 は別に相談）。

## 8. 確かめられていない事・控え

- `save-slots` を `payload = Json` にした時、dialogue_sample の 3 画面と flow が今のまま通るか（S2。Mark の Json の口・Meta の見出し・版 2 を入れた上で）。
- `settings` の requires: 保存まで持つなら `save` が付く。値の一覧と範囲だけにして保存はゲームが `save` で行う形と、S4 をやると決めた時に選ぶ。
- `portrait-cast`・`settings` が 150 行に届くか（S5 の後）。
- agent-eval の試験中のお題として、2D 4 回・3D 2 回を 9 h で回せるか。
- kankan の試しで出た口（押し出し式のクイック・オート 6 枠・設定と既読を 1 ファイルに束ねる・頁の積み方・選択を越えて戻す）は、S5 で同じ要求が出たら拾う。束ね方は `save` の受け持ちかを、出た時に決める。
