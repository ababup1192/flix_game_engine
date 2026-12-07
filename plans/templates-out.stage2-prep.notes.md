# templates-out 段 2（2D 骨組み）の下調べ（2026-12-06・読むだけの担当）

計画: plans/templates-out.md 第 3.2 版 §2（行 9・10・15・23・34）・§3・§6 段 2。段 2-0（assets の写し）は別担当が進行中なので assets の置き場は触らない前提。
編集・java・go・make・flix・ゲーム起動は無し。ファイルは読んだだけ（この notes 1 本のみ書いた）。

## 0. 先に知っておく事（計画と合わなかった点・先頭に置く）

1. **game-starter は rpg-starter が「持っていない」と計画が数えた物の半分を既に持っている**。Main.flix に `App.withCloseRequest`（窓の閉じるボタン→終了の確認）・`App.withDebug(App.debugFromEnv())`（DEBUG 起動）・`App.withAnnotationContext`・`App.onRenderRequest` があり、`assets/keys.schema.json`（262 行）・`assets/player.keys.json`・`project.json`（86 行）もある。**無いのは: title 場面・`web/WebMain.flix`・project.json の `web` 欄・字のある最初の画面（webgpu-v1 の的）**。telemetry は game 側のコードが要らない（`export-web --telemetry` が足す。rpg の WebMain も `DevTools.none()` で telemetry の字は 0）。つまり「門の的になる」差は計画の見込みより小さい。
2. **game-starter は `AGENTS.local.md` に「見本の部分（外したらこの節を消す）」の手順を持つ**（src/sample/・test/sample/・`// 見本:` の印 35 行）。計画 §3 の「持つ」に sample は無いので、800 行へ削る時にこの仕組みごと畳む判断が要る（§1）。
3. **`終了の確認（World.Quit・Press・askQuit・e2e/quit.flow・View.quitPromptText）は骨組み** と AGENTS.local.md が明記し、agent-eval/game.json のお題 `pause-over-scene` も「終了の確認の窓よりは奥」を前提にしている。削る候補に入れたが、**消すなら agent-eval のお題の直しも付く**。
4. **web-telemetry-check（Makefile:555-558・gates.json:19）は行 10 に入っているのに §6 段 2 の「終わりに緑の門」の一覧に無い**。向け替える門に足す（§4）。
5. 作業中に PreToolUse の hook が私の `git grep` の答えとして `bin/fge refactor usages` の索引づくり（`build/refactor/index-resolved.log`・「索引（resolved）を作ります」）を 1 回走らせた。java が起きた可能性がある（私は流していない。hook の動き）。重い処理の担当と重なっていないか親が確かめてほしい。

## 1. src の今の形と 800 行への削り

src は 19 ファイル 1,211 行（コメント約 335・空行約 170・コード約 700）。test 7 ファイル・e2e 3 本（walk・quit・tape）・lint/rules.flix 195 行は src の外。

| ファイル | 行 | 役 |
|---|---|---|
| render/SceneRender.flix | 193 | 描き出し（all・one・shots）＋ atelier 72 行（115-179）＋ spriteSheet・小物 |
| View.flix | 153 | 層の木（backdrop・halo・hero・dust・frameBorder・quitPrompt） |
| World.flix | 135 | Quit・Press・Screen(Play のみ)・step・placeHero |
| Res.flix | 96 | Docs・Res・atlas の組み立て・with* |
| Controls.flix | 79 | step（Esc・Enter・クリック）・tapAt・loadDocs・docTable・reloadX |
| ThemeDoc.flix | 72 | 色の Doc（bg・accent・PxShade 7 欄）・resolver |
| sample/KeysDoc 57・Sample 43・SampleDoc 35・SampleView 35 | 170 | 見本の主人公（軸・動き・halo・hero の描き）と、値を Doc に出す見本 |
| Palette.flix | 56 | Studio 用の色の写しを書く（assets/__NAME__.palette.json） |
| E2e 50・Game 45・render/FlowVideo 35・Main 31・Shots 30・ZOrder 26・Starts 23・DocSchemas 17 | 257 | flow の語彙・App の組み立て・tape の入口・起動・場面名・層の表・始まり・schema 書き |

### 削る候補（行数は読みからの推測。測っていない）

| # | 候補 | 減る | 備考 |
|---|---|---|---|
| a | SceneRender の atelier・spriteSheet・jsonsIn・stripJson（115-192）と project.json の `atelier-preview` task・Makefile の `atelier-preview`・README の行・`atelier/` | 約 -75 | Studio は凍結中（記憶）。atelier はコンタクトシートで Studio 向き。§3「持つ」に無い |
| b | Palette.flix と test/TestPalette・project.json の prebuild/`palette` task・assets/__NAME__.palette.json・art/game.colorgate.json の palette 参照 | 約 -56（src） | 「Studio のドット絵エディタ用の写し」。Studio 凍結なら不要。colorgate（px check）が写しを読むので、colorgate も一緒に畳むか写し先を変えるかを決める |
| c | sample/ の畳み込み: SampleDoc（Doc の見本）を消し、Sample の Axis・step・heroBox と SampleView の halo・hero を World・View へ寄せる。KeysDoc は keys.schema.json とタッチの門の的に要るので残す。`// 見本:` の印 35 行と AGENTS.local.md の「見本の部分」節（約 25 行）も消える | src 約 -110（寄せる分を引いた差引き）・印 -35 を含む | 計画の「持つ」は Doc(look・keys)。`sample.kind.json`・`sample.schema.json`・TestSampleDocs も消える |
| d | ThemeDoc の PxShade 7 欄を 3 欄（rim・contact・dither）へ | 約 -10〜-15 | look の Doc は残る |
| e | コメントの圧縮（View 冒頭 25 行・Game 冒頭 25 行・Res 35 行・Controls 22 行）。CLAUDE.md の「WhyNot だけ」に合わせ How・What のコメントを削る | 約 -60〜-80 | ここは機械的で安い |
| f | SceneRender.oneJob（GPU の `make render SHOT=`・約 45 行）を削る | 約 -45 | 便利機能なので最後の手段。render-all（CPU）だけで門は足りる |
| g | 終了の確認の窓を消し、Esc・閉じるボタンは即終了（withCloseRequest は残す） | 約 -75（World の Quit・Press・answerQuit 約 25＋View.quitPrompt 約 30＋Controls の確認・tapAt 約 15＋Shots の quit・TestRules の 4 テスト） | **既定の骨組みの設計判断なので人に聞く**（§0-3）。門の的（閉じるボタンの配線）は残る |

