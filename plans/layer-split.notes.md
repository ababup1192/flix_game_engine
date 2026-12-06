# layer-split 引き継ぎメモ（12-06）

## 段 1（調べる）済み
- 材料: plans/layer-inventory.md・Makefile の sync-layers/sync-engine-full・docs の backend-parity と flix-conventions・scratchpad の lay1〜8.py（inv.json・modarea.pkl・gamerefs.pkl・dest.pkl）。
- 事実: Flix の mod 名はファイルの中の宣言で決まり、engine_full は ROOT_SRC_PKGS の src をファイル単位の symlink で 1 本の木にする。層の置き場を替えても Mod 名は変わらない。
- scene3d⇄shader の本当の逆向きは 11 件だけ（Scene3d→ShaderGen 3・Decal3d→ShaderGen 1・Mip→ShaderEval 5・ShaderEval→Mip 1・ShaderGen→Scene3d 1）。ShaderDoc を scene へ置けば残りは下向き。
- App⇄開発道具は双方向（開発道具→App 206・Flow 141、App→HitchDetector 72・RemoteDebug 45）。Flow⇄App は 88/141。
- 外から使われない pub 2,130 の行き先（字の出現・templates/bench）: test_helper 979・same_mod 377・dead 286・bench 154・templ_multi+templ&bench 161・game1 122・assembly 51。
- 捨てた案: 層を「大きさ」で割る案・engine_core/engine_ecs の殻の再利用（名前が役割と合わない）・story を App から切る案（Flow⇄App）。
- 注意: Render3d の層別の行数はファイル名の粗い振り。ゲーム・テンプレの参照は字の出現の見積もり（外のゲームは未計数）。
## 次
- 親がレイヤー役へ見せる。人が決める 11 項目（計画 3.3）が答えられれば段 0 から。

## 第 2 版（12-06・直す担当）
- 直した物: plans/layer-split.md 全面（第 1 版 → 第 2 版）。ソース・toml・Makefile は触っていない。台本は scratchpad/v2/{base,files,assign,assign2,edges,run2,commits,pubs,mu,q}.py。
- 必須 8: M1 辺を索引から機械で数え 3 節に表（第 1 版の振り 22 組 677 参照 → 直した振り 9 組 166 参照・各辺に解き方）。M2 4 def を shading へ移す案を取り下げ、SpecKey・TexData(alias)・Mip を scene へ。M3 向きの訂正（desktop が gl と webgpu の上）・根 Render3d.flix の割りを先に（State など 85 シンボル 692 参照）。M4 案ごとの型検査の総量（今 19.8 万 / C' 25 万 / A' 51.7 万 / A 67.8 万行）・build/・書き換えの数・toml 4 種。M5 test 393 本を役へ振り（5.2）。M6 (c) を c1 テストの道具 852 と c2 公開 API 127 に分け、engine_web・外のゲーム 2 本を数に入れ、unused-pub-removal.md の参照を段 7a〜7d に。M7 問いごと 1 役の表・性能の重なりの決め・「層」の言葉の断り。M8 9 節に一覧。
- 人の軸の直接の測り（過去コミット 50 本）: 17 役で 1 役に収まる 18/50、renderer を 1 役にした 14 役で 30/50、今の 4 package で 38/50。→ render 4 区画を 1 役 renderer に。
- 直さなかった指摘: 任意 7（小さすぎる層の線）は未決め（story 2.8k・audio 0.9k は 5 役を gameplay にまとめても 1 役率が増えないので割ったまま・線は引かない）。任意 8 は devtools を 2 つの顔に分けた（Annotate を app へ）。段 3 以降の時間は案が決まってから。
- 未確認: engine_web は索引外で字の出現（GlContext 14・GlConst 18…）。TexData の alias が旧名を通すかは段 2 の先頭で実験。`make test` の総秒・ピーク RAM は流していない（6.1 は行数比の見積もり）。
- 案の推しは空欄（別担当のスパイクの結果待ち。6.4 節）。

