# templates-out 段 1 前撮り・洗い出しの記録（2026-12-06）

計画: plans/templates-out.md 第 3.2 版 §6 段 1。記録だけ（コード・門・テンプレートは触っていない。worktree の git status は clean のまま）。
大きい一覧は plans/templates-out.stage1/ の下（下の各節に名前）。測った場所は worktree agent-ad84f8a37698ff8c5（main の d8f6b5da9）。
走らせた重い処理は全部 ~/cmp/heavy.lock の下で 1 本ずつ。push・コミットなし。

## 0. 先に知っておく事（計画と合わなかった点）

1. **engine の根の `--unused` は bench を既に見ている**（§2.5 は「templates/ も bench/ も入っていない」と書いた）。go/cmd_refactor_trees.go が bench/*（flix.toml を持つ 14 本）と engine_full の索引を足し、「別の package のソースツリーから使われている物は使っている物として扱う」。だから今の `--unused` は「bench から使われる物を除いた」一覧で、入っていないのは templates だけ。T − K の考え方（§2.5）はそのまま成り立つ。K_bench は bench ごとの索引から取れた。
2. **engine_full/src/full（GpuShot・ShaderVariants・VideoOut）は根の索引の外**。根の索引だけ引くと、テンプレートが使うこの 3 つの mod が「engine に無い名前」に見える。engine_full の索引も足して数えた。`--unused` もここは見ていない（下の D2 のうち def 8 件がこれ）。
3. **テンプレートの lib は `build/fpkg-store` の engine_full.fpkg を指す**。sound-novel は main の最新の engine（Tape.Track）が要るが、seed 済みの fpkg は 12-06 03:58 で古く、novel の索引が作れなかった。worktree の中で `make sync-engine-full` を 1 回流して fpkg を作り直した（worktree の build/ の中だけの変更）。ほかの 4 本の索引はその前の fpkg で作ったが、engine の名前の側は同じ（Tape が増えただけ）。
4. **game-starter は索引が作れない**（埋める前の字 `__WW__` があり Parse Error）。段 1 の対象は 5 本（hd2d・retro3d・rpg・novel・tidepool）で、game-starter は作り直す側なので数えていない。
5. **hd2d と tidepool はブラウザ版へ書き出せない**（hd2d: `〜`（U+301C）が font-bake の字の漏れで止まる・src/TownLook.flix:51。tidepool: web/WebMain.flix が無い）。wasm の関数名の集合は rpg・retro3d・novel の 3 本。この 2 本が web の門に入っていない事と合う（計画の §2 行 7・9）。
6. git grep は plans/ の一部（古い計画）と spikes/・bench/hd2d_town/PLAN_final_video.md にも当たる。計画の除外（docs/migrations/・plans/）に **spikes/ と bench の PLAN を足す**（過去の実験・計画書）。

## (a) 覆う範囲の記録

### wasm の engine の関数名の集合
取り方: `bin/fge export-web <template> --draft --no-browser-check --reuse` で書き出し（rpg 1 分 35 秒・wasm-size 込み）、`bin/fge wasm-size <出力> --by def --tsv` の「パッケージ  モジュール.関数」のうち engine・engine_world・render_gl・engine_web の物（単相化の複製はまとめた元の関数）。一覧は **wasm-engine-defs.tsv**（列: パッケージ・関数・rpg・retro3d・novel の 0/1）。

| ゲーム | engine の関数名 | 内訳（engine / engine_world / render_gl / engine_web） | classes.wasm | brotli |
|---|---|---|---|---|
| rpg-starter | 1,678 | 358 / 710 / 469 / 141 | 7,478 KB | 1,101 KB |
| retro3d-horror-starter | 3,630 | 980 / 868 / 1,611 / 171 | 11,936 KB | 1,685 KB |
| sound-novel-starter | 1,758 | 360 / 774 / 469 / 155 | 8,196 KB | 1,222 KB |
| hd2d・tidepool | 取れない（上の 5） | | | |
| **和集合** | **4,035**（274 モジュール） | | | |

- rpg ∩ retro3d の共通は 1,506。retro3d だけ 2,100・novel だけ 233・rpg だけ 146。
- retro3d を 3D 骨組みが引き継ぐ時（段 3）に覆いが削れるのは、この retro3d だけの 2,100 本（render_gl が 1,611 本で大半。骨つき glb・PSX の描き方・影）。段 6b の「覆う範囲」の比べはこの集合を前の値にする。
- パッケージ別の表は wasm-pkg-<ゲーム>.txt。

### lint の当たりの数（`make lint ONLY=<名前>` を 24 本 1 本ずつ・今の worktree）
ログは stage1/lint/<名前>.log、秒と終了コードは lint/summary.txt。「全行」はログの行数、「templates 行」はその行に `templates/` を含む行（hd2d / retro3d / rpg / tidepool / novel の内訳）。

| lint | 終了 | 全行 | templates 行 | 備考 |
|---|---|---|---|---|
| quadratic | 2 | 171 | 68（7 / 21 / 19 / 9 / 11） | 既定の束に入っていない。templates が主 |
| sprite | 0 | 93 | 91（rpg 91） | 注意 86 件・除外 5 件。全部 rpg の sprite.json |
| jargon | 2 | 42 | 8（rpg 7・tidepool 1） | 全量の注意 11,955 件（止めない）。新しい行だけ見る物 |
| audio | 0 | 8 | 6（retro3d 6） | |
| view | 0 | 5 | 3（tidepool 1・novel 1） | 警告のみ。85 秒 |
| template-rules | 0 | 9 | 4（hd2d・retro3d・rpg・tidepool 各 1。novel は rules.flix 無し） | 31 秒 |
| forbid | 0 | 14 | 2（hd2d 1・retro3d 1） | |
| view-perf | 0 | 10 | 1 | |
| fallback | 2 | 40 | 0 | 古い除外 3 件で赤（templates と関係なし） |
| huge-methods | 2 | 3 | 0 | jar が無い（ベンチを流していない）ので見られない |
| 残り 14 本（anim doc-refs f32 hoist images load-copy loop max-lines palette record-wrap state-shape ui value-discard z-table） | 0 | 2〜13 | 0 | |

段 6b で名前の skip 行を直した後の見方: quadratic の templates 行 68 は旧 4 本の分（hd2d 7・retro3d 21・rpg 19・tidepool 9＝56）が消えて novel の 11（＋骨組み 2 本の新しい分）が残るのが正しい。sprite（rpg 91）・audio（retro3d 6）は場所が SR へ移る。新しく 0 から増えたら止める。

## (b) JVM 側は差 T − K

### 取り出し方（1 本で試して決めた）
1. テンプレートの**フォルダで** `../../bin/fge refactor index --stage resolved`（rpg で 2 分 45 秒・実処理は約 30 秒の CPU・多くは flix の型検査）。出る `build/refactor/spans-resolved.tsv` は、列が「種類・ファイル・位置・sym・owner・extra」で、engine（fpkg）の名前の sym には `$pkg$` と `git`＋`hub` の `$ababup1192$flix_game_engine.` の頭が付く（標準・ゲーム自前の名前には付かない）。種類 def-use・type-use・case-construct・case-pattern の sym から頭を外した物が「テンプレートが参照する engine の名前」。
2. engine の宣言は engine の根の同じ tsv（def-decl・enum-decl・alias-decl・case-decl。テスト側を除く）と engine_full の src/full の宣言。
3. K_test＝根の tsv で engine/test・engine_tools/test・engine_world/test・render_gl/test の中から参照される名前。K_bench＝bench の 14 本（flix.toml を持つ）の tsv の同じ頭の名前。bench/webgpu_v1・webgpu_v2 は flix.toml が無く（木を組んで流す）索引に入らないので **K_bench は少なめに出る**。
4. 「守られる」の判定: engine の src の**別の mod**から使われている名前は、テンプレートが無くても残るので処理の対象から外す（owner の mod と sym の mod が違う参照で見分けた）。
- 落とし穴（次に取る人へ）: 索引は flix の型検査を通る状態でしか作れない（game-starter は埋める前の字で作れない・novel は古い fpkg で作れない）。lock の外で `bin/fge refactor search` を 1 回打つだけでも bench と engine_full の索引を作り直しに行く（数分の java）。

### 結果（スクリプトは scratchpad の tk.py。名前は def・type（enum と alias）・case を数える）
- **T（5 本の和集合）= 862 名**（def 524・type 155・case 183）。ゲーム別: hd2d 202・retro3d 343・rpg 271・novel 482・tidepool 231。
- **K_test = 7,302 名・K_bench = 646 名**。
- **差 T − K = 204 名**（def 104・type 41・case 59）。
  - うち engine の src の別 mod から使われていて残る物: 112。
  - **処理の対象（D2）= 92 名**（def 69・type 22・case 1）。外すと守る者がいなくなり、新たに `--unused` に出る口。
  - D2 の今の `--unused` の区分: 参照 0 が 45・同じ mod の中だけが 16・`--unused` の外が 31（type・case と、engine_full の def 8）。**def の D2 は engine_full の 8 本を除いて全部すでに `--unused` に出ている**（計画の「今すでに出ている」と合う）。「テストからだけ」は定義上 K_test に入るので D2 には 0。
- ゲーム別（T / T−K / D2 / そのテンプレートだけが使う T−K）: hd2d 202 / 30 / 24 / 0・retro3d 343 / 65 / 38 / 25・rpg 271 / 69 / 41 / 19・novel 482 / 122 / 49 / 75・tidepool 231 / 54 / 36 / 18。
- **段 6b（旧 4 本を外し novel は残る）の処理の対象 = 43 名**（def 35・type 8）。novel を外す段 8 で増える分が 23 名（def 13・type 9・case 1）。残り 26 名は旧 4 本と novel の両方が使う（段 8 で初めて外れる）。
- 一覧: **diff-T-minus-K.tsv**（204 名・使うテンプレート・engine src からの使われ方・今の `--unused` の区分）・**D2-outgoing4.txt**（6b の 43）・**D2-novel-only.txt**（段 8 の 23）・T-names.tsv（862 名・K に入っているか）。
- D2 の 43 の中身: App 8（withTileLayers・withPixelSnap・withLoadGate・withMouseCapture など、ゲームだけが組む入口）・Yarn 3・SfxSynth 3・Terrain 2・DocSpec/DocField 4・VideoOut 2・ShaderVariants 2 ほか。「テンプレートが 1 本だけ使う小さい口」が大半。
- **今の `--unused` の一覧は別に保存**: stage1/unused-before.txt（2,226 行。pub の def 2,128＝参照 0 が 398・テストからだけ 1,327・同じ mod の中だけ 403＋使っていない use 75）。段 6b の後に同じ形を取り、D2 の分だけ増えたかを比べる。

### §2.5 の表の確定
被覆は「名前が参照されるか」で、挙動の守りではない（名前が K に入っていても、場面の絵は守っていない）。T のうち K_test に入る物: hd2d 162/202・retro3d 264/343・rpg 191/271・tidepool 163/231・novel 347/482。残りが bench か差。

| 機能（旧の守り手） | 確定 | 数 |
|---|---|---|
| HD-2D の見た目・billboard の影の板（hd2d） | bench/hd2d_town（234 名）が T の 122/202 を既に持つ。**足すのは hd2d_town の基準の絵だけ**。名前の差は D2 24（hd2d だけが使う物は 0。retro3d と共有） | 足せば消えない（1 h） |
| PS1 風・霧・灯り・骨つき glb・影（retro3d） | scene3d＋gl_parity＋webgpu_check が T の 103/343 を持つ（全 bench で 149）。差 65・retro3d だけが使う物 25 が**移し先の無い口の主**（SfxSynth.rasp・Scene3d.pointLight・App.withLoadGate・withMouseCapture・SortingLayer.isStacked など） | 場面を足す。口 25 は 3D 骨組みか scene3d で使うか消す |
| 戦闘 UI・タイルマップ・会話窓・メニュー（rpg） | 候補の 2D bench（crowd2d・sprite_stress・swarm2d・physics2d）が覆うのは T の 21/271。全 bench でも 66。差 69・rpg だけ 19（App.withTileLayers・withPixelSnap・withCameraBounds・PxSprite.drawQuadTopLeft・Vec2.floor・Yarn.writeVocab など）。**bench に 2D の UI 場面を足さない限り守りは消える**。§7 #8 の人の決めの根拠の数 | 足す 4〜6 h（人の決め済み） |
| 水・caustics・岩の shader（tidepool） | gl_parity＋scene3d が T の 37/231。差 54・tidepool だけ 18（Color.cool・warm・Sway.drift・DualGrid.segmentsOf・Terrain.cornersOf・flagsOf・ShaderJson.loadOr など）。shader.json の ET への写しは行 12 のまま | 絵は足せば消えない（2 h） |
| ノベル（novel） | 段 8 まで残る。差 122・novel だけ 75・段 8 の処理の対象 23 | 変わらない |
| 2D の sprite・アニメ・UI 部品 | 上のどれかの絵の中 | 2D 骨組みの 4〜6 枚（部分的に消える・rpg の行と重なる） |

### 差の件数からの手間の見積もり直し
計画の仮置き: 20〜50 件・1 件 0.2〜0.3 h＝**4〜15 h**。実測は処理の対象が 6b で 43・段 8 で +23。
- 参照 0 の 24（6b 分）は `remove-dead --apply` が 1 回で消す。同じ mod の中だけの 8 は `make-private`。`--unused` の外の 11（type 8・engine_full の def 3）は手で 1 件ずつ。
- 見積もり（推測）: 機械で消す 32 × 0.05〜0.1 h＋手の 11 × 0.3 h＋remove-dead 後の check・test・docs（doc-refs・api-digest の再生成）1.5 h＝**約 6〜9 h（6b）**。段 8 の +23 は **3〜4 h**。
- K_bench が少なめ（webgpu_v1・v2 が索引外）で D2 は上振れしうるので、6b の頭に「索引外の 2 本が使う engine の名前を確かめる」0.5 h を足す。
- 計画の合計（段 1〜6b の 86〜108 h）は、「差 T − K の処理」4〜15 h → 6〜9 h＋0.5 h で **約 80〜100 h**（Plugin 込み 約 91〜113 h）に直す。

## (c) 行 35: `git grep -n 'templates/<5 本の名前>'`

打った形: 5 本の名前を `|` でつないだ `-E` の正規表現（`templates/(hd2d-starter|retro3d-horror-starter|rpg-starter|sound-novel-starter|tidepool-starter)`）→ **220 件・全部を行 # へ割り当てた・未割り当て 0**。一覧は **row35-assignment.tsv**（path:line・行・理由）。

| 行 # | 件数 | 中身 |
|---|---|---|
| 1 | 5 | gates.json の 5 本のパッケージの行（95-99） |
| 5 | 9 | gl-capture.sh の 8 場面＋gates.json:52 |
| 6 | 4 | determinism.sh:27-29＋gates.json:51 |
| 7 | 1 | Makefile:504（WEB_LOAD_GAMES） |
| 9 | 1 | Makefile:545 |
| 10 | 6 | Makefile:423-426・454・555＋gates.json:53 |
| 14 | 5 | BootFontGen.java 2・TestFontAtlasBake 2・TestHeadlessRenderFull 1 |
| 17 | 2 | gates.json:132・yarn/template_vocab_test.go |
| 19 | 3 | gates.json:103・106・bench/scene3d/src/Main.flix:159 |
| 20 | 1 | engine_world/src/AudioMixer.flix:11 |
| 21 | 1 | testdata/agent-eval/engine-repo.json |
| 22 | 1 | go/internal/checkrefs の test |
| 23 | 3 | go/internal/scaffold の test（hooknote・scaffold 2） |
| 24 | 5 | forbid.json の skip（135-136・476）・go/internal/forbid の test 2 |
| 26 | 3 | check-external.sh:36-38 |
| 29 | 38 | docs/*.md（modules 24・ほか 14。docs/migrations は除外） |
| 30 | 1 | add-template スキル |
| 31 | 2 | Studio の Genesis の fixture（触らない） |
| **35** | 30 | go の文・例・テストの見本（recordwrap:523・539・cmd_jvmprofile:19・core_test:149・161・dashboard・testselect・forbid test ほか）・lint の期待文（testdata/lint/record-wrap 4）・forbid.json:10 の hint・Makefile:337・1261（例・コメント）・game-starter の「手本は tidepool」2 |
| S | 8 | 外す 4 本の自己参照（rpg の art の絶対パス 3・DESIGN.md 3・tidepool README・hd2d World.flix のコメント）。本体と一緒に消える |
| X1 | 91 | docs/migrations 49・plans 35・spikes 4・bench/hd2d_town/PLAN 3（過去の記録。直さない） |

- 利用者に出る誤りの文は recordwrap.go:523・539。同じ文が testdata/lint/record-wrap の期待文 4 件に写してあり、**同時に直さないと lint のテストが赤**になる。
- `templates/*/` の形・TEMPLATE_DIRS・agents-pack の `rpg-starter` だけの名前（`templates/` の字が前に付かない物）はこの grep に出ない。それらは §2 の別の行（1・16・20・22・25・27）で数えている。行 35 の 30 件は計画の「約 1.5 h」と合う。

## (d) 時間の基準（gates.json の time。release の全量は流していない）

- release の門 14 本のうち time が付いた 12 本の和 = 約 1,161 秒 = **19.4 分**（未測定: release-guard・smoke-devtools）。大きい物: web-load-check 3m23s・gl-capture-check 3m・web-telemetry-check 2m52s・determinism 2m8s・webgpu-v1-check-web 1m41s・test-release 2m。
- テンプレートに関わる門: render-all 8m30s（hd2d の 4 枚で決まる）・new-game-check 70s（2 本で 140 秒前後）・lint:template-rules 10s（今回の実測は 31 秒）・web-load-check-2d 1m45s・docs-sync:template-claude／template-engine 各 0.1s。
- パッケージ別 testTime／checkTime: hd2d 45s／7s・retro3d 16s／9s・rpg 1m52s／7s・novel 35s／7s・tidepool 24s／7s。rpg が test の決め手。
- 段 5 の「release が +15 分」: 新旧の並びで render-all と gl-capture-check が倍近くになる見込み。上の time から **+9〜12 分と読める（推測）**ので +15 分は妥当な上限。
- 今回測った実時間（参考）: rpg の export-web 1 分 35 秒・索引 1 本 約 30 秒の CPU（待ちを含め 2〜3 分）・`make sync-engine-full` 数分・lint 24 本の合計 約 2.5 分（view 85 秒・template-rules 31 秒が大半）。

## 次（段 2-0 に渡す事）
1. 段 6b の「覆う範囲」の前の値＝この記録（wasm 4,035 名・T−K 204 名・D2 92 名・lint の行・unused-before）。
2. 索引外の bench（webgpu_v1・v2）が使う engine の名前を 6b の頭に名前で確かめる（D2 が減りうる）。
3. hd2d の web 書き出し（`〜` の字）・tidepool の web 入口は計画の外（web の門に入っていない）。3D 骨組みの web-load-check を作る時に hd2d の字の漏れを踏まない事だけ覚えておく。
4. 計画の本文を直す所: §2.5 の「templates/ も bench/ も入っていない」→「bench は `--unused` が既に見ている・入っていないのは templates だけ」。§6 段 1 の見込み 5 h は妥当（実績: 約 1 時間 20 分。ほぼ索引・書き出し・lock の待ち）。
