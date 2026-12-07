# ノベルとテープを部品（addon）に分ける下調べ（引き継ぎメモ・調べ役 → 計画役）

調べた日: 2026-12-06。読むだけ（java・go・make・flix・起動は打っていない）。部品の形は plans/engine-skeleton-recipes.md §4・plans/plugin-row-contract.md・~/cmp/skel0（addons/water・sunset-sky・tools/fge-addon.py）。
他セッションが sound-novel-starter の Layout・StoryDoc・View・ViewText・render/FlowVideo・assets/novel.story.json（と story.schema.json・test fixture の同名）を書き換え中（git status で M）。

## 0. 先に結論

| # | 結論 |
|---|---|
| 1 | 部品に分けられる線は「ノベル本体」と「テープ」の間にだけ引ける。ノベルの中（芯と舞台）は Saves が Stage・Cast・PropertyTween を持つので、今は 1 つの塊 |
| 2 | テープはノベル抜きでは成り立たない。tape.json の必須欄に yarn・node・timeline・lines があり（go/internal/tape/schema.go の `required`）、頁（template.html 1634 行）も台本の帯・メッセージ窓を前提にする。3D/2D の一般のゲームに付箋は今は付けられない |
| 3 | テープ側から見たノベルの知識は少ない（下の §2）。逆向き（ノベル本体がテープを呼ぶ所）は 6 か所だけで、どれも「台詞の字の差し替え」と「バナー」 |
| 4 | templates/game-starter は 2D（Vec2・PxSprite・Shader）。ただし World が「主人公を動かす」で、ノベルは World ごと別物。部品として「差す」より、ノベルは骨組み（テンプレ）のまま、テープなどの周辺を部品にする方が素直 |
| 5 | 妥当な数は 2（novel と tape）。余力があれば tape を tape-base（一般）と tape-novel に割るが、Go と頁の改修が前提。依存の向きは tape → novel |

## 1. sound-novel-starter/src のファイルを役で分ける

凡例: A 芯 / B 見た目・演出 / C テープ / D ゲーム固有・見本・道具。「Doc」は novel.*.json を読む宣言層。Mod 名はファイル名と同じ（Main.flix だけ mod 無し）。

| ファイル | 役 | 1 行 |
|---|---|---|
| World.flix | A | 状態の形（Screen・Panel・Setting・Event・Executed）と小さな口。talkCursorOf（テープの問いの元） |
| WorldRead.flix | A | 読み進める規則（送る・選ぶ・文字送り・オート・スキップ・restore・openAt）。シナリオ行を字にする所で ScriptEdits.editLine を呼ぶ |
| WorldLog.flix | A | バックログと戻る |
| WorldMenu.flix | A | タイトル・クイックメニュー・確認ウィンドウ。Rail を呼ぶ |
| WorldSaves.flix | A | セーブ・ロード画面の規則 |
| WorldSettings.flix | A | 設定画面の規則（Layout も呼ぶ） |
| Page.flix | A | 画面の文章（NVL 頁・ADV 1 行）と文字送り。行に Yarn.Source（ファイル・行）を持つ（既読の鍵） |
| Talk.flix | A | .yarn とコードの繋ぎ（Commands・Gate・Res を呼ぶ） |
| NovelBeat.flix | A | 1 ビートの出来事を engine の Timeline に並べ、待ちを決める（World・WorldRead・ViewText が使う） |
| Saves.flix | A | セーブデータ・既読・設定と読み書き。Stage・Cast・PropertyTween・Page を中身に持つ（芯と舞台の結び目） |
| Res.flix | A | 描く元の束（Doc 群・dialogue: Yarn.Program・commands・onLine・game・scriptEdits） |
| Controls.flix | A | 入力の解釈・音の宣言・Doc の読み込みと読み直し（docTable）・interact |
| Starts.flix | A（と C） | App.withStarts の登録簿。talk の始まりで ScriptEdits.applyArgs/fileRows/startLine を呼ぶ（テープの「ここから遊ぶ」の入口） |
| Game.flix | A | App の組み立て（withDocTable・addClock・withAudio・withStarts・withFlow …）。実機・flow・テスト共通 |
| Main.flix | A | 入口（Doc・セーブを読んでから起動・addOutput でセーブを書く）。SceneRender を呼ぶ |
| E2e.flix | A（と C） | flow の語彙（probes・drives・roles・ready・replies）。probe talkCursor がテープの timeline の元 |
| Commands.flix | B（芯の表） | 演出コマンドの表と execute（Stage・Cast・PropertyTween を当てる）。引き手は Controls・Talk・Res・World・WorldRead |
| Stage.flix | B | 舞台（背景・文章の出し方・props・立ち絵）の状態 |
| PropertyTween.flix | B | 名前付きの値と tween の表（トランジションの元） |
| Cast.flix | B | 立ち絵・小物の層（出す・替える・消す・置き場） |
| CastDoc.flix | B | novel.cast.json |
| Backdrop.flix | B | 背景写真の時間帯シェーダー |
| BackdropDoc.flix | B | novel.backdrops.json |
| EffectsDoc.flix | B | novel.effects.json（粒の演出の表） |
| ViewStage.flix | B | 舞台の world 層（背景・立ち絵・粒・覆い・カメラ）を並べる |
| ViewText.flix | B（芯寄り） | 文字の層（NVL・ADV・縦の頁）。NovelBeat・Page・Layout を呼ぶ |
| View.flix | B | World → 描く物。タイトル・画面・メニュー・トースト。editedBanner（テープの「直した台本」バナー）をここに持つ |
| Layout.flix | B | 画面の矩形（View と Controls が同じ関数を引く）。FlowVideo の objects も引く |
| Rail.flix / RailDoc.flix | B | 縦の画面の右端の列と … メニュー / novel.rail.json |
| Gate.flix / Hint.flix / Gesture.flix | B | 払い・タップで選ぶ選択肢 / 入力の案内 / 押しの分類。Gesture は KindDoc・World も使う（芯の入力の下地でもある） |
| PromptsDoc.flix | B | novel.prompts.json（Gate の案内） |
| ThemeDoc.flix | B | novel.theme.json（字・窓の色・メッセージ枠の型・話し手の色 speakers）。TapeOut が speakers を読む |
| KindDoc.flix | A/B | novel.kind.json（手触りの数・設定の出発点） |
| KeysDoc.flix | A | novel.keys.json（キー割り当て） |
| StoryDoc.flix | A | novel.story.json（画面の言葉・話し手の呼び名・最初のノード）。Label に ScriptEdited・ScriptEditsSkipped（テープ用の 2 語）。TapeOut が speakerIds・nameOf を読む |
| MixerDoc.flix / SoundLength.flix | A | novel.mixer.json のテンプレ分 / 効果音の長さ |
| PortraitDoc.flix / SmallScreenDoc.flix | B | 縦の画面・小さい画面の字と押せる物の大きさ |
| CreditsDoc.flix / CreditsLayout.flix | B（任意の機能） | クレジット。World と View が使う |
| ScriptEdits.flix | C | 「ここから遊ぶ」が URL に載せた行・直しを当てる。fnv1a・Row・Applied・rowsOf・fileRows・startLine・applyArgs・editLine。Yarn だけを使う（ノベルの他の mod を呼ばない） |
| render/TapeOut.flix | C | Flow.Outcome → tape.json の字。Table（ゲームが渡す表）・Run |
| render/TapeJson.flix | C | tape.json / restore.json の値の小物（TapeOut と MigrateOut が共有） |
| render/MigrateOut.flix | C（移行） | bin/fge migrate diff の記録（events・ranLines・buses・frames）。テープとは別の道だが TapeOut・E2e・World.Executed を使う |
| render/FlowVideo.flix | C | flow を動画に。tapeTable（title・msg・objects・playUrl）を組み、tape.json を書く。Layout・SceneRender・MigrateOut・Game を呼ぶ |
| render/SceneRender.flix | D（道具） | 描き出し（PNG）。ノベルにもテープにも付くが、どちらの部品にも入れず骨組み側 |
| Shots.flix / ShotsDoc.flix | D（道具） | 描き出しの場面を作る World / novel.shots.json。ノベルの World を組むのでノベル側 |
| GameBoot.flix / GameCommands.flix / GameE2e.flix / GameRes.flix / GameView.flix | D | このゲームだけの口（ゲームの持ち物。テンプレの追随では上書きしない）。部品側の「口の穴」になる |
| test/TestTape.flix・TestScriptEdits.flix・TestMigrate.flix・TestFlowVideo.flix | C | テープ・移行のテスト（449・185・183・97 行） |
| e2e/tape.flow・tape_own_pace.flow・tape_thanks.flow | C | テープ用の flow（ほかの flow は A のテスト） |
| Makefile の `include .../mk/tape.mk` | C | make tape・tape-publish（engine の mk/tape.mk） |