### 足す物（title 場面）
`Screen.Title` の case・World の遷移・View の title 部品・Controls の Enter・Starts に `title`・Shots に `title`。rpg-starter の title は WorldTitle.flix 67 行・View.titleIn・WindowView.title・Starts.title（Starts.flix:66）・Bgm.Track.Title だが、2D 骨組みは「字が出る 1 画面＋Enter で Play へ」で足りる。**約 +40〜+55 行**。

### 見込み
1,211 − a 75 − b 56 − c 110 − d 12 − e 70 + title 48 = **約 936**。ここまで行かないと 800 を割れない。**f（-45）か g（-75）を足して約 860〜890、両方で約 815**。つまり **800 行は a〜g の全部をやってもぎりぎり・コメントをさらに 1 割削る必要がある**。
→ 親へ: (1) 800 は `wc -l`（コメント・空行込み）の数か、コードだけの数か（コードだけなら今 700 で title 込みでも 750 前後でほぼ達する）。(2) g（確認の窓）と f（GPU の render）を人に聞く。(3) 見本の仕組みを畳むのは §3 の「ゲームを作る人が消してよい物は README に書く」と合う。

## 2. 「その場で組めない」の原因（埋める前の字）

### 字の一覧と置換（go/internal/scaffold/scaffold.go:189 `Tokens`・:201 `ApplyTokens`）
順に `__NAME__`→パッケージ名・`__TITLE__`→題（既定は名前）・`__WW__`→W×2・`__WH__`→H×2・`__W__`→W・`__H__`→H（既定 W=480・H=300・scaffold.go:29-30）。対象は `*.flix *.json *.toml *.md Makefile`（:207）。ファイル名の `assets/__NAME__.*` は `renameNameAssets`（:516）が先に改名。`replaceTokens`（:534）が全ファイルを書き換える。

