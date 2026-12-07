## plans/engine-skeleton-recipes.md（第 0 版）のレビュー 1 回目

**点数: 62 / 100**

方向は良いと思います。「出発点を小さくし、読み回す種を配る束から外す」は 2 回戦で何が起きたかの分析に合っています。ただ、次の 4 つが大きく欠けています。
- 段 0 で使う道具の選び方が誤っている。
- 門の役の表に漏れが多い。
- 「骨組みを書き換えずに差し込む」は、今の App の作りでは成り立たない。
- 「配る束から外す」と「リポジトリから外す」が 1 つに束ねられている。

---

### 必須の直し

**1. 段 0 は agent-eval では流せない**
- `mk/game.mk:383-392` によると、agent-eval は「claude -p を 1 お題 1 本（**読むだけの道具で**）」走らせ、どの道具を選んだかを採点するだけです。3D の場所を作らせることはできず、トークンも出来も測れません。
- 使えるのは次のどちらかです。
  - engine_compare の流れ（`~/Documents/flix_ge_workspace/engine_compare/README.md`）。デスクトップの新しいセッションに brief を貼り、`session_report.py` と transcript-audit で数え、checklist は作った担当とは別の者が付ける。
  - 書ける道具を持たせた agent-eval の新しい型（Go の道具を足す仕事になる）。
- 用意の見積もり「2〜3 時間」も、この分を入れて出し直してください。

**2. §3.2 の表と §1.2 の漏れ（外すと壊れる・見る範囲が減る物）**

壊れる物:
- (a) `engine/test/TestShaderExprRoundTrip.flix:72-74` が tidepool の rock・water・caustics の shader.json を読んでいます。engine のパッケージのテストなので、`make test-engine` が落ちます。表には「shader.json のブラウザ版の大きさ」しかありません。
- (b) 字体は retro3d だけではありません。
  - `render_gl/test/TestFontAtlasBake.flix:9` と `engine_tools/test/TestHeadlessRenderFull.flix:12` は **rpg-starter の PixelMplus10** を読む。
  - `bench/hd2d_town` も rpg の ttf を読む（gates.json:100 の reads）。
  - gates.json:87・89 の `reads`（templates/ の .ttf・.shader.json）も書き直しが要ります。
- (c) `go/exportweb_touch_test.go:145,178` が rpg・sound-novel の project.json と keys.schema.json を読んでいます（gates.json:128）。
- (d) `go/internal/agentdocs/agentdocs_test.go:43-66` が、テンプレートごとの topics を名前で決め打ちしています。

見る範囲が減る物:
- (e) `bin/gl-capture.sh:40-49` の default_scenes は 9 場面のうち 8 場面が rpg・sound-novel・tidepool です。基準のファイルも撮り直しが要ります（`bench/baseline/0.96.0/gl-capture-*.sha256`・`0.99.0/...webgpu...`）。表の「決定性・gl-capture（2D）→ bench/crowd2d」は 1 行で済む量ではありません。
- (f) `make baseline-check SHOTS_CHECK=1`（Makefile:699）は rpg・sound-novel・tidepool の render-all を流し、`bench/baseline/*/reference-gallery.sha256` と比べます。`bin/baseline-check.sh:156` はテンプレートへ cd するので、外すと落ちます。
- (g) web-load-check は大きさだけを見ているのではありません（Makefile:484-541）。次も retro3d の重さを前提にしています。
  - 遊べるまでの予算（`web-budget-check.sh`）
  - 押す前・すぐ押す・tapfirst の 3 頁と、起動の glb の上限越え（`web-startup-check.sh`）
  - preloadahead の画素一致
  - 骨つき glb・背景の読み込み・decode budget を通ること

  部品 3 つの写しではここまで届きません。TeaVM は届かない engine のコードを wasm から落とすので、**3% の大きさの門が見る engine のコード自体が減ります**。
- (h) `TestShaderVariants` と `web/shader-variants.json`（hd2d・retro3d の 2 本だけが持つ）の、シェーダーの記録の漏れの検査がどこにも移っていません。
- (i) `lint:template-rules`（gates.json:48）は、外すと対象が 0 本になります。game-starter は産む前の字を持つので対象外です。
- (j) hd2d の役が表にありません。billboard の影の板（`render_gl/src/Render3d/WebGpuShadowBoards.flix` の WhyNot が hd2d を前提にしている）と、render-all の HD-2D 4 枚です。