## スパイク（12-06・3 案を模型で比べた）
- 置き場: `~/cmp/layer_spike/`（git 管理外・tools/gen.py で A・Cp・B を作り直せる）。結果は plans/layer-split.spike.md。
- 要点: (1) 同名 mod を 2 ファイルに書くと `Duplicate module`（子の mod `Mod.Ext` なら可）→ 計画の「Scene3d の 4 def を shading のファイルへ・mod 名は変えない」は成り立たない。
  (2) fpkg を lib/ に置いても素の名前で届かない（Makefile 36〜38 の再現）。(3) 案 A・C' の逆向きは「直した役自身の check」でだけ落ちる（上の役の木には両方が入る）。C' は境の内側の逆向きが止まらない。B は lint で止まる。
  (4) 5 題の check は全案 1.4 秒（模型が小さい）。差は範囲: A は題 1・2・4 で 4〜7 package、C' は 3、B は 1。
  (5) 本物の `make test-engine_tools`: 閉包 38.2k 行で 13.2 秒 wall・CPU 52.9 秒・ピーク RAM 4.0 GB（≒ 0.35 s/千行）。plan の A' 517k 行 → 直列 wall 約 181 秒・CPU 約 724 秒（今の 2.6 倍）。
- 推し: B（manifest＋lint）を先に・package は効きが数で出た所だけ後から。

## レビュー 2（12-06・opus・読むだけ）
- 結果: plans/layer-split.review2.md。**76 点**。M1・M2・M4・M6・M7 は直った、M3・M5・M8 は半分。推す案は **B**（今の 4 package は render_gl＝renderer・engine_tools⊇backend_cpu で C' の境とほぼ同じ。A' は CPU 2.6 倍で得が lint で代わる）。
- 新しい必須: N1「Flix の事実」の Render3d 71 ファイルは子の mod（同名 mod は 1 ファイルだけ）・N2 段 3 は Render3d.Types.* へ名前が変わる（enum 5・case 23 の 211 参照は alias で運べない）うえ、どの案でも package の境にならない→後回し・N3 6 役が package をまたぐ（段 2 の 9 は ProcessEnv が engine_world にあり render_gl から見えない・devtools の依存 app＋backend_cpu を満たす package が無い）・N4 lint は索引（use を解いた後の名前）を読む・登録はパスの規則＋例外・N5 test だけが使う pub 836 のうち 82 は別 package の test が使う→engine/testkit を各作業場へ張る・N6 区画 LOD との順番の節が無い（cell-lod 7.2 は第 1 版の段を見ている）。
- 確かめ方: scratchpad/v2/run2.py を流し直し 166/9 が一致。Render3d 根 692/85 も索引で一致。役×package の重なりは scratchpad/rolepkg.py、test だけの pub は scratchpad/tonly.py（どちらも /private/tmp/claude-501/s/931722213906/scratchpad/）。java・make は流していない。
- 次: 直す担当が第 3 版（N1〜N6・S1〜S7）。レビューは残り 1 回。

## 第 3 版（12-06・直す担当・sonnet）
- 直した物: plans/layer-split.md 全面（第 2 版 → 第 3 版）。ソース・他の plans・コミットは触っていない。java・make は流していない（索引 TSV と scratchpad/rolepkg.py だけ）。
- N1: 「Flix の事実」を「1 mod 1 ファイル・動かせる単位はファイル・def や型を動かすと名前が変わる（alias は record だけ）」に。11 節は「ファイルごと動かす限り変わらない」に条件付け。
- N2: 段 3 を合計から外し後回し（4.2・7 節）。enum 5・case 23 の 211 参照は書き換え、record alias 23 は残せる。見積もり 5〜8 h。B 15〜20 h・C' 18〜24 h・A' 41〜59 h。
- N3: 1.1 に役×package の表とはみ出し 9 本（Suggest・Hit・ProcessEnv・AtomicFile・ToolsProcessEnv・ShaderAst 4）を engine へ寄せる行を段 2 の先頭へ。ProcessEnv を先に engine へ（3.2 の #9）。ToolsProcessEnv は ProcessEnv に 1 本化（S7・呼び手 3）。audio の AudioStreamPlayer は scene へ振り直し。devtools の割りは a/b/c の 3 択（おすすめ a=engine_world の 5 本を既存の役へ）。
- N4: 13 節 L1〜L7。lint は索引（use 解決後）を読む・字の lint は採らない。登録は規則＋例外表（layer-assign.tsv の列挙は持たない）。
- N5: 5.1 `engine/testkit/`（package にしない・sync-layers が各 test の木へ張る・836 のうち別 package の 82）。B では test のファイルを動かさない事も明記。
- N6: 14 節。L1〜L3 先に可・P は段 2 と同時に走らせない・LodGroup は 7a の (c2) で残し manifest の publicApi へ。cell-lod 7.2 の段名は次に cell-lod を直す時に合わせる。
- M8: 9 節を選択肢・おすすめつき 17 行に。M1: 前提（18 役・src だけ）・役の境 20 / 区画の間 146 に分けた。S1（単位の大きさの列）・S2（C' = 今の 4 + devtools）・S3（testselect を段 1 から外す）・S4・S5（SpecKey 改名案）・S7 を入れた。framework の閉包 22.7k・A' 約 539k に直した。
- 見つけた事: max-lines.json（1,200 行・exempt）が既にあるので L5 は新しい規則を足さない。engine_world/src は平らな 140 ファイルなので登録の規則はフォルダでなく名前の接頭辞が要る（段 0 で例外表の大きさを数える）。
- 未確認: L3 の「effect の有無を索引の宣言の欄で取れるか」・TexData の alias が通るか（段 2 の先頭）・devtools 5 本の振り先の引く数・9 節 #4 の AudioStreamPlayer の呼び手。

