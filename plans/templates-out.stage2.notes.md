# templates-out 段 2a（game-starter を「その場で組める 2D の骨組み」へ）引き継ぎ（2026-12-06）

枝: worktree-agent-a0606d9c446712b58（worktree .claude/worktrees/agent-a0606d9c446712b58）・コミット 5d8e4a4b1。push・main への merge はしていない。
（このメモは worktree の plans/ に置いた。main の plans/ は worktree からは書けないので、親が写す。）

## できた物
- 字（__NAME__・__TITLE__・__W__・__H__・__WW__・__WH__・assets/__NAME__.*）を無くし、本物の既定値（名前 mygame・題 My Game・480×300・窓 960×600）にした。
  assets は `assets/mygame.*`。World の寸法は `World.designWidth()`・`designHeight()`（Int32・1 行ずつ）から導く。SceneRender の frameW・frameH も World から導く（`__WW__` は無し）。
- scaffold（go/internal/scaffold）: `ApplyDefaults`（mygame→名前・My Game→題。名前が先）・`ApplyDimensions`（project.json の 4 行・project.schema.json の default 4 行・src/World.flix の 2 行だけ。窓は design の 2 倍）・
  `renameNameAssets` が `mygame.` と `__NAME__.` の両方を受ける。`ApplyTokens`・`Tokens` は古い版用に残した。W/H 未指定の案内（トークン式の既定）は消した。
  実テンプレートの大きさの行を規則が全部見つけるテストを足した。
- agentdocs の residueSet は `mygame.` と `__NAME__.` の両方。hooks/pkg.go・docshape・newgame・agentdocs の字の前提はコメントを「古い版」へ直しただけ（コードは残した）。
- 削った物: a（atelier の描き出し・task・Makefile の口・フォルダ）・b（Palette.flix・TestPalette・palette.json・prebuild・palette task・art/game.colorgate.json。colorgate は写しを読むので丸ごと外した）・
  c（src/sample・test/sample・SampleDoc・sample.kind.json・sample.schema.json・「見本の部分」の節。KeysDoc は src/KeysDoc.flix へ移して残し、keys.schema.json も残した。主人公の速さは World の定数）・
  d（PxShade の欄 7→3。rim・contact・dither。光の向きと粒は ThemeDoc.pxShade が固定）・e（How・What のコメントを削った）。f（GPU の render）・g（終了の確認の窓）は残した。
- 足した物: title 場面（`World.Screen.Title`・Enter かクリックで `World.begin`・View の字 2 つ・Starts の title（起動の既定）と play・Shots の title・e2e/title.flow・probe `screen`・scenes.json の行・project.json の shots）。
  場面は title・main・quit の 3 つ。
- Makefile: `TEMPLATE_DIRS` の filter-out を外した（game-starter が test ALL・render-all・template-rules の対象に入る）。WhyNot 3 つと new-game の説明を直した。bin/check-external.sh・determinism.sh・gl-capture.sh の WhyNot は「段 5・6 で入れる」へ。
- gates.json: game-starter 行を `test: true`・gates [lint:template-rules, render-all, new-game-check] に。門 `test-game-starter` を足した。lint:template-rules の about に game-starter を足した。
- engine/test/TestShaderExprRoundTrip.flix の読み先を `game-starter/assets/mygame.shader.json` へ（段 2-0 の別担当が assets の写しを進めているなら、食い違わないよう確認してほしい）。
- add-template の SKILL.md のトークン式の説明を直した。

## 門の結果（ロックの中で 1 本ずつ）
templates/game-starter で check・test（19 本）・render-all・lint-flixlint 緑 / make new-game-check 緑（2 回）/ make lint ONLY=template-rules・palette・forbid 緑 / make test-engine 緑（1731）/
go test: scaffold・agentdocs・hooks・docshape・newgame・dashboard・status・gates・根の package 緑、testselect は既知の TestEngineWorldSrcSkipsOtherLayers だけ赤（それ以外は緑）。
make render SHOT=title（GPU）は落ちない。コードだけの行数 584（上限 800）・src の wc -l 938。

