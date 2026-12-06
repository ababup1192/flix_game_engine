# gpu-render-compare レビュー 2

対象: `plans/gpu-render-compare.md`（コミット 6ce3ba0de・レビュー 1 を受けて直した版）・`.notes.md`（2026-12-07）
読んだ物: 計画・メモ・review1・engine_full/src/full/GpuShot.flix・templates/game-starter/src/render/SceneRender.flix・
go/internal/reference/reference.go・go/internal/precommit/refdrift.go・go/internal/launcher/launcher.go（RenderAll）・
mk/game.mk（render-all〜compare）・bin/reference-check.sh・bin/lint-rules（check-refs・stage-engine）。
refactor で引いた物: `App.Headless.gpuJob`・`App.Headless.JobKind`・`HeadlessRender.renderPngSoft`・`App.Headless.writeShotRecord`・search 数回。
java・make・go は起こしていない。

## 点数: 80 / 100

レビュー 1 の 1〜9 はほぼ全部入り、筋も通った（2 段の作る条件・口の分離・Mode.On・画素の SHA・揺れで緑にしない）。
残る穴は「新しい worktree では基準が無いので毎回自動で作る」所で、計画が新しい利点として挙げた
「GPU だけの退行を止める」が、エージェントの普段の働き方（worktree を立てて render_gl を直す）では効かない事。
あとは 4-2 の中の食い違い 1 つと、game.mk が全ゲームへ配られる事の扱い漏れ。下の必須 1〜5 を直せば 88〜90 点。

## レビュー 1 の取り込みの確かめ

| 指摘 | 判定 | 見た所・残り |
|---|---|---|
| 1 作る条件に CPU と git の全一致 | 入った | 4-2 の 2 段。go のテスト ① もある |
| 2 render-all の波及 | 入った | 4-1 の表。ただし `render-budget` の行は「○ そのまま」と 4-3 の「GPU の回は allGpu が書いた物を見る」が食い違う（任意 3） |
| 3 鍵 | 入った（小さい残り） | 版を meta へ・Dawn・lwjgl・backend・パスは SHA に畳む、は入った。Dawn・lwjgl の版を**どの flix.toml から誰が読むか**（JVM か go か）が無い（必須 4） |
| 4 黙って CPU へ落ちる | 入った | `renderShots` は Mode.On なら `bug!` で JVM ごと落ちる（コードで確かめた）。`oneJob` の `case None => shotsWith(...)` を allGpu へ写さない、と一言あるとよい |
| 5 GPU だけ・CPU だけ | 半分 | 流れは入った。ただし worktree では基準が無く自動で作るので「GPU だけ」が素通りする（必須 1）。差の左右の図が rebuild の時だけ（任意 1） |
| 6 揺れ | 半分 | 描き直しの判定が「基準と同じか」だけ。1 回目と 2 回目が違う場合を分けていない（必須 3） |
| 7 ratchet | 半分 | 場面ごとの記録は入った。ただし記録は鍵ごとの置き場にあり、**鍵が替わった時（唯一の自動の道）には前の記録が無く 1.5% に戻る**（必須 2） |
| 8 左端 20 px | 入った | 段 0。不具合なら別の計画に分ける、も良い |
| 9 誰が描くか | 半分 | go に集めるのは良い。make の `reference-check: render-all` を外すと `$(PALETTE)` の前提と、allGpu を持たないゲームの扱いが落ちる（必須 5） |

## 必須の直し

### 1. 【重大】新しい worktree では基準が無く、毎回自動で作る → 「GPU だけの退行」が worktree の中で素通りする

置き場を `build/gpu-reference/` にしたので worktree ごとに空から始まる。4-2 の表では「基準が無い」は鍵が替わった時と同じく自動で作る。
エージェントが worktree を立て、render_gl の WGSL を直してから最初の reference-check を打つと:
CPU が git と一致（WGSL は CPU の道を通らない）→ GPU と CPU が 1.5% 以内（記録の無い初回の上限）→ その GPU の絵が基準になる → 緑。
4-4 で「この計画の新しい利点」とした「実機の絵だけの退行を止める」が、worktree という一番よく使う形で効かない。

直し（置き場は build/ のまま・isolation は保つ）:
- 基準が無い時は、作る前に**主の checkout（`git rev-parse --git-common-dir` の上）の `build/gpu-reference/<同じ鍵>/` を写す**（読むだけ・写した先にだけ書く）。
  写せた時は「主の基準を写した」と 1 行言い、普通の SHA 比べへ進む。写せる物が無い時だけ 2 段で作る。
- `make worktree-seed` で写してもよい（seed の時点で写せば、最初の check で迷わない）。
- go のテストに ⑥「主の checkout に同じ鍵の基準がある worktree では作らずに写す」を足す。

### 2. 【重大】ratchet の記録を鍵の外へ引き継ぐ

