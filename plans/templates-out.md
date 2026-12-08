# テンプレート撤去の計画（第 3.2 版・2026-12-06・review2 84 点の必須 5 個を反映）

第 3.2 版の直し（plans/templates-out.review2.md）: 必須 1 → §2.5・段 1・段 6b（覆いは差で数える）/ 2 → §5.3・段 6a（engine-upgrade）/ 3 → 段 4・合計 / 4 → 用語・§1 / 5 → 行 6・§2.5・§3。任意は 1〜6 を入れた。
第 3.1 版の直しの対応（plans/templates-out.review1.md）: 必須 1 → §2 行 34・段 2 の頭 / 2 → §2.5・段 1・段 6 / 3・4 → §5・段 6a・6b / 5 → §3 / 6 → §3・§7 / 7 → 用語を **Plugin に統一**（下）/ 8・9 → §4 / 10 → §2 行 35・段 1。任意は安い物（2・3・4・5・6・8・9・10）を入れた。
**用語**: 「アドオン」「部品」の語は使わず **Plugin** に統一する（人の言葉「プラグイン」と Bevy に合わせる。同じ物に別の名前を付けない）。以前の `addons/`・`bin/fge addon` は `plugins/`・`bin/fge plugin` と読み替える（置き場と名前の最終決めは §7 #11）。

状態: 計画のみ（コード・門は触っていない。java・go・make・flix は流していない。数は `git grep`・`ls`・`wc`・gates.json の読みから）。
元: plans/engine-skeleton-recipes.md（12-04 第 3 版＋12-05 の決め）・plans/novel-tape-plugins.md・plans/plugin-row-contract.md。
引き継ぎは plans/templates-out.notes.md。

## 1. 決めと、前の計画のどこを上書きするか

人の決め（12-06・新しい順に効く）:
1. engine は「プラグインだけ」になる予定。`templates/` は外してよい。外した物は別のリポジトリへ移してよい。
2. 残るのは 2D と 3D のゲームスターターだけ。今の rpg-starter・hd2d-starter ではなく、**小さい骨組みを新しく作って置き換える**。
3. ノベルは「今の仕組みがプラグインで入れば」sound-novel-starter を外してよい。外す前にノベルのプラグインで今の機能がそろうこと。

| 前の計画（engine-skeleton-recipes） | この計画での扱い |
|---|---|
| 段 0 の 3 本比べ（A 今のまま・B 骨組み＋部品・C テクニック集） | **やらない**。決め 2 が B の形（小さい骨組み＋Plugin）を選んだ。本番 2 本は済んでいる（B_pier 24 分・$3.84・147 返答 / A_pier 32 分・$7.42・194 返答。notes の 12-05 夜）。C と家は 12-05 の人の決め（「数多すぎ」）で B が勝った時だけだった。比べ直しで決める物が残っていない |
| §5.2 段 1「hd2d・rpg・tidepool を `bench/` へ移す」 | **取り消し**。bench へ移す中間は踏まない。別リポへ直接出す（§5）。bench の増築は新しい的（web3d_stress など）だけ |
| 「sound-novel は templates に残す」（12-04） | **消える**。決め 3 の条件が付く。ノベルのプラグインがそろうまで templates/ に残り、そろったら別リポへ（§4・§6 段 8） |
| 「retro3d は消す・外へコピーは作らない・tag で足りる」 | **変わる**。決め 1 で別リポがあるので、retro3d も他と同じく別リポへ移す（tag も打つ）。消す時期（3D 骨組みが門を引き継いだ後）は前のまま |
| §5.3・§5.6 の「役を移してから外す」「覆う範囲を前後で比べる」「release だけの門を 1 回ずつ流して緑」 | **そのまま使う**（§6 の各段の緑の条件に入れる） |
| §3 骨組み `game-starter-3d`・§4 Plugin（旧名 `addons/`・`bin/fge addon` → `plugins/`・`bin/fge plugin`） | **そのまま**。形は plugin-row-contract の案 R'-ctx に合わせる（§3） |
| DocSpec の完了を待つ | **待たない**。`engine_world/src/DocSpec.flix` は main にあり、game-starter・hd2d・retro3d が `DocSpec.make` を使っている（git grep で確認） |

## 2. 門の役の一覧（35 行・漏れなしを目指して洗った）