## 計画とずれた点
1. **テーマの Doc に accentLight・accentDark を足した**（Palette の写しを外すと lint:palette が legend の意味色キー A・d を解けないため）。派生計算をやめ、Doc の値にした。8 ビットの hex に丸めたので絵の画素が 1/255 ずれる可能性がある（絵は 2b で作り直す。render-all の基準比べはしていない）。
2. gates.json の engine_full の `feeds` に game-starter を**足さなかった**。足すと engine を 1 行触っただけで new-game-check（70 秒）が選ばれ、testselect の TestNarrowGatesFollowOnlyTheirOwnFiles が落ちる。engine 側を直した時に game-starter の test を自動で選ぶかは 2b か 5 で決める。
3. testselect_test の 2 本（全パッケージの PKGS・フォントの PKGS）と agentdocs_test の tidepool の期待（2d-pixel が増える。古い game-starter の sprite.json の写しを持つため）を新しい形に直した。
4. 起動の既定を title にしたので、e2e/quit.flow は表紙から始まる（Esc の確認は表紙でも出る）。walk・tape は `start at` で遊びへ入る。
5. 作業の頭に make sync-engine-full が要った（main の engine_full.fpkg が古く VideoOut.writeTape が無かった）。

## 2b へ渡す物
- reference/（SHA256SUMS.txt が無い）・reference-check・gl-capture・determinism の台本（段 5）・web/WebMain.flix と project.json の web 欄・webgpu-v1 の title・web-load-check-2d・smoke-devtools・web-telemetry-check は触っていない。
- 画風 B（4 色のドット絵）はこれから。ThemeDoc は bg・accent・accentLight・accentDark・shade（rim・contact・dither）。PxShade の光の向きは左上で固定。
- check-external に game-starter を足す（行 26）・gates.json の game-starter の writes・agent-eval のお題の直し（pause-over-scene は終了の確認の窓を前提にしたまま）は残り。

## 2b-1（game-starter の絵を画風 B＝4 色のドット絵へ・2026-12-06）

- 色は 4 色（bg #081820・accentDark #346856・accent #88c070・accentLight #e0f8d0）。PxShade（rim・contact・dither）・halo・塵・アルファの幕は外した。ThemeDoc は 4 欄・Res は作るだけ（withTheme は絵を引数に取らない）。
- sprite.json は gen 台本（scratchpad）で作った 9 種（hero 3 コマ・影・丘 3・木 2・草・小石・花・手前の草）。legend は k=bg・d・a・A。空は shader.json を quantize 2 段にして 2 色だけ出す。
- World: SessionRec に facing・walking。歩きのコマは時刻で交互（World.heroFrame）。足は地面（groundTop+16）より下だけ歩く（minCenterY）。start at の y は 124 以上へ寄る → walk.flow・tape.flow・TestStarts の y を直した。
- 場面は title・main・walk・quit の 4 つ（Shots・project.json・scenes.json）。コードだけの行数 629。
- 門（ロックの中）: check・test(19)・render-all・new-game-check・lint template-rules・lint view,palette,ui すべて緑。reference は撮り直していない（reference/title.png は古い絵のまま・SHA256SUMS 無し）。
- 2b-2 へ: 絵の画素は変わったので reference-update は人の承認後。title.png（Studio のカード）の差し替えも。

## 2b-1 レビュー（90 点の目・2026-12-06・Opus・読むだけ）

対象: templates/game-starter（033bf2931）。src のコードだけ 629 行・test 19 本。

### 点数: 78 / 100

| 軸 | 点 | 一言 |
|---|---|---|
| 読む順（README・毎フレームの流れ） | 8 | 読む順の表は良い。古い行（PxShade・ふち光）が残り、「1 フレームの流れ」の 3 行が無い。Controls が ZOrder の後ろで、update の位置が分かりにくい |
| 状態の置き場 | 9 | Screen の payload・SessionOf の非公開 enum・Res の分け方は手本どおり。sprite・shader の path だけ World にいる |
| データは Doc・振る舞いはコード | 6 | heroSpeed・表紙の題・案内・終了の確認の文言（プレイヤーに見える字）がコード。歩きのコマの速さ（Sway.wave の 25.0）もコード |
| 名前 | 7.5 | ThemeDoc.load・KeysDoc.load は既定へ落ちるのに load（error-handling の決まりでは loadOr）。resolver は名詞。In#titling。Controls.step と World.step が同じ名前 |
| 重複・歪み | 7 | 同じ形の reloadX が 4 つ・FlowVideo で Res.build を 2 回（アトラスを 2 回作る）・sin でコマを選ぶ式が 4 か所・E2e.roles が keys の既定の写し |
| engine にある物を自前で | 6 | PxSpriteDoc の clips（clipFrameAt）・PxSprite の anchor・Vec2.clamp・Render.outline を使っていない |
| テスト | 8 | ルールと進行は揃っている。JSON とコードの橋渡しが 3 つ足りない（下） |
| コメント | 7 | 古い記述（塵・Main の withSpriteAtlases・PxShade）。Game.app の鎖や Shots.sceneOf の行末に What の `//` |
| 二乗のループ | 10 | 無い（scatter は 30×2・草 30・tapAt はクリックの時だけ） |
| エラー処理 | 8 | DocSpec.loadOr・DocJson.loadOr に乗っている。KeysDoc.keysOr は欄ごとに既定へ落ちても黙る |

