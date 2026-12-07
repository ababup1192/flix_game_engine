# scope-guide 引き継ぎメモ

## 段 1（読む・計画）済み
- 読んだ: doclookup/guide.go・index.go・route.go の頭・agentdocs.go・agenteval の gameTopics・layers.json（roles・rules・frozen.unusedPub 299・publicApi 11）・layer-inventory §6・pub-review-merge #14。
- 数は plans/scope-guide.md §7。digest を path→scope の下書きで数えた（python は scratchpad に残さず都度）。engine_world の頭の取りこぼしが 24 Mod・264 本ある。
- 気づき: 全体の減りは 37% 止まり。sprite の混ざりは scope でなく legacy の沈めで効く。refactor の索引は src/engine/… の根で持つ（digest は engine/src/…）。次: レビュー役の採点 → 人へ相談。

## 段 2（人の追加指示の反映）済み
- scope と出どころ（origin）の 2 欄に分けた。novel は scope にしない（早見表・topics・お題は今のまま）。story の役は novel でなく Timeline 等=audio-time・Yarn=常に開く側に直した（数を 182→77 に訂正）。プラグインの計画・文書は repo に無い。
- 足場は +0.25 日（合計 2.75 日）。次: レビュー役の採点 → 人へ相談。

## 段 3（talk はプラグイン・novel と rpg は子）済み
- §10 を足した: requires（推移・循環検査）・向き（子→親のみ・layers edges と同じ数え方）・Mod の振り分け表・節の振り分け。engine→plugin の逆向きは Flow→Yarn.escape の 1 件だけ（移す前に外す）。novel・rpg 専用の engine Mod は無い（templates の中）。templates は索引外。
- 合計 2.85 日。次: レビュー役の採点 → 人へ相談。

- 人の決定（12-07）: 問い 1〜3 すべて推しどおり（① Mod 単位・置き場から決め、出どころの欄を足場として今回入れる ② 2d-pixel→px・test-flow→check・topics all は絞らない・RichText は talk へ ③ 古い口は沈めて印だけ、隠すのは外の使い手 0 の後）。レビューが 80 点以上なら実装へ。

## 第 1 レビュー済み（opus）: 70 点。必ず直す: topics=all で効き目 0（テンプレ既定・測りも）・常に開く scope の表・path 規則の誤り（render2d の InputEvent 等・scene3d の Hit）・go の測りを go/no-go の門に・§2.4 と §10.2 の検査をそろえる。詳細は plans/scope-guide.review1.md

## 第 3 版（レビュー 1 反映）済み
- scope を 3d・2d-pixel・web・tools＋常に開く core に減らし名前を topics にそろえた。置き場の誤りを decl.tsv で数えた: scene3d の Hit・Vec3・Mat4・Quat（56 宣言）と engine_world の 14 Mod（224 宣言）が混ざり、例外は 25〜35 本。go の測りを S0 直後の門に・足場の検査を plannedOrigin の凍結に 1 つへ。合計 3.25 日（門で止まれば 1.25 日）。
- 問いは 2 つ: テンプレの topics が all で効き目 0（推し: テンプレを具体に）・UiDialog の行き先（推し: templates を数えてから）。

## 人の決定（12-07・第 3 版の問い 2 つ）
- テンプレの topics を具体にする: game-starter 2D は `["2d-pixel"]`、3D は `["3d"]`（案 a。all は絞らないの決定はそのまま）。
- UiDialog・UiTypewriter を talk へ出すかは、先に templates での使い手を数えてから決める（推しのとおり）。

## 第 2 レビュー済み（opus）: 81 点。第 1 の必ず直す 5 点は直った（置き場の数は索引で一致・Physics の名と Water3d の数だけずれ）。
- 実装前に書き足す: topics は agentdocs.Choose を使う（Detect の分岐と合わせる）・topics→scope の 4 行（3d-perf→3d・web-publish→web）・測りの前後は topics を変えた同じコピーで guide だけ変える・門の 20 問を先に固定。詳細は plans/scope-guide.review2.md
- 第 2 レビューは人の決定（topics を具体に・UiDialog は数えてから）を前提に採点し直した: 81 点のまま。足す事: smooth の人は make new-game TOPICS=2d-smooth と S4 に書く・テンプレの topics 変更は S4（sync-agents と 32 KiB の門が動く）・UiDialog は数え終わるまで plannedOrigin に入れない。

