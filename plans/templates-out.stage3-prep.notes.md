# templates-out 段 3（3D 骨組み game-starter-3d）の下調べ（2026-12-06・読むだけの担当）

計画: plans/templates-out.md 第 3.2 版 §2（行 7・11 と 3D の行）・§2.5・§3・§6 段 3・§7。手本は plans/templates-out.stage2-prep.notes.md と stage2.notes.md。
編集・java・go・make・flix・ゲーム起動・索引の作り直しは無し（refactor は `--cached` の outline・show・search だけ。このメモ 1 本だけ書いた）。game-starter・Makefile・gates.json は読んだだけ。
段 2b-2（web・title・webgpu・smoke・telemetry の向け替え）は別担当が進行中なので、ここでは「2b-2 が済んだ後の形」を前提にする（2D の web/WebMain.flix と project.json の web 欄は、まだ game-starter に無い）。

## 0. 先に知っておく事（計画と合わなかった点）

1. **「3D の担当」の行は段 3 の外にも多い**。行 7・11 は段 3 だが、行 2（lint:template-rules）は Makefile が `templates/*` を wildcard で拾うので、game-starter-3d に lint/rules.flix を置いた時点で**段 3 で自動的に対象に入る**（計画は段 5）。行 3・4・5・6・10 の 3D の分は、段 3 では「場面と台本を作れる形にしておく」までで、基準の撮り直しは段 5。
2. **web-load-check は retro3d と並べて流す形にする**（§7 #7: retro3d は段 5 の後まで出さない）。`WEB_LOAD_GAMES` を「retro3d と game-starter-3d の 2 本」にし、重い検査（起動の glb の上限・骨つき glb・背景の読み込み・decode budget）は小さい骨組みには届かないので、段 4 の web3d_stress まで retro3d が持つ。release の門は web-load-check が約 3m23s → 約 5 分へ延びる（推測。retro3d の 1m45s 相当が足される）。
3. **scaffold（`ApplyDimensions`）は 3D でも変えなくて済む**: dimRules は project.json の designWidth/Height・windowWidth/Height と src/World.flix の `def designWidth(): Int32 = N`・`designHeight()` の行だけ（go/internal/scaffold/scaffold.go:228-260）。3D の World も同じ形の 2 行にし、design を 2D と同じ 480×300 にすれば go を 1 行も触らない（既定 W・H は 480×300 固定: scaffold.go:29-30・:334）。retro3d は `World.width(): Float64 = 320.0`（浮動小数）で形が違う。**決め事 4 に出す**。
4. **retro3d は title 場面が無い**（起動の既定 `play` は 1 階の昇降口に立つ所）。2D の骨組みは title が起動の既定（webgpu-v1 の的の字のため）。3D の骨組みにも title を置くかは決め事（§6 の 3）。
5. **hd2d の `TownLook`（83 行）がそのまま 3D の LookDoc の手本になる**: 太陽（高さ・方位・強さ・色）・影（距離・濃さ・PCF）・霞・空・ポスト（AgX・露出・ビネット・FXAA）の欄が DocSpec で既に宣言してある。retro3d の LookDoc（145 行）は PS1 風（psx）・テレビのにじみ・点灯り・懐中電灯。骨組みの LookDoc は TownLook から「レンズ・板」の欄を引き、retro3d から psx の欄だけ足す形（約 60〜70 行）。
6. **retro3d の glb 素材の貸し出し（行 19）と字体（行 14）は段 2-0 で済んでいる**（bench/scene3d/assets に teacher_woman.glb・props 束・tools/glb_bundle.py の写し・bench/common/assets・render_gl/test/assets/fonts）。段 4 の行 19 は「コメントの向け先を bench 内へ直す」だけが残る（bench/scene3d/Makefile:19,22）。
7. **設計メモの「src 600 行前後」（plans/engine-skeleton-recipes.md §3）と、計画の「900 行以下」は数え方が違う**。2D は上限 800 を「コードのみ」で守り（631〜647 行）、wc -l では 1,007 行。3D も同じ数え方なら下の見込み（コードのみ約 750・wc 約 1,180）で 900 に収まる。**wc -l の 900 なら収まらない**（決め事 6）。
8. 作業中、PreToolUse の hook が `.flix` の `grep -c 'rule…'` を止めた（索引待ちの文言）。その grep は流していない（打ち直しもしていない）。索引の作り直しが走った形跡は無い（--cached の見出しの時刻は 12-05 13:44 のち 12-06 09:25 へ変わったが、これは別の担当の索引。私は作っていない）。

## 1. 段 3 で直す所の一覧

### 1-1 段 3 の中で直す（行 7・11・2 と、game-starter-3d を足す配線）