game-starter で字を持つ所（git grep）:
- `__NAME__`: project.json 5・ThemeDoc 3・art/game.colorgate.json 3・World 2・Palette 2・assets/__NAME__.sprite.json 2・README 2・TestPalette 1・assets/shader.schema.json 1・assets/__NAME__.palette.json 1・Makefile 1（コメント）・AGENTS.local.md 1。ファイル名は assets/__NAME__.{palette,scenes,shader,sprite,theme}.json の 5 つ。
- `__TITLE__`: project.json・README・render/FlowVideo.flix（tape の題）。
- `__W__`・`__H__`: World.flix（盤の寸法・`width()`・`height()`）・project.json・project.schema.json。`__WW__`・`__WH__`: render/SceneRender.flix（`frameW`・`frameH`）・project.json・project.schema.json。
- 「埋める前」を前提にした周辺: Makefile:148-151（`TEMPLATE_DIRS` が game-starter を外す）・:941（TEMPLATE_RULES の WhyNot）・:1815（new-game-check の WhyNot）・:1837（new-game の説明）／bin/check-external.sh:40・bin/determinism.sh:19・bin/gl-capture.sh:32（WhyNot）／go/internal/hooks/pkg.go:62-69（`__NAME__` が project.json に有れば型検査の対象から外す）／go/internal/docshape/docshape.go:160（`: __W__` を 0 に直して読む）／go/internal/agentdocs/agentdocs.go:156・217（project.json を JSON で読まない理由）・:420-487（engine の game-starter の `assets/__NAME__.<残り>` と同じ中身のファイルを「雛形のまま」と判定する residueSet）／go/internal/newgame/newgame.go:225（題に `__` を含むと出さない）／scaffold.go:286-290（`__W__` が有る時だけ「既定 480×300」を言う）／go テスト scaffold_test.go:41,48・hooknote_test.go。

### トークンを無くす案（`ApplyTokens` は残す・計画 §2 行 23 のとおり）
1. テンプレは**そのまま組める本物の既定値**を持つ: 名前 `mygame`（衝突しにくい綴り）・題 `My Game`・design 480×300（project.json は windowWidth 960・windowHeight 600）。assets は `assets/mygame.*`。
2. scaffold は `new-game` で、(i) `renameNameAssets` を「`mygame.` で始まる物」へも効かせる（古い版は `__NAME__.` のまま。両方受ける）、(ii) `Tokens` の後に**既定値の置換**を足す: `mygame`→名前・`My Game`→題。W・H は文字列の全置換が危ない（`480` は他にも出る）ので、**ファイルと行を決めた置換**にする: project.json の `"designWidth": 480`・`"designHeight": 300`・`"windowWidth": 960`・`"windowHeight": 600`・World.flix の `width()`/`height()` の 1 行。SceneRender の `frameW = __WW__` は `World.width() * 2.0` から導いて字を無くす（`scale = 2` と同じ式。字が 2 つ減る）。World の寸法を project.json から読める口があれば 1 か所にできるが engine 拡張になるので使わない。
3. 古い版の engine で `--engine <古い版>` から作る時は、古い版のテンプレに字が残るので `ApplyTokens` のままで通る（新旧両方の形を受ける）。
4. 消える・縮む物: Makefile:148-151 の filter-out・:941・:1815 の WhyNot・check-external.sh の WhyNot（game-starter を一覧に足せる）・scaffold.go:286-290 の分岐。**直す物**: `agentdocs.go` の residueSet（`mygame.*` と `__NAME__.*` の両方）・hooks/pkg.go（字が無ければ常に false。古い版のため残す）・scaffold_test。
5. テストを足す: 「新しいゲームを W・H 指定で産んで、project.json と World.flix の寸法が指定どおり」（new-game-check が通るだけでは寸法の食い違いは見えない）。TestGame に「World.width() が project.json の designWidth と同じ」の確かめも 1 本。
6. 手間: scaffold と go テスト 0.5〜1 h（計画は 0.5 h）。短い置き換えだが agentdocs の residueSet と README・AGENTS.local.md の `__NAME__` 直し（5 か所）で 1 h を見る。