## 2. 塊の間の依存（誰が誰の名前を呼ぶか）

方法: 各 mod 名の `Mod.名前` の出現をファイルごとに数えた（2 の行列。個別の使い方は refactor usages で確認）。

### 2.1 ノベル内（A と B）

| 向き | 内容 |
|---|---|
| World・WorldRead・Controls・View・Saves → Res・Stage・Cast・PropertyTween・Page・Commands・Layout | ほぼ全部が Res と World を引く。Saves は Stage・Cast・PropertyTween・Page を持つ（セーブに舞台が入る） |
| Commands → Stage・Cast・PropertyTween | 演出コマンドの apply が舞台を直す。Talk・Res・WorldRead・Controls・World が Commands を引く |
| World → Commands・Gate・Gesture・Page・Saves・NovelBeat・CreditsLayout | 状態の形が演出・入力の型を持つ |
| View → ViewStage・ViewText・Hint・Rail・Layout・CreditsLayout・Backdrop（ViewStage 経由） | 描く側の木 |
| 芯（World* ・Page・Talk・Saves）→ 舞台（Stage・Cast・PropertyTween・Commands）は片方向ではなく、Saves と World が舞台の型を持つので切れない | 分けるなら Stage の型を芯へ寄せるか、芯が舞台を「不透明な値」で持つ口が要る |
| GameCommands・GameView → Stage・PropertyTween・Cast | ゲームの穴は舞台の型を直に見る（部品の口が舞台の型を公開する必要） |

### 2.2 テープ → ノベル（テープが知っているノベルの物）

| 使う物（相手の mod） | どこから | 何のため |
|---|---|---|
| World.talkCursorOf・World.Executed・World.Event・World.choicesOf・World.Entry | TapeOut・MigrateOut | 実行位置（timeline）・選択肢（choices）・台詞の出来事 |
| Res の dialogue（Yarn.Program）・story・theme | TapeOut | lines（台詞の行）・speaker/speakers（話し手と色） |
| StoryDoc.speakerIds・StoryDoc.nameOf・ThemeDoc.speakerOf（Speaker の color・ink） | TapeOut | 話し手の名前と色 |
| Page.isDone 系・World.pageOf | E2e（probe lineDone・drive reader） | flow が台詞を読む |
| WorldRead.openAt・WorldRead.restore | Starts・FlowVideo の restore | 始まりの行まで進める |
| Layout.titleHeadingBottomY など | FlowVideo の objects | 画面に出ている物の矩形（付箋で囲める物） |
| Game.app・GameBoot・Shots・SceneRender | FlowVideo | 流す App・描く道 |
| Yarn.Statement・Yarn.Line（engine） | ScriptEdits・TapeOut | 台本の行（行番号・話者・ファイル）。ページ（頁の分け）は知らない。tape の「ページ」は台詞 1 つ=1 行で、NVL の頁区切りは使わない |

テープが知らない物: 立ち絵・背景・レール・トランジション・セーブの中身（Saves）。台本の「行番号」と「話者」は主役（Yarn の Source.file・line と Line.speaker）。

### 2.3 ノベル → テープ（逆向き。部品に分けると穴が要る所）

| 場所 | 呼ぶ物 | 性質 |
|---|---|---|
| Res.flix の欄 `scriptEdits = ScriptEdits.Applied`・`withScriptEdits` | ScriptEdits.Applied | 型を持つ（Res の欄 1 つ） |
| Controls.loadResWith | ScriptEdits.none() | 初期値 |
| WorldRead.shownLineOf・executedOf | ScriptEdits.editLine | 台詞の字の差し替え（`Yarn.Line -> Yarn.Line` の関数 1 つに置き換えられる） |
| Starts.talk | ScriptEdits.applyArgs・fileRows・startLine・rowsOf | 始まりの引数（line・at・edit.<行>・was.<行>）を読む |
| View.editedBanner と StoryDoc.Label.ScriptEdited・ScriptEditsSkipped | env#res#scriptEdits | 「直した台本で遊んでいます」バナーと、その 2 つの文言（他セッションが View・StoryDoc を編集中） |
| E2e.table の probe talkCursor | World.talkCursorOf | 芯が持つ口（テープでなくても flow が使う） |

### 2.4 ノベル抜きで成り立つ部分はあるか

| 部分 | ノベル抜きで可 | 根拠 |
|---|---|---|
| tape.json の game・title・flow・fps・duration・scenes（flow の mark）・sounds・objects（画面の物の矩形）・probes・probeNames | 可（Flow.Outcome と Flow.Table だけで作れる。engine の Flow・App.TraceStep） | TapeOut の scenesOf・soundsOf・spansOf・probesOf は Yarn を使わない |
| tape.json の yarn・node・timeline・lines・speaker・speakers・choices・msg | 不可（台本が前提） | TapeOut.yarnOf・linesOf・speakerRows・choicesOf |
| Go の `bin/fge tape`（go/internal/tape） | 今は不可 | required に yarn・node・timeline・lines。tape.go が yarn.ForTape で分岐グラフと台本原稿を作る。group.go が node 単位で束ねる。template.html の台本の帯・メッセージ窓の直し重ね |
| `bin/fge migrate`（go/internal/migrate） | ほぼ可 | events・ranLines は必須ではなく欄が無ければ飛ばす作りに見える（未確認。record.go の reader を読んだだけ） |
| 付箋そのもの（頁の注釈 annotations[]・scriptEdits[]） | 頁の中の機能。ゲームには存在しない | plans/tape/spec.md のエクスポートの JSON。ゲーム側が持つのは「直しを当てて遊ぶ」入口（Starts）と「バナー」だけ |

3D/2D の一般のゲームへ付箋を付けるには: ① go/internal/tape の required と頁の台本の帯を「無くてよい」にする ② TapeOut を一般部分（tape-base）とノベル部分に割る ③ テンプレが `FlowVideo`（SceneRender 込み）を持つ必要がある（mk/tape.mk の WhyNot に「FlowVideo を持つのはノベル系統だけ」とある）。なお engine には別の注釈の口 App.withAnnotationContext（F8 で書き出す注釈チケット。templates/game-starter/src/Main.flix が使う）が既にあり、テープの付箋とは別の道。

## 3. engine にあるもの / スターターにしか無いもの

| 物 | engine | スターターだけ |
|---|---|---|
| Yarn の木・Source・Line（speaker・text・parts・tags・source）・Node・Statement | engine_world/src/Yarn.flix | |
| 実行器（Event・Action・Bookmark・start・startAt・step・trace・ranSourcesSince） | engine_world/src/YarnRunner.flix | |
| 変数の記憶（Storage・withArgs・toJson・fromJson・visits） | engine_world/src/YarnStorage.flix | |
| コマンドの引数の型表（Spec・parse・toJson/fromJson） | engine_world/src/YarnCommands.flix（と YarnCommands/） | 表の中身（Commands.all・GameCommands.all）と execute |
| .yarn の parse・check・graph・vocab・ForTape | go/internal/yarn | |
| flow（Table・Probe・Drive・Outcome・marks）・Timeline・Emit・Resources.With・Resources.reloadRow | engine_world/src の Flow・Timeline・Emit・Resources | probes・drives の中身（E2e） |
| App.withStarts・withAudio・addOutput・addClock・withDocTable・withAnnotationContext | engine（fge::App） | 組み立て（Game・Main） |
| bin/fge tape（束ねる・strip・publish・group・prune・shrink）・頁の雛形 template.html・tape.mk | go/internal/tape・go/cmd_tape.go・mk/tape.mk | |
| bin/fge tapecheck | go/internal/tapecheck | |
| bin/fge migrate（diff・shoot・video・accept） | go/internal/migrate・go/cmd_migrate.go | 記録を書く側（render/MigrateOut・TapeJson） |
| tape.json を書く側（Flow.Outcome → JSON） | なし | render/TapeOut.flix・TapeJson.flix・FlowVideo.flix |
| 台本の直しを当てる・fnv1a | なし（頁 template.html の fnv1a と同じ計算を 2 か所で持つ） | ScriptEdits.flix |
| ページ（NVL 頁）・文字送り・Page | なし | Page.flix・ViewText.flix |
| 立ち絵・舞台・PropertyTween・NovelBeat | なし（Timeline だけ engine） | 全部スターター |
| セーブ（saves/novel.json の形・既読・設定） | なし（Resources.liftOutput・Fs.FileWrite だけ engine） | Saves.flix |

