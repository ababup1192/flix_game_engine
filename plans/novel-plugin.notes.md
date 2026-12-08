# novel-plugin 引き継ぎメモ

## 12-08 計画担当（第 1 版を plans/novel-plugin.md に書いた）
- 読んだ: templates-out §4・§6・§7、novel-tape-plugins、plugin-row-contract、plugins/README・save/vitals/grid-pick の plugin.json、sound-novel-starter の README・src の行数・test の @Test 数・e2e・reference/SHA256SUMS。
- 事実: engine の App の口（withHudView・withLetterboxView・addClock・withMixer・withLoadWait・withCloseRequest・withFullscreen）は全部 pub で存在（refactor search --cached）。`Tape.toJson` はあるが `writeTape` は索引に 0 件。
- templates-out §4 の場面名（engawa・night・morning・lane・hold・small-*）は古い。実在は SHA256SUMS の 35 行（title nvl adv choice eaves studio invite ending still log save load settings ask credits cast-sample と portrait-*）。reference の PNG は git に 1 枚だけ（SHA256SUMS と ITEMS.tsv が追跡）。
- 既存の `make migrate-baseline`/`migrate-new`/`bin/fge migrate diff` が前後の flow の突き合わせを持つ。S0 で使う。
- 次: 人が §6 の決めを返す → S0。

## 12-08 第 2 版（人の新しい方針: 汎用で軽い Plugin に分ける）
- 第 1 版の 4 分割（stage/core/menu/tape）を取り下げ。7 Plugin（dialogue-flow・backlog・portrait-cast・stage-fx・system-menu・save-slots・dialogue-tape）合計約 2,750 行。ゲーム側に残す: Gate・Gesture・Hint・Layout・Rail・タイトル・クレジット・音の振り分け。
- engine に既にある: RichText（place・Ruby）・UiDialog・UiMenu・UiSlots・YarnRunner・Yarn・Timeline（refactor search --cached）。Typewriter・PropertyTween 相当は engine に無い。
- 「同等」の線は §4.1。見本は bench/dialogue_sample（先）と bench/novel_plugin。
- 次: 人が §6 の決めを返す → S0。
- 12-08 追加方針: Plugin に見た目のコードを入れない（§1.6）。当たりは同じ矩形・文字幅は引数・plugin check に字の検査。見積 60〜75 h。

## 12-08 第 3 版（review1 68 点の必須 8 を反映）
- 6 Plugin（conversation・backlog・portrait-cast・screen-fx・options-menu・save-slots）約 1,900 行。tape は外す。engine の UiTypewriter・UiDialog・UiScroll・Transition・CameraRig・EcsTween・UiFocusNav・YarnCommands・Bookmark は outline で実在確認済み（誤り: 前の「Typewriter・PropertyTween 相当は engine に無い」は取り消し。PropertyTween は EcsTween で置き換わるか S0b で決める）。
- 矩形は Plugin が計算せずゲームが UiFocusNav.Target で渡す・折り返しは述語 fits・Doc 連携は案 X/Y を S0b で比べる。
- S9 は kankan・haioku・calamity-dragon-bride。見積約 80 h。

## 12-08 第 3.1 版（review2 83 点の必須 3）
- restoreTo は (Bookmark, Json, w)・ノードの頭だけ持つ・tape は conversation の小関数（案 a）・S9 は 1 本全部＋2 本部分で約 15 h・private は枝で push しない・3 リポは S0a で gh 確認。

## 12-08 S0a・S0b 担当（worktree agent-ae6645f682660f1ed の枝）
- S0a: bench/novel_plugin/baseline/ に控え（README 参照。flow 7 本・tape.json・saves.json・vocab・scene-elements.tsv（17 場面）・test 名 619 本・SHA）。`make migrate-baseline` は 45 秒で通る（旧 template で）。tag は打っていない。
- S9 の 3 本（clone して読んだだけ）: kankan = public・engine 0.90.0・src 35 ファイル 6,702 行・test 6/1,375 行・e2e は vocab のみ。haioku = private・0.102.1・src 66/14,214・test 26/7,327・flow 約 24 本。calamity-dragon-bride = private・0.122.0・src 59/12,905・test 23/6,635・flow 約 14 本。3 本とも sound-novel-starter から作った（README/AGENTS.local に記載）。現行 engine は 0.128.0 なので版上げが 0.90→0.128 で大きい（S9 の外で別に見る）。
- S0b: plugins/conversation（295 行）＋ bench/dialogue_sample（World 109・View 128・Controls 32・ScreenFx 28 行・test 11 本緑）。結果は担当の報告のとおり。`fge new` は bin/fge-go が古いと guide の節で落ちるので make go-build が先。flix の予約語 from・choose を Plugin に書いて 2 回落ちた（pick に改名）。

