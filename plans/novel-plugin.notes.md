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

## 12-08 段 A・段 B 担当（conversation の口・backlog・save-slots）
- conversation に足した口: hooks#line（行が見える時・Silent の流し直しも）・hooks#chose・takeCommands（Live のコマンドを State に溜めて取り出す）・release(hooks, w)（引数に hooks が増えた: 隠していた行を出す時に line を呼ぶため）・openAt・pointCursor（Input に point）・revealAll。pick は選んだ後に options を消す。restoreTo はノードの頭から 1 手ずつ Silent で流し直し、途中の行・選択肢も hooks に届く（markOf(w) がその行の戻る先）。流し直す間の serial は 0 から数え、終わりに mark の serial へ置く。
- backlog（99 行・12 test）: recordLine・recordChoice・view（古い順）・rollbackTo・rollback・restart（ロード後）・isRead・readKeys・withRead。
- save-slots（178 行・15 test）: Plugin.Save を枠ごとに 1 つ持つ（Map[枠, Pending]）。枠 0 = オート・1 = クイック・2〜 = 手動。save（埋まっていれば Confirm を返す）→ confirm / cancel・onLine でノードへ入るたびオート・outputs は枠ごとの App.Output のリスト。削除と サムネの画像書きは入れていない（サムネは鍵 thumbKey だけ）。
- dialogue_sample: Screen enum（Talk・Log・Saves(cursor)）で画面を持つ。F2 = セーブの画面・F5/F9 = クイック・Tab = 履歴。e2e/saves.flow を足した（roles に slots・quicksave・quickload、probe filled）。tour.flow の結果は変わらない。
- 気づき: Plugin の copy は plugin add で test も写る（Backlog の test は Conversation の木を自分で持つ）。Main の withSlotOutputs だけが Game.app の外（flow に書き出しを持たせない）。