文書・お題・Studio:
- (k) `agents-pack/guide/novel.md` の 15 行が「手本 sound-novel-starter」を指しています。`guide/web.md:9` は「rpg-starter の WebMain.flix が写経元」と書いていますが、**game-starter には web/ がありません**（`ls templates/*/web` で 4 本のみ）。`AGENTS.core.md:75` も tidepool を手本にしています。名前を直すだけでなく、中身の行き先が要ります。
- (l) `testdata/agent-eval/workspace.json:7`（「rpg-starter から作って」）と `engine-repo.json:157,311`、`agents-pack/agent-eval/engine.json:287` のお題を差し替えてください。
- (m) `go/internal/checkrefs/checkrefs.go:567` の Genesis の両方向の対照は、Studio の中で配る束を組むと落ちます（Studio の Genesis.flix は 6 本全部を指している）。凍結中でも、§7 に「解凍時に Genesis を直す」と一行書いてください。
- (n) 配る docs（novel.md・web-export.md・live-device.md など。stage-engine.json:140-205）がテンプレートを指しています。check-refs の「配る文書が指す先」に掛かるかを確かめてください。

**3. 「門を game-starter に移す」はそのままでは成り立たない**
- game-starter の src には `__WW__` などの埋める前の字が残っていて、その場では組めません（`bin/gl-capture.sh:32`・`bin/determinism.sh:19` の WhyNot）。web/ もありません。
- 「`recipe check` が作る写し」は build/ の生成物なので、gates.json の packages に名前を持てません。test-select が web-load-check などへ振り分けられなくなります。
- 移し先は **コミットした bench のパッケージ**（例: `bench/world3d_full`。骨組み＋全部の部品を差した物。`recipe check` が生成と一致するかを見る）にしてください。2D も bench か、産んだ写しをコミットした物にします。
- 骨組み自体も、その場で組める形（埋める字を持たない）にすることを決めとして書いてください。

**4. 継ぎ目が 3 つでは足りず、「骨組みを書き換えない」と矛盾する**
- App の with* は**束ねずに差し替えます**（`App.withHudView`・`App.withAudio` の本文は、欄を 1 つ置き換えるだけ）。部品が自分で `App -> App` を掛ける Bevy の Plugin の形は、engine を拡張しないと作れません。
- retro3d の `Game.app` を見ると、部品が触りうる口は少なくとも次の数だけあります: Res.Docs と build・World の型・step・View.frame・hud・preload3d・audio・sustained・mixer・starts・shots・flow の表と fingerprint・DocSchemas.files・docTable・project.json（音・字体）・keys.schema・places。
- 印の間に 1 行入れるやり方は、骨組みのファイルを書き換えることそのものです。
- 勧め: 骨組みは `Recipes.draws`・`Recipes.step`・`Recipes.docFiles` などの集約を **1 つの生成ファイル `src/Recipes.flix`** から呼ぶだけにし、その中身は `project.json` の `"recipes": [...]` から `bin/fge recipe add` が作り直す。こうすれば骨組みのファイルは不変で、JSON に寄せる方針とも合います。
- 部品が持つ状態の置き場（World の 1 欄に、生成した record を入れる）を決めてください。最初の 3 つ（水・扉・空）は状態をほぼ持たないので、この問題が見えないままです。
- 部品の mod の名前空間（`Recipe.Water.*` のように）を決め、ゲームの mod とぶつからないようにしてください。

**5. `fge new --topics 3d` は今テンプレートを選ばない**
- `--topics` は AGENTS.md の分野を決めるだけです（`go/internal/newgame/newgame.go:104`）。既定は `scaffold.DefaultTemplate = "game-starter"`（scaffold.go:27）です。
- 選ぶようにすると、1 つの旗が 2 つの意味を持ちます。`--template` を案内するか、既定の選び方を別の口として設計してください。
- 外した名前（`--template rpg-starter`）を指定された時の誤りの文（どこへ移したか）も段に入れてください。

**6. 段 4 の済んだ印が足りない・強すぎる**
- 「git grep で 0」から除く物を migrations だけにすると、`plans/`・`bench/*/RESULTS.md`・`bench/baseline/` の過去の記録まで書き換えることになります。除く範囲を列挙してください。
- 外して壊れるのは release だけの門（determinism・gl-capture-check・webgpu-v1-check-web・smoke-devtools・web-load-check-2d）なので、`SUITE=affected` では拾えません。これらを 1 回ずつ流すことを印に入れてください。
- 「覆う範囲の一覧が減っていない」には測る道具がありません（test-select は振り分けで、範囲は測らない）。具体的にしてください。案:
  - wasm にある engine の関数名の集合を、前と後で比べる（web-shader-tree-check と同じ読み方）。
  - 各門のゲームが使う engine の pub の集合を、`refactor usages` で比べる。

