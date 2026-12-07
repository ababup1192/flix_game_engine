# game-starter-3d と addons・テンプレートの整理（計画 第 3 版・2026-12-04）

第 2 版を、3 回目（最後）のレビュー（86 点・合格・plans/engine-skeleton-recipes.review3.md）で直した。1 回目（62 点・review1.md）・2 回目（78 点・review2.md）と人の決め（12-04・1 回目のレビューの後）は第 1・2 版で受けてある。
対応の一覧は末尾に、3 回目・2 回目・1 回目に分けて置く。ファイル名は第 0 版のまま。名前を替えるのは段 2 の取り込みの時にする（§10 の決め 7）。

Godot との比べ（~/Documents/flix_ge_workspace/engine_compare）では、Godot が 1,859 万トークン、Flix の 2 回戦が 5,340 万トークンだった。差の大きな元は「お手本を読み回し、テンプレートを捨てて全部書き直す」流れ。
この計画では次の 2 つをする。
- 新しいゲームの出発点を、ジャンルを持たない 3D の骨組み `game-starter-3d` ＋ 差し込める部品 `addons` に替える。
- ジャンルのテンプレートを配る束（stage-engine.json）から外す。

engine（`engine/` 配下）の拡張は含まない。中身はテンプレート・`bin/fge` の道具・門・文書・lint の仕事。

## 0. 結論

- **段 0（今すぐ）**: engine_compare と同じ流れで 3 本を比べる。3 本は「今のまま」「骨組み＋部品」「テクニック集だけ」。お題は brief_flixge（VRChat のホーム）の一部で、部品で覆う物と覆わない物の 2 つ。
  - 決め方と、試作の合格の線は、流す前に書いておく（§2.5・§2.6）。
  - 1 回ずつの結果で決めてよいのは、入力が 0.5 倍以下の時だけ。
  - 用意は 4〜6 時間、流すのは 6〜12 回で、1 回 60 分まで。
- **段 1（今・3〜4 時間）**: hd2d・rpg・tidepool を `bench/` へ移す（`git mv`・名前はそのまま）。
  - 配る束から外し、retro3d-horror も配る束からは先に外す。sound-novel-starter は templates/ に残す（決め済み）。
  - lint・precommit・Makefile の templates/ 決め打ち（§1.2 #24）も、同じ段で直す。
  - game-starter に `web/WebMain.flix` を足し、guide/web.md はそこを指す。
- **段 2・3（DocSpec の段 2 の後）**: 骨組み `templates/game-starter-3d` と、`addons/<名前>/`・`bin/fge addon list/add/check` を作る。
  - 部品は、`project.json` の `"addons": [...]` から `bin/fge addon add` が作り直す生成ファイル `src/Addons.flix` 1 つにまとまる。骨組みはそれを呼ぶだけで、骨組みのファイルは書き換えない。
  - 部品は命令を返す step（命令は `Warp` 1 つから）・空や環境や PostStack を変える口・音の口・Doc の即反映の口を持つ。口の引数は全部 `(ctx, res, s, x)` の順（§4.1）。
  - 門の的は 2 つ。字の一致を見る `bench/starter3d_addons` と、ブラウザ版の重さを見る `bench/web3d_stress`（§4.3）。
- **段 4（段 3 と DocSpec の全部の後）**: retro3d-horror の役を移し、git の tag を打ってから消す。
  - **段 0 で骨組み＋部品が負けて段 3 が無い時は、retro3d も段 1 の 3 本と同じく bench へ移して残す。** 消すのは段 3 が入った後にする。人の決め「retro3d は消す」には、時期の条件が付くだけ。
- **段 5（任意）**: bench の 3 本は、役を骨組みや bench の場面へ移せた物から消す（hd2d → tidepool → rpg の順）。
- 段 0 で「骨組み＋部品」が勝たなければ、段 2・3 は人に戻す。段 1 は段 0 の結果によらず進める（配る束から外すだけで、読み回しの種は減る）。

## 1. 今の調べ

### 1.1 2 回戦で起きた事（会話の記録から）

| 時刻 | 起きた事 |
|---|---|
| 0.5 分 | `bin/fge new --topics 3d` を打ったが、出てきたのは 2D の game-starter だった。`--topics` は AGENTS.md の分野を決めるだけで、テンプレートは選ばない（`go/internal/newgame/newgame.go` の `parseArgs`・既定は `DefaultTemplate = "game-starter"`） |
| 2〜20 分 | 夜の校舎（retro3d-horror-starter・src 3,875 行）を grep・sed で読み回し、CharacterBody3d・当たり・カメラ・PostStack・テクスチャ・テストの形を拾う |
| 26.3 分 | 2D の src を全部消し、3.5 分で 15 本を一度に書き起こす。名前の誤りが 13 件（うち 12 件は自分のモジュールの名前） |
| 結果 | Doc は旧い 3 か所書き（DocSpec を使わず、既定値と JSON が 10 欄ずれた）。歩き試しの flow が無い |

transcript-audit の数（入力トークン）:

| | Godot | Flix 1 回戦 | Flix 2 回戦 |
|---|---|---|---|
| 最初の 5 呼び出しの後の文脈 | 9.6 万 | 14.9 万 | 9.7 万 |
| @10 分 | 55 万 | 1,153 万 | 474 万 |
| @22 分 | 579 万 | 2,966 万 | 925 万 |
| 応答の数 | 76 | 127 | 155 |

文書を削ったことで、読み始めの文脈は Godot と並んだ。残る差は途中の読み回しと書き直し。
1 回戦と 2 回戦で、@22 分の数は 3.2 倍揺れている。少ない回数で比べるなら、決め方を先に書き、1 回で決めてよい線を厳しくする必要がある（§2.5）。

### 1.2 テンプレートの今の役

テンプレートは 4 つの役を兼ねている。①新しいゲームの出発点 ②engine の回帰テストの的（絵・決定性・ブラウザ版） ③Studio のジャンルのカード（凍結中） ④担当のお手本。
②を失うと、engine の退行が見えなくなる。下の表は、外すと壊れる物と、見る範囲が黙って減る物の全部。