## 4. 2D の骨組みに差す時に要る口（§4.1 の表で足りない物）

templates/game-starter は 2D（Vec2・PxSprite・ShaderDoc・Resources.With[Res, World]・Controls.step・View.frame・Doc 5 つ・flow・shots・Main に withCloseRequest・quitWhen・withAnnotationContext）。World は「主人公を動かす」で Screen は Play 1 つ。

| 必要な口 | 3D 用 §4.1 の表 | ノベルが要る形 |
|---|---|---|
| View | draws・hud（PlacedItem の足し）・sky・environment・post | 画面ごと乗っ取る（タイトル・メニュー・頁）。letterbox・HUD・static layer も別々。「足す」ではなく「骨組みの view を置き換える」口 |
| 入力 | Ctx に入力（プレイヤー向き・位置） | 押し・離し・払い・長押し（Gesture）・キー割り当て（KeysDoc の役）・クリックの当たり（Layout と共有）。入力の優先順位（確認窓 → 画面 → メニュー → ゲート → 選択肢 → 本文）を部品が持つ |
| 資源の読み込み | load（Fs.FileRead・IO・LoadProgress）・docFiles・reloadRows | 足りる形だが、重い写真・立ち絵の BackgroundLoad・withLoadWait・withMissingAssets・decodeBudget・字の本（withFonts）が要る。.yarn の読み込み（Res.dialogue）と reload |
| 保存 | なし | セーブ・既読・設定を 1 つの JSON に書く（addOutput・saveRev・起動前に読む）。World の初期値がセーブに依る。Ctx.Cmd では足りず、起動の順（Main）が絡む |
| 音 | audio（前後の State から名前）・sustained | 足りるが、Mixer（名前付き音量・ダッキング）と SoundLength（wait=true）・音量設定が要る |
| 時計 | Ctx.dt・時刻 | 物語の時計（addClock・paceOf。画面を開くと止まる） |
| 始まり | places | withStarts（talk の node・line・at・edit.*） |
| 場面の乗っ取り | Cmd.Warp だけ | Screen の enum（Title・Reading・Credits）・quit・fullscreen・closeRequest・WorldSummaryMask・StatusLine・fingerprint |
| flow の語彙 | probes・drives | roles（キーの役）・ready・replies も要る |
| 描き出し | shots | Shots の World 組み立て（ノベルの World に依る） |

結論: 表の口は 3D の「足す」型。ノベルは World・Res・Game・Controls・View を丸ごと自分で持つため、骨組みの上の部品でなく「別の骨組み」になる。2D の game-starter の World（主人公・axis）とは合わない。差すなら骨組み側に「game の入れ替え」の口（init・update・view・Resources 一式）を足す必要があり、それは骨組みの不変（§4.4 の「骨組みは書き換えない」）に反する。

## 5. 部品の数と依存の向き（案）

| 案 | 部品 | 依存の向き | 評価 |
|---|---|---|---|
| 勧め | `novel`（芯 A と舞台 B と D の口）と `tape`（C 全部）の 2 つ | tape → novel（requires: novel。ノベルは tape を知らない形にする） | 線が引ける所だけ割る。requires が部品間の依存の初出になる（plans/engine-skeleton-recipes.md 12-05 夜: 依存は 2 つ目が出た時に計画） |
| 余力 | `novel-core`・`novel-stage`・`tape` の 3 つ（例の形） | tape → novel-core、novel-stage → novel-core | Saves と World が Stage・Cast・PropertyTween を型で持つため今は切れない。割るなら Saves の中身を不透明（Json か型パラメータ）にする下準備が先 |
| 余力 | `tape` を tape-base（一般）と tape-novel に割る | tape-novel → tape-base と novel | go/internal/tape の required と template.html の改修が前提（Go を触る） |

分けない方がよい所:
- Stage・Cast・PropertyTween・Commands・Saves・World・Res・Page は 1 塊のまま（型で絡む）。
- Layout は View と Controls と FlowVideo が同じ関数を引く決まり（描いた所と押せる所を合わせる）なので、View と別部品にしない。
- E2e の probes は 1 つの表（talkCursor はテープでなく flow 全体が使う）。tape へ移さない。
- render/MigrateOut・TapeJson・SceneRender・Shots は tape に含めるか骨組み側に残すか決める必要がある。MigrateOut は移行の道（tape と別）。FlowVideo が両方を 1 本にしている。
- ゲームの持ち物 Game*（GameBoot・GameCommands・GameE2e・GameRes・GameView）は部品の「口の穴」として残す。

テープ部品に要る穴（novel 側に足す口。いずれも小さい）:
1. Res に部品の欄（Addons.Res）。`scriptEdits` を Res から外す。
2. 台詞の字の差し替え `editLine`（WorldRead 2 か所）。部品の口 1 つ（`Yarn.Line -> Yarn.Line`）。
3. Starts.talk の引数（edit.*・was.*・at・line）を部品が読む口（開始の登録簿 starts に足す口か、始まりの引数の hook）。
4. View.editedBanner と Label 2 語は部品へ移し、View に「上に重ねる絵」を足す口（draws/hud）。他セッションが View・StoryDoc を編集中。
5. FlowVideo に tape 書き出しを足す口（writeTape の呼び出し）と Makefile の include の追加。

## 6. 他セッションの編集中ファイルとぶつかる所

編集中（git status M）: assets/novel.story.json・assets/story.schema.json・src/Layout.flix・src/StoryDoc.flix・src/View.flix・src/ViewText.flix・src/render/FlowVideo.flix・test/fixtures/sample/assets/novel.story.json。差分は subtitle の削除（StoryDoc の Doc 欄・View のタイトルの副題）と Layout.titleSubtitleY → titleHeadingBottomY の改名、ViewText の縦の頁の stackTop（<<text at=>> の上・真ん中・下）、FlowVideo はその改名の呼び先 1 行。

| ファイル | 分ける時にぶつかる所 |
|---|---|
| StoryDoc.flix | Label の ScriptEdited・ScriptEditsSkipped（テープの 2 語）を部品へ移す時。ここは同時に直されている |
| View.flix | editedBanner・zBanner（テープ用のバナー）を外す時。タイトル周りが直されている |
| Layout.flix | FlowVideo の objects が Layout を呼ぶ名前（titleHeadingBottomY に改名中）。部品の objects 表の側の名前が今動く |
| render/FlowVideo.flix | tapeTable（objects）を部品へ移す時に直接ぶつかる（1 行だけ直されている） |
| ViewText.flix | テープとは直接つながらない（NovelBeat・Page・Layout を呼ぶ芯寄り）。分けるなら novel 側。ぶつかるのは View の分割と同じ時 |
| novel.story.json / story.schema.json | テープの語（scriptEdited・scriptEditsSkipped）の欄を部品の Doc へ出す時に当たる |

勧め: 分ける実装はこの 6 ファイルが落ち着いてから。先に計画を書くだけなら当たらない。

## 7. 調べで確かめられていない物（計画役が確かめる）

- go/internal/migrate が ranLines・events 無しで通るか（record.go の reader を一部だけ読んだ）。
- bin/fge tape の頁（template.html）が msg・speakers 無しでどう崩れるか（コードは読んでいない・数を数えただけ）。
- Saves が Stage・Cast を持つ深さ（型だけか値の形までか）は Saves.flix 全体を読んでいない。
- ~/cmp/skel0/tools/fge-addon.py に requires の口は無い（hooks・overrides の検査だけ）。

---

# 追補（人の決め 2026-12-06）: テープは engine の基礎機能（addon ではない）