**7. 段 0 の比べ方が公平でない（項目 3 の詳細）**
- お題に「水」があり、部品にも水があります。A の部品がお題の一部をそのまま解くので、A に有利です。お題を 2 つ用意してください（部品で覆う物・覆わない物）。B の docs/recipes にも、同じ中身を同じ量だけ入れてください。
- 腕が 2 本では、効き目が骨組みから来たのか部品から来たのか分かりません。「今のまま（テンプレートあり）」の対照も同じ条件で流さないと、1・2 回戦との差が文書や版の差と混ざります。勧め: 3 本（今のまま／骨組み＋部品／テクニック集）、できれば骨組みだけの 4 本目も。
- 両方の腕で、配る束の templates/ と作業場の night_school などが見えないようにしてください。今は `~/.flix_ge/engines/<版>/templates/` を読めてしまいます。
- 1 回戦と 2 回戦で 2.4 倍揺れた数を各 2 回で比べるなら、**決め方を先に書く**必要があります。例: @22 分の入力の中央値が 0.7 倍以下で、作りの点が下がらなければ A。それ以外は数を見て人に戻す。
- 段 0 のお題は brief_flixge（VRChat のホーム）の一部にしてください。そうすると段 5 の 3 回戦の予測に使えます。

**8. DocSpec・web-size との順を段の表に書く**
- `plans/doc-spec-declaration.md` はまだ下書きです。その済んだ印 1（retro3d の classes.wasm.br が 1,662,787 B 以下）と印 4（retro3d・hd2d の PNG がバイトまで同じ）は retro3d と hd2d を前提にしています。
- 書く順:
  - 段 0 は今すぐ始められる（試作は捨てる）。
  - 段 1 は DocSpec の段 2 の後。DocSpec の段 2 の移す一覧に骨組みを足す。
  - 段 4 は DocSpec が全部済んだ後。
- DocSpec が +1% の門で止まった時に、この計画をどうするか（今の形で骨組みを書いて、後で移す）も書いてください。
- web-size.tsv は、段 2 で新しい行を足し、段 4 で retro3d と rpg の行を消すまで両方を流します。web-load-check の時間がほぼ倍になる期間ができるので、gates.json の time に書いてください。

---

### あれば良い直し

- 部品は写した時点でゲームの物になる（shadcn/ui の add と同じ形）ので、後から部品を直してもゲームには届かない、と明記する。`migrationnotes` の followUpDirs（`go/internal/migrationnotes/migrationnotes.go:39`）に recipes を足す。
- `recipe check` は「全部を一度に」だけでなく「1 つずつ」も流す。順番に依存する部品を拾うため。
- recipes/ を stage-engine.json と check-refs に足す段がありません。
- 骨組みの「埋める所の表」は AGENTS.md（agents-pack から生成）ではなく、骨組みの `AGENTS.local.md` に置く。
- 外す時は git の tag を 1 つ打つ（「歴史から戻せる」を安くする）。
- bench/scene3d が使う retro3d の glb（teacher_woman・props_1f_a/b の束。`bench/scene3d/src/Main.flix:159`・Makefile:19-22）と `tools/glb_bundle.py` の行き先も表に入れる。
- 段 3 は 1 行ずつ移すたびに外す方が速いです。門を移した役から順に、テンプレートをすぐ外す（hd2d → tidepool → sound-novel → rpg の順など）。

---

### 項目 2: 部品の仕組みの別案との比べ

| 案 | 良い所 | 悪い所 |
|---|---|---|
| 計画の案（印の間に行を入れる） | 道具が単純 | 骨組みを書き換える。口が十数ある。部品の状態の置き場が無い |
| **生成する `src/Recipes.flix`＋project.json の一覧（勧め）** | 骨組みが不変。JSON が真の元で、if やループを持たない。型検査で部品どうしの食い違いが出る | 生成ファイルを手で直されると消える（lint で止めるか、頭に「生成物」と書く） |
| fpkg のパッケージ | 版を持てる | 部品がゲームの Res・World を参照できない（パッケージはゲームに依存できない）。lib/ の中なので読めず直せず、コンパイルされるお手本という強みが消える |
| engine_world の Internal でない mod | 配りが楽 | engine の pub が増える（汎用で少なく、に反する）。「3 本以上で同じ形なら engine へ」の線引きが既にあり、その手前の物を入れる場所ではない |