## 12-08 形の距離の関数（式の語彙）
- 式は読む時に木（math1/math2 などの kind）へ開き、CPU（ShaderEval）・GLSL・WGSL は木から出す。なので sd* は新しい kind を足さず、ShaderJson/Internal/ExprSdf.flix で既存の演算へ展開した（ExprCall.lowerCall の先頭で振り分け）。描き先の差は出ない。
- 残した: sdEllipse・sdConvexPoly・sdBezier・smin（elder: 17 行・IoU 0.957、前は 27 行・0.959）。消した: sdRoundBox（使わず）・sdUnevenCapsule（sdBezier の 1 区間として内部だけ）。clerk は書いていない。
- 注意: 新しい .flix を engine に足したら `make check`（根の src の symlink を張る）。`bin/fge check` では見えない。

## 12-08 髪の比べ（案 A: 4 関数のまま・案 B: sdPolygon）
- B は sdPolygon（辺への距離の最小＋右への線の交差の偶奇で符号）を ExprSdf に足した。clerk 0.983・traveler 0.985（A は 0.930・0.950）。点の列は下絵から台本で自動に拾って間引いた物（手で打っていない）。

## 12-08 S9 試し: kankan を conversation で書き直す（~/Desktop/kankan-plugin-trial・枝 plugin-trial・push なし）
- コミット: 6763630（0.129.0 版上げ）→ 0a7c69e（agents-pack 配り直し）→ d1547aa・04e650d（conversation 化）。版上げ後の描き出し 35 枚と画素一致。
- 行数（空行・コメントを除く）src 4,709（35 ファイル）→ 版上げ 4,710 → conversation 化 4,953（うち Plugin の写し 232 を引くと 4,721）・test 948 → 983（TestRead 4 本を足した）。減らなかった。
- Plugin に足すと効く口（案）: ① hooks.line(replay, line, w)（頁・バックログ・既読・オートセーブが毎回 State の serial を見張っている）② restoreTo が行ごとの Mark を返す（NVL の頁とバックログの作り直しに、ノードの頭から自前で流し直した）③ release(w)（待ちを素材の到着など条件で外す。今は State を直に書いた）④ pick が options を消す（次の行が出るまで選択肢が残る）⑤ Hooks に効果 ef（効果音の出来事を Emit できず Read の cues へ溜めた）⑥ openAt(program, node, line)（Studio のプレビュー・描き出し）⑦ cursor を i へ置く pointCursor（マウスが乗った選択肢）⑧ revealAll(w)。
- 道具の気づき: ゲームの bin/fge-go が 0.90 のままだと refactor の索引が flixlint で落ちる（make sync-agents GAME=… が bin/fge-go を配り直す）。make upgrade-game は agents-pack・bin/lint-rules を配らず、新しい fge-go と古い lint-rules で make check が落ちた。

## 12-08 考え直しの根拠（kankan が減らなかった理由を数えた）

- 既存 3 本がテンプレート（作った時点の sound-novel-starter）と同じ行: kankan 4,459/4,709（95%・自作 250）・haioku 8,663/9,704（89%・自作 1,041）・calamity 8,569/8,825（97%・自作 256）。
  自作は GameCommands・GameView・GameRes・GameBoot と新しいファイルに集まり、View・Controls はほぼ触っていない（kankan の View 53/918）。
  数えた台本と結果: `/private/tmp/claude-501/s/931722213906/scratchpad/ov/`（消えたら作り直す。`comm` で行の一致を数えるだけ）。
- テンプレート src 8,758 行（空行とコメントを除く）の内訳（ファイル名からの大づかみ）:
  画面を描く 1,894（22%）・入力 734（8%）・状態と読み口 1,242（14%）・仕組み 2,017（23%）・Doc の読み込み 1,447（17%）・道具（撮影・動画・テープ・flow）1,329（15%）・入口と hook 95（1%）。