上の §0・§5 の「tape を部品にする」案は取り下げ。テープは engine が持つ基礎機能で、ゲームが持つ物（オブジェクト・セリフ・音）に応じて付箋の口が増える形。§1・§5 のノベル側の分け方（novel の芯と舞台）は有効。以下 3 節。

## 8. 今のテープの線引き（ノベルに縛られる所 / どのゲームにも効く所）

| 部分 | どのゲームにも効く | ノベルに縛られる | 根拠 |
|---|---|---|---|
| コマ・時刻（fps・duration・コマ → 秒）・動画（video.mp4）・strip.jpg | 効く | | go/internal/tape（strip.go・thumb.go・shrink.go・publish.go・prune.go）と mk/tape.mk の flow-mp4。flow の fps とコマ数だけ |
| scenes（flow の `mark` → 秒・名前） | 効く | | TapeOut.scenesOf は Flow.Outcome#marks だけ。ただし tape.go の nameScenes は名前の無い mark を「最初の台詞」から名づける（ノベル寄りの補い） |
| 画面の位置（objects: id・name・from・to・rect を割合で） | 効く（形は一般） | 物の一覧を出す関数はゲームが渡す（FlowVideo.tapeTable の objects がノベルの Layout を呼ぶ） | TapeOut.Table#objects・spansOf・fractionOf は design の矩形を割るだけ |
| probes・probeNames（flow の問いの値の変わり目） | 効く | | TapeOut.probesOf は Flow.Table の Probe だけ |
| sounds（t・name・kind・label・line） | 効く（名前・種類・時刻） | `line`（その時の台本の行）だけノベル | TapeOut.soundsOf は App.TraceStep#sounds・#sustained の差分。line は talkCursor |
| 付箋の書き出し（頁の annotations[]・scriptEdits[]・README・JSON） | 効く（track・kind・target・scene・frame・seconds・rect・note・probes） | track `script` と scriptEdits[] と「ここから遊ぶ」 | plans/tape/spec.md の書き出し形式。頁は template.html |
| 束ね・公開（bin/fge tape・publish・group・index・prune） | 効く | group は同じ yarn・node でだけ束ねる | go/internal/tape/group.go（Yarn 一致を要求） |
| 必須欄 `yarn`・`node`・`timeline`・`lines` | | 縛り | go/internal/tape/schema.go の required |
| `speaker`・`speakers`・`choices`・`msg` | | 縛り | TapeOut.speakerRows・choicesOf・msgJson |
| 分岐グラフ・台本原稿（script・graph） | | 縛り | tape.go の addScript が yarn.ForTape を呼ぶ。.yarn が無ければ頁は「映像 / グラフ」を出さない（足さないだけで止まらない） |
| 頁（template.html 1634 行）の台本の帯・メッセージ窓の直し重ね（MSG・SPEAKER_INK・drawEdited） | | 縛り | 一部は speakers・msg から引くよう直した（plans/tape/plan.md）が、台本の帯は常にある前提 |
| 「ここから遊ぶ」（URL に line・at・edit.*） | | 縛り（ノベルの Starts.talk） | 一般なら「mark / 時刻から遊ぶ」に当たる（別の口が要る） |
| FlowVideo（flow → コマと音・tape.json） | 本体は一般（Flow.play・VideoOut） | tapeTable と MigrateOut を呼ぶ・Game.app を直に持つ | mk/tape.mk の WhyNot は「FlowVideo を持つのはノベル系統だけ」で、2D・3D には無い |

今の形のまま一般のゲームに付けるには、go/internal/tape の required から yarn・node・timeline・lines・speaker(s)・msg を「あれば」にし、頁の台本の帯と台本トラックを tape.json の欄の有無で出す（trackが増える仕掛け）。FlowVideo と TapeOut の一般部分は engine へ上げる（Flow.Outcome → JSON）。

## 9. 「選べるオブジェクト」を engine が名前・id で持っているか

結論: 選んで矩形・名前を引く仕組みは engine に既にある（Annotate）。id は無い。名前は 2D で弱く、3D は物が名前を持てる。

| 対象 | engine が持つ物 | 名前・id | 足りない所 |
|---|---|---|---|
| 2D（Render.PlacedItem = { at, item }・engine_world/src/engine_world/Render.flix:77） | Annotate.hits（engine_world/Annotate.flix）。F8 で矩形を囲み、重なる描画物を Hit { kind・name・position・zIndex・aabb } で列挙。App.withAnnotationContext で facts と層の名前（SortingLayer の enum）を添える | name は Sprite = テクスチャ名・Text = 本文・Box・Poly・Shader は空。PlacedItem に id・名前の欄は無い。層の名前は SortingLayer の z の範囲から作る | 「このスプライトは ○○ という物」を付ける欄（Render の物に名前・id を持たせるか、View が (id, 名前, PlacedItem) を返す別の列）。今の名前はテクスチャ名と本文なので、同じ絵を 2 つ置くと区別がつかない |
| 3D（Scene3d.Instance3d = InstanceData・engine/scene3d/Scene3d.flix:547・欄に name = ""） | Scene3d.withName で置いた物に名前を持てる。Annotate.named3d は矩形の真ん中の点から Camera3d.screenPointToRay → Ray3d.nearestInstance で、見えている 1 つの物の名前を Hit に入れる（矩形内の全部ではなく 1 つ） | 名前は有（空にもなる）。id は無い | 矩形に入る物の列挙（今は真ん中の 1 つ）・安定した id（同じ名前の複数）・物の矩形（3D の物の画面上の外形） |
| テープの objects（tape.json） | TapeOut.Table#objects = `AppState -> List[ScreenObject]`（id・name・rect）をゲームが渡す。engine の一覧ではなく、ゲームが 1 つずつ書く（ノベルは FlowVideo.tapeTable で Layout から作る） | id・name はゲームが決める | Annotate.hits を flow のコマごとに引けば一般の objects が自動で作れる。ただし id の安定が要る（同じ物を何コマも追う spansOf が id でつなぐ） |
| flow 上の位置 | App.withFlow の Flow.Table（probes・drives・roles）。Flow.ProbeRow は名前つきの問い | 名前は有 | 物（オブジェクト）の問いは無い（物の座標・見えているか） |

必要な物（案）: ① Render の物に付ける id と名前（`Render.named(id, name, item)` のような包み、または View の返り値を 2 列に）。② 3D は Instance3d の name に加え id（`Scene3d.withId`）と画面上の矩形を返す関数。③ Annotate.hits を flow の画面（描き出し）でも呼べる形にして、TapeOut の objects の既定にする。④ 付箋の target（どの物か）= id、無ければ kind と name と矩形。

## 10. 部品がテープへ差し出す口（ノベルがセリフを、音の仕組みが音を渡す向き）

向きの規則: テープ（engine）は部品の名前を知らない。部品が「差し出す物の一覧」を App の組み立て（withTape のような口）へ渡し、テープはその一覧だけを見る。

| 差し出す物 | 今 | 要る口の形（案） | 備考 |
|---|---|---|---|
| セリフ（行・話し手・文・演出コマンド） | TapeOut が Res の dialogue を直に読む（linesOf・rowJson・speakerRows）・probe talkCursor を直に読む・ScriptEdits を呼ぶ | `lines: Res -> List[{ id, who, text, kind }]`（台詞と演出の行）・`cursor: w -> Option[id]`（今出ている行）・`speakers: Res -> List[{id, name, color, ink}]`・`edit: (Res, 直し) -> Res`（セリフの編集を当てる）・`startAt: 引数 -> w`（ここから遊ぶ） | 付箋のトラック `script` はこの口があるゲームにだけ出る。行の id はノベルの Source（ファイル:行）。前の文のハッシュ（fnv1a）で当てる決まりは ScriptEdits にあり engine へ上げるなら移す |
| 選択肢・分岐 | TapeOut.choicesOf が World.choicesOf・World.Entry を直に読む | `choices: List[Played] -> List[Choice]` を同じ口に | 分岐グラフ（yarn.ForTape）も口の宣言（台本のフォルダ）から作る |
| メッセージ窓の寸法（直したセリフを重ねる所） | TapeOut.Msg（ゲームが渡す表） | セリフの口の欄 `window: Msg` | 無ければ重ねない |
| 音 | App.TraceStep#sounds（一発）・#sustained（続く音）は engine が既に持ち、TapeOut.soundsOf が差分を取る | 追加の口は小さい: `soundLabels: Map[論理名, 表示名]`・`hiddenSounds: Set`（今は TapeOut.Table）と、`line`（その音が鳴った時のセリフの id）を任意で。付箋のトラック `sound`（音 → 注釈）は engine だけで出せる | 音の仕組みが部品（Mixer・SoundLength）になっても TraceStep が出す名前は変わらない。論理名は素材名 |
| オブジェクト | ゲームが objects 関数を渡す | 一般の既定は Annotate.hits（§9）。部品が増やす物（3D の水・空・立ち絵）は `objects: (Res, w) -> List[{id, name, rect}]` を部品ごとに足す | 立ち絵（Cast）は id・名前をノベルが持つ（Cast の名前・位置 marker） |
| 問い（probes） | Flow.Table は既に部品が足す口を持つ（§4.1 の probes・drives と同じ） | 追加なし | 部品が足した問いは tape.json の probes に出る |
| 場面の名前 | flow の mark の表（sceneNames） | 追加なし（ゲームが渡す） | |