---

### 項目 5: §6 の決めへの意見

1. **段 0 から始める**: 賛成。ただし必須 1・7 を直してから。用意は 4〜6 時間を見込む。
2. **retro3d を消し、外へ写さない**: 賛成。消す前に、門が読む字体・glb・glb_bundle を engine の testdata と bench へ移し、tag を打つことを条件にします。
3. **rpg を外す**: 別案があります。
   - **「配る束から外す」と「リポジトリから外す」を分けてください。** トークンの問題は配る束（と担当が読める置き場）から外せば解けます。
   - bench/ は配る束に入っていません（stage-engine.json に bench が無い）。rpg・sound-novel・tidepool を `bench/`（例: `bench/rpg_regress`）へ移せば、門の役はそのまま残せます。
   - こうすると §3.2 の大半（gl-capture・determinism・webgpu-v1・smoke-devtools・touch_test・字体・baseline の絵）を作り直さずに済みます。
   - 代わりに engine の変更への追随は続きます。この保つ手間と作り直す手間を人に並べて見せてください。勧めは、まず全部を配る束から外し、bench に置いた後、役を移せた物から消すことです。
4. **外した物を private のリポジトリ 1 つにまとめる**: 置き場は賛成。ただし **sound-novel は別に扱ってください**。人はノベルを今も作っています（ノベルの棚・縦が基本の方針）。ノベルの guide の 15 行と、YarnRunner の動く手本がこれ 1 本です。外すなら、ノベルの骨組みか部品を代わりに用意してください。版を固定した外の写しでは、engine の口が替わると手本が腐ります。
5. **名前**: `world3d-starter` には反対。このリポジトリで world は engine_world・World の型（状態）を指すので、「3D の World」と読み違えます。`game-starter-3d` を勧めます（2D の game-starter と並ぶ）。`fps-starter` はジャンル（撃つ遊び）を含むので不可です。
6. **一人称だけで始める**: 賛成。
7. **DocSpec を先に通す**: 賛成。ただし先なのは段 1 と段 4 で、段 0 は待たなくてよい（必須 8）。

---

### 項目 6: 名前

- **「recipe」は、このリポジトリで既に別の意味を 2 つ持っています。**
  - Makefile のレシピ（`agents-pack/guide/tools.md:13`・`go/internal/makefiledup` の HasRecipe）
  - `docs/headless-render-recipe.md`（写経元の文書）と、レンズの計画の「レシピ」
  - 1 つの字が 3 つ目の意味を持つことになるので、`bin/fge recipe` と `recipes/` は grep で辿れなくなります。業界の語では、写してプロジェクトに入れる物は Godot の `addons/`、shadcn の `add`（registry の component）が近いです。`addons`（`bin/fge addon add`）か、`samples` を勧めます。
- 「型紙」はテンプレートの和語への言い換えです。会話ポリシーに当たるので「テンプレート」に。
- 「継ぎ目」は seam の訳として通じますが、「印」は「マーカー」にしてください。
- 「産声の確かめ」（§1.2 の表）は比喩なので、「new-game-check（産んだゲームの check・test・render）」に。

---

### refactor で引いた回数と、.flix に grep を使った所とその理由

- refactor は 7 回: outline ×2（retro3d の DocSchemas.flix・Game.flix）、show ×4（DocSchemas.files・Game.app・App.withHudView・App.withAudio）、search ×1（Plugin）。
- .flix に grep を使った所:
  - (1) `git grep -l <テンプレート名>` と `git grep -n "templates/"` を、render_gl・engine・engine_tools の test にも掛けた。.flix の中の**パスの文字列リテラル**を探すため（名前ではない）。
  - (2) `git grep -l "TestShaderVariants\|shader-variants.json"`。JSON のファイル名と Go・Java・.flix をまたいで一度に見るため。.flix の分は `refactor search TestShaderVariants` で引くべきでした。
  - (3) `cat ... | grep -c "@test"` でテンプレートのテストの数を数えたが、0 と出て信用できないので報告には使っていない。

### 残したプロセス

0 です。java は走らせていません（refactor は道具の中で済み、常駐は残っていない）。途中で見えた java（PID 21316・build/headless/headless.jar）は別のセッションの物で、確かめた時には既に終わっていました。ファイルの書き換え・コミット・push はしていません。