親の見立てへの意見: heroSpeed は Doc へ（賛成）。spriteScale・groundTop はコードで良い（賛成。絵と結び付く）。ただし groundTop から出る 16.0・12.0・28.0・40.0・草 30 本×16px は絵の大きさ（PxSprite.sizeOf）と World.width から出すべき。丘と木の並び（farLand）は doc-design の表の「演出の振り付け」なのでコードのままで良い。

### 必須（90 点に要る）

1. assets/mygame.sprite.json・src/World.flix `World.heroFrame`・src/View.flix `View.ground`・`View.scatter`・`View.foreground` — sin の符号でコマを選ぶのをやめ、sprite.json に clips（hero: idle・walk（walk1,walk2・fps・PingPong/Forward）、grass・flower・tuft: sway）を書いて `PxSpriteDoc.clipFrameAt(doc, sprite, clip, t + 位相)` で引く。PxSpriteDoc.Loop の doc がまさにこの書き方を止めている。rpg-starter の rpg.ui.sprite.json に手本あり。画素の差が出たら止めて報告。
2. src/World.flix `World.heroSpeed` ＋ src/View.flix `View.titleText`・`hintText`・`quitPromptText` — 新しい DocSpec の Doc 1 枚（例 `GameDoc`・assets/mygame.game.json。DocField.group で tuning と text に分ける）へ出す。Res に欄・with* と Controls.docTable に 1 行・DocSchemas.files に 1 行・project.json editor.resources に 1 行。World.step は速さを引数か Res から受ける。FlowVideo の `View.titleText()` も Doc から。
3. src/ThemeDoc.flix `ThemeDoc.defaultRec` — `Color.hex("#081820")` などで JSON と同じ字にし（Option は getWithDefault で）、欄の並びを spec（bg・accentDark・accent・accentLight）と Rec と JSON でそろえる。
4. src/ThemeDoc.flix `ThemeDoc.load`・src/KeysDoc.flix `KeysDoc.load` — 既定へ落ちる口なので `loadOr` へ改名（docs/error-handling.md の表）。
5. src/World.flix `World.spritePath`・`World.shaderPath` — Doc の置き場（Res か、ThemeDoc.path・KeysDoc.path と同じく Doc 側の mod）へ移す。World は遊びの状態と規則だけ。
6. src/World.flix `World.place` — 自前の Num.clamp 2 本を `Vec2.clamp(p, min, max)` へ。
7. 主役の差し替えやすさ: src/World.flix `World.heroBox`・src/View.flix `View.heroAt` — スプライト名 "hero" を 1 か所（例 `World.heroSprite()`）に。影は主役の幅を前提に `- cell` でずらしているので、影自身の `PxSprite.sizeOf` で足元の中央に置く。差し替えで変わるのが sprite.json の 1 項目だけになるようにする（1 の clips と合わせて、コマ名 "idle" の比較も View から消える）。
8. src/View.flix `View.ground` — `List.range(0, 30)` と 16.0 を `World.width()` と grass の `PxSprite.sizeOf` から出す（designWidth を変えると右に隙間が出る）。`World.minCenterY` の 16.0 も草の縁の高さから。
9. src/View.flix `View.title`・`View.quitPrompt` — 2 枚重ねの RawDraw.box（縁＋中）を 1 枚の box ＋ `Render.outline(color, width, item)` へ。画素の差が出たら止めて報告（出るなら今のままで WhyNot を 1 行）。
10. 古いコメントと README: README の「ふち光・影は読み込み時に PxShade が乗せます」・`World.step` の doc の「塵」・`ZOrder.Layer.Scene` の「塵」・`Shots.renderTime` の「塵の位置」・`Res.atlasName` の「Main の withSpriteAtlases」（今は Game.app）。
11. テストに橋渡しを 2 本足す（今の 19 本は消さない）: (a) sprite.json の legend の値がどれも ThemeDoc で解ける（マゼンタに落ちない）— JSON とコードの橋。下の engine 枠 E3 が入れば要らない。(b) 2 の後、主人公が 1 秒で Doc の heroSpeed だけ進む（期待値を Doc から）。