要る engine の口（まとめ）:
1. テープの App の口 `App.withTape(table)`（title・playUrl・hidden/labels・objects・（任意）lines・cursor・speakers・edit・startAt・choices・window を持つ record）。セリフの欄が `None` なら script トラックを出さない。
2. go 側の required を「ある欄だけ」に（§8）。
3. 差し出す物の型は部品側が組み、engine は型のない JSON か小さな共通型（Line・Speaker）で受ける。ノベルの World を engine が見ない。
4. ノベルの穴（§5 の 5 項）は、そのまま `withTape` の欄を埋める形に置き換わる（Res.scriptEdits の欄と editLine だけがノベルに残る）。

## 11. 確かめていない物（追補分）

- Annotate.hits を描き出し（flow）の画面で呼べるか（今は F8 の実機の道。呼んでいる所は読んでいない）。
- 3D の物の画面上の矩形を返す関数が engine にあるか（Ray3d.nearestInstance と Camera3d.screenPointToRay があるのは確認）。
- tape の頁の track を増やす作りの難しさ（template.html は数を数えただけ）。

## 12. 芯に残す物 / 外へ出す物（人の決め 2026-12-06）

規則: 芯は ffmpeg・GitHub Pages などの置き場・Chrome を知らない。芯は「選ぶ・付箋・セリフ/音の注釈・記録（tape.json と付箋の書き出し）」まで。動画にする・束ねて配る・開くは外側が芯の書き出しを読んで行う。
注: 今の go/internal/tape は 1 つの package に芯の欄の検査と ffmpeg・publish を混ぜている（tape.go の頭の説明も「動画から 1 枚の頁を作る」）。下の表は分け方の案で、go の中の分離は未実装。

| 今のコード | 芯 | 外 | 理由・メモ |
|---|---|---|---|
| go/internal/tape/schema.go（欄の並び fieldOrder・必須欄 required・検査） | 芯 | | 記録の形そのもの。required は §8 のとおり yarn 等を「あれば」にする |
| go/internal/tape/tape.go の tape.json の読み・欄の足し（commit・video の欄）・nameScenes・addScript（台本グラフ） | 芯（読み・欄） | addScript の yarn.ForTape は「セリフの注釈」の口の側 | 動画の長さ・strip を測る呼び出し（ffmpeg）は外 |
| go/internal/tape/group.go（同じ行の選択肢で分岐を束ねる） | 芯（記録の組み合わせ） | | yarn・node 前提は §8 の縛り。ファイルを読むだけで ffmpeg 無し |
| go/internal/tape/thumb.go（見出しの絵の候補を選ぶ） | 芯寄り | | 純粋な選び。コマの絵は外が作る |
| go/internal/tape/strip.go（ffmpeg で 0.5 秒ごとのコマの帯 strip.jpg） | | 外 | ffmpeg を呼ぶ（14 か所）。StripCount の計算だけは芯に残せる |
| go/internal/tape/shrink.go（95 MB 超の動画を ffmpeg で縮める） | | 外 | ffmpeg と置き場の上限 |
| go/internal/tape/publish.go（Pages の置き場へ置く・URL を出す）・index.go（tapes.json）・prune.go（古い動画を捨てる） | | 外 | GitHub・置き場の知識（publish 42 か所）。index・prune は置き場のフォルダ構成の話 |
| go/internal/tape/template.html（頁。付箋 UI・書き出し JSON/README・動画の再生） | 付箋の UI と書き出し（annotations・scriptEdits の形）は芯 | 動画の再生（video.mp4・strip の描画）・「ここから遊ぶ」の URL・playUrl は外 | 頁は 1 枚。芯の頁（記録だけで開く）と、動画つきの頁を分けるなら template を 2 層に（未調査。確かめていない） |
| go/internal/tapecheck（頁を本物の Chrome で開いて確かめる門 `bin/fge tape check`） | | 外 | Chrome・本物の ffmpeg（check.go・ffmpeg.go）。芯の欄の検査は tape の go テストが持つ |
| go/cmd_tape.go（bin/fge tape・publish・check） | 芯の欄の検査の入口だけ | 束ねる・publish・check | サブコマンドで外へ出す |
| mk/tape.mk（flow-mp4・TAPE_X264・make tape・tape-publish・export-web） | | 外 | ffmpeg・ブラウザ版の書き出し・置き場 |
| スターター render/FlowVideo.flix（flow → コマと音の PNG/f64 → mp4 用の素材） | | 外（映像の書き出し） | writeTape の呼び出しだけを芯の口（§10 の withTape の記録の書き手）へ。VideoOut・SceneRender は外 |
| スターター render/TapeOut.flix（Flow.Outcome → tape.json）の一般部分: scenes・sounds・objects・probes・probeNames・duration・fps | 芯 | | §8。engine（Flow.Outcome を持つ側）へ上げる |
| TapeOut のセリフ部分: lines・speaker(s)・timeline・choices・msg・yarn・node | 芯の口の向こう（ノベルが差し出す） | | §10。ノベル部品が `lines`・`cursor` などを渡す |
| render/TapeJson.flix（値の小物） | 芯 | | 純粋 |
| render/MigrateOut.flix（移行の突き合わせの記録） | | 外（別の道具 bin/fge migrate が読む記録） | テープの芯とは別の機能。TapeOut を共有するだけ |
| ScriptEdits.flix（直しを当てる・fnv1a・startLine・applyArgs・editLine） | 「セリフの編集」の芯の口に合う型だけ（Row・Applied・fnv1a） | Yarn に当てる部分はノベル部品 | 前の文のハッシュは頁（template.html）と同じ計算。芯に 1 つだけ持つ |
| View.editedBanner と Label 2 語 | | ノベル部品 | 見た目はノベル |
| Annotate（engine の F8 の矩形選択・Hit・withAnnotationContext） | 芯（選ぶ） | | §9。ffmpeg も Chrome も要らない。付箋の「選ぶ」の元 |
| App.TraceStep の sounds・sustained | 芯（音の注釈の元） | | §10 |

外へ出した後の読み書き:
- 芯が書く物は、tape.json（記録）と付箋の書き出し（annotations[]・scriptEdits[] の JSON・README）に限る。映像の欄（video・videoBytes・strip・stripPerSec・views）と置き場の欄（playUrl・start・commit の足し）は外の道具が tape.json へ足す（今も commit・video・strip は束ねる側が足す。TapeOut の頭に同じ決まり）。
- fieldOrder には映像の欄が混ざっているので、芯の欄と外の欄を分けて持つ。
- 外の道具は芯の記録だけを読む（tape.json の欄が無ければ動画の欄も無い、の向き）。

## 計画の段（12-06・計画役）
- plans/novel-tape-plugins.md を第 1 版で書いた。順は 人の決めどおり 第 1 部 基礎機能（A0〜A8）→ 第 2 部 Plugin（B0〜B2 仕組みと requires・C0〜C5 ノベル）→ 第 3 部 外部連携（D1〜D5）。
- 置き場は engine_world の `Tape`＋`App.withTape`（pub 6 組を §3 に一覧）。go は芯 `tape` と `tapevideo`・`tapepublish` に分ける。
- requires: 宣言・足す順（深さ優先・辞書順）・循環検査・ctx の `peers` で読むだけ。実例は novel → mixer（mixer が切れるかは未確認）。
- 未確認のまま残した物: flow で Annotate.hits が呼べるか・3D の投影の既存関数・2D の乗っ取りの口で足りるか（C1 の試作で見る）。
- 次: レビュー役 → 人へ GO。見積は合計 66〜78 h（未実績）。
- §9 に門の振り分け（tape-check・web 系を外側へ・plugin-check 新設・release の秒は大きくは減らない）を足した。