## レビュー 3（12-06・opus・最終回・読むだけ）
- 結果: plans/layer-split.review3.md。**84 点・GO**（残る穴 1〜5 を書き足してから段 0）。N1・N2・N5・N6 は直った、N3 は訂正 2 つ、N4 はほぼ直った（穴 3 つ）。
- 未確認 5 つ: (1) 索引に effect は無い（decl は def・enum・case・alias だけ・`eff` 17 本も載らない）→ L3 は `ext=` の範囲で `\ IO` を字で見る。Java import は純粋な役に 25 本あるので物差しにしない。(2) TexData は record の alias・参照 95 は全部 type-use → alias で旧名が通る見込み。(3) devtools 5 本: PropertyTest→app・Scene3dCheck→physics・RenderManifest→drawing・AllocMeter→framework・GameLogger→framework（呼び手 0・(d) 候補）。どれも src の呼び手 0 で逆向きなし。(4) AudioStreamPlayer は引く物 0（「engine の別ファイルが引く」は誤り）・scene へ振って逆向きなし。(5) engine_world の頭の語 91（87 は 1 役）→ 規則は約 90 行の名前の表。全体で規則と例外 140〜150 行。
- 残る穴: L1 に effect の辺の補い・L3 の物差し・L2 の engine_world・5.1 の 82 def を testkit へ動かすと名前が変わる（test 133 ファイル・897 参照）・14 節の cell-lod 7.2 の記述が古い。見積もり B は 16〜21 h（段 1 を 5〜6 h）。
- 台本: /private/tmp/claude-501/s/931722213906/scratchpad/r3/{a,b,c}.py（v2/run2.py を import）。java・make は流していない。
- 次: 担当が残る穴 1〜5 を第 3 版へ書き足す → 親が差分を見て人へ 9 節（最終 10 行）を通す → 段 0。

## 第 3.1 版（12-06・直す担当・sonnet）
- 直した物: plans/layer-split.md だけ（第 3 → 第 3.1）。ソース・他の plans・コミットは触っていない。調べ直しはせず review3.md を根拠にした。
- 穴 1: 13.2 L1 に effect の辺の補い（17 本の名前を字で探す・+0.5 h）。穴 2: L3 (a) を `\ IO` だけに（`ext=` の範囲・Java import は物差しにしない・凍結の初め 10 ファイル）。
- 穴 3: L2 の engine_world は頭の語の表（約 90 行）・`bin/fge layers add`・「1 手が無い」は engine と render_gl だけ・フォルダ切りは採らない（1.1 にも）。9 節 #18 を追加。
- 穴 4: 5.1 を「段 0 は test のファイルだけ・src の 82 def は段 7a の審査の後（名前が変わる 133 ファイル・897 参照）」に。穴 5: 14 節を条件で書き直し済みに直し、cell-lod 側へ「layer-assign.tsv の行を消す・相談番号は #12」の申し送り。見出しは第 3.1 版。
- 小さな直し: 1.1 の #2 → #3・devtools 5 本の振り先の表・AudioStreamPlayer の理由（引くファイルは自分以外に 0）。9 節の先頭に最終 10 行の表・#18（engine_world の登録）・#19（AGENTS.md・engine-dev.md の文言・段 6 で見せる）・#17 は表から外した旨。
- 見積もり: 段 1 を 5〜6 h・B 16〜21 h（段 0・1 だけ 9.5〜11.5 h）・C' 19〜25 h・A' 42〜60 h。0 節・6.4 の表・7 節・12 節をそろえた。
- 次: 親が差分を見て人へ 9 節の 10 行を通す → 段 0。