## S0 の段（担当: worktree agent-afeb39f928a623ec5）
- 計画へ足した: topics は agentdocs.Choose・topics→scope 表（3d-perf→3d・web-publish→web・2d-smooth/novel→無し）・測りの前後は同じ作業場・門の 20 問を §5.1 に凍結・止まった時の見積もり 約 1.75 日に統一・宣言単位の例外は Render だけ・UiDialog は数えるまで plannedOrigin に入れない。
- UiDialog・UiTypewriter の使い手: game-starter 2D・3D とも 0 件。使うのは rpg-starter 6 ファイル・sound-novel-starter 2・retro3d-horror-starter 2（触らない）。templates の refactor 索引はゲームの src だけで engine の宣言（UiDialog.Dialog など）が引けず usages が落ちたので、テンプレのフォルダを grep で数えた。
- Studio の NewGame は凍結中で前の並びのまま産むので、Studio から産んだゲームは topics が all のままになりうる。
- S0 実装: go/internal/scopes/（scopes.go=型・振り分け・開く scope・プラグイン宣言の検査／check.go=digest 読み・Cover・plannedOrigin の凍結／draft.go）・go/cmd_scope.go（`scope draft|check`）・bin/lint-rules/scopes.json（下書き）。`scope check` は Mod 283・規則 4・例外 16・legacy 10 で OK、plannedOrigin(talk) の参照は凍結 1 件（Flow→Yarn.escape）と一致。plannedOrigin に RichText は入れていない（UiDialog が使うので、UiDialog の行き先が決まるまで数が変わる）。shader は 2d-smooth の ShaderDoc も使うので core のまま（計画の 3d から外した）。3d の宣言数は 523（計画の約 780 より少ない）。engine_world の 14 Mod の混ざりは実物の説明を読むと大半が 2D（Light・Material・Shadow・Mirror・Daylight・Terrain・CameraRig・Viewport・Persp・Depth・WallFaces・Scatter）で core のまま、3d へ出す例外は CharacterBody3d・Collider3d・RigidBody3d・PhysicsWorld3d・PhysicsMaterial・Scene3dCheck・Water3d と Render の 5 宣言。
- 門の測り（go/internal/doclookup/scope_measure_test.go・FGE_SCOPE_MEASURE=<ファイル> で流す・20 問は plans §5.1 で凍結）。数字は上位 8 件・20 行の枠を真似た物。
  - `--kind api`（絞りの本来の使い方）: 上位 8 件に範囲外が入った問い 9/20（条件 6 以上は満たす）。ただし tools を閉じた時だけで、**tools を常に開くと 4/20**（範囲外の大半は tools の SoftRaster 系・HeadlessRender）。行の合計 前 327・絞り 345（+1 行の範囲外の件数が付く分増える）・Mod まとめ 167（51%・半分に 4 行届かず）・全部 185。
  - 全種類（既定の guide）: 範囲外が入った問い 1/20。行 前 193・絞り 212・まとめ 179・全部 198。早見表の行・doc が上位を占め、api の絞りはほとんど見えない。
  - 期待の順位: 絞り（tools 閉）は下がった問い 1 本（#11 headless gif: HeadlessRender が 5 位→圏外。P のゲームは tools を開かないので、tools の scope は引きたい口を隠す）。tools を開けば下がった問い 0 本。Mod まとめは上がった 7・下がった 0（#2 圏外→7・#5 圏外→4・#8 圏外→1・#13 2→1・#18 圏外→2 ほか）。legacy の沈めは 20 問で順位が動かなかった（沈めた口が当たりに出る問いが無い）。
  - 期待の語は全種類では 20 問中 19 問が前から圏外（日本語の語の組が長く当たり数百件）。順位の条件は api で見るのが実質。
- **判定**: 計画の条件（範囲外 6 問以上 かつ 順位が下がった問い 0 本、または Mod まとめで行が半分以下）を厳密に見ると、scope の絞りは **no-go**（tools を閉じると 9/20 だが順位が 1 本下がる・tools を開くと 4/20 で 6 に届かない・全種類では 1/20）。Mod まとめは api で 51% と半分に近く、順位は 7 本上がり 0 本も下がらないので **go**。legacy の沈めは害が無く費用が小さいので計画どおり入れる。→ S1 以降の scope の絞り（表の確定・--scope・範囲外の 1 行）は止め、**Mod まとめ＋legacy の沈めだけを入れる（約 1.75 日）**を推す。scope の表・origin・plannedOrigin の足場（S0）は残す（プラグイン用）。人の判断: 絞りを止めるか、tools を常に開き 3d・2d-pixel だけを絞る案（4/20）で続けるか。
- go の変更はすべて worktree のブランチ（main へ取り込まない）。

## 人の決定（12-07・門の後）
- scope の絞り（S1 以降の表の確定・`--scope`・範囲外の 1 行）は止める。Mod ごとのまとめと legacy の沈めだけを入れる（約 1.75 日）。S0 の足場（go/internal/scopes）はプラグインの宣言の検査用に残す。
- テンプレの topics を具体にする件は、絞りを止めたので今回は行わない（AGENTS.md の節の絞りとして別に要るなら改めて相談）。