## 3. 行 9・10・15 の的: rpg-starter にあって game-starter に無い物

| 物 | rpg-starter の場所・行数 | game-starter | 最小で写すなら |
|---|---|---|---|
| title 場面 | src/WorldTitle.flix 67・View.titleIn・WindowView.title（:102 から）・Starts.title（Starts.flix:66）・Bgm.Track.Title・InputLayer.Layer.Title | 無い | 約 45〜55 行（§1 の title）。「title」の名で START できる Starts の 1 行が要る |
| DEBUG 起動・RemoteDebug | src/Main.flix:20 `App.withDebug(App.debugFromEnv())` | **有る**（Main.flix） | 0 行 |
| 窓の閉じるボタン | src/Game.flix の `App.withCloseRequest` | **有る**（Main.flix。Game でなく Main） | 0 行（Game に移すかは任意） |
| telemetry | game 側のコード無し（export-web の `--telemetry`） | — | 0 行。web/WebMain.flix が組めれば通る見込み（未確認） |
| web/WebMain.flix | 18 行（セーブ込み。Game.app を `App.DevTools.none()` で `WebLayer.withProject(".")`・`WebFs.runFileRead/Write` の上に走らせる） | 無い | **約 12 行**（セーブ無し・`Game.app(Controls.loadDocs())`） |
| project.json の `web` 欄 | project.json:338-364（startupBudget・keysDoc・deferred・virtualPad dpad＋A・B） | 無い（86 行） | **約 8 行**（startupBudget・keysDoc `assets/player.keys.json`・virtualPad の dpad だけ）。音が無いので deferred は無し |
| keys.schema.json | rpg 390 行 | **有る**（262 行） | 0 行。ただし go/exportweb_touch_test.go:179 の突き合わせの対象へ足す |
| project.json（JSON として読める形） | 364 行 | 有る（字を持つ） | §2 の字を直す |
| webgpu-v1 の title | 「START=title の画面」を PC（gl-capture）とブラウザ（`capture:6`）で撮る | 無い | title 場面を**起動の既定**にするか、門の START を `title` にする。字のある画面が要る（tolerance.tsv の理由） |

### 門がどこを指しているか（向け替えの行）
- **webgpu-v1-check-web・webgpu-v1-check**: Makefile:414・425-430（`templates/rpg-starter:title`・`rpg-starter__title`）・:437-444（`WEBGPU_V1_PAGE = $(WEB_LOAD_OUT)/rpg-starter`）・:456-457（export-web の対象）・:471-475（`--name rpg-starter__title`・`rpg-starter__title-web-vs-pc`・`w1/rpg-starter__title/frame-6.png`）・:478-481（`web-size-check.sh rpg-starter`・shader-tree・shader-expr・telemetry-tree）。bench/webgpu_v1/tolerance.tsv:3-4 の場面名 2 行。
- **web-load-check-2d**: Makefile:545-547（`WEB_LOAD_GAMES=templates/rpg-starter`）。testdata/web-size.tsv:3（`rpg-starter 1095308`→ 新しい行を取り直す。計画 §7 #10 のとおり前の値と比べない）。
- **web-telemetry-check**: Makefile:555-558（`templates/rpg-starter`・出力 `$(WEB_TELEMETRY_OUT)/rpg`）。gates.json:19 の `input`・about。
- **smoke-devtools**: bin/smoke-devtools.sh:5・9（既定 `rpg-starter`）・Makefile:714-717（`SMOKE_TEMPLATE` の既定の説明）。中身は `DEBUG=1 FLIX_GE_HIDDEN=1 make run`＋名簿＋ /help・/halt・/step・/resume・/perf＋`debug/flow-record/latest.flow`。game-starter に Main の `withDebug` が有るので**そのまま通る見込み**（Game.withFlow も有る）。
- **go/exportweb_touch_test.go**: :144 `[]string{"rpg-starter","sound-novel-starter"}`・:179 の schema 2 本。game-starter の `web` 欄が解けるか（virtualPad の dpad の 4 方向が keysDoc の操作名に有る → player.keys.json に left・right・up・down が有るので通る見込み）。
- gates.json の `rpg-starter` 行（:97）の `gates` の 6 つ（lint:template-rules・render-all・determinism・gl-capture-check・smoke-devtools・webgpu-v1-check-web）のうち、段 2 で game-starter へ付けるのは lint:template-rules・render-all・smoke-devtools・webgpu-v1-check-web。determinism・gl-capture-check は段 5。

