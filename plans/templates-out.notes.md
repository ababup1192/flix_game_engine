# templates-out 引き継ぎメモ

## 12-06 第 1 版（plan-templates-out）
- 読んだ: engine-skeleton-recipes（本文 §0〜§10・notes）・novel-tape-plugins（§0〜§11）・plugin-row-contract（§0〜§1）。review1〜3 は読んでいない（本文に反映済みと見た）。
- 洗い方: `git grep` を Makefile・gates.json・mk・bin・.github・agents-pack・go・testdata・docs へ。.flix には grep していない。
- 分かった事:
  - 別リポの下地は既にある。ゲームの Makefile の ENGINE は `$(FGE_HOME)/engines/$(FGE_VERSION)` へ落ちる（rpg Makefile:17）。flix.toml は engine の版 0.127.0 を持つ。
  - bench/ に rpg 等を移す中間（旧 段 1）は取り消し。
  - physics2d-same・bench/physics2d は templates に依存しない。
  - reference の数: hd2d 4・retro3d 16・rpg 16・novel 35・tidepool 8 = 79。
  - DocSpec は main にある（段を待たない）。
  - ノベルのプラグインは未着手（novel-tape-plugins §8 が次の計画へ送った）。
- 未確認: retro3d の tracked 28.8 MB のうち glb の量・docs の名前の数の再計測・git filter-repo の有無・go 側の template 参照 34 パッケージの中の本当に直す所（行 24 の go/internal/* は一部しか見ていない）。
- 次: 人が §7 を決める → 段 1（前撮り）から。

## 12-06 第 3.1 版（review1 76 点の必須 10 個）
- 段 1（直し）: review1 を全部読み、必須 1〜10 を反映。§2 に行 34（game-starter の assets を外から読む所・約 20 か所）・行 35（go・bin の templates 決め打ちの漏れ: recordwrap:523,539・cmd_jvmprofile:19・core_test:149,161 ほか）。
- 段 2（直し）: §2.5（旧 79 枚の機能→守りの表・`--unused` の 6〜20 h）・§3（小さい線: 2D 800 行・3D 900 行・持たない物）・Plugin の受け口は段 7 へ寄せる（§7 #13）。
- 段 3（直し）: §4 を README 22 行のまま「確かめる物」付きに（候補・engine の要/中の列）・§5 と段 6 を 6a/6b に割り、lib のそろえ方（engines install → use-engine）・版の固定・壊した時の決め・旧名の履歴・tag は v 始まりでないので describe に拾われない。
- 用語は Plugin に統一（§7 #11）。見積は 70〜95 h（Plugin 込み 80〜108 h）。段 5 の間は release を打たない。
- 確かめていない: 行 34 のファイル数は git grep の行頭 20 件まで（全件は段 1）・§4 のテスト名は候補・fpkg-store.sh:197 は第 1 版の引用のまま。

## 12-06 第 3.2 版（review2 84 点の必須 5 個）
- 段 1（直し）: review2 を全部読む。覆いは `--unused` でなく差 T − K（索引は engine 層だけで templates/・bench/ が入らないため）。取り出し方は段 1 の頭で 1 本試す。差の処理は 4〜15 h の仮置き。
- 段 2（直し）: lib は engines install → make engine-upgrade TO=<版>（use-engine は使わない）。6a の 1 本目で空の lib の CI を書き取る。版は flix.toml だけで持つ。
- 段 3（直し）: 段 4 に §2.5 の bench の場面 10〜12 h を入れ、合計 86〜108 h（Plugin 込み 97〜121 h）。determinism は testdata/determinism の入力の台本（rpg は戦闘に入らない）。用語の文と §1 の旧名を直した。任意 1〜6 を入れた。

## 12-06 段 1 前撮り・洗い出し（stage1）
- 本体は plans/templates-out.stage1.md・一覧は plans/templates-out.stage1/（スクリプトは scripts/）。コード・門・テンプレートは触っていない。
- 数: wasm の engine の関数名 4,035（rpg 1,678・retro3d 3,630・novel 1,758。hd2d は `〜` の字の漏れ・tidepool は web/WebMain.flix 無しで書き出せない）・T=862・K_test=7,302・K_bench=646・差 T−K=204・処理の対象 D2=92（6b は 43・段 8 は +23）・行 35 は 220 件で未割り当て 0。
- 計画に合わなかった所: ① `--unused` は bench と engine_full を既に見ている（入っていないのは templates だけ）② engine_full/src/full（GpuShot・ShaderVariants・VideoOut）は根の索引の外 ③ sound-novel は古い fpkg で索引が作れず worktree で sync-engine-full を流した ④ game-starter は索引が作れない（5 本だけ数えた）⑤ git grep は spikes/・bench の PLAN にも当たる（除外に足す）。
- 見積もり直し: 差 T−K の処理 4〜15 h → 6〜9 h（段 8 は別に 3〜4 h）・索引外の bench（webgpu_v1・v2）の確かめ 0.5 h を足す・合計 約 80〜100 h。
- 次: 段 2-0（素材の貸し出し）。D2 は webgpu_v1・v2 の確かめで減りうる。取り出し方の落とし穴は stage1.md の (b)。

## 12-06 段 2-0 素材の貸し出し（枝 worktree-agent-ac0dc9bf62d1870a4・コミット ddd8449bc）
- 写した所: engine_tools/test/assets/（Xolonium・PixelMplus10・OFL-Xolonium.txt・LICENSE-PixelMplus.txt）・render_gl/test/assets/fonts/（PixelMplus10・KaiseiTokumin＋OFL・M+ 表記）・engine/test/assets/background.shader.json・bench/common/assets/（Xolonium・PixelMplus10＋表記）・bench/scene3d/assets/（glb 6 本を実体で・deferred/props_a.glb は ../props_a.glb への symlink）・bench/scene3d/tools/glb_bundle.py（参照用の写し）。
- bench の 3 本（hd2d_town・scene3d・sprite_stress）の font の symlink は bench/common/assets へ張り替え。webgpu_v2 の BakedCases は ../common/assets を読む。gates.json は reads を bench/common/assets/ に替え、webgpu_v2 に足し、engine_tools・render_gl から .ttf の templates reads を外した。BootFontGen は render_gl/test/assets/fonts の PixelMplus10 を読む。
- 残し: render_gl/test/TestWgslDawn.flix:146 と Makefile の `.layers/templates` は templates の .shader.json を読むので消さない（行 12・tidepool の写しと一緒に）。docs/shader-doc.md・modules/sprite.md は例としての game-starter（段 2 で直す）。
- go test testselect の TestEngineWorldSrcSkipsOtherLayers は main でも落ちる（tape-check が余分）。無関係。

## 12-08 段 3c（web-load-check の 3D の的・TestShaderVariants を game-starter-3d へ）
- 変えた: Makefile の WEB_LOAD_GAMES 既定を templates/game-starter-3d・testdata/web-size.tsv に game-starter-3d 1570300（取り直した初回の値・3% の門の基準）・gates.json の about と writes・game-starter-3d に web/WebMain.flix（game-starter の写し＋withProject3d）・web/shader-variants.json（TestShaderVariants が書いた・materialShapes 空・variants は "" だけ）・test/TestShaderVariants.flix・SceneRender.shaderScenes（View.sceneInOf を pub に）。
- 書き出しで出た 2 つの template 側の直し: LookDoc の `〜`（フォントに無い字）を「0 から 1」へ（assets/look.schema.json も）・SceneView の environment.background を None へ（sky と両方あると console.error が出る。engine は空を描き background を使わないので画素は同じはずだが reference は撮り直していない）。
- 門: game-starter-3d check OK・test 33 件緑・make web-load-check（game-starter-3d）OK（webgpu・webgl2・preloadahead 同一画素・startup・size・shader-tree・telemetry-tree）。
- 行 8（retro3d を消す前に残る穴）: game-starter-3d には glb が無く記録の materialShapes が空・skinned/cutout/doubleSided の材質の変種・+psx の変種・web.deferred（押してからの読み込み・Controls.loadGate）・大きい束の起動予算・NPC/アイテムの glb の経路が web-load-check で通らない。retro3d の wasm（1,720,575）の方が大きく、TeaVM に無いメソッドで落ちる検出の幅も広い。retro3d を消す前にこれらを bench/web3d_stress 等へ持たせるか決める。WEB_LOAD_GAMES の既定からは外したが、retro3d は手で指せば今も通る。

## 12-08 人の決め: web3d_stress は作らない
- 行 8 の重い web の検査（glb の材質の変種・web.deferred・大きい束の起動予算・人物の glb）は、retro3d を外した時点で守りが無くなるのを受け入れる。下書き plans/web3d-stress.md は作らない決めの記録として残す。

## 12-08 段 6a（examples 枝 stage-6a・push なし）
- 手順: fge engines install 0.128.0 → 各ゲームで make status（bin/fge を配る・無いと engine-upgrade が落ちる）→ make engine-upgrade TO=0.128.0 → test・render-all・reference-check。lib 空は最初の check が約 10 秒で取る。Makefile の直しは不要（ENGINE は FGE_HOME の版へ落ちる）。
- 5 本とも check・test 緑。reference: hd2d・rpg・retro3d 一致。tidepool 全 8 枚・sound-novel の title と portrait-title は engine 側でも同じ不一致（出力は engine と画素一致・基準が古い）。撮り直していない。
- examples に .gitignore（agents-pack 生成物）・README 追記・docs/ci-draft.yml（無効）。