| # | 行 | ファイル:行 | 今 | 新しい向け先 |
|---|---|---|---|---|
| a | 7 | Makefile:504 `WEB_LOAD_GAMES ?=` | `templates/retro3d-horror-starter` | `templates/retro3d-horror-starter templates/game-starter-3d`（重なる間は 2 本。6b で retro3d を落とす）。ログ名・出力先は `$$name` から作るので手入れ不要（Makefile:508-536） |
| b | 7 | Makefile:486-487 コメント（「既定は retro3d … 軽い hd2d-starter より覆う範囲が広い」） | retro3d が既定の理由 | 「3D 骨組みと retro3d の 2 本。重い検査は retro3d が持つ（段 4 で web3d_stress へ）」へ。WhyNot の置き換え |
| c | 7 | gates.json:17 web-load-check の `writes`（`build/web-load-check/retro3d-horror-starter`）と about（「既定 retro3d」） | retro3d | `build/web-load-check/game-starter-3d` を足す・about を直す・time を測り直す（3m23s は retro3d 1 本の値） |
| d | 7 | testdata/web-size.tsv:2 | `retro3d-horror-starter 1720575` | `game-starter-3d <新しい値>` の行を足す（前の値と比べない・§7 #10）。retro3d の行は 6b まで残す。取り方: `make web-size-update WEB_LOAD_GAMES=templates/game-starter-3d WEB_EXPORT=off`（書き出しは 1 本 1〜2 分・重い処理なので担当 1 人） |
| e | 7 | docs/engine-verify.md:37（「make web-load-check（retro3d-horror-starter・約 1 分 45 秒…」）・docs/web-capture.md:134（既定は retro3d）・docs/performance.md:424（wasm の上限を retro3d の書き出しで測る） | 名前と時間 | 2 本に（performance.md:424 の 1,432.8 KB・+6% の話は retro3d の測りのまま。「当時の測り」と添える） |
| f | 7 | testdata/agent-eval/engine-repo.json:113（why: web-load-check が retro3d を export-web） | retro3d | 2 本に |
| g | 11 | game-starter-3d/test/TestShaderVariants.flix（新）＋ web/shader-variants.json（新） | — | retro3d・hd2d と同じ 12 行のテスト。記録は `FLIX_GE_SHADER_VARIANTS` を付けてテストを 1 回流すと書き足される（TestShaderVariants の冒頭） |
| h | 11 | gates.json:43・46（test-hd2d-starter・test-retro3d-horror-starter の about に TestShaderVariants を含むと書いてある） | 2 本 | `test-game-starter-3d` の門を足す（hd2d の分は SR・旧の 2 本は 6b まで残す） |
| i | 2 | gates.json:51 `lint:template-rules` の about の列挙 | game-starter・hd2d・retro3d-horror・rpg・tidepool | game-starter-3d を足す（Makefile:940 の `TEMPLATE_RULES_DIRS` は wildcard で自動） |
| j | 1/27 | gates.json:96-97 の隣に `{"id": "game-starter-3d", "dir": "templates/game-starter-3d/", "test": true, "gates": ["lint:template-rules","render-all","new-game-check","web-load-check"], "testTime": …, "checkTime": …}` | — | 2a の game-starter と同じ形（2a は `engine_full` の `feeds`（gates.json:94）へは足さなかった。同じ理由で足さない・段 5 で決める） |
| k | 23 | Makefile:1811-1821 new-game-check（game-starter 1 本を産む）・gates.json:37 の about/time・Makefile:1815 の WhyNot | 1 本 | `game-starter` と `game-starter-3d` の 2 本（`NEW_GAME_CHECK_DIR` を名前で分ける）。70 秒 → 約 140 秒。TEMPLATE を渡す口は既にある（Makefile:1894 の `--template "$(TEMPLATE)"`・`TOPICS`） |
| l | 23 | .github/workflows/windows.yml:178 `fge new --template game-starter` | 1 本 | 任意: 3D も 1 本足すか（Windows の CI の分だけ延びる）。決め事 |
| m | 16 | go/internal/agentdocs/agentdocs_test.go:44-45・63-64（TestDetectOnTemplates・TestChooseOnTemplatesFollowsProjectJSON の期待 map） | retro3d `{3d, web}`・hd2d `{3d, web}` | 段 3 では `game-starter-3d` を足す（期待 `{3d, web}`・選び `3d・web`）。旧 2 本の行は 6b で消す |
| n | 35/1 | go/internal/testselect/testselect_test.go:175,182,201,247,279,486,494,511,512,543 の期待（PKGS の文字列に全パッケージの名前が入る） | 名前の並び | 2a と同じく `game-starter-3d` が `test: true` で増えるので PKGS の文字列を直す（2a の f4195a099 が同じ直し） |
| o | — | 新しいフォルダ templates/game-starter-3d/（flix.toml・Makefile・project.json・project.schema.json・AGENTS.local.md・README.md・devbox.json・lint/rules.flix・e2e・test・web・assets・reference）。Makefile の wildcard（:109・:149・:138・:1509・:1017・:1149・:1717・:1738）は**自動で拾う** | — | `Makefile` は retro3d のをそのまま写し、`SHOTS` と名前を替える。lib/ は gitignore（`bin/fpkg-store.sh link` が張る） |

### 1-2 3D の担当の行で、段 3 の後に回る物（段 3 では「作れる形にする」だけ）

| 行 | 内容 | 段 | 段 3 でやっておくこと |
|---|---|---|---|
| 3 | render-all の絵と reference-check（新しい 4〜6 枚） | 5 | Shots の場面名・Makefile の SHOTS・project.json の shots・scenes.json を置く。`reference/SHA256SUMS.txt` は撮らない（2D と同じ）。title.png だけ 1 枚（Studio のカード・add-template の決まり） |
| 4 | baseline-check の鍵（rpg-starter/battle.png → 2D・3D の鍵） | 5 | 無し |
| 5 | gl-capture-check の 3D 2 場面（bin/gl-capture.sh:41-48 の `default_scenes` に game-starter-3d を足す。今の 3D は bench/scene3d の 1 つだけ。retro3d は named_scenes にも無い） | 5 | `START` の名前（`title`・`walk` など）を Starts に置く |
| 6 | determinism の入力の台本 `testdata/determinism/game-starter-3d.flow` と bin/determinism.sh の default_targets | 5 | e2e/walk.flow は置く（台本は別物） |
| 10 | webgpu-v1 の 3D の 1 場面（Makefile:414-481 は rpg の title 専用。3D は今無い） | 5 | 無し（計画の行 10 は「3D の 1 場面」を段 2 に書いているが、3D 骨組みが無いと作れないので段 5 へ） |
| 15 | go/exportweb_touch_test.go:144 の 2 本の名前（rpg・novel）に game-starter-3d の project.json の `web` 欄を足すか | 6 | 3D の web 欄（virtualPad）を書く。突き合わせの対象へ足すかは決め事 |
| 20・21 | 配る文書の手本の行き先（agents-pack/guide/web.md:9 の「写経元」）・agent-eval のお題（「game-starter から」・3D のお題は無い） | 6 | 無し |
| 22 | stage-engine.json:262 の `templates` を丸ごと同梱する項（game-starter-3d は自動で入る）・check-refs.json:59,70 | 6 | 新しいフォルダが束の検査（testdata/lint/check-refs の fixture）に当たるかだけ 6b で確かめる |
| 23（外した名前の誤りの文） | `fge new --template retro3d-horror-starter` の誤り | 6b | 無し |
| 26 | bin/check-external.sh:36-40 に game-starter-3d を足す | 6 | 無し |
| 27 | LOCK_DIRS・clean-game-builds・flix.toml の版の更新・fpkg-store の link は wildcard で自動 | — | 自動（漏れの確認は `make check-pkgs` の DIRS に入るか） |
| 28 | check-docs-sync の template-claude・template-engine の「同じ形」・gates の検査（`make gates-facts` の test-pkgs に game-starter-3d が増える） | 6b | `AGENTS.local.md`・README の見出しの形を game-starter に合わせる（ListTemplates が README の見出しの次の 1 行と project.json の title を読む: go/internal/newgame/newgame.go:199-200） |