### 望ましい

1. README — 「1 フレームの流れ」を 3 行（入力 → Controls.step → World.step（純粋）→ View.frame → SortingLayer.compose）。読む順を Game → World → Controls → Res → View → ZOrder へ。
2. src/Controls.flix `Controls.step` — `Controls.update` へ（App の欄の名前と同じ・World.step との取り違えを防ぐ）。
3. src/Controls.flix `reloadKeys`・`reloadTheme`・`reloadSprites`・`reloadShader` — docTable の中のラムダへ畳む（約 -8 行）。
4. src/render/FlowVideo.flix `FlowVideo.playJob` — `Res.build(docs)` を 1 回にして使い回す（今はアトラスを 2 回作る）。
5. src/E2e.flix `E2e.roles` — 移動の 4 行を `KeysDoc.defaults()` の各列の先頭から作る（keys の既定と手で合わせている）。
6. src/ThemeDoc.flix `ThemeDoc.resolver` — engine 枠 E3 が入るまでは名前を `colorOf` に（動詞の決まり）。
7. src/View.flix `View.In#titling` → `onTitle`、`View.put` → `drawSprite`、`Res.bakedOf` → `bakeAtlas`。
8. src/KeysDoc.flix `KeysDoc.Rec#version` — 読むだけで使っていない欄を外す。`keysOr` は欄を既定へ落とした時に `Log.fellBack` で 1 行（E2 が入れば DocSpec が言う）。
9. src/View.flix `View.frameBorder` — 静的な層は「Poly と飾りの無い箱」が対象なので RawDraw.box ＋ at で書けるはず。polygon にする理由があるなら WhyNot を 1 行。
10. src/View.flix `View.quitPrompt` — 窓の中のどこを押しても「はい」になる。はい・いいえの 2 つの当たりに分ける（TestRules の窓の 2 本は当たりの位置だけ合わせ直す。消さない）。
11. src/Game.flix `Game.app` の鎖の `//`・`Shots.sceneOf` の行末・`ZOrder.Layer` の case の行末・`Res.Res` の欄の `//` — What なので消すか WhyNot へ（初学者向けの説明は /// か README へ）。
12. 立ちの 1 セルの上下（View.heroAt の bob）も hero の idle clip（2 コマ・PingPong）にすると View から sin が消える。画素の差が出たら止める。
13. テスト: player.keys.json を読んだ値が `KeysDoc.defaults()` と同じ（README とファイルの note が「同じ」と言っている）。

### engine を直す必要がある物（人へ相談）

- E1. assets/sprite.schema.json（game・rpg・tidepool の 3 つとも）に clips が無い — PxSpriteDoc は clips を読むのに Studio で編めない。schema の元（engine 側）に clips を足す。必須 1 の前提。
- E2. KeysDoc を DocSpec へ移すには `DocField.keyList`（schema に widget "key" と Key の enum を出す）が要る。textList では Studio の「押して割り当て」が消える。**判断: 移すべき**（キー割り当てはどのゲームにもある・手書きの keys.schema.json 400 行と KeysDoc の手書きの橋渡しが消える）。ただし engine の拡張なので相談の後。それまでは今のままで良い。
- E3. legend の意味色キー → Doc の色の欄を spec から引く口（例 `DocSpec.colorOf(spec, rec, key)`。hex 欄の key で引き、無ければ None）。ThemeDoc.resolver の String の match と、legend と Doc の食い違いを型で止められないのが消える。

### engine へ寄せる候補（汎用の計算・仕組み）