## 計画の段（第 2 版・review1 反映）
- 第 2 版: must 7 つ全部・should 15 を直し、wasm の段（A2w・§9.1）と手数の測り（§9.2・agent-eval 1.1 倍）を足した。
- 口は Flow.Table の欄＋Flow.Cli の環境変数（wasm に届かない）を先に採り、App.withTape は代わりの案へ。pub は 5 行。
- §10 は今の門の仕組みで書き直し: release は 14 本のまま＋plugin-check 1 本。差で選ぶ release は段 G（5〜8 h）として人へ。
- 人へ上げる 8 つは §13。未確認: Flow.Cli で静止画まで書けるか・mixer の向き（B1a）・2D の口で足りるか（C1）。
- 第 2 版へ §6.5 を足した（Bevy との比べの表・芯の effect の守り・Plugin 間の書き込みを Cmd の値で返す案 2 を勧め）。

## 計画の段（第 3 版・review2 反映）
- 第 3 版: 削る案を土台に、テープの芯だけ（S0〜S7・約 18 h 推測）。Plugin 化・requires・Cmd・段 G/H・3D は §8 へ送った。
- 頁は外部連携の側。入口は engine_tools に 1 つ（FlowVideo の汎用部分を移す）。表は引数だけで App・Flow.Table は変えない。pub は 4 行。
- wasm は入口からだけ届く作りで守り、S2 の後に web-load-check と Tape.* 0 本を見る。手数は S2 の後に 1 回だけ記録。

## S0 の答え（2026-12-06・読むだけ。refactor は --cached。novel の編集中 6 ファイルは作業木の版を読んだ。FlowVideo の差分は題字の Layout 名 1 行だけで線に影響なし）

### ① 移す関数の一覧（行数は目安）

| 元（Mod.名前） | 行 | 行き先 | 備考 |
|---|---|---|---|
| TapeJson.secondsAt・intJson・numJson・valueJson・probeValue | 31 | Tape（probeValue は `w` を一般化） | 今は AppState 固定。`Flow.Probe[w]` で書ける |
| TapeOut.ScreenObject・Span・Fraction・spansOf・fractionOf・spanJson | 55 | Tape | 純粋・ノベル語なし。fractionOf は pub のまま |
| TapeOut.changesOf・scenesOf・uniqueMarks・withExtra | 40 | Tape | scenesOf は Run の marks と Outcome#marks を使う |
| TapeOut.soundsOf | 15 | Tape | `line` だけ Dialogue.cursor 経由（ノベルの `World.talkCursorOf` を外す） |
| TapeOut.probesOf・probeNamesOf・shortDoc | 22 | Tape | 今は `E2e.table()#probes` を直に引く。**Table に問いの行（`Flow.Table[w]` の probes か Map）を渡す口が要る**（§2 の口の形に無い） |
| TapeOut.toJson・toJsonWith の骨 | 45 | Tape | 欄の組み立てを「芯」と「Dialogue がある時」に割る |
| VideoOut に足す: FlowVideo.write（fps.txt・audio.f64・writeFrames）・frameBudgetOf 一式（stepFrames・recordedFrames・stepSeconds・spanSeconds・readyWaitSeconds）・writeAudio・writeSamples・loadSounds・loadLoops・soundFiles・sampleRate・nameOf・writeText・projectTitle | 約 120 | VideoOut（engine_full） | writeAudio は `Controls.mixerOf`（World から mixer）に依存 → 引数 `w -> Mixer` が要る。soundFiles は project.json の sounds を読む（ゲーム非依存だが読む場所は引数かこの def の中）。frameBudgetOf は flowTake が上限 1 億固定なので、まず flowTake 側へ寄せるか決める |
| TapeOut.Msg・msgJson・msgWhenKnown・Choice・choicesOf・pickedDuring・pickedIn・choseText・choiceJson・optionTexts | 70 | ノベルに残す（Dialogue の部品として組んで渡す） | World.Event・WorldRead・バックログに依存 |
| TapeOut.nodesOf・singleFile・yarnOf・lineNumberOf・lineJson・speakerRows・speakerJson・linesOf・rowJson | 55 | ノベルに残す | Yarn・ScriptEdits・ThemeDoc・StoryDoc に依存 |
| FlowVideo.playJob・finishPlay・viewOf・Shape・designOf・screenOf・appOf・loadRes・frameCapOf・capOf | 130 | ノベルに残す（S5 で薄くする） | Phone の縦画面・MIGRATE_OUT の分岐 |
| FlowVideo.tapeTable・objectsOf・objectsUsing・portraitMessage・readingHud・boxOf・rectOf・advMsg・sceneOf | 120 | ノベルに残す | 物の選びはノベル固有（S4 の自動 id と別に残る） |
| FlowVideo.migrate* 一式（writeMigrate・writeMigrateWith・shootFrames・layerSceneOf・restore*） | 約 140 | ノベルに残す | 移行の道具。今回の外 |

**計画の口の形とのずれ（S1 の前に直す）**
- `Dialogue.cursor = w -> Option[Int32]` は合わない: ノベルのカーソルは `"ファイル:行"` の字（`World.talkCursorOf`）で、yarn のファイル名は cursor の字から取る。→ `cursor = w -> String` のままにするか、yarn と node を Outcome から組む関数に。
- `Dialogue.yarn・node` は静的でない: `nodesOf(worlds)`・`yarnOf` が**流した結果から**決め、`singleFile` が Err を返す。→ `Dialogue` は値でなく `Flow.Outcome[w] -> Result[String, Dialogue]` を Table に持たせる形が素直。
- `Dialogue.choices = w -> List[Choice]` は合わない: `choicesOf` は**フレームの前後**（`TraceStep` の before/after・Picked 出来事・ログ）で選んだ所を決める。→ `choices = List[Flow.Played[w]] -> List[Choice]`。
- `msg`（メッセージウィンドウ）と `msgWhenKnown`（when が probes に居る検査）は Dialogue の messageBox に入れる。`msgWhenKnown` は probes の名前を要るので Table 側の検査にする。
- `toJsonWith(extra)` は MigrateOut が使う（移行の欄）。芯の `toJson` にも extra を残す（S5 まで）。

### ② flow の画面で `Annotate.hits` の `sizeOf` を引けるか

| 項目 | 答え |
|---|---|
| 型 | `sizeOf: String -> Option[GameEngine.TextureInfo] \ ef`（Annotate.flix:260）。実機は `Platform.GpuResources.getTextureInfo`（RemoteDebug:898・Halt:73） |
| headless | **引ける（ただし生成した絵だけ）**。`HeadlessRender.imageTextureInfo`・`generatedTextureInfo`（engine_tools・純粋）で名前 → 幅高さの表が作れ、`VideoOut.sizeInfoOf(video)`（private・VideoOut.flix:110）が `video#images` と `video#soft#generated` から既に同じ物を作っている。2D の SceneRender.shootWith も同じ表を `Render.softSceneOf` へ渡している |
| 穴 | ファイルのテクスチャ（assets の PNG）は表に居ない → `itemAabb` は寸法 0 の点（sourceRect 付きは切り出し × scale で出る）。2D のスターターは `PxSprite` のアトラス（生成）が主なので多くは当たる。PNG の寸法の読みは **未確認** |
| 呼び方 | 1 コマごとに `Annotate.hits(sizeOf, 画面全体の矩形, items)`。items は `video#scene fonts world`（動画の描き元と同じ。毎コマ 2 回呼ぶので重さは要測定・コマごとの items を 1 回持ち回す案もある） |

### ③ `writeFlow`・`flowTake`・`Flow.Outcome` の合わせ方（案・未確認）