## 2. `git grep -n 'retro3d-horror-starter\|hd2d-starter'` の全件の割り当て

範囲: リポ全体から docs/migrations・plans・bench/baseline・spikes と、2 本自身のフォルダを除いた **65 件**。過去の記録のフォルダ（docs/migrations・plans・spikes・bench/baseline）は別に 14 ファイル（直さない・段 1 の X1 と同じ扱い）。他のテンプレート（rpg・novel・tidepool・game-starter）の中に 2 本の名前は 0 件。
`templates/` の下にある自己参照（2 本のフォルダの中）は本体と一緒に消える（段 1 の行 S）。

| 行 # | 段 | 件数 | 場所 |
|---|---|---|---|
| 7 | 3 | 8 | Makefile:486・504／gates.json:17／docs/engine-verify.md:37／docs/web-capture.md:134／docs/performance.md:424／testdata/web-size.tsv:2／testdata/agent-eval/engine-repo.json:113 |
| 3 | 5 | 1 | gates.json:30（render-all の time「hd2d-starter の 4 枚で決まる」。5 本が減ると決め手が変わる） |
| 1（と 11・27） | 3・6b | 5 | gates.json:43（test-hd2d-starter）・46（test-retro3d-horror-starter）・94（engine_full の feeds）・96・97（package の行）。3 では新しい行を足し、旧の行は 6b で消す |
| 2 | 3 | 1 | gates.json:51（lint:template-rules の about） |
| 16 | 3・6b | 4 | go/internal/agentdocs/agentdocs_test.go:44・45・63・64 |
| 35 | 3・6b | 13 | go/cmd_jvmprofile.go:19（使い方の例 hd2d）／go/internal/forbid/forbid_test.go:277・280（`templates/retro3d-horror-starter/tools/x.py` は skip の動きを見る仮の道。どのテンプレート名でもよい）／go/internal/testselect/testselect_test.go の 10 件（:175・182・201・247・279・486・494・511・512・543。期待の PKGS の文字列と、hd2d の Main.flix を触った時の選び） |
| 18 | 4 | 2 | render_gl/src/Render3d/WebGpuShadowBoards.flix:11・13（行 18 の「コメント 3 行」の 2 行。残りの 1 行は grep の字に当たらない書き方） |
| 19 | 4 | 2 | bench/scene3d/Makefile:19・22（glb は 2-0 で bench に写し済み。コメントの向け先だけ） |
| 21 | 6 | 1 | testdata/agent-eval/engine-repo.json:251（お題の prompt の例 `make -C templates/hd2d-starter render SHOT=title`） |
| 24 | 6b | 2 | bin/lint-rules/forbid.json:10（hint の手本 `templates/hd2d-starter/src/TownLook.flix` → game-starter の ThemeDoc か GameDoc へ）・476（dev-request-outside-main の skip 行） |
| 29 | 6b | 19 | README.md:121・122・281・282／docs/ai-setup.md:43／docs/art-ref/visual-dict/3d.md:120／docs/engine-verify.md:32／docs/flow.md:147／docs/headless-render-recipe.md:200／docs/live-device.md:132・136・141・170／docs/modules/data.md:16／docs/performance.md:564・804・846／docs/scene3d.md:1339／docs/startup.md:185。**live-device.md の 4 件と performance.md:564・846 は測った記録**（実機の数・hd2d の 63 コマ・`build --top` の日付つき）なので名前は直さず「当時の」と添える。手本の行き先（flow.md・headless-render-recipe.md・scene3d.md・startup.md・modules/data.md・forbid の手本）は game-starter-3d か game-starter へ向ける |
| X1（過去の記録・直さない） | — | 4 | bench/hd2d_town/PLAN_final_video.md:231・249／bench/scene3d/RESULTS.md:251・283 |
| **漏れ** | 6b | 3 | **engine_world/src/DocField/Internal.flix:4**（コメント「retro3d-horror-starter で 9 種…」）／**render_gl/src/Render3d/ShadowMaps.flix:279**（コメント「hd2d-starter を北へ歩くと…」）／**render_gl/src/Render3d/WebGpuShadows.flix:306**（コメント「hd2d-starter を歩く 63 コマで…」）。どれも WhyNot の根拠に使った測りで、計画の行に無い。行 18 を「engine の .flix のコメントに残る 2 本の名前」へ広げて 6b で見る（名前を「bench/hd2d_town」「bench/scene3d」へ替えるか、「当時の測り」と添えるかは件ごと） |

合計 8+1+5+1+4+13+2+2+1+2+19+4+3 = **65、未割り当て 0（漏れ 3 は行 18 を広げて割り当てる案付き）**。

