# 引き継ぎメモ: template-dev-to-engine

段 1（調べる）終了。計画は plans/template-dev-to-engine.md（第 1 版）。次はレビュー役（opus・設計だけ）→ 人との相談。

## 親が引いた物（再利用できる）
- 入口の決め打ち: go/internal/launcher/launcher.go（SceneRender.one/all・E2e.play）・go/internal/flow/run.go（E2e.vocab）・mk/game.mk（E2e.vocab）・mk/tape.mk 94（FlowVideo.play）・bin/headless-run（E2e.serveHeadless・FGE_HEADLESS_NARROW=SceneRender）・bin/determinism.sh・go/internal/migrate/shoot.go（FlowVideo.play/restore）・go/internal/talk/talk.go。置き場（パス）の決め打ちは lint/rules.flix・forbid.json・docs・README だけ。
- engine の既存の部品: `App.Headless.job/gpuJob/videoJob/serveJobs`（src/engine_world/App/Headless.flix 111〜121・595）・`Flow.Cli.mainOf/vocabMainOf`（src/engine_world/Flow/Cli.flix）・`HeadlessLoad.handle`（src/engine_tools）・`GpuShot.renderShots/modeOf/connect`・`VideoOut.settingsOf/writeTape`（engine_full/src/full）・`App.buildFrame`（src/engine_world/App.flix 1025。使っているのはテストだけ）・`Resources.shotsOf`。
- 層: ShotOut の置き場は engine_full/src/full（assembly・deps *）。engine_world・engine_tools に置くと GpuShot/VideoOut へ逆向き。
- game-starter 系の `jobs()` は呼ばれていない（serveHeadless は sound-novel だけ）。

## 未確認（spike で）
1. App.buildFrame + staticLayers + hud で CPU の絵が reference とバイト一致するか（B 案）。
2. App から fingerprint・shots を読む口の有無（`App.withFingerprint` の読み手）。
3. 常駐が serveHeadless 無しのゲームでどう落ちるか（headless-run 670 行・go/internal/resident）。
4. go/internal/migrate/shoot.go 484 行がファイル名 FlowVideo.flix を探す所は src/dev/ でも動くか。
5. ShotOut が App の shots から World を引いた時、Shots.worldOf を直接呼ぶ今と同じ World（t=renderTime）か。

## 触っていない物
engine のコードは 1 行も直していない。plans/ の 2 ファイルを足しただけ（git にコミットしない）。

## 段 2（レビュー 1・opus）終了
- plans/template-dev-to-engine.review1.md に書いた（66 点）。必須: src/render を開発の道具と見なす Go 3 か所（fontbake DefaultDevDirs・view.go・audio.go isRenderFile）と forbid の skipDirs "render" 5 規則が漏れ / A 案の Spec.scene が 3D（HeadlessRender.Scene の passes）と 2D の texInfo・cfg 上書きを表せない。
- spike (b)(c)(d) は読んで答えが出た（指紋の pub の読み手は無い・常駐は 125 で素の java へ・shoot.go は再帰で探すが中身の FLOW_VIDEO の字で新旧を決める）。spike は (a) だけ。

## 手直し 1（第 2 版）
- レビュー 1（66 点）の指摘を計画へ反映: Go 3 か所・forbid skipDirs 5 規則の表を足し「修正 0 件」を撤回 / A 案を HeadlessRender.Scene + cfg 上書き 1 欄へ・B 案を先に spike (a) / spike (b)(c)(d) は結果として記載 / 名前を playMain・vocabMain・jobs・writeAll・oneMain・allMain・tapeMain へ / App.getFingerprint を口へ（`Flow.fingerprintOf` が既存なので fingerprintOf は避けた）/ allowIn 表・docs 約 40 ・agent-eval 314・315 を作業表へ / 見積もり 18〜23 h。
- 問いは 11 本（9 probes の渡し方・10 置き場 dev・11 src の下のフォルダの役の表を追加）。各問いに推しを併記・決めは人。相談する事項を 6 節の冒頭に列挙。
- 次: レビュー 2 → 人と相談。engine のコードは 1 行も直していない。

