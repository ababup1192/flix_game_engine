# compute C4 の下ごしらえ — 引き継ぎメモ（git の外）

書いた日: 2026-12-04。main ce6134113。読むだけ（コードは書いていない）。

## 段 1・2（読む）の終わり

- 計画: `plans/engine-gpu-compute.md` の 3.8（受け口・置き換えの表）・5 節（C4 = 2〜2.5 時間）・6.3（当たる所）・R24〜R27・末尾「C0〜C3 の実装で変わった事」。
- 途中の差分: `~/Documents/flix_ge_workspace/flix-plans/wip/compute-c4-on-d94198714.patch`（808 行・12 ファイル＋symlink 3）。
- **大きな事実**: d94198714（C0〜C3 の取り込み）は **今の main の祖先ではない**。
  - `git merge-base --is-ancestor d94198714 HEAD` → 偽。origin/main にも無い。
  - d94198714 を持つのは枝 `worktree-agent-acdcbb34ba5db3691`（C4 の担当の枝の先）だけ。C0〜C3 の本体は枝 `worktree-agent-acea528a59b194393`（13a10362d・origin にもある）。
  - main の first-parent は 16cec8709 → 83a9ffe41（d94198714 の親 16cec8709 の次）。つまり取り込みの merge は C4 の担当の worktree の枝の上で作られ、main へは進められていない。
  - 今の main に `Simulation3d*`・`Render3d/Internal/{Compute,Kernels,SimulationRunner}.flix`・`ComputePass.java` などは無い（`git ls-tree -r HEAD` で 0 件）。
  - HANDOFF.md:29 の「main d94198714 に取り込み済み」は事実と違う。
- 差分の設計（要約）:
  1. MultiMesh3d の record に `simulation` の欄（R24 の形）。`MultiMesh3d.Internal`（新）に withSimulation・simulationOf・asExternalInstances・withState・solveOnCpu。
  2. `Render3d.Internal.SimulationHooks`（新）= encode・instancesOf・solve・endFrame・release の関数の組。実体は `cpu()` と `webGpu(gpu)`（Runner は初めて積む時に作る）。
  3. WebGPU: prepare の頭で compute を積み、宣言の MultiMesh を「体の数だけの 0 の transforms」の印へ置き換え、計画・行は普通の MultiMesh として流す。1 体ごとの値の buffer の印の場所は CPU で書かず、compute の出口から **copyBufferToBuffer で写す**（計画の「1 番に直に差す draw」ではない・WhyNot あり）。
  4. GL・CPU の描き出し（C5 の先取り）: `wrapGl`・`solveOnCpu`・`toInstances` が CPU で解く。
  5. 入口（C6a の先取り）: `WebLayer.withProject3dSimulations`・`Render3d.makeRendererWithSimulations`・`makeScenesWithSimulations`・lint 2 本・DrawHash の鍵。

## 段 3（突き合わせる）の終わり

- 32 ハンク = そのまま当たる 7・替える 10・作り直す 15（WebGpuRenderer.flix の 15 全部）。表は `plans/compute-c4.rebuild.md` の 2 節。
- 差分に無い直し 3 つ: ① C0〜C3 が main に無い ② C3 の pack が 31 番（今は withDitherOpacity・MultiMesh は 1）に 0 を書く → 群れが消える ③ 点光源の影の面の鍵（S1・aed0f798b）が印の行で止まる。
- ぶつからないと読んだ物: W1 の provider・L5 の group 0（写す形なら）・デカールと不透明の写し・太陽の影の控え・depthFromColorAll・IdentityCache。

## 段 4・5（手順を書く）の終わり

- 手順: 段 A（C0〜C3 を載せる 4 本）→ 段 B（C4 本体 7 本）。見込み 3.5〜5.5 時間。
- 相談 4 つ: 写すか差すか・C4 の範囲（C5・C6a の物を外す／MultiMesh3d.Internal は前倒し）・影の鍵・段 A をいつ main へ。
- 道具の記録: refactor の --cached を約 30 回。.flix に grep は打っていない。1 回 `git grep` を打とうとして hook に止められ、hook が代わりに `bin/fge refactor usages WebGpuRenderer.makeScenes` を流した（索引の作り直しで flixlint を起こした・すぐ終わり、残ったプロセスは無い）。