## 4. 段 2 の門が今見ているテンプレと、game-starter へ向ける時の行

| 門 | 今 | 替える行 |
|---|---|---|
| check | `bin/fge check`（各フォルダ）。game-starter は字で組めず対象外（check-pkgs の `DIRS` は Makefile:1020 で flix.toml を持つ物を拾うので game-starter は入るが、字で赤か飛ばされる。**字を無くせば自動で入る**） | 字の除去（§2）。確かめ: `make check-pkgs` の DIRS に game-starter が入るか |
| test | gates.json:95-99 の 5 本。`make test ALL=1` は `TEMPLATE_DIRS`（Makefile:151 が game-starter を外す）・:170・:262・:290・:293・:313・:1825 | Makefile:151 の `filter-out` を外す。gates.json に `{"id":"game-starter","dir":"templates/game-starter/","test":true,"gates":[…],"testTime":…,"checkTime":…}`（今は :100 が `"gates": ["new-game-check"]` だけ）。`gates-facts` の test-pkgs（:1825）に game-starter が増えるので gates の検査が通るか |
| lint:template-rules | `TEMPLATE_RULES_DIRS`（Makefile:941-943）= TEMPLATE_DIRS の lint/rules.flix を持つ物。game-starter は lint/rules.flix 195 行を持つ | filter-out を外せば入る。gates.json:96 の `lint:template-rules` の about の列挙を直す（:96・:97 の `gates` に付ける） |
| render-all | `TEMPLATE_DIRS` を巡る（Makefile:262-265）。reference は `.gitkeep` と title.png だけ（SHA256SUMS.txt が無い） | filter-out を外すと game-starter の render-all も走る。`make reference-update` で SHA256SUMS.txt を新しく作る。gates.json の `render-all` の gates 付け |
| new-game-check | gates.json:37・Makefile:1814-1821。game-starter を産んで check→test→lint-flixlint→render-all | 通る形を保つ（寸法の置換を確かめる）。.github/workflows/windows.yml:178 は変えない |
| web-load-check-2d | Makefile:545-547・web-size.tsv:3・gates.json:18（`writes`・about） | §3 |
| smoke-devtools | bin/smoke-devtools.sh:5・9・Makefile:714・gates.json:53（`writes` に `templates/rpg-starter`）・:97 の gates | §3 |
| webgpu-v1-check-web | §3。gates.json:54（`writes` の `build/web-load-check/rpg-starter`）・:97 | §3 |
| web-telemetry-check（§0-4） | §3・gates.json:19 | §3 |

追加で拾った所: gates.json:93 `engine_full` の `feeds` に game-starter が無い（rpg ほか 5 本は有る）→ game-starter をテンプレとして test するなら足す。gates.json:103・106・107 の bench の `reads`（game-starter/assets）は段 2-0 で写す側と一緒に直る。bin/check-external.sh:36-40 に game-starter を足す（check-external は 2D・3D の骨組みへ向ける物・行 26）。

## 5. 画風の候補（visual-dict.md の手順 1〜3・決めるのは人）

骨組みは「数ある画風の 1 つ」でよく、他のテンプレとそろえない。字が読める 1 画面（title）が要る。