## 段 0（12-06・実装担当・枝 worktree-agent-ad0b704069f5577d0・push・merge なし）
- 置き方: 台本は python でなく **go（`bin/fge layers cover|edges|testroles|commits`・go/internal/layers/・go/cmd_layers.go）**。manifest は `bin/lint-rules/layers.json`。`make lint ONLY=layers` は 3 本（cover・edges --check・testroles --check）を流す。索引（build/refactor/spans-resolved.{decl,refs}.tsv）が要るので既定の束には入れていない。
- 振りの出し方: 規則は上から最初に当たった物が効く（`where` 前方一致・`heads` 名前の頭の英単語・`regex`）。例外表は規則との差だけ（規則と同じ振り先の例外は止まる）。src 555・test 393 を 1 度ずつ覆う（規則 43 行・例外 81 件）。python の v2 の振りに、Mip・AudioStreamPlayer → scene と engine_world の 5 本（PropertyTest→app・Scene3dCheck→physics・RenderManifest→drawing・AllocMeter・GameLogger→framework）の決めを入れて生成した（生成の台本は scratchpad/s0/gen.py・一度きり）。
- 辺の検査: 逆向き **166 件・9 組・役の境 20・区画の間 146 で 3.2 の表と一致**（組ごとの件数も 134/11/9/5/2/2/1/1/1）。devtools の deps は `backend_cpu` だけ（1 節の「app は引かない」どおりで 166 のまま）。Mip を scene に振っても scene → shading は 9 のまま（中身は Mip→ShaderEval 5＋ShaderGen 4。4.1 の「Mip の 5 は振り直すと消える」は TexData を下ろす段 2 の後の話で、段 0 の時点では消えない。3.2 #3 の中身の書きぶりを後で直す）。
- test の振り: 引く物の一番上で振った結果が manifest と 0 本の差（`layers testroles`）。5.2 の表から動いた所: devtools 25→15・app 39→43・framework 28→31・physics 6→8・scene 64→63（devtools の 5 本の振り直しで、それを引く test の振りが動くため）。自前の道具だけの 6 本は、同じ頭の語の test と同じ役にした（引く物が無い物は差に数えない）。
- 過去コミット: pinned の 50 本（性能 25・表現 25）で 1 役に収まる割合は **18 役 18/50・14 役 30/50・今の package 38/50 で 7 節と一致**。「2 つ以内」は 40・45・46（7 節は 38・43・46。段 0 の振りで 2 本ずつ増えた）。平均の大きさは 6.4k・7.7k・19.2k（package は engine_web・engine_full を含む 6 単位）。
- testkit: sync-layers に `engine/testkit/*.flix` を各作業場の test へ張る 1 行（probe の .flix で 3 作業場へ張れる事を確かめて消した）。**ファイルは動かしていない**。索引では TestGltf・TestDecoder を引くのは engine/test の中だけ（他 package から 0 件）で、engine 自身の test は engine/test を直に組む（engine の側にも張る道が無い）ので、今動かすと engine の test が壊れる。移す物が出る段 7a で「engine 側にも張る道」を足す（Makefile のコメントに書いた）。
- 見つけた事: 索引は effect の宣言を持たない（L1 の補いは段 1）。`LINT_SH_layers` と gates.json の go の表への登録が要った（gates の門が止めた）。
- 測り（6.3）: 段 0 の「測りの前（総秒・ピーク RAM・build/ の容量）」は **やっていない**（重い処理の lock を他の担当と共有するため。段 1 の前に別の 1 本で取る）。
- 次: 親が段 0 の枝を見て main へ merge → 段 1（fge layers check・凍結リスト・search --layer・docs 生成）。段 1 では `frozen.reverseEdges` を「増えたら止める」に使い、`publicApi` を L4 に使う。この notes.md は main では未追跡なので、merge の前に main 側の同名ファイルをどけるか、この枝のファイルを main の物に重ねて上書きする。