自動で作る道は「鍵が替わった（ドライバ・Dawn の更新）」と「基準が無い」の 2 つだけで、どちらも今の鍵の `stats.tsv` は無い。
つまり ratchet は自動の道では一度も効かず、効くのは人が打つ `GPU_BASELINE=rebuild` だけ（人が決めた後なので門として弱い）。
直し: 新しい鍵の基準を作る時は、同じゲームの**一番新しい別の鍵の `stats.tsv`**（無ければ必須 1 で写した主の物）を前の記録として ratchet にかける。
ドライバの更新で GPU の字の縁が大きく変わった時は、そこで止まって人が見る。`stats.tsv` はゲームごとに 1 本（`build/gpu-reference/stats-latest.tsv`）を別に持つ形でもよい。
あわせて「ratchet を超えた時、`GPU_BASELINE=rebuild` で人が通すにはどう打つか」（例 `GPU_BASELINE=rebuild ACCEPT=1`）を書く。今は「超えたら止める」と「rebuild が出口」が同じ口で、通し方が無い。

### 3. 【中】揺れの判定は「2 回目が 1 回目と同じか」も見る

4-5 は「描き直しが基準と同じ → 揺れ」「まだ違う → 中身が変わった」。2 回目が基準とも 1 回目とも違う（揺れていて、しかも中身も変わったか、揺れが大きい）場合が「中身が変わった」に入り、人へ間違った説明を出す。
直し: 3 つに分ける。2 回目 = 基準 → 揺れ・2 回目 = 1 回目 ≠ 基準 → 中身が変わった・2 回目 ≠ 1 回目 → 揺れ（flaky.tsv に足し CPU 比べへ）。
もう 1 つ: 描き直しは「その場面だけの JVM」で TileCache が空から始まる（`paintAll` は前の場面の TileCache を持ち越す）。段 0 で単独と全場面が同じ事は測ってあるので今は良いが、
「単独の描き直しと全場面の 1 回目が並びのせいで違う」も揺れに見える事を 4-5 に 1 行書き、段 0 の追試（並び替え）をその根拠として引く。

### 4. 【中】4-2 の中の食い違い（meta.txt の CPU の SUMS の SHA は比べに使うのか）と、鍵を誰が作るか

- 4-2 の末尾は「`meta.txt` … 比べには使わず、止めた時の説明に出す」。一方、同じ 4-2 の表の 3 行目と 4-6 は、`meta.txt` の SUMS の SHA の写しで**古さを判定**している。
  直し: SUMS の SHA の写しは判定に使う物として `key.txt` と並ぶ別のファイル（例 `source-sums.txt`）へ出し、`meta.txt` は本当に記録だけ（engine の版・JVM の版・時刻）にする。
  写しは SUMS 全体の SHA でなく**場面ごとの CPU の SHA** にすると、止めた時に「どの場面の基準が古いか」を名前で言える（判定の重さは同じ）。
- 鍵の素は 2 つの所から来る: adapter・backend・ドライバの字は JVM（`GpuOffscreen.painterOf`）、Dawn・lwjgl の版は flix.toml。
  ゲームの flix.toml と engine の flix.toml のどちらの `[mvn-dependencies]` か、誰が読むかを決める。推し: `allGpu` が鍵の素の字を `build/shots-gpu/key.txt` へ書き（JVM の中なら実際に載った jar の版を取れる）、go はそれを SHA に畳むだけ。
  go は鍵を知るのに必ず GPU の JVM を 1 回起こす事になる（1〜2 s）ので、4-3 の順 1. の「基準があれば」は「描いて key.txt を読んでから基準を探す」と書き直す。

### 5. 【中】mk/game.mk は全ゲームへ配られる — allGpu を持たないゲームの道と、外す make の依存

- `reference-check` は game.mk にあり、テンプレ 7 本（hd2d・retro3d・rpg・sound-novel・tidepool を含む）と既に作られた人のゲームも同じ口を使う。
  allGpu を足すのは game-starter 2 本だけ（人の決め）なので、go の `reference check` は**そのゲームが GPU の全場面の口を持つか**を先に知る必要がある
  （例 `fge render --list` の出力・`SceneRender.jobs()` の名前・project.json の印）。持たなければ黙って今の CPU の道、と 4-3 に書く。
- `reference-check: render-all` の依存を外すと、`render-all: $(PALETTE)`（project.json へ移す前のゲームの色票の作り直し）が落ちる。
  go の CPU の道が `Launcher.RenderAll`（`RunPrebuild` は通る）を使うなら project.json の prebuild だけで、make の `PALETTE` は通らない。残すか捨てるかを決める。
- `bin/reference-check.sh`・`reference-update.sh` は stage-engine でゲームへ配られている（check-refs・stage-engine.json）。「go の薄い包み」にするなら Windows で飛ばす扱い（`bundleSkipOnWindows`）と、
  古いゲームの Makefile が直に呼んでいる場合の互換を 5 節に書く。

## 任意の直し