- `Flow.Outcome[w] = { frames, marks: Map, starts, last = w, state, notes }`。`FlowTake[w] = { played, painted, segments }` は **in_/out_ の区間で切った後**の物で、`last`（resources の取り元）・全 frames・元の script（mark の書いた順）を持たない。tape.json は全 frames と `outcome#last` と marks の順を要るので、`flowTake` の結果は使えない。
- `Outcome#marks` は Map（順なし・同名は上書き）。ノベルは `script#lines` から mark の名前を**書いた順**に取り、`uniqueMarks` で同名を止める。→ **marks を持つのは入口（VideoOut の新 def）**: script を読む所で `marks: List[String]` を作って `Tape.Run` に渡す。
- 案: `takeOfScript`（今 `Result[FlowTake]`）の中の `Flow.play` までを `playOf(app, design, flowPath, fresh) : Result[String, (Flow.Script, Flow.Outcome[w])]` に出し、`flowTake` と新 def の両方が使う。新 def は
  `pub def writeTape(settings, video, app, table: Tape.Table[w], flowPath: String, tapeDir: String): Result[String, Painter] \ ef + IO`
  （コマ・audio・tape.json を書き、flow が止まった時は `failure#upTo` までを書く＝ノベルの `video(failure#upTo)` と同じ）。コマは全 frames（stride 1）。
- 差: ノベルは全フレームを flow の fps で書く。`writeFlow` は `fps` へ間引く（stride）。tape は間引かない版が要る（audio.f64 のフレーム数と合わせるため）。
- 上限: flowTake は `limit = 100000000`、ノベルは `frameBudgetOf(script)`。tape の入口は後者（無限 flow の保険）。
- `Tape.toJson(table, outcome)` では marks が足りない → `Tape.toJson(table, run)`（`Run = { game, flow, fps, design, marks, outcome }` を TapeOut から移す）か、marks を Table に入れる。**勧め: Run を移す**（plan §2 の `toJson(table, outcome)` は直す）。

### ④ go の migrate は tape.json のセリフ系の欄無しで通るか

| 見た所 | 答え |
|---|---|
| `migrate.LoadTape`（record.go:181）は `reader.get` で欄を読み、**欄が無ければ黙って飛ばす**（351-355）。required の検査は無く、`has` に在る欄を記録するだけ | yarn・lines・timeline・speakers・choices・msg が無くても**読み込みは通る**。fps ≤ 0 は 30 にする |
| `compare.go` の `Lines[*row.Line]` は ok を見て引く（275）。`has` は複製の時にしか触っていない | 欄の有無で止まる経路は見つからず。ただし compare の全分岐（Screen の nil など）は精読していない（**未確認**） |
| 別の物: `go/internal/tape/schema.go` の `Parse`（頁を作る側）は `required` 18 欄を全部要求し、知らない欄も止める | S3 の対象。migrate とは別 |

### 加えて: 2D の game-starter の headless の入口と配線の見込み

- 今ある入口: `src/E2e.flix` の `play`/`playJob`（`Flow.Cli.mainOf(Game.app(Controls.loadDocs()), env)`・flow を流して判定するだけ）と `src/render/SceneRender.flix`（`cfgOf` 27 行・`shootWith` で `HeadlessRender`・`App.viewCtxOf`・`View.frame` + `View.frameBorder` を使い、texInfo は `generatedTextureInfo`）。flow を動画にする口は無い。
- **mk/tape.mk は `$(HEADLESS_RUN) FlowVideo.play`（環境変数 FLOW・FLOW_OUT・FLOW_VIEW）を直に呼ぶ**（tape.mk:94）。→ 2D も `mod FlowVideo` の `pub def play()` を持つ形にそろえるか、tape.mk の入口名を変数にする（後者は mk の 1〜2 行）。
- 足す物の見込み: `src/render/FlowVideo.flix` 新規 25〜35 行（`play`・`playJob`＝env 読み・`Video` の組み立て（SceneRender.cfgOf＋`View.frame` を scene に）・`VideoOut.writeTape` 呼び出し・`jobs()`）＋ `Main`/`E2e.jobs` と常駐の束（serveJobs）へ 1〜2 行＋ `e2e/tape.flow`（walk.flow の写し 10〜20 行）＋ Makefile の include 1 行。mixer は 2D に無い（`App.withMixer` が既定）→ `w -> Mixer` の引数に既定を渡す。計画の「10〜20 行の入口」は **30 行前後**が現実的（`Video` の組み立てが 10 行ある）。
- 注意: `Shots.flix` の WhyNot のとおり Game.app から描き出しの物（HeadlessRender 等）を引かない。入口は render/ の下に置く。

### 親へ（§3 を確定する前の 3 つ）
1. 口の形の直し（①のずれ 4 つ・特に Dialogue を「Outcome から組む関数」にする）。
2. 入口の型 = `VideoOut.writeTape`（③の案）。`FlowTake` は変えず、`takeOfScript` の前半を出して共有。
3. tape.mk の入口名（`FlowVideo.play` 固定）の扱い。

## S1（2026-12-06・枝 worktree-agent-ac6f7068e3834c85a・コミット 6016d1b42）
- 作った物: `engine_world/src/Tape.flix`（pub = 型の束・`emptyTable`・`toJson(table, flowRun)`）と `Tape/Internal/{Values,Spans}.flix`（Internal）。spansOf・fractionOf は Internal へ。
- 型の形: `Table[w]`（title・sceneNames・soundLabels・hiddenSounds・probes・**probeRows = Flow.ProbeRow[w] のリスト**・probeNames・`objects = Option[w -> List[ScreenObject]]`・`dialogue = Option[Dialogue[w]]`）。`Dialogue[w] = { open = Outcome -> Result[String, Opened], cursor = w -> String, choices = List[Played] -> List[Choice], messageBox }`。`Opened = { yarn, node, lines: List[Line], speakers }`。`Run[w]` は TapeOut から移した（marks を持つ）。
- 確かめ: starter の `test/TestTapeCore.flix`（3 本）で同じ Outcome を TapeOut と Tape に通し、`playUrl` と `schema` を除いて字まで一致。starter 625 緑・engine_world 2146 緑・apidigest の go テスト（Tape の pub に effect 無し）・forbid 規則 `tape-core-pure`（違反で止まるのを確認）・precommit 素振り OK。
- 計画からのずれ: `play`（ここから遊ぶ）は今の TapeOut に無いので入れず・`frames` 欄（コマの置き場）は入口が足すので toJson は書かない（schema は 2）・`toJsonWith(extra)` は pub を増やさないため入れていない（MigrateOut は S5 まで TapeOut を使う）・`Line` は kind でなく `speaker: Option`（None = コマンド）・Speaker の色は `#rrggbb` の字。
- S2 への申し送り: Table を VideoOut.writeTape の引数に渡す。marks は入口が script から作り `Run` に入れる。`frames` 欄と外の欄は入口か go が足す（toJson は知らない欄を書かない）。ノベルの Dialogue の写しは TestTapeCore の openOf・speakersOf・linesOf が S5 の下書き。

## S2（2026-12-06・枝 worktree-agent-a9fadb2a53d78fe04・コミット d6984b22c・実時間 約 0.9 h）
- 作った物: `VideoOut.writeTape(settings, video, app, table, flowPath)`（pub はこの 1 つ）。流す所は `playScript`（非 pub）に出し `flowTake` と共有。全コマ・fps.txt・audio.f64・tape.json を書く。戻りは Ok(None)=最後まで・Ok(Some 理由)=途中で止まった（そこまで書く）・Err=読めない／tape.json を作れない。音は `App.mixerOf(app)`（無ければ `AudioMixer.defaults`）と project.json の soundManifest。video#fps は入口が flow の fps で上書き。
- game-starter: `src/render/FlowVideo.flix`（33 行）・`e2e/tape.flow`・Makefile に tape.mk の include・lint の allowIn 2 行・SceneRender の design/ttf/cfgOf を pub に。tape.mk の `FlowVideo.play` は両方同じ名前で動くので変更なし。
- 動く物: `make new-game-check`（check・test 19 緑・lint・render-all）の後、産んだゲームで `make tape FLOW=e2e/tape.flow TAPE_PLAY=0` → コマ 45（1.5 秒×30）・audio.f64・tape.json（scenes・probes）・video.mp4 まで。**頁は `bin/fge tape` の必須欄（yarn・node・timeline・lines・speaker・speakers・msg・branches）が無いと落ちる = S3 の分**。
- wasm: web-load-check-2d（rpg-starter）OK・1,123,882 B（記録 +2.6%・上限 +3%）。wasm の関数に Tape・VideoOut・AudioMixdown は 0 本。+2.6% が S2 前からの差かは未確認（S2 の前の版で測っていない）。余裕が薄いので次の engine の足しの前に web-size の記録を見直す案内を。「Tape.* が 0 本」の検査はまだ足していない。
- S3 への申し送り: schema.go の required 18 欄を「あれば」に・`frames` 欄が tape.json に無い（Tape も入口も書かない）。`make tape` の既定は `TAPE_PLAY=1`（export-web が走る）。tape.mk の冒頭コメント「FlowVideo を持つのはノベルだけ」は古くなった。手数の測り（agent-eval）は未実施。