## 段 1（12-06・実装担当・枝 worktree-agent-a02f4dcd767718b85・push・merge なし）
- 作った物: `bin/fge layers check [--info] [--if-fresh]`（L1〜L7）・`layers docs [--check]`（docs/layers.md を manifest から生成）・`layers add <ファイル> [役]`（同じ役の頭の語の規則があれば語を足す・無ければ例外表へ）・`layers freeze [--init]`（凍結を減る方向にだけ書き換える）・`bin/fge refactor search … --layer <役>[:区画]`（search だけ。中は --all で全件を受け、30 件で切り直す）。precommit に `layers` を足した（索引が古い・無い時は索引を読む検査を飛ばして知らせる・覆いと docs の食い違いは止める）。`make lint ONLY=layers` は check ＋ testroles --check。
- 凍結（layers.json の frozen）: reverseEdges 9 組（166 のまま）・effectEdges 1 組（scene → platform 5）・internalEdges 12 組・ioFiles 10・unusedPub 409。`ioForbidden`（base・scene・shading・physics）を manifest に足した。
- 計画とずれた所:
  - L3(a) は kind=pure の役全部だと 14 ファイルになる（audio・drawing の engine_world 4 本が入る）ので、計画どおり base・scene・shading・physics だけを `ioForbidden` で選んだ（10 ファイルで計画と一致）。
  - effect の逆向きが 1 組出た（scene → platform 5）。計画の 166 には入っていない別の凍結。解くのは段 2 で一緒に見る。
  - L4 は「参照が 0 の pub」を索引全体で数えた（409 本）。計画の 2,130（外から使われない pub）とは別の物で、ゲーム・テンプレが使う物を含む。名前に `$` が付く Flix 生成の def は索引を作るたびに番号が変わるので除いた。
  - L6 の Internal（別の役が `X.Internal.*` を引く）は 12 組・約 230 参照が最初から凍結（renderer → scene 96・backend_cpu → scene 73・shading → scene 29 が大半）。段 2 の逆向きの解消と別の話で、減らすかは人が決める。
  - L3(b) は 210 ファイル（情報だけ・`--info` で一覧）。
  - 索引の `decl.tsv`・`refs.tsv` は、.flix を直した後の `search` では作り直されない（直したファイルを字で補うだけ）。check の前に作り直すには `build/refactor/spans-resolved.{decl,refs}.tsv` を消して `bin/fge refactor search <語>`。`--if-fresh` は索引より新しい .flix があれば飛ばす。
  - `--role perf|look` は作っていない（計画 8 節の併用の印。`docs/layers.md` の表で足りる間は見送り）。AGENTS.md・engine-dev.md は触っていない（段 6）。
  - layers.json の書き出しは go の MarshalIndent（末尾に改行が付く）。freeze で 同じ件数の組の並びが入れ替わることがある。