- 今の 3 プラグイン（conversation 371・backlog 99・save-slots 178）が置き換えるのは約 650 行 = 7%。仕組みを全部プラグインにしても 23% が上限。
- 0 から組む時の数: dialogue_sample（aee9 の枝）はゲーム側 約 560 行（View 137）＋プラグインの写し 約 570 行で、会話・ログ・セーブの 3 画面が動く。
- ui.json を使うテンプレート・ゲームは 0 本（engine のテストと lint の見本だけ）。画面はどれも View に手で描いている。
- 人への提案（返事待ち）: プラグインは「仕組みだけ・見た目なし」のまま。物差しを「既存ゲームが減るか」から「0 から足す時の行数」へ替える。
  テンプレート並みの画面（44%）はプラグインの外（examples の見本）に置く。engine の今ある UI の部品で 1 画面を書き直すスパイクで、画面がどこまで短くなるかを先に測る。
- kankan の 4,681 の出どころ: ~/Desktop/kankan-plugin-trial の枝 plugin-trial・コミット ade8e96（hooks と backlog）。src 全体から `src/Plugin/**`（Plugin の写し 331 行）を引いた数。
## 12-08 段 A・段 B 担当（conversation の口・backlog・save-slots）
- conversation に足した口: hooks#line（行が見える時・Silent の流し直しも）・hooks#chose・takeCommands（Live のコマンドを State に溜めて取り出す）・release(hooks, w)（引数に hooks が増えた: 隠していた行を出す時に line を呼ぶため）・openAt・pointCursor（Input に point）・revealAll。pick は選んだ後に options を消す。restoreTo はノードの頭から 1 手ずつ Silent で流し直し、途中の行・選択肢も hooks に届く（markOf(w) がその行の戻る先）。流し直す間の serial は 0 から数え、終わりに mark の serial へ置く。
- backlog（99 行・12 test）: recordLine・recordChoice・view（古い順）・rollbackTo・rollback・restart（ロード後）・isRead・readKeys・withRead。
- save-slots（178 行・15 test）: Plugin.Save を枠ごとに 1 つ持つ（Map[枠, Pending]）。枠 0 = オート・1 = クイック・2〜 = 手動。save（埋まっていれば Confirm を返す）→ confirm / cancel・onLine でノードへ入るたびオート・outputs は枠ごとの App.Output のリスト。削除と サムネの画像書きは入れていない（サムネは鍵 thumbKey だけ）。
- dialogue_sample: Screen enum（Talk・Log・Saves(cursor)）で画面を持つ。F2 = セーブの画面・F5/F9 = クイック・Tab = 履歴。e2e/saves.flow を足した（roles に slots・quicksave・quickload、probe filled）。tour.flow の結果は変わらない。
- 気づき: Plugin の copy は plugin add で test も写る（Backlog の test は Conversation の木を自分で持つ）。Main の withSlotOutputs だけが Game.app の外（flow に書き出しを持たせない）。