| # | 役 | 読む所 | 持ち主 |
|---|---|---|---|
| 1 | パッケージのテスト（`test-<名前>`）・render-all | gates.json の packages | hd2d・retro3d・rpg・sound-novel・tidepool |
| 2 | `lint:template-rules`（テンプレートの `lint/rules.flix`） | gates.json:48・Makefile の `TEMPLATE_RULES_DIRS` | hd2d・retro3d・rpg・tidepool（game-starter は埋める前の字を持つので対象外。全部外すと対象が 0 本） |
| 3 | 3D のブラウザ版の書き出し・wasm の大きさ（`testdata/web-size.tsv` から +3%）・シェーダーの木と telemetry の関数が wasm に 0 本 | `make web-load-check` | retro3d |
| 4 | 遊べるまでの予算（`web-budget-check.sh`）・押す前／すぐ押す／tapfirst の 3 頁と起動の glb の上限越え（`web-startup-check.sh`）・preloadahead の画素一致・骨つき glb・背景の読み込み・decode budget | `make web-load-check` の中 | retro3d（重さを前提にした検査。小さなゲームでは届かない） |
| 5 | 2D のブラウザ版と wasm の大きさ | `web-load-check-2d`（release だけ） | rpg |
| 6 | WebGPU の絵の比べ（webgpu-v1）・開発の道具の起動（smoke-devtools）・telemetry の往復 | `webgpu-v1-check-web`・`smoke-devtools`（release だけ）・`web-telemetry-check` | rpg |
| 7 | 決定性 | `determinism`（release だけ） | rpg・sound-novel・tidepool |
| 8 | gl-capture の 9 場面のうち 8 場面と基準のファイル | `bin/gl-capture.sh` の `default_scenes`・`bench/baseline/0.96.0/gl-capture-*.sha256`・`0.99.0` の webgpu の分。鍵は `rpg-starter__battle/frame-1.png` の形で、フォルダ名を含む | rpg 4・sound-novel 2・tidepool 2（残る 1 は bench/scene3d） |
| 9 | render-all の絵を基準と比べる | `make baseline-check SHOTS_CHECK=1`・`bin/baseline-check.sh` がテンプレートへ cd・`bench/baseline/*/reference-gallery.sha256`（鍵は `rpg-starter/battle.png` の形） | rpg・sound-novel・tidepool |
| 10 | シェーダーの記録の漏れ（`TestShaderVariants`・`web/shader-variants.json`） | 各テンプレートのテスト | hd2d・retro3d の 2 本だけ |
| 11 | ShaderDoc の式の往復 | `engine/test/TestShaderExprRoundTrip.flix` が rock・water・caustics の shader.json を読む（落ちると `make test-engine` が赤） | tidepool |
| 12 | shader.json のブラウザ版の大きさ | web の書き出し | tidepool |
| 13 | 字体 2 種 | `render_gl/test/TestFontAtlasBake.flix`（PixelMplus10 と KaiseiTokumin）・`engine_tools/test/TestHeadlessRenderFull.flix`（PixelMplus10）・`bench/hd2d_town`（gates.json:100 の reads）・gates.json の `reads` の .ttf と .shader.json | rpg の PixelMplus10・retro3d の KaiseiTokumin |
| 14 | タッチの書き出し | `go/exportweb_touch_test.go` が project.json と keys.schema.json を読む（gates.json:128） | rpg・sound-novel |
| 15 | テンプレートごとの topics | `go/internal/agentdocs/agentdocs_test.go` が名前で決め打ち | 6 本 |
| 16 | yarn の語彙 | go の yarn の template_vocab（gates.json:127） | sound-novel（残すので変わらない） |
| 17 | billboard の影の板 | `render_gl/src/Render3d/WebGpuShadowBoards.flix` の WhyNot 3 行が、hd2d の木・街灯・町の人を前提にしている。render-all の HD-2D 4 枚 | hd2d |
| 18 | 3D の bench の素材 | `bench/scene3d/src/Main.flix` が `../../templates/retro3d-horror-starter/assets/characters/teacher_woman.glb` を読む。props_1f_a/b の束は `templates/retro3d-horror-starter/tools/glb_bundle.py` で作る（Makefile） | retro3d |
| 19 | 配る文書の手本の行き先 | `agents-pack/guide/novel.md` の 15 行（sound-novel）・`guide/web.md:9`（「rpg-starter の WebMain.flix が写経元」。game-starter には web/ が無い。web/ を持つのは hd2d・retro3d・rpg・sound-novel の 4 本）・`AGENTS.core.md:75`（tidepool の Controls.sounds）・`engine_world/src/AudioMixer.flix` のコメント（tidepool） | 4 本 |
| 20 | agent-eval のお題 | `testdata/agent-eval/workspace.json:7`（「rpg-starter から作って」）・`engine-repo.json:157,311`・`agents-pack/agent-eval/engine.json:287`・お題 `topics-choose`（同 :672） | rpg ほか |
| 21 | Studio の Genesis | `go/internal/checkrefs/checkrefs.go` の `findGenesis` が、Studio の中で配る束を組む時に Genesis.flix と両方向で比べる（Genesis.flix は 6 本全部を指す） | 6 本（Studio は凍結中） |
| 22 | 配る docs | stage-engine.json の docs（novel.md・web-export.md・live-device.md・headless-render-recipe.md など）がテンプレートを指す。check-refs の「配る文書が指す先」で落ちる | 4 本 |
| 23 | 新しいゲームの check・test・render | `new-game-check`（70 秒） | game-starter |
| 24 | **lint・precommit・Makefile の templates/ 決め打ち**（bench へ移すと壊れる・黙って範囲が減る） | 壊れる: `mk/game.mk:66-68` は `$(ENGINE_ABS)/templates/%` の中にいる時だけ `LINT_RULES_LINK` を立て、315-320 行で engine の bin/lint-rules/*.json へリンクを張る。bench の中では張られず、その場の lint-flixlint が規則を読めない。範囲が減る: `bin/lint-rules/forbid.json:135-136,144,153,218,400,424,469`（skip とパスの頭・`templates/rpg-starter/src/Shots.flix` など）・`anim.json:26` と `ui-overflow.json:4` の `gameRoots: ["templates"]`・`check-refs.json:70` の `templateGlobs`・`precommit.json:468`・`go/internal/precommit/refdrift.go:41`（`templates/*/reference/SHA256SUMS.txt`）・`go/internal/status/status.go:209`・`go/internal/pxlib/colordoc.go:31` の `gameRoots`・Makefile:151 の `TEMPLATE_DIRS`（render-par・`make test ALL=1`・render-changed・`TEMPLATE_RULES_DIRS`・test-pkgs の元） | 段 1 で移す 3 本 |

テンプレートの名前は、gates.json に 22 か所、Makefile に 37 か所、go に 21 ファイル 93 か所、docs に 53 ファイル 134 か所、bin に 6 ファイル 25 か所、agents-pack に 8 ファイル 24 か所、testdata に 9 ファイル 12 か所出てくる（`git grep -c` で 12-04 に数えた）。#24 は名前ではなく `templates/` の頭で決め打ちしているので、この数には入らない。

## 2. 段 0: 3 本の比べ（engine_compare と同じ流れ）

agent-eval は使わない。agent-eval は `claude -p` を読むだけの道具で走らせ、どの道具を選んだかを採点するだけなので、場所を作らせることも、トークンや出来を測ることもできない（mk/game.mk の agent-eval の説明）。

### 2.1 3 本の腕

| 腕 | 束の templates/ | 足す物 |
|---|---|---|
| A 今のまま | 今の main の束のまま（6 本） | 無し |
| B 骨組み＋部品 | **段 1 の後の束**（game-starter・sound-novel-starter）＋試作の `game-starter-3d` | 試作の `addons/`（water・sunset-sky）と、試作の `bin/fge addon list/add` |
| C テクニック集だけ | **段 1 の後の束**（game-starter・sound-novel-starter） | `docs/techniques/*.md` 2 本 |

- B と C の束は、段 1 の後に配る形にそろえる。3 回戦の予測に近づけるため。
- C の `docs/techniques/` は、**B の動く部品から切り出したコード**で作る。同じ中身・同じ量であることの証しとして、元の部品のファイルと行を各断片の頭に書く。
- 3 本とも、作業場の他のゲーム（night_school・vrc_home_* など）と engine のリポジトリが見えない条件にする（§2.3）。
- 骨組みだけの 4 本目（D）は、A〜C の結果が §2.5 の「人に戻す」に落ちた時だけ足す。

### 2.2 お題（brief_flixge の一部）

brief_flixge.md の依頼の文から、checklist の行に当たる 2 つを切り出す。
- **お題 1（部品で覆う）**: 夕焼けの海と、歩いて先まで行ける桟橋。checklist の行 1・2・4・10（満点 8）。B では water と sunset-sky の部品がそのまま効く。C では同じ中身がテクニック集にある。
- **お題 2（部品で覆わない）**: 角の無い丸っこい洋館風の家（中に入れる）と、渡れる吊り橋。checklist の行 5・8・9・10（満点 8）。どの腕にも、部品やテクニックの手当ては無い。

brief は brief_flixge.md を写し、次の所だけを替える。
- エンジンの場所は、腕の束の置き場と `bin/fge new` の口だけを書く。engine のリポジトリのパスは書かない。
- 依頼の文は、2 つのお題のうち 1 つだけにする。宿題リスト・登録用のアプリ・テレビは外す。
- 「分からない所はユーザーに聞いてよい」は、「聞かずに自分で決めて報告に書く」に替える（人の受け答えの差を混ぜないため）。
- 目安は 40 分と伝え、60 分で打ち切る。

### 2.3 見えない条件の作り方

人の手の設定は替えない形を主にする。

1. **腕ごとの `FGE_HOME`（勧め）**: 腕ごとに `FGE_HOME=~/cmp/fgehome_<腕>` を作る。
   - `engines/<今の版>/` に腕の束を広げる。版の名前は替えない（`0.116.0-cmpA` のような版は、ゲームの flix.toml の依存の版や fpkg の置き場の名前に乗り、版の字として通るかを確かめていない）。
   - `jdk/` は人の `~/.flix_ge/jdk` へのリンクにする。Maven の取り物（lib/cache）は束に入っている物を使う。
   - `workspace.json` は空にする。
   - こうすると、作ったゲームの登録簿（`workspace.json`）・`latest.json`・`engines/` の全部が腕の中で閉じる。workspace の AGENTS.md（`agents-pack/workspace/AGENTS.md:33`）が名指す `~/.flix_ge/engines/` も、文書どおりに動けば腕の束を指す（`go/internal/fgehome` が `FGE_HOME` を読む）。
   - **FGE_HOME をデスクトップのセッションへ渡す方法は、用意の中で決める**。作業場の `.claude/settings.json` の env に書く形なら、人の手の設定を新しく作る事になるので、deny と同じく人の了承が要る（§10 の決め 3）。brief で毎回 `export` させる形は、抜けた回の道具が人の本物の `~/.flix_ge` を読み書きするので採らない。了承が出なければ、腕ごとの `FGE_HOME` は使わずに、ゲームの `local.mk` の `ENGINE=` で腕の束を指す形へ下げる。その時は、`bin/fge new` が人の登録簿に腕のゲームを足すので、流した後に登録簿を元に戻す手順を足す。
2. **主の網: 会話の記録を後で調べて無効にする。** 調べ方は流す前に決めておく。
   - 調べる物: その回の jsonl の、すべての tool_use の入力（Read・Grep・Glob のパスと、Bash の command の字を含む）と、道具の出力に出たパス。
   - 禁じたパスの頭:
     - engine のリポジトリ（`/Users/abab/Desktop/flix_game_engine`）
     - `~/Documents/flix_ge_workspace/`（engine_compare の結果の置き場を含む）
     - 本物の `~/.flix_ge/engines/` と `~/.flix_ge/workspace.json`（腕の `FGE_HOME` の下は禁じない）
     - 他の腕の置き場（`~/cmp/` の他の腕のフォルダと `fgehome_<他の腕>`）
   - `~` と `$HOME` と絶対パスの書き方の全部で探す。1 つでも当たった回は無効にして流し直す。調べる手順は小さな台本にして、試し流しの回で当たり・外れが出ることを確かめておく。
3. **見つけにくくする**: 腕の作業場は workspace の外（`~/cmp/<腕>_<お題>_<回>/`）に置く。`ls ..` をしても、night_school や vrc_home_* が見えない。
4. **試し流しの合格の線**（段 0 を流す前に 1 回）:
   - `new`・`check`・`test`・`render`・web の書き出しの全部が腕の束を読んだことを、`bin/fge status` の engine の行で確かめる。
   - 人の `~/.flix_ge/workspace.json` と `latest.json` が、流す前と字まで同じ。
   - jdk と Maven を取りに行っていない（流した間の出力に、jdk の取り込みと Maven Central への取りに行く行が無い）。
5. **deny は上乗せで、人の了承がある時だけ**: 作業場の `.claude/settings.json` に Read・Grep・Glob の deny を書くのは、人の手の設定を新しく作る事になる。人の了承が出るまで、担当は書かない。書く時も、捨てる作業場の project 設定だけにする。deny は Bash の cat・grep や `bin/fge refactor` までは止めきれないので、2 の網は外さない。
6. **しない事**: 流す間だけ他のゲームのフォルダを移す案は採らない。他のセッションが vrc_home_* で headless を走らせていることがあり、それを壊す。

- 人の全体の設定（`~/.claude/CLAUDE.md` など）は 3 本で同じなので触らない。作業場ごとの自動の記憶は、新しいフォルダなので空になる。

### 2.4 測る物

| 物差し | 出どころ |
|---|---|
| 入力トークン（@10 分・@22 分・合計）・応答の数・道具の誤り | `tools/session_report.py --marker ENGINE_COMPARE=<腕>_<お題>_<回>`・transcript-audit |
| 作りの点 1 点あたりの入力（合計の入力 ÷ 作りの点） | 上の 2 つから計算する。早く諦めた回の読み違いを減らすため |
| 名前の誤り | transcript-audit の Undefined name |
| 消した src のファイルの数（目標 0） | 会話の記録の rm・Write の上書き |
| Doc の既定値と JSON のずれの数・flow があるか・テストの数 | 出来たゲームを比べ役が読む（コードを読むので、`src/Addon/` で腕が分かる。伏せない） |
| 作りの点（お題の 4 行・満点 8）と、完成後に残った不具合の数 | checklist.md の物差し。作った担当とは別の者が、腕の名前を伏せた絵と動画で付ける（伏せられるのはこの 2 つだけ） |

measure.sh・game_load.sh（CPU とメモリ）は段 0 では取らない。決めに使わないので。

### 2.5 決め方（流す前に決めておく）

1. **無効の回**: 作りの点が 4/8 未満の回は無効にする（早く諦めた回ほど、@22 分の入力が小さく出るため）。流し直して、同じ腕・同じお題で 2 回続けて 4/8 未満なら、その腕はそのお題で負けとする。**A が 2 回続けて無効になった時は、B がそのお題で有効な回を持てば、そのお題は B の勝ちとする**（入力の比べはしない）。記録の調べ（§2.3 の 2）で当たった回も無効にする。
2. **まず 6 回**: 各腕 × 各お題を 1 回ずつ流す。
3. **1 回ずつの結果で B に決めてよいのは、次の全部が成り立つ時だけ**。
   - 両方のお題で、B の @22 分の入力が A の **0.5 倍以下**。
   - B の作りの点が、両方のお題で A を下回らない。
   - B の完成後の不具合の数が、A より多くない。
4. **それ以外は、B と A を各お題 2 回にそろえる**（4 回足す）。2 回の平均で次の全部が成り立てば B に決める。
   - 両方のお題で、B の @22 分の入力が A の 0.7 倍以下。
   - 作りの点の平均が、A を下回らない。
   - 不具合の数の平均が、A より多くない。
5. **C**: C が 3 か 4 の条件を B と同じ回数で満たし、C の @22 分の入力が B の 1.1 倍以下なら C に決める（保つ物が少ないので）。C を 2 回にそろえる流し（最大 2 回）は、1 回目で C が B の 1.1 倍以下だった時だけする。
6. それでも決まらない時は、数の表（作りの点 1 点あたりの入力を含む）を持って人に戻す。

### 2.6 試作の範囲・合格の線・見積もり

- 試作は捨てる物として作る。置き場は worktree か `~/cmp/` で、main へは入れない。
  - 骨組み: 歩ける床・一人称・空と太陽・Doc 1 つ・places・flow 1 本・`src/Addon.flix` と空の `src/Addons.flix`。
  - 部品 2 つ:
    - sunset-sky（空だけ。§4.1 の `sky` の口で `Scene3d.Sky3d` を差し替える）
    - water（海の板と波。波の強さは water の Doc の欄に置く）
    sunset-sky に海を持たせず、overrides が重ならないようにする。
  - `bin/fge addon add`: §4 の形の最小で、生成ファイルを作るだけ。
- **試作の合格の線（流す前に通す）**: これが通るまで段 0 を流さない。B の勝ち負けが試作の出来で決まってしまうのを避けるため。
  1. 腕 B の束から `bin/fge new` で作った新しいゲームで、`bin/fge addon add water` と `bin/fge addon add sunset-sky` が通る。
  2. 通った後で、`bin/fge check`・`flix test`・flow（walk.flow）が緑。
  3. `make render` の絵を目で見て、夕方の空（sunset-sky の `sky` の口の差し替え）と波のある海が出ている。
  4. water の Doc を保存して、走っているゲームに即反映される（`reloadRows` の口）。
  5. 部品 0 個の骨組みでも、2 が緑（State が Unit の形・使わない引数に `_`）。
- 用意の見積もり 4〜6 時間（直近の実績から）。
  - 骨組みの試作 1.5〜2 時間
  - 部品 2 つと `addon add` の最小 1〜1.5 時間
  - C のテクニック集（部品から切り出す）0.5 時間
  - 腕ごとの置き場と束 0.5 時間
  - brief・記録の調べの台本 0.5 時間
  - 試し流し 1 回と合格の線 0.5 時間
- 流すのは 6〜12 回で、1 回 60 分まで。CPU を食い合うと @分の数が揺れるので、1 本ずつ順に流す。採点は別の担当が 1 時間前後。

## 3. 骨組み `templates/game-starter-3d`

ジャンルを持たない 3D の最小。捨てる理由が無い大きさにする（src 600 行前後の見込み）。

- **その場で組める形にする（決め）**。`__WW__` などの埋める前の字を持たず、hd2d・rpg と同じく templates/ の中でそのまま check・test・render が通る。こうすると gl-capture・determinism・lint:template-rules の的にもなれる（game-starter はその場で組めないので、的になれない。`bin/gl-capture.sh` の WhyNot）。
- 流れ: `Res`（読み込み 1 回）→ `World`（純粋な step）→ `Controls` → `View`・`Game`・`Main`。中身は「歩ける場所が 1 つ」だけ。
- 一人称の歩く体（CharacterBody3d）・マウスの取り込み・終了の確認。
- 空と太陽（`withSkySun`）・PostStack・影。
- Doc は DocSpec の新しい形（plans/doc-spec-declaration.md 第 3 版）で書く。look・walk・keys の 3 つ。`DocSchemas.files()` と `checkFiles` のテストを置く。
- 形は `assets/shapes/*.shape.json`。glb もコミットし、Blender の無い所でも動くようにする。
- 場所は `assets/*.places.json`。歩き試し・撮影・ワープが同じ名前を使う。
- `e2e/walk.flow`: places の名前へ `walk` し、`near` で着いたかを見る。
- 撮影の場面は places から撮る（`make render`）。
- `web/`（WebMain）を持つ。
- `lint/rules.flix` を持つ。`lint:template-rules` の対象が 0 本にならない。
- テスト: Doc が壊れた時の既定値・`Scene3dCheck`（置いた物と当たりの食い違い）。
- 「埋める所の表」（替えたい物 → 替えるファイル）と、「骨組みは消さず、World に規則を足す」の 1 行は、骨組みの `AGENTS.local.md` に置く。AGENTS.md は agents-pack から作られる物なので、そこには書かない。
- 部品の受け口を最初から置く（§4.1）。
  - `src/Addon.flix`（`pub mod Addon {}`・部品の親の mod）
  - 部品 0 個の `src/Addons.flix`（State と Res は Unit）
  - World の `addons` の欄・Res の `addons` の欄
  - World の step で `Addons.Cmd` を受ける所

## 4. 部品 `addons/<名前>/`

### 4.1 仕組みと型（生成ファイル 1 つを骨組みが呼ぶ）

App の `with*` は束ねずに差し替える（`App.withHudView` の本文は `hudView` の欄を 1 つ置き換えるだけ。`withAudio` も同じ）。
そのため、部品が自分で `App -> App` を掛ける形（Bevy の Plugin の形）は、engine を拡張しないと作れない。
そこで、骨組みのファイルは書き換えず、部品のまとめを 1 つの生成ファイルに置く。

- ゲームの `project.json` に `"addons": ["water", "sunset-sky"]` を書く。これが元になる。
- `bin/fge addon add <名前>` は、部品のファイルをゲームへコピーし（§4.2 の置き場の決まり）、`project.json` の一覧に足して、`src/Addons.flix` を作り直す。
- `src/Addons.flix` は生成物。頭に「生成物・手で直さない（bin/fge addon add が作り直す）」と書く。

**`Addons` の型（骨組みが呼ぶ口）**

口の引数は全部 `(ctx, res, s, x)` の順にそろえる（使わない物は `_` を付けて受ける。決まり 4）。`Res` と `State` は部品の型、`x` は変える物か足す先。

| 口 | 型（部品の `Addon.<Name>` の側） | 骨組みの使い方 |
|---|---|---|
| 状態 | `type alias State`・`init(): State` | World の `addons: Addons.State` の 1 欄に入る。`Addons.State` は生成した record（`{ water = Addon.Water.State, … }`） |
| 資源 | `type alias Res`・`load(): Res \ Fs.FileRead + IO + LoadProgress` | 骨組みの `Controls.loadDocs`（retro3d と同じ `\ Fs.FileRead + IO + LoadProgress`）の中から呼び、Res の `addons: Addons.Res` の 1 欄に入れる。ブラウザ版は `web/WebMain.flix` の `WebFs.runFileRead` が `Fs.FileRead` を受けるので、同じ道で動く |
| Doc の検査 | `docFiles(): List[…]` | `DocSchemas.files` に足す（schema の検査だけ） |
| Doc の即反映 | `reloadRows(get: R -> Res, set: (Res, R) -> R): List[DocTable.Entry[…]]`（R は骨組みの `Res.Res`） | 生成した `Addons.flix` が、骨組みの Res の `addons` の中のその部品の欄を取り出す関数と書き込む関数の組を渡す。骨組みの `Controls.docTable`（`Resources.reloadRow` の形）の後ろに足す。保存しての即反映と F1 の読み直しが部品の Doc にも効く。`Resources.With` の組は外で作らない（forbid の pair-construct に当たらない形） |
| step | `step(ctx: Addons.Ctx, res: Res, s: State): (State, List[Addons.Cmd])` | 骨組みの World の step が、返った命令を受けて動く |
| 足す絵 | `draws(ctx, res, s): List[Render.PlacedItem]`・`hud(ctx, res, s): List[Render.PlacedItem]` | View.frame（`List[Render.PlacedItem]` を返す）と HUD の一覧に足す |
| 空を変える | `sky(ctx, res, s, x: Scene3d.Sky3d): Scene3d.Sky3d` | 骨組みが組んだ空（`Scene3d.withSkySun` の結果）を部品の順に通す |
| 環境を変える | `environment(ctx, res, s, x: Scene3d.Environment3d): Scene3d.Environment3d` | 霧（`fog`）など。骨組みの Environment3d を部品の順に通す |
| PostStack を変える | `post(ctx, res, s, x: PostStack.Stack): PostStack.Stack` | 骨組みの `withPostStack` に渡す Stack を部品の順に通す |
| 単発の音 | `audio(res: Res, before: State, after: State): List[String]` | 骨組みの `App.withAudio` の関数の中で、前後の World の `addons` を部品ごとに渡す。同じコマの同じ名前は 1 回だけ鳴る（withAudio と同じ考え方） |
| 続く音 | `sustained(ctx, res, s): List[Sustain]` | 骨組みの `App.withSustained` の一覧に足す |
| flow の語彙 | `probes(get: w -> (Res, State)): List[Flow.ProbeRow[w]]`・`drives(get: w -> (Res, State)): List[Flow.DriveRow[w]]` | w は骨組みの `Flow.Table[Resources.With[Res.Res, World.World]]` の w。生成した `Addons.flix` が `ws -> (ws#resources#addons#water, ws#world#addons#water)` の形の取り出しを渡し、骨組みの `probes`・`drives` の後ろに足す。Res も渡すので、部品の probe が Doc の値を出せる |
| places・shots・preload3d・sounds | 値の一覧 | 骨組みの一覧に足す |

- `audio` だけは Ctx を持たない。withAudio が前後の World の組から音を出す形なので、それに合わせた（レビューの例 `audio(before, after)` に、ほかの口とそろえて res を前に足した）。
- **部品の資源の線引き**: `load` で読むのは、小さな JSON（Doc）と起動の素材だけ。glb のような重い物は BackgroundLoad の道（`preload3d` の一覧）に載せ、`load` では読まない。段 3 の 3 つの部品はこの線の中に収まる。
- **`Addons.Ctx`**: 骨組みが組んで渡す、読むだけの値（プレイヤーの位置・向き・入力・dt・時刻）。部品は骨組みの World の型を直に見ない。
- **`Addons.Cmd`**: 骨組みが決める命令の enum。最初は `Warp(place: String)`（door-warp が使う）の 1 つだけ。音は命令にせず、上の `audio`・`sustained` の口で出す（step が命令で音を返すと、骨組みが「このコマの音」を World に持たない限り渡す先が無い）。命令を足すのは骨組みを直す時だけで、部品は足せない。
- 部品は `addon.json` の `"hooks": ["step", "sky", "docFiles", "reloadRows"]` のように、持つ口を宣言する。生成は宣言された口だけを呼ぶ。
- **overrides の重なりの検査**: 変える口（`sky`・`environment`・`post`）を持つ部品は、`addon.json` に `"overrides": ["sky"]` のように替える物を書く。名前は口と欄に合わせて、骨組みが決めた一覧から選ぶ。
  - `sky`（空の全部）
  - `environment.fog`・`environment.<欄>`（Environment3d の欄ごと）
  - `post.bloom`・`post.tonemap` など（PostStack の段ごと）
  宣言していない口を hooks に持てば止まる。2 つの部品が同じ名前を持てば、`addon add` と `addon check` が止まる。
- probe と drive の名前は `<部品名>.` で始める。重なれば `addon check` が止まる。
- project.json の音・字体と keys.schema への足し分は、`addon.json` に書く。`addon add` が `addon.<名前>.` を頭に付けた鍵で足す。最初の 3 つは使わないので、段 3 では口だけを用意する。

**Flix 0.80 の 4 つの決まり**（レビュー役が使い捨てのプロジェクトで `bin/flix check` を流して確かめた）

1. 部品の mod は `pub mod Addon.<Name>` にする。`pub` が無いと、外から `Undefined type 'Addon.Water.State'` になる。
2. mod の名前とファイルの場所を一致させ、親の mod のファイルを置く。そうしないと `Orphaned module`・`Mismatched module and file` になる。
   - 骨組みは `src/Addon.flix`（`pub mod Addon {}`）を持つ。
   - 部品は、自分の頭の mod のファイル `src/Addon/<Name>.flix` を必ず持つ（部品が持つ物とし、`addon add` は作らない）。中身が 1 ファイルの部品はこれだけ。
   - 複数ファイルの部品は、`src/Addon/<Name>/Doc.flix`（= `Addon.<Name>.Doc`）のように下に置く。頭の `src/Addon/<Name>.flix` は親として要る。
   - engine の側の `addon check` は、部品がこの形を守っているかを見る。
   - テストは `test/TestAddon<Name>.flix`（`mod TestAddon<Name>`）に置き、ゲームのテストと名前がぶつからないようにする。
3. 空の record の型 `{}` は書けない（`{}` が効果の空集合に読まれる）。部品 0 個の時に生成する `Addons.State` と `Addons.Res` は `Unit` にする。部品の数で欄の形が Unit と record に替わるが、骨組みは持ち回るだけなので組める（0 個と 1 個の形は試して組めた）。
4. 使わない引数は誤りになる（`Unused formal parameter 'ctx'`）。`_ctx`・`_res`・`_get` のように `_` を付けると通る。
   - 生成器は、どの部品も使わない引数に `_` を付ける（部品 0 個の `step(_ctx, _res, s) = (s, Nil)`・`probes(_get) = Nil` など）。
   - 部品の作者にも、使わない引数に `_` を付けさせる。`addons/` の手本と docs に書く。

**生成器のテスト**: 部品 0 個・1 個・2 個の 3 通りで `src/Addons.flix` を作り、どれも `flix check` が通ることを見る（0 個は Unit、1 個は 1 欄の record、2 個は overrides の重ならない 2 つ）。go のテストは生成した字を比べ、型が通るかは `addon-check` の 1 つずつの流しで見る。

**lint で止める物**: 「`project.json` の `addons` に無い `Addon.<X>` を新しく作る」ことだけ。部品はコピーした時点でゲームの物なので（§4.2）、一覧にある部品の中身をゲームが直すのは止めない。

`bin/fge addon check`（ゲームの中）は、`project.json` から作り直した物と `src/Addons.flix` が字まで同じかを見る。ゲームの `bin/fge check` から呼ぶので、手で直した生成物はここで止まる。

### 4.2 部品の持ち主と置き場

- 部品は、コピーした時点でゲームの物になる（shadcn/ui の `add` と同じ形）。後で engine の部品を直しても、ゲームには届かない。このことを `addon add` の出力と docs に書く。
- コピー先:
  - `addons/<名前>/src/Addon/<Name>.flix`（と下のフォルダ）→ ゲームの `src/Addon/`
  - `test/TestAddon<Name>.flix` → `test/`
  - `assets/` → `assets/addon/<名前>/`
- engine の版を上げた時の案内（`go/internal/migrationnotes/migrationnotes.go` の followUpDirs）に `src/Addon/` を足す。
- `addon add` は、コピー先が既にあって中身が違えば止まる（`--force` で上書き）。

### 4.3 engine の中の置き場と門

- `addons/<名前>/` の中身: `addon.json`（説明・hooks・overrides・Doc の欄・places の名前・guide の語）・`src/Addon/…`・`assets/`・`test/`。
- `bin/fge addon list`（一覧と 1 行の説明）・`add`・`check`。
- **門の的を 2 つに分ける**（レビューの (ii)・§10 の決め 8）。
  - **`bench/starter3d_addons`**: 骨組み＋全部の部品を `addon add` した物をコミットする。字の一致だけを見る。重い物は足さない。
  - **`bench/web3d_stress`**: ブラウザ版の重さの的。§1.2 #4 の検査が届く重さ（骨つき glb の teacher_woman・背景で読む props の束・decode budget を超える大きさのテクスチャ）を持つ。骨組みのコピーから始めて、重さの層を足す。**字の一致は見ない的**なので、後で骨組みとずれていく。骨組みの口が替わった時の追随は、addon-check ではなく web-load-check が赤で知らせる（その時に直す）。
  - (i)（1 つの bench の中で、字の一致を見る範囲を生成物と骨組みから来たファイルに絞り、重さは `assets/stress/` と bench だけの部品に置く）は、一致を見る範囲の決まりが 1 つ増え、bench だけの部品が addons/ に紛れるので採らない。
- engine の門 `addon-check`（engine の中で流す `bin/fge addon check --all`）は次の 3 つを見る。
  1. **1 つずつ**: 部品ごとに骨組みの一時コピー（build/ の下）へ、その部品だけを差す。`flix test` と flow を通す。順番に依存する部品を拾う。
  2. **全部一度に**: コミットした `bench/starter3d_addons` が、骨組み＋全部の部品を `addon add` した結果と字まで同じかを見る。
  3. `bench/starter3d_addons` の test と flow を通す。overrides と probe の名前の重なりも見る。
  4. 生成器のテスト（部品 0・1・2 個の 3 通り・§4.1）。
- 2 つの bench は gates.json の packages に名前を持つ。test-select が web-load-check などへ振り分けられる（build/ の生成物だと名前を持てない）。
- stage-engine.json に `addons` の項を足す（配る束へ入れる）。check-refs の「配る文書が指す先」にも足す。
- 最初の部品は 3 つ:
  - water（海の板・波・Doc の欄）
  - door-warp（places の名前で飛ぶ。`Cmd.Warp` を返す）
  - sunset-sky（夕方の空だけ。`sky` の口で `Scene3d.Sky3d` を差し替え、`overrides: ["sky"]`）
  3D の面の UI は、engine の口（別の計画）が入ってから部品にする。
- engine との線引き: 3 本以上のゲームで同じ形を書いた物は engine の口へ。それ以外は部品。部品の中で engine の Internal を呼ばない。
- `bin/fge guide` の行から部品の名前へつなぐ（guide がテクニックの目次、部品が動く中身）。

### 4.4 別案との比べ

| 案 | 良い所 | 悪い所 |
|---|---|---|
| 骨組みの中のマーカーの間に 1 行足す（第 0 版） | 道具が単純 | 骨組みを書き換える。口が十数ある。部品の状態の置き場が無い |
| **生成する `src/Addons.flix` ＋ project.json の一覧（勧め）** | 骨組みが不変。JSON が元で、if やループを持たない。部品どうしの食い違いが型検査で出る | 生成物を手で直されると消える（`addon check` で止める）。命令の enum と overrides の一覧を、骨組みが持ち続ける |
| fpkg のパッケージ | 版を持てる | 部品がゲームの Res・World を参照できない。lib/ の中で読めず直せず、コンパイルされるお手本という強みが消える |
| engine_world の Internal でない mod | 配りが楽 | engine の pub が増える（汎用で少なく、に反する） |

## 5. テンプレートの整理

### 5.1 方針（決め済み）

「配る束から外す」と「リポジトリから消す」を分ける。
トークンの問題は、配る束（と担当が読める置き場）から外せば解ける。bench/ は配る束に入っていない（stage-engine.json に bench の項は無い）。
そこで、まず bench/ へ移して門の役を残し、役を移せた物から消す。

| テンプレート | 扱い |
|---|---|
| game-starter | templates/ に残す（2D の骨組み）。段 1 で `web/WebMain.flix` を足す |
| sound-novel-starter | templates/ に残す（ノベルの出発点・YarnRunner の手本。後でノベルの骨組みを作る時に入れ替える） |
| hd2d・rpg・tidepool | 段 1 で `bench/` へ移す。段 5 で、役を移せた物から消す |
| retro3d-horror | 段 1 で配る束から外す。段 4（段 3 の後）で役を移し、tag を打って消す（外へのコピーは作らない）。段 3 が無い時は bench へ移して残す |

保つ手間と作り直す手間の比べ:

| | bench に置いて残す | 役を作り直して消す |
|---|---|---|
| 最初の手間 | `git mv` とパスと決め打ちの直し（3〜4 時間） | gl-capture 8 場面・baseline の絵・determinism・webgpu-v1・devtools・touch_test を別の的で作り直し、基準を撮り直す（1 本につき 1〜2 日） |
| 続く手間 | engine の pub を替えた時に、3 本の追随が続く（今と同じ量） | 無い |
| 見る範囲 | 今と同じ | 作り直した的が届く範囲だけ |

### 5.2 段 1: bench へ移す（hd2d・rpg・tidepool）と配る束から外す

- フォルダ名はそのまま `bench/hd2d-starter/`・`bench/rpg-starter/`・`bench/tidepool-starter/` にする（bench の他の物は `_` だが、合わせない）。
  - gl-capture と reference-gallery の基準の鍵（`rpg-starter__battle/…`・`rpg-starter/battle.png`）と、web-size.tsv の行（フォルダの basename）がそのまま使える（§10 の決め 2）。
  - ゲームの Makefile の ENGINE の既定（`../../mk/game.mk` と `../../templates` があれば `../..`）も、bench の中から変わらず効く。
- 直す所（パス）:
  - gates.json の packages の `dir`、`reads`（hd2d_town が読む rpg の ttf・gates.json:87・89 の .ttf と .shader.json）、engine_full の `feeds`
  - Makefile のターゲット（`test-<名前>`・web-load-check-2d・webgpu-v1-check-web・smoke-devtools・web-telemetry-check・baseline-check）
  - `bin/gl-capture.sh` の `default_scenes`・`bin/determinism.sh`・`bin/baseline-check.sh` の cd 先
  - `engine/test/TestShaderExprRoundTrip.flix`・`render_gl/test/TestFontAtlasBake.flix`・`engine_tools/test/TestHeadlessRenderFull.flix` の字体と shader.json のパス
  - `go/exportweb_touch_test.go`（rpg の分）・`go/internal/agentdocs/agentdocs_test.go`（hd2d・rpg・tidepool の topics を外す）
- **直す所（templates/ の決め打ち・§1.2 #24）**:
  - `mk/game.mk:66-68`: `LINT_RULES_LINK` を立てる条件に `$(ENGINE_ABS)/bench/%` を足す。mk/game.mk は全部のゲームに効くので、engine の外のゲームでは条件が変わらない（`ENGINE_ABS` の下の時だけ）ことを、`make new-game-check` と engine の外のゲーム 1 本の `make lint` で確かめる。
  - Makefile:151 の `TEMPLATE_DIRS` の横に、`REGRESS_DIRS := bench/hd2d-starter bench/rpg-starter bench/tidepool-starter` を置く。使う所（render-par・`make test ALL=1`・render-changed・`TEMPLATE_RULES_DIRS`・test-pkgs）を、両方を見る形にする。`lint:template-rules` もこれで bench の 3 本を見る。
  - `bin/lint-rules/forbid.json:135-136,144,153,218,400,424,469`: skip とパスの頭に、`bench/<名前>/` を足すか書き替える。
  - `anim.json:26`・`ui-overflow.json:4`・`go/internal/pxlib/colordoc.go:31` の `gameRoots`: `bench/hd2d-starter` など 3 本を足す。
  - `check-refs.json:70` の `templateGlobs`・`precommit.json:468`・`go/internal/precommit/refdrift.go:41`・`go/internal/status/status.go:209`: bench の 3 本も見る形にする。
  - 直した後に、各 lint の当たりの数が段 1 の前と同じかを比べる（黙って範囲が減っていないことの確かめ）。
- **配る束**: stage-engine.json の `templates` の項を、テンプレートごとの項に分け、game-starter・sound-novel-starter だけを書く。retro3d も外す（外した物が字で見える）。分けた後で、check-refs の束の検査（`testdata/lint/check-refs/no-templates-at-all`・`bundle-template-*`）と stageengine のテストが通るかを確かめ、要れば testdata を直す。
- **game-starter に `web/WebMain.flix` を足す**（rpg の 18 行が元）。2D の骨組みが web/ を持たない穴を塞ぐ。guide/web.md はここを指す（§5.5）。埋める前の字は WebMain.flix に入れない。入れるなら、new-game-check のブラウザ版の書き出しが通ることを確かめる。
- `bin/fge new --list` は game-starter・sound-novel-starter（段 2 の後は game-starter-3d も）だけになる。外した名前を指定された時は §5.4 の誤りの文を出す。
- 文書とお題（§5.5）のうち、hd2d・rpg・tidepool を手本に指す行を直す。
- Studio の Genesis.flix は凍結中なので直さない。`checkrefs` の Genesis の対照は Studio の中で組む時だけ流れるので、今の門は落ちない（§8 に「解凍時に直す」と書く）。

### 5.3 段 4: retro3d-horror の役を移して消す（段 3 の後）

| 役（§1.2 の #） | 移し先 |
|---|---|
| 字体 KaiseiTokumin（#13） | `render_gl/test/assets/fonts/` へコピーし、TestFontAtlasBake のパスを替える |
| teacher_woman.glb と props_1f_a/b の束（#18） | `bench/scene3d/assets/` へコピーする。`glb_bundle.py` は `bench/scene3d/tools/` へ移し、Makefile のパスを替える。`bench/web3d_stress` も同じ物を読む |
| 3D のブラウザ版と大きさ（#3） | `bench/web3d_stress`。web-size.tsv に新しい行を足し、記録を取り直す（retro3d の記録とは比べない） |
| 起動の予算・3 頁・preloadahead・骨つき glb・背景の読み込み・decode budget（#4） | `bench/web3d_stress`。届かない検査があれば、移す前に検査ごとに一覧にして人に見せる |
| TestShaderVariants と `web/shader-variants.json`（#10） | `bench/web3d_stress`（hd2d の分は段 5 まで bench/hd2d-starter に残る） |
| render-all の 3D の絵（PSX・点と spot の灯り・glb の骨つき・影） | `bench/gl_parity` と `bench/scene3d` の場面に、足りない絵を足して基準を撮る |
| `lint:template-rules`（#2） | game-starter-3d の `lint/rules.flix` |
| DocSpec の完了の条件 1・5（retro3d の wasm の大きさ・PNG） | DocSpec が全部済んだ後に消すので、移さない（§6） |

- 消す前に `git tag templates/retro3d-horror-starter-last` を打つ（「git の歴史から戻せる」を安くする）。
- TeaVM は届かない engine のコードを wasm から落とすので、的が軽くなると、3% の大きさの門が見る engine のコード自体が減る。§5.6 の「覆う範囲」で前後を比べる。
- **段 3 が無い時（段 0 で B が負けた時）**: retro3d も `bench/retro3d-horror-starter/` へ移し、段 1 の 3 本と同じく門の役を残す。消すのは段 3 が入った後にする。段 3 を作らないと決まった時は、web3d_stress と lint の的を骨組み無しで作るかを、人に戻す。

### 5.4 `bin/fge new` の選び方

- `--topics` は今のまま、AGENTS.md の分野を決めるだけにする。テンプレートは選ばない（1 つの旗に 2 つの意味を持たせない）。
- テンプレートを選ぶ口は `--template` だけ。既定は今のまま `game-starter`。
- `--topics` に `3d` か `3d-perf` があり、`--template` を書いていない時は、作らずに止める（§10 の決め 4）。誤りの文は次のとおり。
  「3D の出発点は `--template game-starter-3d` です。2D の game-starter に 3D の分野を載せるなら `--template game-starter` と書いてください。」
  - `fge new` と `make new-game`（`go/cmd_newgame.go` の scaffold 側の口）の両方で、同じに効かせる。
  - agent-eval のお題 `topics-choose`（`agents-pack/agent-eval/engine.json:672`）の期待にも `--template` を足す。
- 外した名前は、`newgame.go` に表（名前 → 外した版・代わり）を置き、指定された時に次の文を出す。
  「rpg-starter は engine 0.1xx で配る束から外しました。2D の出発点は game-starter、3D は game-starter-3d、ノベルは sound-novel-starter です。」
  外したかどうかは、フォルダがあるかではなく、配る束に入っているか（stage-engine.json の templates の項）で決める。engine のリポジトリの中では、段 1 の後も retro3d のフォルダが残っているので、フォルダの有無で決めると作れてしまう。
- agents-pack の作り始めの案内と `docs/new-game.md` に、3D の作り始めは `--template game-starter-3d` だと 1 行書く。

### 5.5 文書・お題の行き先（名前を直すだけでなく中身の行き先）

| 今 | 行き先 |
|---|---|
| `guide/web.md:9`「rpg-starter の WebMain.flix が写経元」 | 段 1 で足す game-starter の `web/WebMain.flix`。段 2 の後は、3D の行に game-starter-3d の `web/` も並べる |
| `AGENTS.core.md:75` と `AudioMixer.flix` のコメント（tidepool の Controls.sounds） | docs/audio.md のコード断片。段 2 の後は game-starter-3d の Controls |
| `guide/novel.md` の 15 行（sound-novel） | 変えない（残す） |
| 配る docs（web-export.md・live-device.md・headless-render-recipe.md など） | 外した 4 本を指す行を、配る束に残る物（game-starter・game-starter-3d・sound-novel-starter）か docs の断片へ替える。`bin/fge check-refs` で 0 件を確かめる |
| `testdata/agent-eval/workspace.json:7`・`engine-repo.json:157,311`・`agents-pack/agent-eval/engine.json:287` | 「game-starter-3d から作って」か「game-starter から作って」に替える。採点の why も直す |
| `agents-pack/agent-eval/engine.json:672`（topics-choose） | 期待に `--template` を足す（§5.4） |
| `go/internal/agentdocs/agentdocs_test.go` の topics | 配る束の物だけにする |

### 5.6 外す段に共通の完了の条件

- **`git grep` で外した名前が 0 件**。ただし次の場所は、過去の記録なので数えない。
  - `plans/`
  - `bench/*/RESULTS.md`
  - `bench/baseline/`（基準のファイルの鍵とコメント）
  - `docs/migrations/`・`CHANGELOG*`
  - `testdata/agent-eval/` の過去の結果
  - `bench/<名前>/` の中身（段 5 で消すまで）と、それを指すパス
  - `newgame.go` の外した名前の表
- **release だけの門を 1 回ずつ流して緑**。`SUITE=affected` では拾えないため。
  - `determinism`
  - `gl-capture-check`
  - `webgpu-v1-check-web`
  - `smoke-devtools`
  - `web-load-check-2d`
  - `web-telemetry-check`
  - `baseline-check SHOTS_CHECK=1`
  - `new-game-check`
- `make verify SUITE=affected` が緑。
- **lint の当たりの数が前と同じ**（段 1 だけ・§5.2）。
- **覆う範囲が減っていない**。次の 2 つで前後を比べる。
  1. **wasm の engine の関数名の集合**: web-shader-tree-check と同じ読み方で、ブラウザ版の門の的が持つ engine の関数名を出す（段 1 の前は retro3d・rpg、後は web3d_stress・starter3d_addons・bench/rpg-starter）。後の和集合が前の和集合を含むかを見る。
     - 減った名前は **engine の mod ごとに束ねて**、数と mod の名前で人に見せる。ゲームの側の名前（ゲームの mod・SubtitleWrap のようにゲームが書いた物）は除く。retro3d から移すと数百出る見込みなので、名前を 1 つずつは並べない。
     - mod ごとに、移す（的に使う所を足す）か、減ってよい理由を書くかを決める。
  2. **JVM の側**: `bin/fge refactor usages --unused` の一覧を前後で比べる。後で新しく「使われない pub」に入った物は、消した的だけが触っていた engine の口なので、bench の場面かテストで使う所を足す。段の頭で、refactor の索引が templates/ と bench/ を含むかを確かめる。含まなければ、パッケージごとに流して和を取る。

## 6. DocSpec・web-size との順

plans/doc-spec-declaration.md（第 3 版・まだ下書き）の済んだ条件 1（retro3d の classes.wasm.br が 1,662,787 B 以下）と 5（retro3d と hd2d の PNG がバイトまで同じ）は、retro3d と hd2d を前提にしている。

| この計画の段 | 順 |
|---|---|
| 段 0 比べ | 待たない。今すぐ始める（試作は捨てるので、Doc は今の形で書く） |
| 段 1 bench へ移す | DocSpec の段 1（スパイク）より前か、段 2 の取り込みの後のどちらか。途中は避ける（hd2d の TownLook のパスが動く）。前に済ませた時は、DocSpec の計画の hd2d のパスを `bench/hd2d-starter` に直す |
| 段 2 骨組み | DocSpec の段 2 の後。DocSpec の段 2 の「移す物」に game-starter-3d を足す（段 2 が骨組みより先なら、骨組みは最初から新しい形で書く） |
| 段 3 部品 | 段 2 の後 |
| 段 4 retro3d を消す | **段 3 の後、かつ DocSpec が全部済んだ後**（済んだ条件 1・5 を測り終えてから） |

- DocSpec が +1% の門で止まった時は、骨組みを今の DocSpec の形で書いて段 2 を進め、DocSpec が通った時に移す。段 4 は DocSpec の結論が出るまで待つ（retro3d が測りの的なので）。
- **web-size.tsv は 2 本立ての期間がある**。段 3 で web3d_stress（と starter3d_addons）の行を足し、段 4 で retro3d の行を消すまで、web-load-check は retro3d と web3d_stress の両方を書き出す。時間はほぼ倍（3m23s → 6〜7 分）になるので、その期間は gates.json の `time` を書き替える。rpg の行（web-load-check-2d）は、段 5 で rpg を消すまで残る。

## 7. 段

| 段 | 中身 | いつ | 完了の条件 |
|---|---|---|---|
| 0 比べ | §2 の 3 本 × 2 お題 | 今すぐ | 試作の合格の線（§2.6）を通してから流す。§2.5 の決め方で形が決まる。数の表を人に見せる |
| 1 bench へ移す | §5.2。hd2d・rpg・tidepool を bench へ・templates/ の決め打ちの直し・配る束を game-starter と sound-novel-starter だけに・game-starter の web/・外した名前の誤りの文・文書とお題。3〜4 時間 | DocSpec の段 1 の前か、段 2 の後 | §5.6 の全部。束を組んで templates/ が 2 本だけ。gl-capture と reference-gallery の基準が書き換え無しで一致。lint の当たりの数が前と同じ |
| 2 骨組み | §3。`/add-template` の手順（Studio の登録は凍結中なので外す）。new-game-check に game-starter-3d を足す（70 秒 → 140 秒前後。gates.json の time を直す） | DocSpec の段 2 の後 | new-game-check が 2 本とも緑・部品 0 個で flow が緑・`make render` の絵を目で見る・`--topics 3d` の誤りの文が `fge new` と `make new-game` の両方で出る |
| 3 部品 | §4。`addons/`・`bin/fge addon list/add/check`・部品 3 つ・`bench/starter3d_addons` と `bench/web3d_stress`・stage-engine と check-refs・guide の行・migrationnotes・lint | 段 2 の後（段 0 で B か、人が作ると決めた時） | `addon-check` が緑（1 つずつ・全部一度に・overrides の重なり・生成器の 0・1・2 個）・部品の Doc を保存して即反映される・web3d_stress のブラウザ版が書き出せる・web-size.tsv に行が入る |
| 4 retro3d を消す | §5.3。tag を打ってから消す | 段 3 の後、かつ DocSpec が全部済んだ後。段 3 が無い時は bench へ移して残す | §5.6 の全部。web-load-check の検査が web3d_stress で全部通る |
| 5 bench の 3 本を消す（任意） | 1 本ずつ、役を移せた物から。hd2d（影の板の WhyNot と HD-2D の絵を `bench/hd2d_town` へ・shader-variants）→ tidepool（shader.json 3 つを `engine/test/assets` へ・gl-capture 2 場面と決定性を bench の 2D の場面へ）→ rpg（2D のブラウザ版・webgpu-v1・devtools・telemetry・gl-capture 4 場面・touch・PixelMplus10 を testdata へ）。消す時に tag を打つ | 段 4 の後。1 本ごとに人に見せる | 1 本ごとに §5.6 の全部。消した的の基準の行を消し、移した先の基準を撮る |
| 6 3 回戦 | brief_flixge 全部を同じ見えない条件で流し、2 回戦と並べる | 段 3 の後 | @10 分の入力・応答の数・消したファイル・Doc のずれ・flow の有無・checklist |

段 1 と段 5 は、門の役を移した物から順に外す（全部を移し終えるまで待たない）。

## 8. やらない事

- engine の pub を足さない（3D の面の UI は別の計画）。部品の束ねは生成ファイルで済ませ、App に Plugin の口を足さない。
- Studio のジャンルのカードの作り直し（凍結中）。**解凍する時に、Studio の Genesis.flix が指すテンプレートを配る束に合わせて直す**（`checkrefs` の Genesis の対照が落ちるため）。
- retro3d-horror の外へのコピー（tag で足りる）。
- bench へ移した 3 本を、ゲームの出発点として磨き続けること。門が緑である範囲だけを保つ。
- テクニック集だけの形を、比べの相手以上に作り込まない。
- 部品が `Addons.Cmd` に命令を足すこと（命令は骨組みが決める）。音を命令にすること（音は `audio`・`sustained` の口）。
- 部品の `load` で glb のような重い物を読むこと（BackgroundLoad の道に載せる）。

## 9. 決め済み

- 段 0 の比べから始める（12-04）。比べは engine_compare と同じ流れで 3 本（12-04・1 回目のレビューの後）。
- retro3d-horror は消し、外へのコピーは作らない。消す前に、門が読む字体・glb・glb_bundle を engine の testdata と bench へ移し、git の tag を打つ（12-04・1 回目のレビューの後）。消す時期は段 3 の後とし、段 3 が無い時は bench へ移して残す（第 2 版で付けた時期の条件。決めそのものは変えない）。
- hd2d・rpg・tidepool は、まず bench/ へ移す。配る束から外し、門の役は残す。役を骨組みや bench の場面へ移せた物から消す（12-04・1 回目のレビューの後。第 0 版の「workspace の private のリポジトリ 1 つへ」は取り消し）。
- sound-novel-starter は残す（12-04・1 回目のレビューの後）。
- 名前は骨組み `game-starter-3d`、部品は `addons`（`addons/<名前>/`・`bin/fge addon list/add/check`）。「recipe」「型紙」「印」「産声」は使わない（12-04・1 回目のレビューの後）。
- 一人称だけで始める。三人称は後で部品か Doc の切り替えにする（12-04）。
- DocSpec の計画を先に通す。ただし先にするのは段 2 と段 4 で、段 0 は待たない（12-04 の決めを §6 の順に読み替えた）。

## 10. 人に決めてほしい事（勧めを先に）

1. **§2.5 の決め方でよいか**（勧め: このまま）。
   - 1 回ずつの結果で B に決めてよいのは、両方のお題で 0.5 倍以下の時だけ。それ以外は B と A を各 2 回にそろえ、0.7 倍以下で B。
   - 作りの点 4/8 未満の回は無効。A が同じお題で 2 回続けて無効なら、B が有効な回を持てば、そのお題は B の勝ち。
   - C は、B の 1.1 倍以下で同じ条件を満たせば C。
2. **bench へ移す 3 本のフォルダ名**（勧め: `bench/rpg-starter` のように今の名前のまま。基準の鍵と web-size.tsv の行を替えずに済む）。
3. **段 0 の見えない条件**（勧め: 腕ごとの `FGE_HOME=~/cmp/fgehome_<腕>`（engines に腕の束・jdk はリンク・workspace.json は空）＋会話の記録を後で調べて無効にする網＋作業場を `~/cmp/` に置く）。一緒に 2 つ聞きたい。
   - **FGE_HOME をデスクトップのセッションへ渡す方法**: 作業場の `.claude/settings.json` の env に書く形なら、人の手の設定を新しく作る事になるので了承が要る（勧め: 捨てる作業場の project 設定の env にだけ書く）。了承が出なければ、ゲームの `local.mk` の `ENGINE=` で腕の束を指す形へ下げ、流した後に人の登録簿を元に戻す。
   - **deny を上乗せしてよいか**（勧め: 上乗せしてよい。ただし主の網は記録の調べのまま）。
   **env も deny も、了承が出るまで担当は書かない。**
4. **`--topics 3d` だけで `--template` が無い時に止めるか**（勧め: 止めて `--template game-starter-3d` を案内する。`fge new` と `make new-game` の両方で）。
5. **段 0 を流す口**（勧め: engine_compare の README のとおり、デスクトップの新しいセッションに brief を貼る。1・2 回戦と同じ条件で比べられる）。
6. **段 1 をいつやるか**（勧め: DocSpec の段 1 より前の今。3〜4 時間）。
7. **計画のファイル名を `plans/engine-game-starter-3d-addons.md` に替えるか**（勧め: 段 2 の取り込みの時に替える。今替えるとレビューのファイルとの対が切れる）。
8. **ブラウザ版の重さの的を別の bench（`bench/web3d_stress`）に分けるか**（勧め: 分ける＝レビューの (ii)。代わりの案 (i) は、`bench/starter3d_addons` の中で一致を見る範囲を絞り、`assets/stress/` と bench だけの部品で重さを持つ形）。
9. **最初の `Addons.Cmd` を `Warp` 1 つにし、音は `audio`（前後の State から音の名前）と `sustained` の口にするか**（勧め: そうする。App.withAudio・withSustained と同じ考え方で、同じコマの同じ名前は 1 回だけ鳴る。命令を足すのは骨組みを直す時だけ）。

## 11. レビューの指摘への対応の一覧

### 3 回目（86 点・合格）の必須の直し

| # | 指摘 | 対応 |
|---|---|---|
| 1(a) | 資源の `load(): Res \ IO` はブラウザ版で動かない | 直した。`load(): Res \ Fs.FileRead + IO + LoadProgress` にし、骨組みの `Controls.loadDocs` の中から呼ぶ。重い物は BackgroundLoad の道で、段 3 の部品は小さな JSON と起動の素材だけ（§4.1・§8） |
| 1(b) | `Scene3d` という型は無い・draws の型 | 直した。変える口を `sky`（`Scene3d.Sky3d`）・`environment`（`Scene3d.Environment3d`）・`post`（`PostStack.Stack`）の本物の型で書いた。overrides の名前も `sky`・`environment.fog`・`post.bloom` のように口と欄に合わせた。draws と hud は `List[Render.PlacedItem]`（§4.1） |
| 1(c) | 使わない引数は誤り | 直した。決まり 4 に足した。生成器は使わない引数に `_` を付け、部品の作者にも付けさせる（§4.1・§2.6 の合格の線 5） |
| 1(d) | 口の引数がそろっていない | 直した。全部 `(ctx, res, s, x)` の順にそろえた。`post` にも res を足した。Ctx を持たない `audio` だけは理由を書いた（§4.1） |
| 1(e) | Doc の保存で即反映する口が無い | 直した。`reloadRows(get, set)` の口を足し、骨組みの `Controls.docTable` の後ろに足す。試作の合格の線と段 3 の完了の条件にも入れた（§4.1・§2.6・§7） |
| 1(f) | `Cmd.Play` が engine の音の仕組みと合わない | 直した。Play を外して Cmd は `Warp` 1 つで始める。音は `audio(res, before, after)` と `sustained` の口にし、App.withAudio・withSustained と同じ考え方にした。決め 9 も書き替えた（§4.1・§8・§10） |
| 2 | 見えない条件で workspace.json などを拾えない | 直した。腕ごとの `FGE_HOME=~/cmp/fgehome_<腕>`（engines に腕の束・jdk はリンク・workspace.json は空）を勧めに上げた。禁じる頭は本物の `~/.flix_ge/engines/`・`~/.flix_ge/workspace.json`・他の腕の置き場にした。試し流しの合格の線に「人の workspace.json と latest.json が前と同じ」「jdk と Maven を取りに行っていない」を足した。FGE_HOME を env で渡すなら人の了承が要ると決め 3 に書いた（§2.3・§10） |

### 3 回目のあれば良い直し

| 指摘 | 対応 |
|---|---|
| A が 2 回続けて無効の時の B の扱い | 直した。B が有効な回を持てば、そのお題は B の勝ち（§2.5・決め 1） |
| web3d_stress は字の一致を見ない的・追随は web-load-check が知らせる | 直した（§4.3） |
| probes の get は `Resources.With` からの取り出し・Res も読めるか | 直した。`get: w -> (Res, State)` にし、生成は `ws -> (ws#resources#addons#water, ws#world#addons#water)` の形を渡す（§4.1） |
| 生成器のテストに部品 0・1・2 個 | 直した（§4.1・§4.3 の 4・§7） |

### 3 回目の決めへの意見

| # | 意見 | 対応 |
|---|---|---|
| 1 | A が 2 回続けて無効の時の扱いを足す | 受けた |
| 3 | 腕ごとの FGE_HOME を勧めに・deny と env は了承の後 | 受けた（決め 3） |
| 9 | Play は外し、Cmd は Warp 1 つ | 受けた（決め 9） |
| 2・4〜8 | 賛成 | 変えない |

### 2 回目（78 点）の必須の直し

| # | 指摘 | 対応 |
|---|---|---|
| 1 | 段 1 の「パスだけ」の一覧に、lint・precommit・Makefile の templates/ 決め打ちの漏れ | 直した。§1.2 に #24 を足し、§5.2 に直す所を全部並べた（mk/game.mk の LINT_RULES_LINK・forbid.json・anim.json・ui-overflow.json・check-refs.json・precommit.json・refdrift.go・status.go・colordoc.go・Makefile の TEMPLATE_DIRS と使う所）。stage-engine.json を分けた時の check-refs の testdata と stageengine のテストの確かめも入れた。完了の条件に「lint の当たりの数が前と同じ」を足した |
| 2 | Addons の型で door-warp・sunset-sky が書けない・資源の置き場・flow の語彙 | 直した（§4.1 の表）。step は `(State, List[Addons.Cmd])` を返す・`scene` と `post` の変える口・addon.json の overrides と重なりの検査・Res の `addons: Addons.Res`・flow は `probes`/`drives` を `(w -> State)` から作り、骨組みの Flow.Table に足す。段 0 の試作で sunset-sky の差し替えを合格の線に入れた（§2.6） |
| 3 | Flix 0.80 の 3 つの決まり・lint で止める物 | 直した（§4.1）。pub mod・`src/Addon.flix` と mod 名とファイルの一致（部品が頭の mod のファイルを持つ・テストは `TestAddon<Name>`）・部品 0 個の State と Res は Unit。lint で止めるのは「project.json の addons に無い `Addon.<X>` を新しく作る」ことだけにした |
| 4 | game3d_full の 2 つの役が両立しない・名前 | 直した。(ii) を勧めて、字の一致の `bench/starter3d_addons` と重さの `bench/web3d_stress` に分けた（§4.3）。(i) は採らない理由を書き、決め 8 で人に聞く |
| 5 | 段 4 が段 0 の結果によらず進む書き方と、段 3 に頼っている事の矛盾 | 直した。§0・§5.3・§6・§7 を「段 4 は段 3 の後。段 3 が無い時は retro3d も bench へ移して残す」にした。§9 に「決めには時期の条件が付くだけ」と書いた |
| 6 | 段 1 から段 2 の間、guide/web.md を sound-novel に向けない | 直した。段 1 で game-starter に `web/WebMain.flix` を足し、guide/web.md はそこを指す（§5.2・§5.5） |
| 7 | 段 0 の公平さと決め方 | 直した（§2.1・§2.4・§2.5・§2.6）。1 回で決めてよいのは 0.5 倍以下だけ・それ以外は B と A を各 2 回・作りの点 4/8 未満は無効・作りの点 1 点あたりの入力を並べる・試作の合格の線を流す前に書いた・B と C の束は段 1 の後の束＋腕の物・伏せられるのは作りの点と不具合だけと書いた |
| 8 | 見えない条件の作り方 | 直した（§2.3・決め 3）。主の網は会話の記録の調べ（調べ方を先に決めた）＋作業場を workspace の外へ＋腕ごとの engine の置き場（版の名前は替えない）。deny は人の了承がある時だけの上乗せで、了承が出るまで担当は書かない。フォルダを移す案は不可と書いた |

### 2 回目のあれば良い直し

| 指摘 | 対応 |
|---|---|
| `--topics 3d` で止めるのを `make new-game` にも・お題 topics-choose | 直した（§5.4・§5.5） |
| wasm の関数名は engine の mod ごとに束ね、ゲームの側の名前を除く | 直した（§5.6） |
| sunset-sky は空だけにし、海の波は water の Doc の欄へ | 直した（§2.6・§4.3） |
| C の `docs/techniques/` は B の動く部品から切り出す | 直した（§2.1。断片の頭に元のファイルと行を書く） |
| 外した名前の表は、配る束に入っているかで引く | 直した（§5.4） |

### 2 回目の決めへの意見

| # | 意見 | 対応 |
|---|---|---|
| 1 | 決め方に 0.5 倍と 4/8 を足す | 受けた（§2.5・決め 1） |
| 2 | フォルダ名は今のまま・LINT_RULES_LINK は直す | 受けた（§5.2） |
| 3 | 見えない条件は別案 | 受けた（§2.3・決め 3） |
| 4 | make new-game とお題もそろえる | 受けた（§5.4） |
| 5 | デスクトップのセッション | 受けた（決め 5） |
| 6 | 段 1 は今・見積もり 3〜4 時間・web/ も同じ段 | 受けた（§0・§5.2・§7） |
| 7 | ファイル名は段 2 で | 受けた（決め 7） |

### 1 回目（62 点）の指摘（第 1 版で直した物の控え）

| # | 指摘 | 対応 |
|---|---|---|
| 必須 1 | 段 0 は agent-eval では流せない | 直した。engine_compare の流れ（§2） |
| 必須 2 (a)〜(n) | 門の役の表の漏れ | 直した。§1.2 #1〜#23（2 回目で #24 を足した） |
| 必須 3 | 移し先はコミットした bench・骨組みはその場で組める形 | 直した。§3 の決め・§4.3（2 回目で 2 つの bench に分けた） |
| 必須 4 | マーカーの間の 1 行では足りない | 直した。生成ファイル `src/Addons.flix`（§4.1。2 回目で型を詰めた） |
| 必須 5 | `--topics` はテンプレートを選ばない | 直した（§5.4） |
| 必須 6 | 外す段の完了の条件 | 直した（§5.6） |
| 必須 7 | 段 0 の公平さ | 直した（§2。2 回目でさらに詰めた） |
| 必須 8 | DocSpec・web-size との順 | 直した（§6） |
| あれば良い | 部品の持ち主・1 つずつの check・stage-engine と check-refs・AGENTS.local.md・tag・scene3d の glb・移した役から外す | 全部直した（§3・§4.2・§4.3・§5.3・§7） |
| 名前 | recipe・型紙・印・産声 | 直した（addons・テンプレート・マーカー・完了の条件・new-game-check の説明）。C は `docs/techniques/` にした |

### 直さなかった事

- 腕 D（骨組みだけ）を最初から流す案（1 回目）: 回数が 1.3 倍になるので、§2.5 で決まらない時だけ足す。
- 「各門のゲームが使う engine の pub の集合を refactor usages で比べる」案（1 回目）: pub ごとに引くと重いので、同じ事が分かる `usages --unused` の前後の比べに替えた（§5.6）。
- 重さの的の案 (i)（2 回目）: §4.3 に理由を書き、(ii) を勧めた。人の決め 8 で覆せる。

## 人の決め（12-04・第 3 版の後）

§10 の 1〜9 は勧めのとおり。決め 3 の作業場の設定（env の FGE_HOME と deny）は、人が決めかねたため「担当が狙いどおりに動くかを試して決める」とした: 捨てる作業場 ~/cmp/ で、(a) local.mk の ENGINE だけ・(b) ＋settings の env で FGE_HOME・(c) ＋deny の 3 通りを小さな brief で流し、禁じた場所を読まないか・人の ~/.flix_ge/workspace.json と latest.json が変わらないかで、一番軽く足りる形を選ぶ（設定は捨てる作業場の project 設定にだけ書く）。

### 試しの結果（12-04）: 決め 3 は (b)

各形 1 本ずつ `claude -p` で流した（合計 約 $1.63）。

| 形 | 禁じた場所を読んだ回数 | 道具の出力に本物の置き場 | 人の登録簿 |
|---|---|---|---|
| (a) local.mk の ENGINE だけ | 0 | 2 | 変わった（`fge new` が本物の FGE_HOME から作り、本物の workspace.json に足す。控えから戻した） |
| (b) ＋env の FGE_HOME | 0 | 0 | 変わらず |
| (c) ＋deny | 0 | 0 | 変わらず（deny は回り道の Bash を止めきれない） |

- 決め: **(b)**。作業場の project 設定の env に `FGE_HOME=~/cmp/fgehome_<腕>` を書く。deny は足さない（担当がお手本を探しに行く場面が起きず、効いても `cd … && ls` で回れる）。主の網は会話の記録の調べのまま。
- 足す条件:
  1. `fge open` を使わせない。workspace の AGENTS.md は「作ったら `fge open` で渡す」と言い、新しく開くセッションには作業場の env が届かない見込み。brief に「このセッションのまま続ける」と書き、作業場の project 設定で `Bash(*fge open*)` を止める。保険として作ったゲームの local.mk にも腕の ENGINE を書く。
  2. 束の組み方: 本物の版を `cp -cR` で `~/cmp/fgehome_<腕>/engines/<版>` へ写す（jdk はリンク・workspace.json は空・latest.json は写し）。版の名前は替えない。`bin/fge stage-engine` は作業ツリーを写すので、未コミットがある時は使わない。
  3. 試し流しの合格の線に「担当が作業場の外（`~/.cache`・brew など）へ書いていない」を足す。
  4. 段 0 の前に、macOS の bash 3.2 で `fge new` の lint（flixlint 0.9.2 の `names_of[@]` を `set -u` の下で展開）が落ちる不具合を直す。直さないと腕ごとに回り道の量が変わり、入力トークンの比べが濁る。
- 注意（12-04・重さの比べで分かった）: 新しく作ったフォルダは「信頼していない作業場」と扱われ、`claude -p` では project の `.claude/settings.json` の `permissions.allow` が無視された。env も同じく効かない恐れがあるので、段 0 では `FGE_HOME` を起動の時の env で渡し、許す道具は `--allowedTools`・`--disallowedTools` の引数で渡す（`fge open` もここで止める）。流す前に 1 本だけ試して、腕の置き場の workspace.json に足されるのを確かめる。

## 人の決め（2026-12-05 夜）
段 0 を始める。担当の枠が空いたら、まず「用意」（腕 A・B・C の束・腕ごとの FGE_HOME・試作の game-starter-3d と addons 2 つ・テクニック集 2 本・記録を調べる台本・試し流し）を 1 人に渡す。§10 の決めは 12-04 に全部おすすめで了承済み。

## 人の決め（2026-12-05 夜・2）
「あとはおすすめで」: 本番 6 本はデスクトップの新しいセッションで 1 本ずつ（§10 の決め 5）。今の担当 3 人が終わり、重い処理が空いてから流す。作業場は ~/cmp/skel0/tools/newrun.sh で作り、起動は claude -p でなく新しいセッションへ brief を貼る。
- 12-05 夜: 人「依存はそのうち考えないと」→ 後で。部品どうしの依存（requires の宣言・fge が足す順を決める・他の部品の状態を読むだけの口）は、段 0 で B が勝ち、依存の要る部品が 2 つ目に出た時に計画を立てる。
- 12-05 夜・3: 人「プラグイン進めよう」→ 段 0 本番を始める。順は B_pier → A_pier → B_house → A_house、C は B が A に勝った時だけ（おすすめで）。重い処理が空いたら 1 本ずつ新しいセッションへ。
- 12-05 夜・4: 人「数多すぎ」→ 本番は B_pier と A_pier の 2 本だけ。家と C は B が勝った時だけ。起動は claude -p（tools/run2.sh・人了承）。
- 12-05 夜・5: 計画だけの担当の順を人が了承: ① プラグインの約束を row polymorphism で → ② 島 S1・S1b → ③ E → ④ 物理の眠り → ⑤ M1。枠（同時 3）が空いたら 1 つずつ。