1. **差の左右の図は止めた時にいつも出す**。今は `GPU_BASELINE=rebuild` の時だけ。基準の置き場に PNG を置くと決めたので、
   鍵が同じで SHA が違って止めた時点で、基準の PNG と今の PNG の差（場面・px・最大差）と debug/ の左右の図を出せる（数十 ms）。人が「意図した変更か」を決める材料がその場で揃う。
2. **pre-commit の時間と形**: refdrift は今「描かずに、前のコミットより後に描いた絵だけ見る」（WhyNot がコードにある）。GPU でもこの形を保ち、
   描くのは reference-check だけ・pre-commit は `build/shots-gpu/` を読んで画素の SHA を取るだけ、と明記する（960×600 の 2 倍＝1920×1200 の PNG を go で復号して 1 枚 20〜40 ms・2 テンプレ 9 枚で 0.5 s 以内）。
   また「GPU の基準があれば GPU・無ければ今まで通り」の二択ではなく、**新しい方の置き場をそれぞれの基準と比べる**（CPU へ落ちた回は build/shots が新しい）。二択だと、CPU へ落ちた回の build/shots の差を見落とす。
   GPU だけの意図した変更（WGSL）は SUMS が変わらず「意図した差の印」が無いので、`GPU_BASELINE=rebuild` で基準を合わせてからコミットする、と書く。
3. **budget の記録を書く所は engine の拡張**: 今 `.items.tsv` などは `HeadlessRender.renderPngSoft` → `renderPngFull` の中で**塗るのと一緒に**書かれる。
   「塗らずに組んで書く」には engine_tools に記録だけを書く口を足す要がある。5 節の flix の表に `HeadlessRender`（engine_tools）を足し、engine 拡張の相談に入れる。
   書く先が build/shots-gpu なら `check-render-budget`（shotsdir.Pick で build/shots を見る）にも置き場を渡す要があり、4-1 の表の「○ そのまま」を直す。
4. **allGpu の中の順**: `HeadlessFont.buildUiAtlas`（CPU の組み立てが使う）は AWT を使う。GL へ落ちる機械では AWT の後に GL の文脈を作れない（GpuShot の WhyNot）。
   allGpu は `GpuShot.connect` → GPU で全場面を塗る → その後で CPU の組み立て（budget の記録）の順、と書く。
5. **画素の SHA の形を決める**: go の `image/png` は PNG の色の型（RGB・RGBA・パレット・16 bit）で返す型が違う。「幅・高さ・8 bit の NRGBA を行の順に」へ揃えてから SHA を取る、と決め、
   go のテストに「同じ画素を RGB と RGBA で書いた PNG が同じ SHA」を足す（ImageIO の書き手が色の型を替えても基準が冷えないための物）。
6. 見積もり 7.5 日は、必須 1・2・5 と任意 3（engine_tools の口）で **+0.5〜1 日**。8〜8.5 日と見る。

## 7 節の問いへの推し（人の決めの範囲で）

1. **初回の作り方**: 計画どおり 2 段（CPU が git と SHA で全一致 → GPU と CPU を許容幅）。その前に「主の checkout に同じ鍵の基準があれば写す」を置く（必須 1）。許容幅は前の鍵の `stats.tsv` で ratchet（必須 2）。
2. **古い時**: 人の決めどおり「止めて CPU 比べへ・作り直しは reference-update の終わりか `GPU_BASELINE=rebuild`」。足すのは 3 つ:
   ① 落ちた時の 1 行に「今 CPU は git と一致したので `GPU_BASELINE=rebuild` で作り直せる」と打つ字をそのまま出す（その回の CPU 比べが 2 段の 1 段目を満たしているので、人が打てば 2 s で済む）
   ② 写しを場面ごとにして、古い場面の名前を出す（必須 4）
   ③ 人が `git pull` で他人の reference-update を取り込んだ時に毎回 CPU へ落ち続けるのを、`make status` に「GPU の基準が古い（rebuild で直る）」と 1 行出して知らせる。
3. **budget**: `allGpu` が CPU の組み立てを塗らずに組んで書く、に賛成。ただし engine_tools に「記録だけ書く口」が要る（任意 3）ので engine 拡張の相談へ入れ、順は GPU を塗った後（任意 4）。
4. **置き場**: `build/gpu-reference/<鍵の SHA>/` に賛成。worktree では主の checkout の同じ鍵の物を写して始める（必須 1）。主の物へは書かない。
5. **release の門**: 計画どおり（git の CPU 基準との SHA 比べが門・手元に今の鍵の GPU の基準があれば GPU も流す・無ければ 1 行言って飛ばす）。release は主の checkout で流すので必須 1 の穴は当たらない。
6. **SHA の取り方**: 画素の SHA に賛成。形（幅・高さ・8 bit NRGBA）を決めてテストで縛る（任意 5）。AWT の字のアトラスが JVM に依るかは段 0 の追試で見る、も良い。