| ゲームの Mod.名前 | engine に既にある似た物 | 寄せる先 | pub |
|---|---|---|---|
| World.heroFrame・View.ground/scatter/foreground のコマ選び | `PxSpriteDoc.clipFrameAt`・`PxSpriteDoc.Clip`（**既にある → 必須 1**） | — | 増えない |
| World.place（箱を画面内に収める） | `Vec2.clamp`（**既にある → 必須 6**）。箱ごと収める形は無い（Rect2 は grow がスカラーだけ） | engine（core の Rect2 に `clampCenterInside(bounds, size, p)`） | +1 |
| View.standing・View.heroAt の左上の計算（足を地面に置く） | `PxSprite` の anchor（sprite.json の anchor）・`PxSprite.anchorOffsetOf`・`drawQuadTopLeft`（**既にある**。anchor を足元のセルにすれば standing の高さ引きが消える → 必須 7 と一緒に） | — | 増えない |
| View.snap（座標をドットの升目へ） | `Render.snapped`（Poly と MultiMesh だけ・Sprite は何もせず通す） | engine_world（Render.snapped を Sprite にも効かせるか、PxSprite.drawQuad が scale の升目に置く） | 増えない（既存を広げる） |
| View.title の点滅（Sway.wave > -0.7） | `Sway.wave` だけ（点滅は無い） | engine_world（`Sway.blink(time, period, onRatio)`） | +1 |
| 揺れ（草・花・手前の草） | `Sway.wave`・`Fx.derive`（既に使っている） | — | — |
| Res.bakedOf（アトラスの画素から鍵を作る） | `PxSpriteAtlas.bake` は鍵を返さない。`Texture3d.contentHash` は 3D だけ | engine_world（`PxSpriteAtlas.keyOf(name, baked)`） | +1 |
| ThemeDoc.resolver（legend キー → 色） | 無い（E3） | engine_world（DocSpec） | +1 |
| KeysDoc（キー列の Doc） | `InputMap.keysOf`・`DocField.textList`（widget が無い） | engine_world（E2 `DocField.keyList`） | +1 |
| Controls.axisOf（キーの列 → -1/0/+1） | `App.axis`（キー 1 つずつ） | engine_world（`App.axisOfAny(negative = List[Key], positive = List[Key], frame)` か App.axis を列に広げる） | +1 か 0 |
| View.frameBorder（画面の四辺の枠） | `Render.outline`（box の縁） | engine_world（RawDraw に枠の口） | +1・優先は低い |
| SceneRender.oneJob/shotsWith/shoot・FlowVideo.sceneOf（描き出しの道・GPU から CPU への落ち・静的な層を足し直す） | `GpuShot.renderShots`・`Render.softSceneOf`・`Resources.shotsOf`。6 つのテンプレートが同じ骨を持つ | engine_tools（Shots から jobs を作る口。静的な層は描き出しの道が App から自分で足す） | +1〜2（静的な層の方は増えない） |
| E2e.play/vocab/jobs（flow の入口） | `Flow.Cli.mainOf`・`vocabMainOf` | engine_world（`Flow.Cli.jobsOf(app)`） | +1 |
| Starts.coordOf（START の引数を数に） | 無い | engine_world（Resources の Start の引数の口） | +1・優先は低い |
| ディザの模様 | コードには無い（sprite.json に手で打った市松・空は shader.json の quantize で engine 側） | — | — |
| 終了の確認（World.Quit・askQuit・answerQuit） | `App.withCloseRequest`・`App.quitWhen` | 寄せない（ゲーム側に置くと決まっている） | — |

### 行数の見込み

必須を全部入れて約 +40（新しい Doc の mod 約 25・Res/Controls/DocSchemas の配線 約 8・clips で View/World は ±0・Vec2.clamp と reload の畳み込みで -10）→ 約 670。望ましいまで入れても 700 前後。800 以内に収まる。

### この調べの作り方
refactor で引いた回数: 約 85 回（outline 約 30・show 13（1 回に複数の名前）・search 約 40。全部 --cached・鍵は取っていない）。
.flix に grep を使った所: 1 回（engine_world の終了の確認の口を探そうと `grep -rn ... --include=*.flix` を打ったが zsh の glob で走らず、結果は使っていない。refactor search confirm で引き直した）。

## 2b-2a（flix くん・必須 11 件）