`hd2d` `retro3d` の名前が字でそのまま出ない物（名前の別の書き方）も洗った: bin/lint-rules/doc-shape.json:17-21（bench/hd2d_town の地図・hd2d_lab）・bin/strays.sh（hd2d_cdp_ は Chrome の一時フォルダ名）・bench/hd2d_town（bench の名前）・agents-pack/agent-eval/engine.json:464（お題の id `hd2d-lens-shift`）は**テンプレート 2 本とは無関係**で直さない。Makefile:151 の `BENCH_TEST_DIRS := bench/hd2d_town …` も bench の名前で関係無し。

## 3. 3D の骨組みに入れる物の案

### 3-1 retro3d（src 37 ファイル・4,358 行）の mod ごとの扱い

「残す」は名前と役を残して作り直す（中身は 4〜6 割に削る）。「出す」は 6a で別リポへ（retro3d のフォルダごと）・必要なら段 4 の bench へ。

| mod（行） | 扱い | 骨組みでの形・見込み行 |
|---|---|---|
| World（540） | 残す | 状態（SessionRec: body・yaw・pitch・walked・steps・dashing）・Input・Quit/Press・Screen（Title・Walk）・walk（向き→歩き→CharacterBody3d.moveAndSlide）・povOf・マウス取り込みの 2 つ・終了の確認。会話・拾う・持ち物・地図・扉・通知・perf を外す。約 170 |
| Controls（226） | 残す | inputOf・step（Esc・Enter・クリック）・docTable・loadDocs・tapAt。束の読み込み（withBackgroundLoads・loadGate・decodeBudget）は出す。約 70 |
| View（334） | 残す | frame（3D の場面 1 枚）・hud（title の字・操作の案内・終了の確認の窓）。字幕・持ち物・地図の画面・perfLines を外す。約 100 |
| SchoolView（82）→ SceneView | 残す（改名） | sceneOf（空・太陽・影・霧・psx）・cameraOf。懐中電灯・点灯りは持たない（psx 欄だけ LookDoc に）。約 60 |
| LookDoc（145） | 残す | hd2d の TownLook を土台に psx 欄と crt の欄を足す。約 65 |
| WalkDoc（99） | 残す | 速さ・走り・向きの速さ・マウスの感度・目の高さ・揺れ（hint は title があれば案内の字のみ）。約 50 |
| KeysDoc（81） | 残す | 段 2b-2 の game-starter（DocField.keyList）と同じ形。約 30 |
| PlacesDoc（30） | 残す | `Flow.Place` の読み口。engine に無い（search で 0 件）ので 30 行のまま。engine 化は相談の 2（下） |
| Res（123） | 残す | Docs・Res・build・with*。束・人物・持ち物の部分を外す。約 50 |
| Game（60） | 残す | app の鎖。withCrt（PostStack.withCrt）は LookDoc の psx に crt があれば。withPreload3d は小さな場面でも宣言しておく（最初のコマの暗転を避ける）。約 45 |
| Main（29） | 残す | 約 12 |
| Starts（50） | 残す | `title`（既定）・`play`・`at`・`place` の 4 つ。`perf` は外す。約 30 |
| Shots（133） | 残す | title・walk・look_up（空）・shadow・psx（任意）・quit の 4〜6 枚。約 40 |
| E2e（71）・ZOrder（31）・DocSchemas（17） | 残す | 約 45・20・15 |
| render/SceneRender（129）・render/VideoRender（91） | 残す | 2D の SceneRender・FlowVideo と同じ作り。約 80・35 |
| Sounds（89）・render/SfxRender（263） | 残す（縮める） | 足音と風だけ。音も絵と同じ強さで扱う（CLAUDE.md）ので 0 にはしない。SfxRender は足音 1 種＋風 1 種に縮め約 60。縮めたくなければ wav をコミットして生成器を持たない案（決め事 7） |
| Textures（78） | 残す（縮める） | 床と壁の質感の手続き生成を 1〜2 面だけ（5 性質「面に質感」のため）。約 30 |
| 新: Level（約 70） | 足す | 置いた物と当たり（shape の `.col.glb` → `CollisionShape3d.boxesOfNodes` → CollisionWorld3d）・places の glb の印（MK_）。School（307）・Layout（197）・Blocks（51）・Bundles（109）の代わり |
| 新: GameDoc（約 35） | 足す | title の字・案内・終了の確認の文言（2D の GameDoc と同じ形。データはコードに書かない） |
| SoundDoc（51）・PerfText（17） | 出す | 足音の大きさは GameDoc か WalkDoc の 1 欄に畳む。重さの表示は engine の DEBUG 起動（`withDebug`）で足りる |
| School（307）・Layout（197）・Blocks（51）・Bundles（109）・PaperMap（124）・MapView（95） | 出す | 校舎の組み・紙の地図。束の読み込みは段 4 の web3d_stress に「届かない検査」として渡る |
| Cast（111）・CastDoc（61）・CastView（68）・SubtitleWrap（52）・RoomCaption（69） | 出す | 人物・会話・字幕・部屋名 |
| Items（134）・ItemsDoc（119）・ItemsView（92） | 出す | 持ち物・鍵・扉 |

assets・test・その他の retro3d の物: school（20 MB）・characters・items・fonts 4.4 MB（Kaisei）・sfx 2.3 MB・ui は全部出す。tools/glb_bundle.py・placeholder_layout.py・trailer.py も出す。test は 791 行 → 骨組みは約 250 行（TestDocs・TestRules の walk と quit・TestStarts・TestShaderVariants・Scene3dCheck の食い違い 1 本（TestSchoolCheck 29 行が手本）・TestSounds の足音 1 本）。lint/rules.flix（210 行）は game-starter の 195 行を写し「このゲームの表」の節を直す（src の行数に入らない・約 0.3 h）。

### 3-2 hd2d（src 26 ファイル・2,698 行）