## レビュー 2（opus・第 2 版）
- plans/template-dev-to-engine.review2.md に書いた（79 点）。レビュー 1 の指摘は 6 番（tape の scene 欄）が半分のほかは全部入った。
- 必須: (1) `Flow.Cli.playMain`・`vocabMain` は既存の `Flow.Cli.main`・`writeVocabOf` と同じ動き → jobs を消すなら Flow.Cli への追加は 0 / (2) B 案は pub の `App.buildFrame` が view を受けるので「倍率だけ」は不可。前例は GpuShot の `App.Internal.Paint` 呼び。字（ttf）・2D の非 AA・2D の背景は Spec に要る。場面の World は `App.buildStart` / (3) `src/dev/` に E2e・Shots・Starts（Game.app に繋がり出荷される）を入れて skipDirs に `dev` を足すと lint が外れる → 推しは SceneRender・FlowVideo だけ `src/render/` に残す (c)（Go・forbid 0 件）/ (4) `getFingerprint` は get でなく、返すのは元の字 → `fingerprintTextOf` か Internal で pub 0。
- 見積もり: (c) を取れば 13〜17 h。spike (a) は 3〜4 h。

## 手直し 2（第 3 版）
- レビュー 2（79 点）の必須 4 つを反映: (1) Flow.Cli への追加 0（既存の main・writeVocabOf。jobs は消す）/ (2) B 案は「view は App.Internal.Paint（GpuShot の前例）・字と cfg 上書き 1 欄は Spec」へ。判定の決まり（全場面バイト一致→B・不一致は画素数→cfg 欄で消えれば B・消えなければ A・Spec は 1 つ）を 2 節へ。World は App.buildStart / (3) 置き場は (c): SceneRender・FlowVideo は src/render/ のまま、E2e・Shots・Starts は src 直下のまま。src/dev/ 案を取り下げ（出荷物が lint から外れる）。Go・forbid・rules 本文の直し 0 件 / (4) 指紋は pub を足さず Internal（RecFields.toolsOf）を読む。pub にするなら `App.fingerprintTextOf`。
- review1 の 6 番（tape の scene 欄）: TapeSpec の `scene` を Option で持ち、3D の「後がけ無し + View.hud」に使う。`VideoOut.tapeMain` は Unit（exit まで）。
- 問いは 11 本 → 人に聞くのは 4 本（Internal を呼んでよいか・置き場 (c)・常駐を消す・口の名前）。engine 拡張の相談事項は 3 つ（ShotOut/tapeMain の追加・Internal を呼ぶこと・shoot.go 申し送り）。
- 見積もり 13〜17 h。engine のコードは 1 行も直していない。

## 人の決め（12-07）
- 置き場の物差しは「ゲームのコードとして頻繁に変わるか」。E2e・Shots・Starts → src/dev/、SceneRender・FlowVideo → src/dev/render/。dev は lint から外さない。
- 親が go を読んだ: audio.go・view.go・forbid の skipDirs はフォルダ名で見るので src/dev/render でも効く。fontbake の DefaultDevDirs は前方一致なので "src/dev/render" を 1 つ足す（相談事項）。rules.flix 2 本の src/render/ 判定も直す。
- 問い 1（ShotOut が App.Internal を呼ぶ）・3（jobs と allowIn の 3 行を消す）・4（ShotOut・VideoOut.tapeMain の名前）は推しのとおりで良いと人が決めた。相談事項（公開 API の追加・fontbake の 1 行）も含めて実装へ進む。

## 段 0 結果（実装担当・12-07）: B 案で決定
- 2D・3D とも ShotOut（App から view・HUD・後がけ・静的な層を `App.buildFrame` + `Paint.staticPausedItems`・World は `App.buildStart`・指紋は RecFields.toolsOf#fingerprint）で CPU の絵が reference とバイト一致（2D は build/shots 全ファイル diff 空・GPU の SHA も一致。3D は main・title で一致を確認、残りは下）。
- Spec は `loadApp・scale・cfg`（ttf は project.json の fonts の default・地の色は project.json の clearColor）。ttf の字は "./" を落とす（drawhash に入るため）。
- 注意: 2D の project.json clearColor を theme bg と同じ小数（0.03137254901960784…）へ直した。丸め値 0.031373 だと PNG は同じでも tape の drawhash.txt が変わる（確認済み・直すと前と一致）。
- 3D は地の色が project の空色でも CPU の PNG は黒のままの時と同じ画素（cfg 上書きなし）。ただし PNG の cache 鍵が変わるので初回の render-all は 1 場面 90 秒ほどかかる（2 回目以降は速い）。
- ShotOut.fontPathOf は pub（VideoOut.tapeMain が使う）。api-digest に出る。