- 主役: flix くん 18×24 マス（帽子 A・体 a と右下の影 d・輪郭 k・目 A）。idle（まばたき入り）・walk（接地 a/b と通過の往復）。anchor は足元の中央。体を accent にしたのは、accentDark の体が地面と同じ色で沈んだため（親の指摘）。
- 必須 1 済（hero idle/walk・grass/flower/tuft sway を clips で。clipFrameAt）。2 済（GameDoc・game.json・schema・Res・docTable・project.json・DocSchemas）。3 済（Color.hex・欄の並び）。4 済（loadOr）。5 済（Res.spritePath/shaderPath）。6 済（Vec2.clamp）。7 済（World.heroSprite・anchor 足元・影は中心 anchor）。8 済（World.grassSize から草の数・縁・足の下限）。10 済（古いコメントと README）。11 済（TestGame に legend の橋・TestHero に heroSpeed の橋。テストは 21 本）。
- 必須 9 は見送り: Render.outline にすると表紙で約 9,000 画素・確認の窓で約 8,000 画素変わる。今のままで WhyNot を 1 行。
- 望ましいも一部: Controls.update・reload の畳み込み・bakeAtlas・onTitle・drawSprite・colorOf・frameBorder を box に・README の流れ。残り（quit の 2 当たり・KeysDoc#version・FlowVideo 以外の What コメント）は未。
- コードのみ 647 行。

## engine A・B
- 口: `DocField.keyList(key, get: r -> List[GameEngine.Key], set)`・`DocSpec.colorOf(spec, rec, key): Option[Color]`（hex の欄だけ・無い名前と hex でない欄は None）。下回りは DocField.Internal（Access.Keys・Meta.widget・keysMeta・notesAt）。
- 知らないキー名は 1 個だけ落とし、その 1 行は DocSpec.read の lines で返す（Log へ直に出すとテスターが stderr で落とす）。全部落ちる・空配列は seed へ 1 行。schema は widget "key"＋ GameEngine.allKeys 全部の enum（手書きの 52 個より増える）。
- 消えた手書き: keys.schema.json の手書き（生成物へ）・KeysDoc.fromRoot/keysOr/version・TestDocs の keys の橋渡し 2 本・ThemeDoc.colorOf の String の match。
- テスト: engine は TestDocSpec に 10 本増。game-starter は 21 → 19 本（橋渡し 2 本を engine 側へ）。コードのみ 647 → 631 行。
- 絵: 画素の変化は無い想定（render-all の結果は親の確認待ち）。

## 2b-2（門を game-starter へ向ける）

- 行 9: `web-load-check-2d` は rpg と game-starter の 2 本を流す。testdata/web-size.tsv に game-starter 795,589 の行（rpg の行は残す）。
- 行 10: Makefile に `webgpu-v1-check-web-game-starter`・`smoke-devtools-game-starter`・`web-telemetry-check-game-starter` を足した（元の口は変数 WEBGPU_V1_GAME・WEB_TELEMETRY_GAME で的を替えるだけ・rpg の分は残す）。gates.json に同名の門・RELEASE_GATES に 3 本・game-starter の unit の gates に 2 本。run_batch_test の組の期待を足した。
- game-starter に web/WebMain.flix と project.json の web 欄（keysDoc・dpad）を足した。
- 行 15: exportweb_touch_test の 2 本（web が解ける・keys.schema.json の綴りが WebLayer と同じ）に game-starter を足した。
- bin/check-external.sh の既定の的に game-starter を足した。
- 字体: 書き出しの font-bake が「字の漏れ 94 字」で止まった（Xolonium は日本語の字を持たず、scenes.json・Doc のラベル・テストの文言が日本語）。assets を Xolonium から PixelMplus10-Regular.ttf（rpg と同じ 1.1 MB・fontSize 10）へ替え、SceneRender.ttf も合わせた。4 色のドット絵に合う。M+ のライセンス表記は rpg 側と同じ扱い（写し先に置く件は計画の行 14・34）。
- reference: title.png と ITEMS.tsv・SHA256SUMS.txt を撮り直した（字体が替わり、表紙は全画素が変わった）。game-starter の reference-update だけ打った。
- engine_full の feeds に game-starter は足さない: 足すと engine を 1 行触っただけで new-game-check が選ばれ、testselect の TestNarrowGatesFollowOnlyTheirOwnFiles が落ちる。
- testselect の TestEngineWorldSrcSkipsOtherLayers（tape-check が余分に選ばれる）は、HEAD の素の木でも落ちる。この段の変更とは関係ない。
- check-external: game-starter は基準から増えたエラー 0。落ちたのは外のゲーム（night_apartment・internet_dungeon・fps3d_lab・Studio の server）の 50 件で、この段の変更とは別（基準の作り直しの話）。