骨組みへ**入れる mod は無い**（全部 6a で別リポへ）。使うのは作り方だけ: TownLook の宣言（LookDoc の土台）・Game.flix の `withPostStackParams` の WhyNot（post を毎コマ組み直さない）・test/TestShaderVariants.flix（12 行）・web/WebMain.flix（stick の virtualPad）・new-game.exclude と bin/with-sample-tests の仕組み（作例専用のテストを写さない。骨組みは作例を持たないので不要）。TileMap3d（613）・TownScene（196）・TownMap（223）・CollisionGrid（142）・Faces（79）・Images（57）・Walkers・FollowTrail・Facing・TownCamera（レンズシフト）・TownDecor・ExploreDoc・Knobs は 6a。**HD-2D の絵・billboard の影の板の覆いは bench/hd2d_town に既にある**（段 4 の行 18・§2.5 の最初の行。足すのは基準の絵だけ）。

### 3-3 門の的として要る物（明記）

| 的 | 骨組みの物 | 決まり |
|---|---|---|
| title 場面 | `World.Screen.Title`・Starts の `title`（起動の既定）・Shots の `title` | 字のある 1 画面（webgpu-v1・gl-capture・telemetry が 3D でも字を見る）。決め事 3 |
| web/ | web/WebMain.flix（約 12 行）・project.json の `web` 欄（startPrompt・startupBudget・keysDoc・virtualPad の dpad か stick）・`deferred` は無し | 重い物を持たないので押す前/すぐ押す/tapfirst の 3 頁・preloadahead の画素一致は通る形（通るかは動かすまで未確認） |
| web/shader-variants.json | TestShaderVariants が埋める | TestShaderVariants の門。LookDoc の psx を切り替える shot を 1 つ持てば PS1 風の変種も記録に入る |
| Starts | title・play・at・place | `START=…` が gl-capture・determinism・RemoteDebug の入口 |
| Shots | 4〜6 枚 | render-all・reference（段 5） |
| flow | e2e/walk.flow（places へ walk・near で着いたか）・e2e/vocab.json | places は骨組みの `assets/*.places.json`。determinism の台本（段 5）とは別の物 |
| Doc | look・walk・keys・places・game（title・案内・確認の字） | DocSpec の新しい形・DocSchemas.files と checkFiles のテスト |
| 画風の宣言 | AGENTS.local.md の「この画面の画風」 | add-template の 7 手順（reference/title.png・lint-palette・Doc 外形規約・画風の宣言） |
| shape | assets/shapes/*.shape.json と commit した glb・`.col.glb` | `bin/fge shape`（Blender は devbox の nix store にある・PATH に無い）。glb もコミットし Blender 無しで動かす |
| lint | lint/rules.flix | `lint:template-rules` が 0 本にならない |

### 3-4 行数の見込み

| 数え方 | 見込み | 上限 |
|---|---|---|
| コードのみ（2D の 631〜647 行と同じ数え方） | **約 750 行**（World 170・View 100・Controls 70・Level 70・Res 50・Walk 50・Look 65・SceneView 60・SceneRender 80・Shots 40・E2e 45・Game 45・GameDoc 35・Sounds 35・Sfx 60・VideoRender 35・Textures 30・KeysDoc 30・PlacesDoc 30・Starts 30・ZOrder 20・DocSchemas 15・Main 12 の合計 約 1,180 のうちコメント・空行を 4 割と見て） | 900 |
| wc -l（コメント・空行込み） | 約 1,180 行 | 900 では**収まらない**（2D も wc -l は 1,007 で 800 を超えている） |

見込みは retro3d の「残す」の 21 ファイル 2,701 行（出す 16 ファイル 1,657 行）に、コメントの圧縮と外す機能の分を掛けた推測で、測っていない。上限に近づく順に削る候補: Sfx の縮小（-35）・Textures（-30）・VideoRender（-35）・psx 欄（-25）。

## 4. engine に既にある 3D の口（骨組みが使える物）と、足さないと書けない物

### 使える口（`bin/fge refactor search --cached` で実在を確認。索引は一部古い物があり、確認できなかった物は注記）

- 体と当たり: `CharacterBody3d.moveAndSlide`・`CharacterBody3d.settings`・`isOnFloor`（engine_world/src/CharacterBody3d.flix）／`CollisionWorld3d`（engine/scene3d）／`CollisionShape3d.boxesOfNodes`（shape の `.col.glb` から箱を取る）／`Scene3dCheck`（engine_world/src/Scene3dCheck.flix。置いた物と当たりの食い違い。`--cached` の索引では 0 件だったが、ファイルは実在（git ls-files）・retro3d の `World.collisionProblems` が使っている）。
- 空・太陽・影・霧: `Scene3d.withSkySun`・`Scene3d.skySun`・`Scene3d.directionalLight`（影の欄を持つ。hd2d の TownScene.sceneOf が手本）・`Scene3d.withLightUnits`・環境（ambient・hemisphere・fog・background）・`Daylight.sunAt`（engine_world/src/Daylight.flix。時刻から太陽を引く。骨組みは使うかを決める）。
- PS1 風・後がけ: `Scene3d.withPsx`・`PostStack.withCrt`・`App.withPostStack`・`App.withPostStackParams`。
- 入力と見回し: `App.withMouseCapture`（クリックで取り込み・`frame#mouseDelta`）・`App.withStarts`・`App.withShots`・`App.withFlow`・`App.withDocTable`・`App.withPreload3d`・`App.withHudView`・`App.withAudio`・`App.withSustained`・`App.withMixer`・`App.withLoadGate`・`App.withDecodeBudget`。
- Doc: `DocSpec.make`・`DocField.float/int/bool/hex/rgb/vec2/choice/group/range/label`・`DocField.keyList`・`DocSpec.colorOf`（段 2 で足した物）・`DocJson.loadOr`。
- 場所と flow: `Flow.Place`（at・radius。engine_world/src/Flow.flix:87）・`Flow.placeVocab`・`Model3d.nodesWithPrefix("MK_", …)`・`Model3d.nodeOrigin`（shape の marker）。
- 形: `bin/fge shape`（`bin/fge guide 3d-shape`・marker・light・recess・sweep 付き）。
- Flow の入口: `Flow.Cli`・`App.Headless`（E2e の 3 行）。

### engine に足さないと書けない物

**無い**（骨組みは engine の pub を足さずに書ける見込み）。ただし次の 3 つは「足した方が骨組みが短くなるが、今は足さない」候補（engine の拡張なので相談が先・いずれも今回は提案だけ）。

| # | 候補 | 骨組みでの今の形 | 汎用性・pub |
|---|---|---|---|
| 相談 1 | 一人称の歩きの入力 → 向き・見上げ・水平の速さの純粋関数（`FirstPerson3d` のような小さい口。retro3d の World.walk の約 30 行と Input 型） | ゲーム側に 30 行 | Godot・Unity の FPS の既定がある。**使い手は retro3d と骨組みの 2 本だけ**（retro3d は 6a で出る）なので、汎用の根拠はまだ薄い。pub は +1〜2 |
| 相談 2 | `Flow.Place` の Doc を読む口（`PlacesDoc` の約 30 行。flow の walk・near・start place が同じ名前を引く） | ゲーム側に 30 行 | 3D のゲームは全部これを書く。DocSpec は record 用で行の表（rows）の形は `DocField.record` の列かもしれない（要確認）。pub は +1 |
| 相談 3 | 足音のタイミング（歩いた歩数 → 起きた音の名前の列。Sounds.events の 10 行） | ゲーム側に 35 行（Sounds） | 小さい。engine に寄せる根拠は弱い。pub は +1 |

**おすすめ: 3 つとも今は足さず、骨組みの中に書く**（engine の計画は汎用・少数の pub。使い手が増えてから）。

### §2.5 の守りとの関係（段 3 が覆う範囲）
retro3d の「PS1 風・霧・点と spot の灯り・骨つき glb・影（16 枚）」のうち、骨組みが覆うのは **影・空・霧・psx（任意）**。**点と spot の灯り・骨つき glb・背景で読む束・大きい glb** は骨組みに無いので、段 4 の bench/gl_parity・scene3d・web3d_stress に移し先が要る（stage1.md の「retro3d だけが使う口 25」: SfxSynth.rasp・Scene3d.pointLight・App.withLoadGate・withMouseCapture・SortingLayer.isStacked など）。**骨組みは withLoadGate・withMouseCapture・withPreload3d・withDecodeBudget を使う形にしておくと、25 のうち数本が骨組みで覆われる**（使う口が増える分は行数に効く: withDecodeBudget と withLoadGate は束が無いと意味が薄いので入れない案）。

## 5. 人に決めてもらう事（おすすめ付き）

| # | 決め | 選択肢 | おすすめ・理由 |
|---|---|---|---|
| 1 | **画風** | A 昼の低ポリ（太陽の影・空・霞。LookDoc の psx 欄で PS1 風へ切り替えられる）／B 夜の PS1 風（retro3d の延長・点灯り）／C HD-2D 風（ドット絵の板＋見下ろし。hd2d の延長）／D 2D の骨組みと同じ 4 色（3D でも階調を 4 色に落とす） | **A**。§3 の「空と太陽・PostStack・影」に合い、影・空の変種が web の記録に入る。psx 欄 1 つ（約 25 行）で PS1 風の変種（retro3d が守っていた Scene3d.withPsx・PostStack.withCrt）も覆える。C は板の絵を描く手間（Sprite 1〜2 h）が増え、画風は「ゲームごとに決め直す・既定は無い」と食い違う。**画素の見え方は人の好みなので候補を並べて撮って見せる**（render-loop・style-interview の手順） |
| 2 | ジャンル・場面の中身 | 何もしない小さな広場（段差・坂・小物 3〜4・places 3 つ）／部屋と廊下／屋外の道 | **小さな広場**（段差と坂で CharacterBody3d の step・slope を的にし、小物は shape.json で作る。「同じ物は 1 つも無い・形のある物は形を作る」の流儀どおり） |
| 3 | title 場面を持つか | 持つ（起動の既定・Enter かクリックで歩きへ＋マウスを取り込む）／持たない（retro3d と同じく起動で歩き出す） | **持つ**（2D と同じ形・3D の webgpu-v1・gl-capture・telemetry が字を見られる。約 +40 行） |
| 4 | design の大きさと scaffold | 480×300（2D と同じ・go 変更 0）／320×240（4:3・PS1 風に合う・scaffold に 3D の既定の口が要る） | **480×300**（`ApplyDimensions` が 2D と同じ行の形で通る。`Scene3d.Resolution.Design` が粗さを出す） |
| 5 | retro3d の何を bench へ回すか（§7 #8 の 3D 側） | ①影・空は骨組み／②PS1 風・霧は骨組みの psx 欄＋bench/scene3d の場面／③骨つき glb・背景の束・大きい glb は web3d_stress／④点と spot の灯りは bench/gl_parity か scene3d に 1 場面 | 左のとおり。**④は 1 場面足す**（stage1.md の差 25 の大半が点灯り・SfxSynth.rasp。足さないと守りが消える）。足す場所は段 4 |
| 6 | 行数 900 の数え方 | コードのみ（2D と同じ）／wc -l | **コードのみ**（見込み約 750。wc -l なら 900 に収めるには足音の音・質感・VideoRender を捨てる） |
| 7 | 音 | 足音・風を合成して持つ（SfxRender 約 60 行）／wav をコミットして生成器を持たない（約 -60 行） | **合成を残す**（音も絵と同じ強さで扱う・docs/audio.md）。行数が逼迫したら wav をコミットへ |
| 8 | web-load-check の重なりの間の形 | retro3d と 2 本を流す（release が約 5 分に）／3D 骨組みに切り替えて retro3d を外す | **2 本**（§7 #7 のとおり。重い検査が web3d_stress に移るまで retro3d を的に残す） |
| 9 | Windows の CI（.github/workflows/windows.yml:178）に 3D を足すか | 足す／足さない | **足さない**（Windows で 3D の産声を見る必要が出てから。CI が延びる） |
| 10 | go/exportweb_touch_test.go の突き合わせに 3D の `web` 欄を足すか | 足す／足さない | **足す**（0.2 h・タッチの書き出しの食い違いが 3D でも止まる） |
| 11 | 上の相談 1〜3（engine に足すか） | 足す／足さない | **足さない**（骨組みの中に書く） |

## 6. 段 3 の進め方の案（段・担当・順）

1 担当ずつ（重い処理は同時に 1 人）。段ごとに担当を替え、各段の終わりに plans/templates-out.stage3.notes.md へ書く。

| 段 | 中身 | 担当・モデル | 門 |
|---|---|---|---|
| 3-0 | 決め事 1〜4 の返事を待つ。画風は候補 3 つを同じ小さい場面で撮って並べる（render-loop） | 親＋Sonnet（撮り）。決めるのは人 | — |
| 3a | フォルダを作る（retro3d の Makefile・flix.toml・project.json を写して名前だけ替える）→ src の骨（World・Res・Controls・View・Game・Main・Doc 5 つ・Level）→ test → lint/rules.flix → AGENTS.local.md・README | Sonnet 1 人。レビューは Opus（設計・必須/望ましい形式で 80〜90 点まで） | check・test・lint:template-rules・make new-game-check（3D 1 本） |
| 3b | shape.json で小物を作り glb をコミット・床と壁の質感・足音と風・title の字・Shots 4〜6 枚・title.png | Sonnet 1 人。「画素の差が出たら入れる前に止めて報告」を依頼文に | render-all（目で見るのは最後の少し） |
| 3c | web/WebMain・project.json の `web`・TestShaderVariants と記録・web-size.tsv の新しい行 | Sonnet 1 人（書き出しが重いので他の重い処理と重ねない） | web-load-check（2 本）・TestShaderVariants |
| 3d | 向け替え（§1-1 の a〜n）・testselect_test と agentdocs_test の期待の直し・gates.json | Sonnet 1 人 | check・test（go の関係分）・new-game-check（2 本）・make gates-facts |
| レビュー | 絵と手触りは人に見せる（スクリーンショットと動画）。歩きの手触りは参考を測ってから（記憶: 推測の動きは 3 倍ずれた） | 親 | — |

依頼文に必ず書く 3 つ（段・引き継ぎメモの置き場・親が引いた Mod.名前）と refactor の表（--cached 版ではなく通常版）を貼る。**親が先に引くとよい Mod.名前**: World.walk・World.step・World.povOf・Controls.step・SchoolView.sceneOf・LookDoc.spec・TownLook.spec・TownScene.sceneOf・PlacesDoc.load・Res.build（retro3d の物は templates/retro3d-horror-starter で、hd2d の物は templates/hd2d-starter で `../../bin/fge refactor show`）。

## 7. 見積の見直し

計画: §3「3D 8〜14 h」と §6「8〜14 h＋行 3.5 h（行 7 = 2・行 11 = 1.5）」。2D と同じく**行の分が §3 の幅に含まれるか二重か**が読めない（§3 の 2D は「門の的 1.5〜2.5 h」を含むと書いてあるが、3D の行には書いていない）。ここでは「含まない」として別に数える。

段 2 の実績（コミットの時刻から。担当の並行・レビューの待ちを含む。測り直しはしていない）:
- 2-0（素材の貸し出し）の merge 11:14・2a（字の除去・削り・title・scaffold）の commit 11:47・2b-1（絵 画風 B）12:26・2b-2a（flix くん・GameDoc・clips）12:57・engine A/B（keyList・colorOf）13:10・merge 14:18。**2a から 2b-2a までが約 1 時間 40 分、engine を含めて merge まで約 3 時間**（11:14 → 14:18）。
- 計画の段 2 は 9.5 h（§6）・prep の見直しで 11〜15 h。**2b-2（web・webgpu・smoke・telemetry）を除く 7 割ほどが約 3 時間で済んだので、実績は計画の 1/3〜1/2**。web の 3 本と 2b-2 の残りは別担当の進行中で、実績は未確定。

3D の見積（実時間・推測）:

| 項目 | h |
|---|---|
| 3a 骨（World・Controls・View・Doc 5・Level・test・lint・README） | 2〜3 |
| 3b 絵と音（shape・質感・音・title・Shots・title.png。画風の候補を撮って並べる 0.5 を含む） | 1.5〜2.5 |
| 3c web（WebMain・web 欄・shader-variants・書き出し 2〜3 回・tsv） | 1〜1.5 |
| 3d 向け替え（§1-1 の 15 件・testselect_test・agentdocs_test・gates.json・new-game-check 2 本・docs の 4 か所）と赤の回り直し | 1.5〜2 |
| レビュー 2 回（Opus）の直し | 1〜1.5 |
| 手触りの調整（歩き・見回し・マウス取り込み。人に動画を見せる往復） | 0.5〜1.5 |
| **合計** | **約 7.5〜11.5 h** |

計画の「8〜14 h＋行 3.5 h = 11.5〜17.5 h」より短い。理由: 2D の実績が計画の 1/3〜1/2、行 2・行 7・行 11 の向け替えは 2D の向け替え（段 2 の 2b-2 の担当）と同じ形で済む。**上振れする所**: (1) 歩きの手触りと shape.json の形（Blender の台本が要る場面）(2) web の書き出しで 3D だけ落ちる事（hd2d は `〜` の字で書き出せなかった例があり、字の漏れを踏まない: stage1.md の注意）(3) 画風の候補を並べて人が選ぶ往復 (4) web-load-check が 3D の最小の場面で通るかは動かすまで未確認。重い処理（書き出し・render-all・new-game-check）の待ちを多めに見て **実時間 8〜12 h** を提案する。合計（段 1〜6b）の 80〜100 h は、この分で **約 2〜3 h 減**（変えるほどではない）。

## 8. 計画（plans/templates-out.md）への直しの提案

1. 行 2 の段を 5 → 3 へ（wildcard で段 3 に自動で入る）。
2. 行 7 の移し先に「retro3d と 2 本を流す（6b で retro3d を落とす）」を書き、release の門が約 5 分へ延びると §6 段 3 に足す。
3. 行 10 の「3D の 1 場面」を段 2 → 段 5 へ（3D 骨組みが無いと作れない。今の Makefile:414-481 は rpg の title 専用）。
4. 行 18 に「engine の .flix のコメントに残る 2 本の名前 3 件（DocField/Internal.flix:4・ShadowMaps.flix:279・WebGpuShadows.flix:306）」を足す（漏れ 3 件）。
5. 行 19 は 2-0 で済み。段 4 の残りは「bench/scene3d/Makefile:19,22 のコメントの向け先」だけ（0.1 h）。
6. 行 14 も 2-0 で済み（段 4 の 1 h は 0 へ。TestWgslDawn.flix:146 と `.layers/templates` の道の話は tidepool の写しと一緒に残る）。
7. §3「小さい」の 3D の行数は「コードのみ 900」と数え方を書く。
8. 行 23 に「new-game-check を 2 本（NEW_GAME_CHECK_DIR を名前で分ける）」の Makefile の直し方を足す。
9. §6 段 3 の門に `web-load-check（2 本）` と `gates-facts`（test-pkgs の増え）と `go test`（testselect・agentdocs）を足す。

## 9. この調べの作り方

- 読んだ: plans/templates-out.md（全）・.stage2-prep.notes.md・.stage2.notes.md・.stage1.md の retro3d/hd2d の節・plans/engine-skeleton-recipes.md §3・templates/retro3d-horror-starter と templates/hd2d-starter の README・outline・主要な本文・project.json・web/・e2e/・test/・Makefile（486-547・1811-1897）・gates.json（17・30・37・43・46・51・88-107）・go/internal/scaffold/scaffold.go（20-40・228-260）・bin/gl-capture.sh（30-60）・bin/web-startup-check.sh・bin/web-budget-check.sh。
- refactor で引いた回数: 約 100 回（outline 約 35・show 約 10・search 約 55。全部 `--cached`。索引は作っていない・usages は 0 回）。「後で usages で確かめる」所: (1) 骨組みが使う engine の pub のうち retro3d だけが使う 25 件（stage1 の差 T−K の retro3d 分）が骨組みで覆われる数（6b の頭）(2) Scene3dCheck・Daylight は `--cached` の索引では 0 件だったので、骨組みを書く担当が通常の search で引き直す。
- .flix に grep・sed を使った所:
  - `git grep -n 'retro3d-horror-starter\|hd2d-starter'` をリポ全体に（.flix のコメントの名前を拾うため。文字列の検索で、宣言・呼び手の検索ではない）。
  - `grep -c 'rule\|def '`（retro3d・hd2d・game-starter の lint/rules.flix）は hook に止められ、打ち直していない。
  - **`sed -n` で .flix を読んだのが 7 回**（retro3d の src/World.flix の 455-540・src/Controls.flix の 36-66・src/SchoolView.flix の 20-60・src/Game.flix の 1-60・src/Bundles.flix の 1-16・src/Blocks.flix の 1-12・lint/rules.flix の 1-20・hd2d の src/View.flix の 28-70・src/Game.flix の 1-50 で計 9 か所）。表では `show --numbered` へ置き換える事になっているが、`show` で既に出ていた宣言の周りのコメント（WhyNot）と鎖の本文を連続で読むために使った（hook には止められなかった）。理由はここに残す。
- 触っていない: game-starter・Makefile・gates.json・engine の .flix（読むだけ）。コミット・push は無し。

## 10. 人の決め（2026-12-06）
- §5 #1 画風: **A 昼の低ポリ**（候補 5 枚 debug/style3d/compare.png を見て選んだ。psx 欄は A の切り替えとして付ける案）。撮った試しは worktree-agent-a179bf5c67ccfd396 の spikes/style3d（コミットなし）・メモは同じ worktree の plans/templates-out.stage3-style.notes.md。
- §5 #2〜#11: 未回答。
- 形と当たり: **glb を使わない**（人の決め）。形はコードの多角形（spikes/style3d の Shapes の形）・当たりは `CollisionShape3d.box3d` → `CollisionWorld3d.build`・坂は傾けた箱・場所の印は Doc の表。glb を読む道は段 4 の web3d_stress が守る。
- 視点: **三人称**（人の決め）。主役の後ろのカメラをマウスで回す。追うカメラは engine に口が無いので骨組みに 20〜30 行。壁で寄せる動きは当たりの箱で書けるか作る時に確かめる（未確認）。歩きは CharacterBody3d.moveAndSlide・マウスは App.withMouseCapture・カメラは Camera3d.camera。
- 主役: **flix くん**（2D と同じ主役・人の決め）。glb なしなので低ポリの多角形で組む（2D の sprite.json の形と色を手本に・帽子・体・目・手足）。idle と walk は部品を動かす。
- §5 #2〜#10: **おすすめで了承**（広場・title を持つ・480×300・点灯りは段 4 で bench に 1 場面・コードのみで 900・音は合成・web-load-check は 2 本・Windows CI に足さない・タッチの突き合わせに 3D の web 欄）。#11 engine に足さない（glb なしで shape・`.col.glb` の行は無くなる）。