## 段 A の終わり（12-04）
- A1 56fb36614（C0〜C3 の枝を merge）・A2 d20f29f63（pack の 31 番に 1.0）・A3/A4 は sync-engine-full の生成物と HANDOFF.md:29 の直し。
- test-engine 1703 緑・test-render_gl 1253 緑（Dawn は実機で動き SKIP 0。testPackKeepsDitherOpacityAtOne も緑）。lint f32・forbid は OK。api-digest は差分なし。
- jar は main の a71dd272d9ce から 74a38999ac15 へ変わった（A1 の merge で pin 済み・gl-jar-pin をもう一度流しても差なし）。gl-jar-publish は未実行（push と一緒に人の承認待ち）。
- 計画とずれ: check-api-index は make の口でなく、precommit の check-docs-sync の中（緑）。影の面の持ち越し（相談 3）は段 B で直す。

## 段 B の B6 の終わり（12-04）
- 影の面の鍵から印の行を外した: Upload.numberInstances が withContentKeys の答えを Simulations.withoutKeysOver(reserved, …) に通す。ShadowMaps は触っていない。
- TestSimulationsDawn の testMovingFlockRedrawsItsShadowFaces（点光源 1・64 羽・0.0 と 0.5 秒の 2 コマ）: 直す前は赤・直した後は緑。test-render_gl 1254 緑（画素の差なし）。
- 未追跡だった symlink 4 本（sync-engine-full の生成物）と TestSimulationsDawn は B6 のコミットに含めた。TestSimulationsDawn は B7 で他の 4 本を足す。

## 段 B の B7 の終わり（12-04）
- TestSimulationsDawn に 4 本（出口と CPU が刻み 0 で一致・同じ宣言 2 コマでバイト同じ・30 刻み後も近い・宣言は数 0 に見える）。Dawn は実機で動き SKIP 0。
- test-render_gl 1258 緑・test-engine 1709 緑。camera の roll・createFrom の None は B6 までに入っていた。

## 段 B のレビュー 1 回目（12-04・opus・読むだけ）
- 点数 84。B1〜B7 と相談 1〜3 の決めに合う。C5（cpu・wrapGl・solveCached・toInstances）・C6a（fromSimulation・WebLayer・forbid・DrawHash）は紛れていない。
- 正しさで見た所（問題なし）: reserved は next が単調なので若い順・writeInstances の区間の切り方・copy の位置 (instanceBase + first) × 128 と大きさ min(count)・prepare の頭の compute は stageScene の flush で先に submit される・buffer の作り直しは stageScene の後に引くので新しい方・endFrame の世代の比べ（進める前の gen）・影の pass の群れの行は plain＝VertexColor。
- 必須: ① TestSimulationsDawn.testComputePathStaysCloseToCpuAfterSteps は lit(cpu)=0 でも通る（0*4<=0）→ lit > 50 を足す。② 画素の閾値（20 画素・1/4）の根拠に実測の値をコメントかここへ書く。
- できれば: testDeclarationLooksEmptyToCountReaders は engine の testDeclarationHasNoBodiesYet と同じ中身（Dawn 側を消す）・時刻の違う 2 コマで WebGPU の絵が変わる 1 本・sendInstances の isEmpty の枝は writeInstances(Nil) と同じ（1 本に）・rowOverlaps の VertexColor 限りに WhyNot・SimulationHooks.isSimulation は非 pub でよい・reachOf と boundsOf の半径の重複・知らせの字が C6a の fromSimulation を名指し・Slots の名前・群れの無い場面で毎コマ MutList.empty/toList（小さい）。

## 段 B のレビュー 1 回目の直し（12-04）
- 必須 2 つ・できれば 8 つを入れた。実測: 刻み 0 の GPU と CPU の差 0 画素（群れ 135 画素・閾値 20）・30 刻み後 0 画素（群れ 106 画素・閾値 1/4）。群れを 0 体にした形で closeness の本は赤になるのを確認してから lit > 50 を戻した。
- test-render_gl 1258 緑・test-engine 1709 緑。Slots の名前・性能の件は触っていない。