- 前の測り（6.3・段 1 の前・worktree・温まった状態）: test-engine 10.6 s / 3.8 GB・test-engine_world 19.2 s / 7.0 GB・test-engine_tools 12.8 s / 3.5 GB・test-render_gl 43.0 s / 8.1 GB（ピーク RSS）→ 総 wall 約 86 s。根の make check 5.8 s / 6.7 GB。`du`: build 120M・.layers/*/build は engine_tools 220K・engine_world 64K（render_gl の .layers は 13M 全体・build 小）。
- 次: 段 2（ProcessEnv ほか 9 本を engine へ寄せる・SpecKey・TexData・Mip・colorOf…）。段 2 で凍結を縮める時は `layers freeze`。

## 段 2（12-06・実装担当・枝 worktree-agent-a68aa3f6e99422014・push・merge なし）
- コミット: bd7e856e6（はみ出し 9 本）・935190959（GpuTimer）・6b7639527（TexData・colorOf・Sustain・ViewCtx・Filmstrip）・merge（段 E 取り込み）。
- はみ出し 9 本の行き先: Suggest→engine/src/core・Hit→scene3d・ProcessEnv と AtomicFile→platform・ShaderAst 4 本→shader（ファイルごと・mod 名そのまま）。ToolsProcessEnv は消して呼び手 3 を ProcessEnv.snapshot へ。test は動かしていない（TestHit は engine_world・TestShaderAst は render_gl に残り、engine を見るので通る）。
- ずれ 1: engine の契約層の規則（forbid.json の engine-contract-import・jvm-call・system と process-env/exit-entry）が ProcessEnv（Sys.Env・System.exit）と AtomicFile（java.io.File）を止めた。skip に 2 ファイルを足し WhyNot を書いた。計画は「引く先は engine の中か標準だけ」としていたが契約層の規則は見ていなかった。docs/modules/engine.md に 5 モジュールの行を足した（api-index の門）。
- ずれ 2（3.2 の #2）: GpuTimer は「ファイルを動かす」でなく manifest の振りを gl→plan へ変えるだけで済んだ（GL の呼びを持たない）。
- ずれ 3（#3）: SpecKey を ShaderDoc.Internal.SpecKey へ改名して scene へ置く案は **やっていない**。置くと L6（別の役の Internal）が shading→scene 29→34・renderer→scene 96→97 に増え、凍結は増やせない。人の判断待ち: (a) 凍結をこの 2 組だけ +5・+1 して改名する (b) SpecKey は shading のまま（今の形）にして scene→shading の 4 参照（MaterialBuild 2・StaticBatch 1・Merge 1 → ShaderGen.hashMaterial/eqMaterial）を残す。今は (b)。TexData は Mip（scene）へ実体を下ろし ShaderEval.TexData は `type alias TexData = Mip.TexData` で残した（Mip→ShaderEval 5 は 0）。alias で旧名は通る（engine・engine_world・render_gl のテストと bench の参照が緑）。
- #4 colorOf: 実体と補助 4 本を DocJson へ（DocJson.colorOf は pub。UiDoc.colorOf は包みで残る）。LightDoc・TerrainDoc・FxDoc は DocJson.colorOf を呼ぶ。これで drawing→ui 5 が 0。新しい pub 1 本（DocJson.colorOf）なので事後の確認を人へ。
- #6 #7: SortingLayer は ctx を `{ warnOnce = WarnSink.WarnSink | r }`（App.ViewCtx は構造が合うので呼び手は変わらない）・AudioMixdown.MixFrame は Sustain の形を直に書いた。pub の型は構造で同じ。
- #8: Filmstrip（PNG-8 の書き出し）は RenderCache が使うので役を devtools→backend_cpu に振り直した（ファイルは動かさない）。
- #5 は **飛ばした**（scene→platform 2 参照）: Gltf.Internal.preparse→ProjectLoader.Internal.gltfOptionsOf は中で ProjectLoader.readGltf（platform の private def）を呼ぶので、1 def を動かすだけでは消えない。readGltf ごと Gltf 側へ移すと platform→scene の Internal が新しく 1 組できて L6 が増える（または Gltf に新しい pub）。Model3d.loader→ProjectLoader.loadProject は project.json を読む effect で、これも別の直しが要る。preparse は索引の呼び手 0（Worker の JS から名前で呼ぶ見込み）なので引数を変えない。
- 逆向きの前後: 166 件・9 組 → 140 件・3 組（残り: plan→gl 134・scene→platform 2・scene→shading 4）。役の境 20 → 6。計画の「役の境 0」は #3（4）と #5（2）が残る分だけ未達。
- 確かめ: shader-dump の前後 diff は 0（2727 本・62,786,779 字・main の 404031390 と比べた）。make test の engine 1731・engine_world 2162・engine_tools 438・render_gl 1276 が緑。sync-engine-full で engine_full の型検査も緑。テンプレートの check は rpg・tidepool・retro3d・sound-novel が OK（game-starter は project.json が置換前の形で元から check できない）。rpg-starter の reference-check は 16 枚一致。
- 道具の注意: worktree の bin/fge-go は古いことがあり `make go-build` が要る。索引を作り直すと root src/ の symlink が自動で足される（git へ入れる）。python の heredoc や複数行の sed は worktree の判定器が止めるのでファイルに書いて流す。

## 段 2 の続き（12-06・枝 worktree-agent-a0d914f1f4c746051・push・merge なし）
- 段 A（22f1e8ec3）: キー名の引きを `GameEngine.getKey`・`getKeys`（platform）へ。`InputMap.keyOf`・`keysOf` は pub のまま中で呼ぶだけ（bench/hd2d_town が使う）。`DocField.Internal` は GameEngine を直に呼ぶ。engine の TestKey に 2 本。framework → app 2 → 0（check の落ちが消えた）。逆向き 142 → 140。
- 段 B（3ed830244）: SpecKey は notes の想定どおり `ShaderGen.Internal.SpecKey` という mod だった（改名先は `ShaderDoc.Internal.SpecKey`）。ファイルを engine/src/shader/ShaderDoc/Internal/ へ動かし layers.json の例外表で scene に振った（`layers add` は shader/ の規則に当たって足せない）。scene の 4 か所（MaterialBuild 2・Merge 1・StaticBatch 1）は直に呼ぶ。ShaderGen の外向きの口（eqSpec ほか 5 本）は残す。scene → shading 4 → 0。逆向き 140 → 136・2 組（plan→gl 134・scene→platform 2）。
- L6 の凍結: shading → scene 29→34・renderer → scene 96→97（人の許した分だけ手で増やした）。ほか renderer → shading 3→2（MaterialIntern が scene の Internal を引くようになった）は freeze で縮めた。
- 確かめ: shader-dump 前後 diff 0（2727 本・62,786,779 字）・test engine 1733・engine_world 2244・render_gl 1276・engine_tools 438 緑・make check OK・layers check OK・docs --check 一致。
- 次: 残る逆向きは plan→gl 134（render_gl の中の区画）と scene→platform 2（段 2 の #5・readGltf と loadProject）。
- 道具の注意: worktree は build/refactor の索引の clone が古く refs.tsv が無い。spans-resolved.*.tsv を消して `refactor search` で作り直してから layers check。engine/src のファイルを動かす時は src/ と engine_full/src/ の symlink も git mv 相当で付け替える。

## #5（12-06・枝 worktree-agent-ad8c819d15e8db0ba・push・merge なし）
- "gltf" の読み方を scene へ移した。新 mod `Gltf.Internal.ProjectOptions`（engine/src/scene3d/Gltf/Internal/ProjectOptions.flix・readRoot・readText・loadFile）。ProjectLoader は新 pub `Gltf.readLoadOptions(root)`（中は readRoot）を buildProject から呼ぶ。Internal を直に呼ぶと L6 が増えるので pub で包んだ。
- `Gltf.Internal.preparse` は readText を呼ぶ（引数・戻りは同じなので engine_web の Worker は変更なし）。`Model3d.loader` は loadFile（project.json の "gltf" だけを読む。ほかの欄が壊れていても gltf は読める点だけ前と違う）。
- 消した: ProjectLoader.readGltf・optionalBool・ProjectLoader/Internal.flix（空になった）と layers.json の例外と symlink 2 本。
- 逆向き: scene→platform 2→0・L6 scene→platform 1→0。残りは plan→gl 134 のみ（役の境 0）。make check・test-engine 1733・test-engine_world 2244 緑。

## pre-commit の穴（12-06・枝 worktree-agent-a6b758e542d50f9dc）
- 原因: layers が読む build/refactor/spans-resolved.{decl,refs}.tsv を書くのは flixlint の LoadDecls/rebuildDecls（show・context・`index --decls`）だけ。`usages`・`search` が作り直すのは spans-resolved.tsv（全体）だけで decl・refs の更新時刻は動かない。IndexStale は refs.tsv の更新時刻を見ていたので、usages の直後でも「索引より新しい .flix」と出て --if-fresh が L1・L3・L4・L6 を飛ばした。
- 直し: IndexStale を中身で決める（decl.tsv の `#file <パス> <ハッシュ>` と今の .flix の sha256 頭 8 バイト・decl と refs の頭の src= の一致）。写しの道（src/<pkg>/…）は realPath で実体へ。索引に入らない区画（engine_web・engine_full）は見ず、入る区画のフォルダに足した新ファイルは古い扱い。
- コミット時: precommit.json の when が .flix（覆う src・test）か layers.json・docs/layers.md を足した時だけ layers を呼ぶ。そこで古ければ `refactor index --decls` で作り直し（落ちたらコミットを止める・作り直しても古いなら止める）、`layers check`（--if-fresh なし）を流す。関わらない物だけのステージでは layers 自体が走らない。
- 秒数: 作り直し 7.2 秒（常駐が温かい時・.flix 1 本変更）／冷えた索引から 8.4 秒。合っている時は java を起こさず約 1.4 秒。
- 手で直した後は `bin/fge refactor index --decls`（usages だけでは decl・refs は新しくならない）。