## 12-08 比べ（S5 の前倒し・Plugin あり／無し × 各 2 人）
- お題 `~/cmp/s5/TASK.md`（game-starter の歩き＋村人 2 人の会話・2 択と変数・履歴・3 枠セーブ・flow 1 本）。ゲームは `~/cmp/s5/{plug-a,plug-b,none-a,none-b}`、数えた台本 `~/cmp/s5/count.sh`（最初のコミットからの差・空行とコメントを除く・描く = *View*/*Draw* のファイル）。Plugin は S2 の枝（agent-ace98543ff3d9a394）の物。4 本とも親が check・test・flow を流し直して緑。
- 配線と規則: あり 149・139／無し 290・264（約半分）。描く: 73・77／87・58。ツール: 49・48／60・46。時間: 9・8 分／13・8 分。赤: 3・8 前後／5・4 前後。
- 中身の差: あり 2 本はセーブをファイルへ書く（save-slots の outputs）。無し b はメモリだけ（終わると消える）、無し a は SaveManager でファイルへ。
- Plugin ありの穴: ① 写した src/Plugin と test/TestPlugin* がゲームの precommit（flixlint の pub-no-caller・test-branch など・doc-refs）で止まる。a は除外を自分で書いて通し、b はコミット 0 本で終わった ② `Conversation.open` が storage を受けず、会話をまたぐ変数は両者とも回り道 ③ 歩いている間のセーブの例が手本に無い。
- 無しの詰まり: `$answer` の名前（両者）・lint の作法・S キーが下の歩きと重なる。

## 12-08 ノベル風の比べ（穴の直しの後・あり／無し × 各 2 人）
- お題 `~/cmp/s5/TASK-NOVEL.md`（タイトル・背景の切り替え・左右の立ち絵・字送り・選択肢で結末 2 つ・ログ・オート・既読スキップ・3 枠セーブ・flow 2 本）。ゲームは `~/cmp/s5/{nplug,nnone}-{a,b}`。Plugin は枝 worktree-agent-aaf80d5ea55866557（穴の直し）。4 本とも親が check・test・flow 2 本を流し直して緑。並べた絵 `debug/s5-novel-compare.png`。
- 配線と規則: あり 232・275／無し 493・507（約半分）。描く: 132・150／232・209。ツール: 47・79／72・75。時間: 9・20 分／17・18 分。
- 見た目: あり 2 本は手本（dialogue_sample）の窓と丸い人型にそろい、無し 2 本は顔・窓の外の景色・ボタンの帯など自分で描き込んで見た目が豊か。描くコードの差の多くはこれ（手本に寄せた分）。
- あり の手当て: 既読を「記録する前に見る」をゲームが書いた・立ち絵の並びと背景の切り替えは 2 人とも自前（portrait-cast の要る理由）。写した Plugin が原因の lint の止まりは 0。
## 12-08 S2 担当
- 調べ: backlog の上限は `Backlog.empty(limit)` で既に引数（4 は何もしない）。save-slots が conversation を使っていたのは Entry#mark・excerpt（view#line）・onLine（entry#node）だけ。
- 実装: ① `Conversation.markToJson` / `markFromJson`（Mark ⇄ Json。名前は engine の `YarnRunner.bookmarkToJson` に合わせた。`markOf(w)` が既にあるため `markOf(json)` は使えない）。
  ② save-slots の Entry・Meta を `{ stamp, place, excerpt, payload = Json }` に（extra は payload に畳んだ）・requires は save だけ・版 2。`onLine` は消し、`autosave(key, meta, w)`（key が前と同じなら書かない）だけ残した。`save`・`quicksave` は Blocked を conversation の無さでは返さない（ゲームの metaOf が None なら呼ばない）。
  ③ 古い版 1 の枠は読めず空き枠として扱う（migration は書かない。test: testAVersionOneSlotIsNotReadAsAnEntry）。
  ④ Tape: `lineMarker`・`choiceMarker`・`optionMarkers`・`track`（約 30 行）。`Tape.markerJson` は pub でないので JSON までは見ず、Marker の欄を test。
  ⑤ backlog の test に `$ran` の `<<set>>` を足し、選択を越えて戻すと変数も戻る test を 1 本。
- 確かめ: bin/fge plugin check OK・dialogue_sample の make check OK・make test 98 本緑・tour.flow（指紋 ebfe33a9）と saves.flow（7af5758f）exit 0。描き出しの画素は見ていない（描く所は触っていない）。

## 12-08 比べの穴の直し
- 調べ: 止めていたのは各ゲームの lint/rules.flix（flixlint のゲーム側の規則）の pub-no-caller・test-branch・test-calc・test-shipped-doc と、doc-refs（Conversation の頭のコメントの `Key.Enter`）。
- ① 写した Plugin を検査の外へ: 6 テンプレートと dialogue_sample の lint/rules.flix に `isPluginFile`（src/Plugin/・test/TestPlugin*）を足し、pub-no-caller・inTest・testShippedDoc から外した。Conversation の `Key.Enter` は文に直した。go テスト TestStarterLintRulesExemptCopiedPlugins が 7 本の表に免除が入っている事を見る。既に作った古いゲームは lint/rules.flix を自分で直す必要がある（plugin add は書き換えない）。
- ② Conversation に `openWith(storage, program, node, …)`（open はこれを empty で呼ぶ）と `storageOf(w)` を足した。test 2 本。
- ③ save-slots の頭のコメントと plugin.json の usage に、会話の外で位置と変数を payload へ入れて quicksave する例を足した。
- 確かめ: plugin check OK・go test OK・dialogue_sample make check/test（100 本）・tour/saves flow exit 0・game-starter 由来の新ゲームに 3 Plugin を足して git commit が通る。dialogue_sample 自身のゲーム側ファイル（TestSaves など）の flixlint 指摘は元からあり、今回は触っていない。