- **A 夜の紙芝居（今の骨組みの延長）**: 題材=夜の舞台の幕・色=紺の下地／淡い青の主役／黄の差し色・やらない=輪郭線を引かない。2d-pixel（PxShade のふち光）＋宣言シェーダーの背景。今の絵を最小の手直しで保てて、title.png（Studio のカード）も近いまま使える。
- **B 4 色のドット絵（ゲームボーイ風）**: 題材=小さな液晶画面・色=濃緑の下地／淡緑の主役／最明色の差し色（4 階調）・やらない=グローとアルファを使わない。2d-pixel（ディザ）。画素が決定的で、webgpu の差・字の距離場の許容差が小さい（門の的に向く）。title は字だけで読める。
- **C 明るい紙と墨（水彩の紙）**: 題材=和紙の上の墨・色=生成り／墨／朱の差し色・やらない=加算のグローと黒の輪郭線を使わない。2d-smooth（シェーダーで紙の粒）。今の骨組みと正反対で「画風に既定は無い」の見本になるが、2d-pixel の主人公（8×8）と合わず sprite の絵を描き直す手間（Sprite 0.5〜1 h）が増える。
おすすめ: A（手間が最小）か B（門の的に向く）。段 2 の目的は門の的なので **B** を第 1 候補にしたいが、人の好みなので確認する。

## 6. 見積もりの見直しと、計画とずれた点

計画: §3「2D 5〜8 h（作り直し・削り・印 3〜5 h＋scaffold 0.5 h＋門の的 1.5〜2.5 h）」と §6「5 h＋行 4.5 h（行 9=1・10=3・15=0.5）」。

- **二重に数えている**: §3 の「門の的 1.5〜2.5 h」と §6 の「行 4.5 h」は同じ仕事を含む。§6 の書き方（5＋4.5＝9.5 h）だと門の的が 2 回入る。**§3 の 5〜8 h に行 4.5 h は含まれる**と読むか、§6 を「作り直し 5 h＋行 4.5 h」と読むなら §3 の幅から 1.5〜2.5 h を引く。
- 今回の読みでの実時間（推測。流して測った値は無い）:
  - 字の除去・scaffold・agentdocs・go テスト・README/AGENTS.local の直し 1.5〜2 h（計画は 0.5 h のみ）
  - 削り（a〜e＋title）と check・test・render の赤の回り直し 3〜4 h（f・g を足すなら +0.5〜1 h・agent-eval のお題の直しを含む）
  - 新しい画風の絵（sprite・shader・title・reference の撮り直し）1.5〜2.5 h（画風 B・C は絵の描き直しで上振れ）
  - 行 9（web の書き出し 1 回 1 分半・tsv の行）0.7 h・行 10（web/WebMain・web 欄・title の START・gl-capture と web で webgpu-v1 の許容差の確認・smoke-devtools・telemetry の往復）2〜2.5 h・行 15 0.3 h。
  - Makefile・gates.json・tsv・bin の向け替え（§4・§3 の行）1 h
  - 合計 **約 11〜15 h**（計画の 9.5 h より 2〜5 h 多い）。主因は (1) 字の除去が scaffold だけでなく agentdocs・hooks・テストに波及する (2) 800 行は a〜g の全部＋コメントの圧縮が要る (3) webgpu-v1 と telemetry は動かしてみないと分からず、赤の回り直しの幅が大きい。
- ずれた点: (a) §0 の 1（game-starter が既に持つ物が多い→行 10 は見込みより軽い）(b) §0 の 2・3（見本の仕組みと終了の確認の窓が既定の設計）(c) web-telemetry-check が §6 の門の一覧に無い (d) gates.json:93 の `feeds` と `engine_full` のテンプレ追加が段 2 の仕事に入っていない (e) 計画 §2.5 の「2D 骨組みの 4〜6 枚」は、game-starter の場面名が今 main・quit の 2 つ（+title で 3）なので、4〜6 枚にするなら場面をあと 1〜3 つ足す（行数に効く）。

## 7. 親が決める事（まとめ）
1. 800 行は `wc -l` か、コードだけか。f（GPU の render を消す）・g（終了の確認の窓を消す）をやるか。
2. 画風（A・B・C）。
3. 名前の既定（`mygame`・`My Game`・480×300）でよいか。
4. Studio 用の写し（Palette・atelier・colorgate）を畳んでよいか（Studio は凍結中）。
5. §0-5 の hook の索引づくりが重い処理と重なっていないか。