## テープのデータの形（2026-12-06・設計のみ・plans/tape-data.md）
- 人の方針: go のテストは最悪 1 本・大事なのはテープが吐くデータの構造とジャンルごとに汎用データを足せる事。芯は動画・頁を知らない。
- 案: tape.json = 芯（scenes・sounds・objects・probes）＋ `tracks`（name・version・title・intervals・events・series・data）。汎用の形は区間・出来事・値の列の 3 つだけ engine が持つ。
- Flix: `Tape.Track`・`TrackMaker[w]`・`Table#tracks`。Dialogue 以下 6 型は engine から出てノベルへ。pub は 11 → 10（未確認）。名前の重なり・版の食い違いは toJson の Err。
- 順: T1（汎用の形）→ T2（ノベルが dialogue トラックを作り旧と一致を確かめ）→ T3（Dialogue を消す）→ S3（go: 必須 5 欄・tracks は名前で引く・未知は汎用・schema 2 も読む）。計約 22 h（推測）。
- 注意: sounds の `line` は芯から外し頁が cursor の系列から引く。人に聞く 3 つは tape-data.md §8。

## S3（2026-12-06・枝 worktree-agent-a6917e128d38a1eed・コミット f752816a2・実時間 約 0.8 h）
- 直した所: `schema.go` の required を芯の 6 欄（game・title・flow・fps・duration・scenes）だけに。lines・speakers・timeline・sounds・objects・probes・msg・branches・yarn・node は「あれば」形を検査する。知らない欄の拒否をやめ、`Render` が fieldOrder の後ろへ名前順で解釈せずそのまま頁へ渡す（人の方針: go は芯だけ読む）。
- 頁: template.html の冒頭で台本系の欄を空で補い、lines と timeline が無ければ台本の帯（scriptRow）を隠す。video が無い時の出し分けは未（go の build が video.mp4 を要る。動画なし頁は S6 の package 割りで）。
- `frames`: go は読まない・頁へも渡さない（migrateOnly）。Tape も入口も書かないまま。要るなら S5 の migrate diff の時に決める。`schema: 2` は知らない欄として通る（版 1 の読み替えは欄の有無で足りたので入れていない）。
- 確かめ: go test tape・tapecheck 緑（旧「知らない欄は拒否」の 1 本を「知らない欄が頁へ届く」1 本に差し替え・モックとの比べに雛形の追加行を 1 つ登録）・go-build・FGE_ANY_BRANCH=1 で new-game-check の後 `make tape FLOW=e2e/tape.flow TAPE_PLAY=0` が頁まで通る（debug/tape-s3/page.png）・bin/fge tape check 233 行緑。
- S4 への申し送り: new-game は枝が main に無いと engine_full を作り直さないので FGE_ANY_BRANCH=1 が要る。ジャンルの欄名は親の設計待ちで、今の go はどの欄名でも通す。

## tape-data.md レビュー 1（2026-12-06・plans/tape-data.review1.md・70 点）
- 必須 7: 区間は Timeline.Clip（start・dur）を使い Timeline からトラックを作る純粋な道・時刻の鍵の対応表・TrackMaker を消す・schema 3 を作らず 2 を定義し直し go は版 1 を読む・ref の文法・丸めと点の間引きは toJson・T1+T3 を 1 段に S6 は送る。
- 見積 22 h → 16〜17 h。§6-1 は頁が s.line を読むので確定（S3 で直す）。

## tape-data 第 2 版（2026-12-06・設計のみ）
- review1 の必須 7 つを直した: 区間は Timeline.Clip・`clipsOfTimeline`（Playhead ごと）・tracks は `List[Run[w] -> Result[String, Track]]`・schema は 2 のまま版 1 だけ読み替え・ref は最初の `:` で割る・丸めは toJson・S6 は次へ。
- 段: T（engine）2.5 → N（ノベルの dialogue・S5 と同じ関数）2 → S3 続き（go・頁の s.line）2 → S4 2・S5 1・S7 1.5。残り約 11 h・全体 14〜17 h（推測）。pub 11 → 10。
- 人への問い 3 つは tape-data.md §8（Dialogue を出す・汎用 3 つ・版 1 だけ読む）。

## tape-data.md レビュー 2（2026-12-06・plans/tape-data.review2.md・84 点・必須なし）
- 必須 7 つは全部直った。pub 10 で良い（1 回目の 8 は ClipTag と clipsOfTimeline の数え漏れ）。
- T の前に: clipsOfTimeline の 1 フレームより短い・長さ 0 のクリップが消える穴と、引数 tags を消す。3D のカメラの Timeline は engine に無いので例を言い換え・待ちありのテストの中身は review2 の S4。

## T 段（2026-12-06・枝 worktree-agent-a67a0182c92c802e8・実装担当）
- engine_world: `Tape` に ClipTag・Marker・Series・Track・`Table#tracks`・`clipsOfTimeline` を足し、Dialogue 以下 6 型・`dialogueJson` 以下・`messageBoxKnown`・sounds の `line` を消した。pub は 10。区間の畳みは `Tape/Internal/Clips.flix`（新・symlink を src と engine_full に足した）。`Values.roundSeconds` を足した。
- toJson: tracks を書く（丸め 3 桁・start/at/t 順・series の同じ値の点を落とす・名前の重なりと空は Err）。title は空なら書かず、data は JNull なら書かない。id・ref も空なら書かない。
- テスト: engine_world/test/TestTape.flix に 11 本（clipsOfTimeline 4・toJson の tracks 7）。S1 の TestTapeCore は sound-novel-starter 側にある。`make test-engine_world` 2156 緑・api-digest 作り直し・go apidigest 緑。
- N 段へ: templates/sound-novel-starter/test/TestTapeCore.flix が Tape.Dialogue・Tape.Opened・Tape.Line・Tape.Speaker・`dialogue =` を使っているので、この枝のままでは starter のテストは通らない（触っていない）。dialogueTrack を starter に移す時に直す。
- 注意: record（Clip・Marker）は Eq・ToString を持たないので、テストは (id, start, dur) の組へ射影して比べる。

## N 段（2026-12-06・枝 worktree-agent-ac9664da1f19ecab5・実装担当）
- 新 templates/sound-novel-starter/src/render/TapeDialogue.flix: `dialogueTrack(box, probeNames, flowRun)`（部分適用で `Run -> Result[String, Track]`）。clips = 実行位置が居た行（id = 行番号・label = 「話し手: 字」）、markers = 選択肢（id = choiceN・ref = dialogue:行・payload = line・node・options・picked・question）、series cursor = 旧 timeline の点、data = yarn・node・lines・speaker・speakers・msg。セリフの型と choicesOf はここへ写した（TapeOut は S5 まで残す・重複は S5 で消える）。
- 旧との差: branches（いつも空）は書かない。cursor の位置が出ていない間は null（Series の値は数か文字だけ、の例外）。when の問いが probeNames に無ければ Err（"dialogue: …"）。
- TestTapeCore を書き直し 7 本（旧 ⇔ 新: data・cursor・markers・clips の一致 4 ＋被覆・schema・when の Err）。sound-novel-starter の fge test 629 緑・FGE_ANY_BRANCH=1 make new-game-check 緑（game-starter の FlowVideo は変更なしで組める）。
- S5 へ: FlowVideo が `tracks = TapeDialogue.dialogueTrack(msg, probes) :: Nil` を足し、TapeOut・TapeJson の旧い書き手を消す。頁（S3 続き）は series cursor の null を欠けとして読む。