洗った所: 根の Makefile・gates.json・mk/game.mk・mk/tape.mk・.github/workflows（windows.yml:178 の `fge new --template game-starter` だけ）・bin/*.sh・bin/lint-rules/*.json・go/（34 パッケージ）・docs/engine-verify.md・.claude/skills/release・add-template・agents-pack・testdata。
略号: **2D**＝新しい 2D 骨組み・**3D**＝新しい 3D 骨組み・**BN**＝bench・**ET**＝engine のテスト（assets を engine 側へ写す）・**SR**＝別リポ（§5）・段は §6。手間は実時間（推測。実績の無い所は幅で）。

| # | 門・役 | 根拠 | 今の担い手 | 移し先 | 段 | 手間 |
|---|---|---|---|---|---|---|
| 1 | パッケージのテスト・`make test ALL=1` | gates.json:95-99・Makefile:151 `TEMPLATE_DIRS` | hd2d 45s・retro3d 16s・rpg 1m52・novel 35s・tidepool 24s | 2D・3D の 2 本の test。残りは SR の CI | 6 | 0.5 h |
| 2 | `lint:template-rules`（各自の lint/rules.flix） | gates.json:95-99・Makefile `TEMPLATE_RULES_DIRS` | hd2d・retro3d・rpg・tidepool（game-starter は埋める前の字で対象外） | 3D の lint/rules.flix＋2D（その場で組める形にして対象に入れる）。全部外すと対象 0 本になるのを防ぐ | 5 | 1 h |
| 3 | render-all の絵と reference-check（5 本 79 枚: hd2d 4・retro3d 16・rpg 16・novel 35・tidepool 8） | `reference/SHA256SUMS.txt`・docs/engine-verify.md:57・release SKILL.md:26-29・precommit の refdrift（go/internal/precommit/refdrift.go:41） | 同上 | 2D・3D の新しい場面（各 4〜6 枚）で基準を新しく撮る。旧 79 枚は SR へ reference/ごと。novel の 35 枚は novel が残る間 templates/ のまま | 5 | 2 h＋目視 |
| 4 | baseline-check `SHOTS_CHECK=1`（鍵 `rpg-starter/battle.png`）と `bench/baseline/*/reference-gallery.sha256` | Makefile:708・bin/baseline-check.sh:156-158 | rpg・novel・tidepool | 2D・3D の鍵へ替えて基準を取り直す（新しい版の基準の置き場に） | 5 | 1.5 h |
| 5 | gl-capture-check（9 場面中 8 場面: rpg 4・novel 2・tidepool 2。残り 1 は bench/scene3d） | bin/gl-capture.sh:41-48・gates.json:52 | 同上 | 2D 2 場面・3D 2 場面。novel の 2 場面は残る間そのまま。基準 sha256 を取り直し | 5 | 2 h |
| 6 | determinism（記録の再生と World の指紋） | bin/determinism.sh:27-29・gates.json:51 | rpg・novel・tidepool | `testdata/determinism/game-starter.flow`・`game-starter-3d.flow`（実機のキー・マウスの代わりの入力の台本。役の名前・start・until・expect は書けない形で、e2e/*.flow とは別の物）と bin/determinism.sh の default_targets（:27-29）。旧 rpg の台本は題名 → 村を歩く → メニューの開閉までで戦闘に入らない。乱数を守るなら 2D の台本に乱数を使う所（粒など）を通す。novel は残る間そのまま | 5 | 1.5 h |
| 7 | web-load-check（3D・既定 retro3d）と wasm の大きさ（3% 越え） | Makefile:504・testdata/web-size.tsv（retro3d 1,720,575） | retro3d | 3D（`WEB_LOAD_GAMES` を替え、tsv の行を新しい骨組みで取り直す。前の記録とは比べない） | 3 | 2 h |
| 8 | web の重い検査: 遊べるまでの予算・押す前/すぐ押す/tapfirst の 3 頁・起動の glb の上限・preloadahead の画素一致・骨つき glb・背景の読み込み・decode budget | web-load-check の中（web-budget-check.sh・web-startup-check.sh） | retro3d（重さが前提） | **BN `bench/web3d_stress`**（重い glb をわざと載せる的。小さい骨組みでは届かない）。届かない検査は検査ごとの一覧にして人に見せる | 4 | 8 h |
| 9 | web-load-check-2d（2D の wasm の大きさ） | Makefile:545・web-size.tsv（rpg 1,095,308） | rpg | 2D（記録は小さくなる。減った engine の関数は §6 の「覆う範囲」で見る） | 2 | 1 h |
| 10 | WebGPU の絵の比べ（webgpu-v1-check-web）・DEBUG 起動の道具（smoke-devtools）・telemetry の往復（web-telemetry-check） | Makefile:423-454・555・bin/smoke-devtools.sh:10・gates.json:53-54 | rpg（title 場面と App） | 2D（title を持ち DEBUG 起動・RemoteDebug が通る形にする）。webgpu-v1 は 2D の title・3D の 1 場面 | 2 | 3 h |
| 11 | シェーダーの記録の漏れ（TestShaderVariants・web/shader-variants.json） | gates.json:96・95 | hd2d・retro3d | 3D（web/ を持つ）。hd2d の分は SR | 3 | 1.5 h |
| 12 | ShaderDoc の式の往復 | engine/test/TestShaderExprRoundTrip.flix が tidepool の rock・water・caustics の shader.json を読む | tidepool | ET（`engine/test/assets/` へ 3 ファイルを写してパスを替える） | 4 | 0.5 h |
| 13 | shader.json のブラウザ版の大きさ | web の書き出し | tidepool | BN web3d_stress に shader.json を 1〜2 個 | 4 | 0.5 h |
| 14 | 字体 PixelMplus10（M+ FONT LICENSE）・KaiseiTokumin | render_gl/test/TestFontAtlasBake.flix・engine_tools/test/TestHeadlessRenderFull.flix・bin/BootFontGen.java:12,30・Makefile:1555（`.layers/templates`）・gates.json:90,92,103 の reads | rpg・retro3d | ET（`render_gl/test/assets/fonts/` へ 2 ファイル＋ライセンス表記。engine_tools のテストと BootFontGen と reads を替える。`.layers/templates` の道は要らなくなる） | 4 | 1 h |
| 15 | タッチの書き出しの突き合わせ | go/exportweb_touch_test.go が `templates/*/project.json`・keys.schema.json を読む（gates.json:133） | rpg・novel | 2D（keys.schema.json を持たせる）。novel は残る間そのまま | 2 | 0.5 h |
| 16 | agents-pack の topics の決め打ち | go/internal/agentdocs/agentdocs_test.go | 6 本の名前 | 残る名前に | 6 | 0.3 h |
| 17 | yarn の語彙（template_vocab） | gates.json:132（`templates/sound-novel-starter/`） | novel | novel が残る間は変えない。novel を出す時に fixture を go の testdata へ写す | 8 | 0（段 8 で 0.5 h） |
| 18 | billboard の影の板の WhyNot（hd2d の木・街灯・町の人） | render_gl/src/Render3d/WebGpuShadowBoards.flix のコメント 3 行 | hd2d | コメントを bench/hd2d_town（HD-2D の絵を既に持つ）に向ける | 4 | 0.5 h |
| 19 | bench の素材の貸し出し | gates.json:103（hd2d_town が game-starter・rpg の assets）・106（scene3d が game-starter・retro3d）・107（sprite_stress が game-starter）・bench/scene3d/src/Main.flix の teacher_woman.glb・glb_bundle.py | retro3d・rpg・game-starter | BN の assets へコピー（`bench/scene3d/assets/`。glb_bundle.py は bench へ。retro3d の tracked は 28.8 MB・うち glb は数 MB の見込みで要確認） | 4 | 1.5 h |
| 20 | 配る文書の手本の行き先 | agents-pack/AGENTS.core.md:34,43,75・guide/novel.md・guide/web.md:9・guide/tools.md・skills/quality-assurance・engine_world/src/AudioMixer.flix のコメント | 4 本 | 2D・3D・SR の URL へ向け直す（novel.md は novel が残る間そのまま） | 6 | 1.5 h |
| 21 | agent-eval のお題（「rpg-starter から作って」ほか） | testdata/agent-eval/workspace.json・engine-repo.json・agents-pack/agent-eval/engine.json | rpg ほか | 「game-starter から」へ。過去の結果は直さない | 6 | 1 h |
| 22 | 配る束（stage-engine）と check-refs | bin/lint-rules/stage-engine.json:262（`templates` を丸ごと同梱）・check-refs.json:59,70・go/internal/checkrefs | 6 本 | game-starter・game-starter-3d（＋残る間 novel）の項に分ける。束の検査の testdata を直す | 6 | 1 h |
| 23 | 新しいゲームの写し元・産声の確認・Windows の CI | `make new-game`（Makefile:1842）・new-game-check（gates.json:37）・go/internal/newgame（`DefaultTemplate`・`ListTemplates`）・.github/workflows/windows.yml:178 | game-starter | game-starter はそのまま、3D を足す。外した名前には誤りの文（別リポの案内）。new-game-check は 2 本（70 秒 → 140 秒前後）。scaffold の `ApplyTokens`（埋める前の字の置換）は**消さない**: 古い版の engine（`--engine <古い版>`）で作る時に要る。新旧の両方の形を受ける | 2（scaffold）・6b（外した名前の誤りの文） | 1.5 h |
| 24 | `templates/` の決め打ち（lint・precommit・status） | mk/game.mk:66-68（`LINT_RULES_LINK`）・forbid.json:135-136,144,153,218,400,424,469・anim.json:26 と ui-overflow.json:4 の `gameRoots`・go/internal/pxlib/colordoc.go:31・status.json:35・go/internal/status/status.go:209 | 6 本 | templates/ は 2〜3 本で**残る**ので範囲は変わらない。消えた名前の skip 行（`templates/rpg-starter/src/Shots.flix` など）を消す。直す前後で各 lint の当たりの数を比べる | 6 | 1.5 h |
| 25 | リリースの手順書 | .claude/skills/release/SKILL.md:26-29（`for d in templates/*/` のループ） | 全テンプレ | ループは残る本数へ自動で縮む。文言だけ直す | 6 | 0.3 h |
| 26 | 古い版からの上げ直しの確認（check-external） | bin/check-external.sh:36-38 | rpg・novel・tidepool | 2D・3D（＋残る間 novel）。SR 側の上げ直しは SR の CI | 6 | 0.5 h |
| 27 | 版・lock・配り | Makefile:109 `LOCK_DIRS`・136 clean-game-builds・1018・1150・1498-1510（flix.toml の版の更新）・bin/fpkg-store.sh:28,197・gates.json:12 sync・:93 engine_full の `feeds` | 6 本 | 名前を落とす。SR は自分の flix.toml で engine の版を持つ（§5） | 6 | 1 h |
| 28 | docs-sync の検査 | gates.json:70-77（check-refs・template-claude・template-engine「6 つとも同じ形」・gates） | 6 本 | 本数を替える。template-claude は SR にも持たせる。gates.json の time（test の決め手が rpg 1m52 でなくなる）と `make test ALL=1` の説明も書き換える | 6b | 0.7 h |
| 29 | docs の名前（git grep で 53 ファイル 134 か所。12-04 の数・今は再計測） | docs/modules/*.md・docs/*.md・README.md ほか | 6 本 | 手本の行き先を直す。docs/migrations/ と plans/ は過去の記録なので直さない | 6 | 3 h |
| 30 | スキル add-template（8 か所） | .claude/skills/add-template/SKILL.md | 6 本 | 名前ごと「骨組み 2 本の直し方」へ替える（Studio の登録は凍結中なので外す。add-plugin へ寄せるかは §7 #12） | 6 | 1 h |
| 31 | Studio のジャンルのカード（reference/title.png・Genesis.flix） | stage-engine.json:264 の why・go/internal/checkrefs の `findGenesis` | 6 本 | **触らない**（Studio は凍結中）。Studio の中で束を組む時だけ落ちる。解凍時に直すと §8 に書く | — | 0 |
| 32 | physics2d-same（PC とブラウザの物理の指紋） | Makefile:615-629・bench/physics2d | bench だけ | 依存なし（bench/physics2d・web_engine_compare に starter の言及 0 を git grep で確認）。何もしない | — | 0 |
| 33 | 作例のテスト（sample-test を test/ へ貼る） | bin/with-sample-tests（`templates/` の下かで判定） | hd2d・novel | hd2d は SR へ。novel は残る間そのまま。SR 側は自分の判定に替える | 6 | 0.2 h |

| 34 | **game-starter の素材を外から読む所**（review 必須 1） | `templates/game-starter/assets/`（Xolonium-Regular.ttf ほか）を engine_tools/test の 17 ファイル（TestSoftRaster 系・TestRenderPasses 系・TestHeadlessRender 系・TestShadowmaskBake）・bench/webgpu_v2/src/BakedCases.flix が読む（`git grep` で約 20 か所）。gates.json:103・106・107 の reads（hd2d_town・scene3d・sprite_stress）・docs 4 か所 | game-starter | **段 2 の前に**素材を ET（`engine_tools/test/assets/`・`engine/test/assets/`）と BN（`bench/common/assets/`）へ写し、パスと reads を替える。game-starter の assets は作り直しで自由になる | 2 の前。写したフォント（Xolonium・PixelMplus10・KaiseiTokumin）のライセンス表記（OFL・M+）は写し先にファイルごと置く。gates.json の webgpu_v2 に無い reads（BakedCases.flix:96）も足す（TestShaderExprRoundTrip の tidepool の shader.json は行 12） | 2 h |
| 35 | go・bin の `templates/<名前>` の決め打ち（漏れの追加） | go/internal/recordwrap/recordwrap.go:523・539（誤りの文が「手本 templates/tidepool-starter」を指す。利用者に出る）・go/cmd_jvmprofile.go:19（使い方の例が hd2d-starter）・go/core_test.go:149・161（rpg の reference の画像パス）・go/internal/scaffold/hooknote_test.go:35・testselect・dashboard・forbid・checkrefs の各 test | 5 本 | 文と例を残る名前（game-starter・game-starter-3d）へ。段 1 に「`git grep -n 'templates/<5 本の名前>'` の全件を行 # へ割り当てた一覧」を作り、どの行にも当たらない件を 0 にしてから段 2 へ | 1・6b | 1.5 h |

合計（行の手間の和）: 約 45 h。依存の向き: 3・4・5・6 は 2D・3D の骨組みができてから。8・14・19 は 3D の重い的が要るので bench が先。


## 2.5 旧 79 枚が守っていた engine の機能は、移した後どこが守るか（review 必須 2）

wasm の関数名の集合だけでは足りない。JVM 側（`bin/fge refactor usages` をテンプレートのフォルダで流した pub の一覧）と、絵の覆いも前後で比べる。段 1 で一覧を作り、**下の表の「候補」を確定**する。移し先の無い行は §7 #8 で人が決める。

| 機能（旧の守り手） | 旧の守り（絵・門） | 移した後の守り（候補） | 守りが消える？ |
|---|---|---|---|
| HD-2D の見た目・billboard の影の板（hd2d 4 枚） | render-all 4 枚・TestShaderVariants | bench/hd2d_town（HD-2D の場面を既に持つ）に基準の絵を足す。3D 骨組みには入れない | 足せば消えない（1 h） |
| PS1 風・霧・点と spot の灯り・骨つき glb・影（retro3d 16 枚） | render-all 16 枚・web-load-check | bench/gl_parity・scene3d に場面を足す（前計画 §5.3）＋3D 骨組みの 2 場面（影・空） | 足せば消えない（3 h） |
| 戦闘の UI・タイルマップ・会話窓・メニュー（rpg 16 枚） | render-all 16 枚・determinism（台本は戦闘に入らないので乱数は守っていない）・gl-capture 4 場面 | 2D 骨組みは小さいので**持たない**。bench に 2D の UI 場面（タイルマップ・窓・文字）を足すか、守りを捨てるか | **消える候補**。足す手間 4〜6 h |
| 水・caustics・岩の shader（tidepool 8 枚） | render-all 8 枚・TestShaderExprRoundTrip・shader.json の大きさ | ET（shader.json 3 つ）＋web3d_stress。水の絵は Water3d の Plugin と bench/gl_parity | 絵は足せば消えない（2 h） |
| ノベルの頁・立ち絵・ぼかし（novel 35 枚） | render-all 35 枚・gl-capture 2・determinism | 段 8 まで templates/ に残る（変わらない） | 消えない |
| テープの会話の注釈（TestTape・TestFlowVideo・flow `tape`・`tape_own_pace`・`tape_thanks`） | novel の test と flow | dialogue_sample の Marker の test（novel-plugin 第 4.2 版 S2）。残りは旧と一緒に examples へ出る | 部分的に消える（12-08 novel-plugin 第 4.2 版の決め） |
| 2D の sprite・アニメ・UI 部品 | 上のどれかの絵の中 | 2D 骨組みの 4〜6 枚 | 部分的に消える（段 1 の usages で確定） |

**JVM 側の覆いは「差」で数える（`--unused` は使わない）**: engine の根の refactor の索引は engine・engine_world・engine_tools・render_gl とそのテストだけで、templates/ も bench/ も入っていない。だからテンプレートだけが使う pub は**今すでに `--unused` に出ており**、外しても新しくは出ず、bench で使う所を足しても消えない。物差しは次の差:
- 集合 T＝「テンプレート 5 本が参照する engine の名前」。集合 K＝「engine のテスト・bench・新しい骨組み 2 本が参照する名前」。**差 T − K が「外すと守る者がいなくなる口」**。各フォルダで `bin/fge refactor index` を作り、refs の tsv から engine の名前空間への参照を拾う。
- 取り出し方（フォルダの索引に engine の名前がどう載るか）は、**段 1 の頭で 1 本だけ試して書く**。今の `--unused` の一覧は「元から誰も使っていない」物として別に持つ。
- 差の各件を (a) bench の場面かテストで使う (b) 使われない pub として engine から消す、に決める（流儀は plans/code-audit.md）。**件数が出るまで手間は決められない**。仮に 20〜50 件・1 件 0.2〜0.3 h で **4〜15 h**（推測）を入れ、段 1 の後に見積もり直す。

## 3. 小さい 2D・3D の骨組みに要る物

### 「小さい」の線（review 必須 5）

| | 2D（`game-starter`） | 3D（`game-starter-3d`） |
|---|---|---|
| src の行数の上限（段 2・3 の完了条件） | 800 行（今 1,211 行から減らす） | 900 行 |
| 持つ | title・動かせる主役 1・地面と背景 2 層・キーとタッチ・Doc（look・keys）・e2e 2 本（walk・tape）・`testdata/determinism/` の入力の台本 1 本・web・lint/rules | 一人称の歩き（CharacterBody3d）・空と太陽・PostStack・影・shape と places・e2e の歩き・web・lint/rules |
| 持たない | 戦闘・会話・セーブ・メニュー・複数の部屋・敵の AI・音楽の切り替え | 同左＋複数の階・敵・物を拾う・水（Plugin） |
| 「門のため」の印を付ける物 | DEBUG 起動・窓の閉じるボタンの配線・telemetry・webgpu-v1 の title・keys.schema.json。コメントに `門のため` と 1 行。ゲームを作る人が消してよい物は README に書く | shader-variants.json・web/ |

### 共通（門の的になるための最小）
- **その場で組める形**（埋める前の字を持たない。今の game-starter は持つので的になれない: Makefile:148-151・939）。`make new-game` は既定の名前・題・大きさを置換で差し替える（scaffold の `ApplyTokens` は残す・§2 行 23）。
- 流れは Res → World（純粋な step）→ Controls → View・Game・Main。`DocSpec.make` の Doc と `checkFiles` のテスト。`reference/` は新しい基準。
- 場面は 4〜6。`RawDraw.box` だけにしない（docs/art-ref/visual-dict.md の手順・画風は 1 つ決める）。
- **Plugin の受け口は段 2・3 では置かない**（review 必須 6）。plugin-row-contract の 7 口のうち sky・light・environment・instances は 3D の口で、2D に当てはまらない。段 7 の決め（row か get/set か）で作り直しになるのを避け、受け口は段 7 で骨組みへ足す。2D の口は別に一覧する（novel 計画の `exclusive`・`input`・`timeScale`・`view`・`save`。engine の pub が要るかは §4・§7 #9）。

### 2D の見積: 5〜8 h（作り直しと 1,211 → 800 行への削りと「門のため」の印 3〜5 h・その場で組める形と scaffold 0.5 h・門の的 1.5〜2.5 h）。scaffold の変更は段 2 で入れる。上限 800 行を超えたら止めて見せる。
### 3D の見積: **8〜14 h**（推測。前例 retro3d 4,358 行・hd2d 2,698 行の半分以下を目標。幅は DocSpec の新形・shape・歩きの手触りの赤の回数）。

### Plugin（別計画の見積を引く）
`bin/fge plugin list/add/check`・`plugins/{water,sunset-sky}`・`bench/starter3d_plugins`・`bench/web3d_stress` は engine-skeleton-recipes §4・段 3 のまま（名前だけ Plugin）。plugin-row-contract の段は約 2.9〜3.2 h。時間だけ段 7 として数える（約 11〜13 h・推測）。engine の pub の追加は含まない。「engine はプラグインだけ」の置き場（engine リポの `plugins/` か engine/ の外か）は §7 #11。

## 4. ノベルのプラグインで sound-novel-starter の機能がそろうか（照合表・review 必須 8・9）

**今そろっていない**。plans/novel-tape-plugins.md §0・§8 は「ノベルの Plugin 化・requires・deps・2D 骨組みへの載せ替え・Plugin 間の Cmd・mixer の切り出し」を**次の計画へ送った**。決め 3 の条件を満たす物がまだ無い。
今の規模: src 12,845 行・test 6,750 行・e2e 7 本（bookmark・kept_map・showcase・tape・tape_own_pace・tape_thanks・true_ending）・reference 35 枚・Doc 14 種・tracked 9.4 MB。
下は README の「ノベルゲームの機能」表 **22 行をそのまま**に、確かめる物を 1 つずつ割り当てた物。test・flow・場面の名前は templates/sound-novel-starter/test・e2e と README の場面一覧から取った**候補**で、段 8 の頭に実在を確かめる。「engine」列: 骨組みの中で済む（中）／engine の pub が要る見込み（要）。

| # | 機能（README の行） | 確かめる物 | engine |
|---|---|---|---|
| 1 | 台詞・地の文・話し手 | TestTrace・true_ending.flow・場面 nvl・adv | 中（YarnRunner は engine にある） |
| 2 | ルビ | TestRules（ルビ）・場面 nvl | 中 |
| 3 | 選択肢・条件・変数 | TestCommands・kept_map.flow・場面 choice | 中 |
| 4 | 背景のぼかしと時間帯・切り替え | TestStageEffects・場面 engawa・night・morning | 中 |
| 5 | メッセージ枠の型（NVL/ADV）・頁・枠を消す | TestGameHooks・場面 nvl・adv | 要（`view` の乗っ取り） |
| 6 | 字の置き場・大きさ・揃え・速さ | TestSmallScreen・TestRules | 中 |
| 7 | 話し手を明るく・字を出さずに話す | TestSpeaker・TestCast | 中 |
| 8 | 払い・タップで選ぶ選択肢 | TestGesture・場面 lane | 要（`input`） |
| 9 | 環境音・音楽・効果音 | TestAudio | 要（mixer の切り出し・§8 送り） |
| 10 | 画面の演出（蛍・雪・揺れ・覆い・寄り） | TestStageEffects・TestPropertyTween | 中 |
| 11 | 待ち | TestLoadWait・showcase.flow | 中 |
| 12 | 立ち絵と小物（表情・位置・滑り・動かす） | TestActors・TestPortrait・showcase.flow | 中 |
| 13 | 文字送り・オート・スキップ・既読 | TestGate・showcase.flow | 要（`timeScale`） |
| 14 | バックログ・そこへ戻る | TestRail・場面 log | 中 |
| 15 | ロールバック | bookmark.flow | 中 |
| 16 | セーブ・ロード・クイック・オート | TestMigrate・bookmark.flow・場面 save | 要（`save`） |
| 17 | 確認のウィンドウ | TestGameHooks・場面 ask | 要（`exclusive`） |
| 18 | 設定 | TestDocs・場面 settings | 中 |
| 19 | タイトル・クレジット | TestDocs・場面 title | 中 |
| 20 | スマホ（横持ち）の小さい画面 | TestSmallScreen | 中 |
| 21 | ブラウザ版の裏読み・タッチの払い | go/exportweb_touch_test・web-load-check-2d（novel を的に足すか決める） | 要（web の起動順） |
| 22 | 縦の画面（頁・アイコンの列・…メニュー） | TestRail・全 reference 場面 | 中 |
| 付 | テープ | TestTape・TestTapeCore・tape*.flow 3 本 | novel-tape-plugins S5 |

「要」の 7 行（5・8・9・13・16・17・21）は **engine 拡張の相談**として §7 #9 に出す（次のノベル計画で根拠と代替案を出す。ここでは決めない）。手間は 35〜45 h（推測）の幅のまま。
**外す条件（確かめられる形）**: ① 上の 22 行＋付の「確かめる物」が全部緑 ② `make flow` を e2e **7 本全部**（旧は 2 本だけ書いていた）で同じ字 ③ reference 35 枚は**差 0 が原則**。2D 骨組み＋Plugin で描き方が変わり差が出たら、場面ごとに前後を並べて人が通す（通した物だけ基準を撮り直す）④ `bin/fge yarn` の語彙の検査が緑。

## 5. 別リポジトリへ移す手順（review 必須 3・4）

置く物: hd2d・rpg・tidepool・retro3d（段 6）、sound-novel（段 8）。Studio は凍結中なので触らない。

1. **形（おすすめ）**: 1 リポに 5 本のフォルダ（`games/<名前>/`）。名前の候補は `flix_game_engine_samples` か `flix_game_engine_examples`（Godot の demo-projects・Bevy の examples に合わせるなら examples。§7 #1）。
2. **engine の版の固定**: 各ゲームの flix.toml が `"github:ababup1192/flix_game_engine" = { version = "0.127.0", ... }` を持ち、Makefile の `ENGINE` は engine が隣に無ければ `$(FGE_HOME)/engines/$(FGE_VERSION)`（templates/rpg-starter/Makefile:17）。固定する版は **段 6a の頭の最新の release**（0.127.0 のまま保つとは限らない。layers 段 2・区画 LOD 段 E の後で API が変わっていないか、6a の試しで確かめる）。版は各 flix.toml だけで持つ（`ENGINE_VERSION` の別ファイルは作らない。2 か所の食い違いを避ける。Makefile が flix.toml を読む）。
3. **lib のそろえ方**: engine 内のテンプレートの `lib/` は `bin/fpkg-store.sh link` が張る置き場への symlink（fpkg-store.sh:197・`lib/` は .gitignore）。別リポではこれが無いので、手順は **`fge engines install <版>` → `make engine-upgrade TO=<版>`（mk/game.mk:168-170 → `bin/fge engine-upgrade`・配った engine を使うゲームの普段の道）→ check・test・render-all → reference 一致**。`fge use-engine` は一時的に別の版へそろえる道具で置き場も違う（`~/.flix_ge_studio`・無ければ worktree で組む）ので**使わない**。この順を、**6a の最初に小さい 1 本（tidepool か hd2d）で試して書き取り**、残りへ広げる。1 本目では特に「CI の新しい機械で lib が空の時に何が起きるか」（Flix が GitHub へ取りに行くのか・engine-upgrade が要るのか・何秒かかるか）を書き取る。
4. **履歴を残す（おすすめ）**: `git filter-repo --path` で 5 本を 1 リポへ（rpg 331・novel 275 コミット）。改名前の履歴が落ちないよう、先に `git log --follow --name-status -- templates/<名前>` で旧名を洗い、`--path` に足す。git filter-repo が無ければ人に入れてもらう。流す前に人が確認する。
5. **tag**: engine 側は消す前に `git tag templates/<名前>-last`。Makefile:842 の `git describe --match 'v[0-9]*'` は `v` で始まる tag だけを拾うので、この tag は版の判定に混ざらない（確かめ済みの書き方）。
6. **engine の release が別リポを壊した時の決まり（おすすめ）**: 別リポは**最後に緑だった engine の版に留まる**。版を上げる PR が赤なら閉じて留まる。直すのは人が頼んだ時だけ。README に「どの engine の版で動くか」を書く。別リポの CI は engine の release の門にしない。
7. **担当が読む手本の行き先**: README に別リポの URL。agents-pack の guide に「手本は別リポ」と 1 行。

## 6. 段（順・各段の終わりに緑であるべき門・見込み）

段の間は **旧 6 本を消さない**。「新しい的を足す → 同じ物を覆うと確かめる → 旧を外す」。各段の終わりに notes を書く。

| 段 | 中身 | 終わりに緑の門 | 見込み |
|---|---|---|---|
| 1 前撮り・洗い出し | (a) 覆う範囲の記録（wasm の engine の関数名の集合・lint の当たりの数）(b) **JVM 側は差 T − K**（§2.5。最初に 1 本で取り出し方を試して書く。`--unused` の今の一覧は別に保存）と §2.5 の表の確定。差の件数が出たら手間を見積もり直す (c) 行 35: `git grep -n 'templates/<5 本の名前>'` の全件を行 # へ割り当て、未割り当て 0 (d) 時間の基準は gates.json の time で代える（release の全量は流さない） | 変更なし（記録だけ）。既存の門が緑のまま | 5 h（差の取り出しの試し 1 h を含む） |
| 2-0 素材の貸し出し | **段 2 の前**に行 34（game-starter の assets を ET・BN へ写す）・行 14・19 の写し先 | make test-engine_tools・test-render_gl・hd2d_town・scene3d・sprite_stress・webgpu_v2 の check | 2 h＋行 14・19 の 2.5 h |
| 2 2D 骨組み | §3。行 9・10・15。行数 800 以下 | check・test・lint:template-rules・new-game-check・web-load-check-2d（新しい tsv の行）・smoke-devtools・webgpu-v1-check-web。**2-0 の門も再び緑** | 5 h＋行 4.5 h |
| 3 3D 骨組み | §3。行 7・11。行数 900 以下 | check・test・new-game-check（2 本）・web-load-check（新しい tsv の行）・TestShaderVariants | 8〜14 h＋行 3.5 h |
| 4 受け皿 | 行 8・12・13・18・（19 の残り）。bench/web3d_stress（写す MB を先に測って書く。重い glb は engine リポを太らせるので、足す量を人に見せる）。§2.5 の「足せば消えない」場面 | test-engine・render_gl・engine_tools・hd2d_town・scene3d・web-load-check（web3d_stress）。旧 6 本は残る | web3d_stress 8 h＋ET の写し 1 h＋§2.5 の bench の場面 10〜12 h（hd2d 1・retro3d 3・tidepool 2・rpg の 2D UI 4〜6。§7 #8 の答えで 4〜6 h が出入り）＝ 19〜21 h |
| 5 基準を移す | 行 2〜6。新旧の基準を**並べて両方緑**。この間は release の門が倍に伸びる（render-all・gl-capture）ので、打つなら +15 分を見込む | determinism・gl-capture-check・baseline-check SHOTS_CHECK=1・render-all | 8 h（この間に区切りのリリースが来たら +15 分で打つのを既定にする） |
| 6a 別リポを緑にする | §5。**engine は 1 行も変えない**。最初に小さい 1 本で手順を書き取る → 残り 4 本。各ゲームで check・test・render-all・reference 一致 | 別リポの CI が 5 本とも緑（engine 側の門は変わらず緑） | 7 h |
| 6b engine から外す | 旧 4 本を `git rm`・行 1・16・20〜30・33・35・§2.5 の差 T − K の処理。完了条件: 外した名前が `git grep` で 0 件（plans/・docs/migrations/・bench/baseline/・testdata/agent-eval の過去の結果を除く）・覆う範囲（wasm の関数名の集合と差 T − K）が段 1 を含む・減った engine の関数は mod ごとに束ねて人に見せる | **release の門を全部 1 回**（make verify・determinism・gl-capture-check・webgpu-v1-check-web・smoke-devtools・web-load-check・web-load-check-2d・web-telemetry-check・new-game-check・baseline-check SHOTS_CHECK=1） | 8 h＋差 T − K の処理 4〜15 h＋全量 2 h |
| 7 Plugin | §3・plugin-row-contract・skeleton §4。3D 骨組みへ受け口を足す。段 6 の後でもよい | plugin-check・bench/starter3d_plugins | 11〜13 h |
| 8 ノベル（条件付き） | §4 の条件がそろった後。行 17 と novel の分の 3・5・6・15・20 を移す。別リポへ。templates/ は 2 本だけに | 段 6b と同じ release の門 | 5〜6 h（プラグイン化 35〜45 h は別計画） |

合計（段 1〜6b）: **約 86〜108 h**（行の手間 45 h＋2D 5〜8 h＋3D 8〜14 h＋前撮り 4 h＋差の取り出しの試し 1 h＋差 T − K の処理 4〜15 h＋§2.5 の bench の場面 10〜12 h＋別リポ 7 h＋全量 2 h。web3d_stress は行 8 の 8 h に含む）。Plugin 込み 約 97〜121 h。ノベルは別（35〜45 h＋5〜6 h）。推測の元は、前計画「段 1: 3〜4 h」・plugin-row-contract「2.9〜3.2 h」の規模感・gates.json の time。直近の実績は未照合で、GUI の門の撮り直しと型検査の赤の回り直しで上振れしうる。
重い処理の担当は同時に 1 人。依頼文に CLAUDE.md の「3 つ」と refactor の表を貼る。段 1 の `usages` は担当 1 人で流す。

## 7. 人が決める行（おすすめ付き）

| # | 決め | おすすめ | 理由 |
|---|---|---|---|
| 1 | 別リポの形と名前 | 1 リポに 5 本・`flix_game_engine_examples`（第 2 候補 samples） | 版を 1 か所で上げる・Godot と Bevy の呼び方 |
| 2 | 別リポへ履歴を残すか | 残す（`git filter-repo`・旧名を洗って・engine 側は tag） | rpg 331・novel 275 コミットの理由が残る |
| 3 | 段 0 の 3 本比べ | やらない | 決め 2 が形を決めた・B が安かった（$3.84 対 $7.42） |
| 4 | 2D の名前 | `game-starter` のまま作り直し・その場で組める形 | new-game・CI・agent-eval の名前が変わらない |
| 5 | 別リポの CI を release の門にするか | しない・最後に緑だった版に留まる（§5 の 6） | 版を上げる側が 2 つになるのを避ける |
| 6 | 旧 reference 79 枚と旧基準 | 別リポへ移し engine は取り直す | 的が変わるので値は比べられない |
| 7 | 3D 骨組みが門を引き継ぐ前に retro3d を出すか | 出さない（段 5 の後） | web 3D の門が空く期間を作らない |
| 8 | §2.5 で守りが消える行（rpg の 2D UI・タイルマップ・窓など） | bench に 2D の UI 場面を足す（4〜6 h） | rpg の 16 枚の守りを丸ごと捨てると engine の退行が見えなくなる。捨てるなら人が行ごとに決める |
| 9 | ノベルのプラグイン化に要る engine 側の口（§4 の「要」: view の乗っ取り・input・timeScale・save・exclusive・mixer の切り出し・web の起動順） | 今は決めない。次のノベル計画で根拠と代替案を出して相談 | CLAUDE.md の engine 拡張の決め・汎用性が軸 |
| 10 | web の大きさの 3% の門の記録が小さくなる | 受ける。重さは web3d_stress | 前の記録と比べても意味が無い |
| 11 | 「アドオン」を **Plugin** に統一・置き場（engine リポの `plugins/` か engine/ の外） | Plugin・engine リポ直下の `plugins/` | 人の言葉と Bevy。外へ出す話は別 |
| 12 | add-template スキル | 「骨組み 2 本の直し方」へ名前ごと替え、Plugin の足し方は別スキル（add-plugin）にする | スキルの一覧が短くなる |
| 13 | Plugin の受け口を段 2・3 で置くか | 置かない（段 7 で足す。2D の口は別に一覧） | 7 口は 3D の口・作り直しを避ける |

## 8. やらない事

- Studio（凍結中）の Genesis.flix・ジャンルのカード・同梱。解凍時に配る束に合わせて直す。
- engine の pub を足す事（足すなら §7 #9 で個別に相談）。Plugin の仕組みの本体（別計画）。ノベルのプラグイン化（別計画）。
- 別リポのゲームを磨き続けること（緑である範囲だけ・§5 の 6）。
- docs/migrations/ と plans/ の名前の直し（過去の記録）。
