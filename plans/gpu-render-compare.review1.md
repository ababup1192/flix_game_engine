# gpu-render-compare レビュー 1

対象: `.claude/worktrees/agent-af52ef04636d4ecfc/plans/gpu-render-compare.md`・`.notes.md`（2026-12-07）
読んだ物: 計画・メモ・docs/headless-render-recipe.md 9 節・backend-parity・render-cache・engine-verify・
plans/gpu-cpu-content-diff.notes.md・noise-int-hash.notes.md・go/internal/reference/reference.go・precommit/refdrift.go・
shotsdir/shotsdir.go・mk/game.mk（render-all〜compare）・Makefile（render-all・render-par・diff・baseline-check）・
engine_full/src/full/GpuShot.flix（refactor の索引に無いので Read）・bench/webgpu_v1/tolerance.tsv。java は起こしていない。

## 点数: 68 / 100

測りは良い（揺れ 0 を JVM・並び・単独で追試・GPU と CPU の差を場面ごと・位置まで出している・時間の比が明快）。
方向（3）を推す理由も筋が通る。ただし「GPU の基準をいつ・何から作ってよいか」の条件が 1 つ欠けていて、
その穴から退行を基準へ焼き込める。また `render-all` の意味を替える波及が表から漏れており、鍵の中身も engine のリポでの
開発と合わない。下の 1〜4 を直せば 85 点前後。

## 直すべき点（重さ順）

### 1. 【重大】GPU の基準を作る条件に「今の CPU の絵が git の SHA256SUMS.txt と完全一致」が無い

4-2 の「無い時の作り方」2. は「GPU の絵と CPU の絵を許容幅で突き合わせる（CPU の絵が無ければ CPU で描く）」だけで、
その CPU の絵が git の基準と同じかを見ていない。作業ツリーに未コミットの絵の変更（字 1 行の退行を含む）がある時に
reference-check を打つと:
CPU で描く → git と違う絵 → GPU と許容幅で比べると通る（同じ中身どうし）→ GPU の基準に退行が入り、
しかも「作った時の CPU の SUMS の SHA」は git の物なので**古さの検出も通る**。以後その退行は GPU の SHA 比べで永久に緑。

直し: 作る（作り直す）条件を 2 段にする。
1. 同じ作業ツリーの CPU の描き出しが git の SHA256SUMS.txt と **SHA で全場面一致**（ここで退行は止まる。render-cache が効けば 15〜17 s）。
2. その CPU の絵と GPU の絵を許容幅で比べる（ここは「GPU が壊れていないか」だけを見る）。
1 が通らなければ GPU の基準は作らず、CPU 比べの結果（NG）をそのまま返す。
この形にすると問い 1・問い 2 の答えが同じ規則で決まる（下の「問いへの推し」）。

### 2. 【重大】`render-all` を GPU へ替える波及が 4-1 の表から漏れている

`render-all` と `build/shots/` は計画の表に無い所でも CPU の絵として読まれている（grep で確かめた）:

| 口 | 今の前提 | GPU 化で起きる事 |
|---|---|---|
| `Makefile` の `diff`（336 行） | `make render-all && make diff` の後、`build/shots`（か gallery の新しい方）を CPU の reference と並べる | render-all が shots-gpu へ書くと、diff は**古い CPU の絵**を並べる（黙って古い） |
| `bin/baseline-check.sh`（`SHOTS_CHECK=1`・Makefile 705〜722） | テンプレの render-all の build/shots を CPU の SHA と比べる | GPU の絵になれば毎回赤、または古い絵を比べる |
| `render-par`・`render-changed`（release スキルの 1 番目の手順） | 各テンプレの render-all = CPU | release の前の全量が GPU になる（4-1 の「release は CPU」と食い違う） |
| `new-game` の産声の確認（Makefile 1832・1918） | render-all を通す | GPU の無い/ある機械で道が分かれる。確かめる物が揺れる |
| `go/internal/status`（shotsdir.Pick） | build/shots の新しさを出す | shots-gpu を知らない |
| `reference-update`（game.mk 252）の依存 `render-all` | `FGE_RENDER_CACHE=verify` の CPU | GPU の絵で SUMS を作る事故（FGE_GPU=off を target に付け忘れると git の基準が GPU の絵になる） |
| agents-pack/AGENTS.core.md 74 行・release / render-loop / critique-render / add-template の SKILL・docs 10 本ほど | 「render-all = CPU・決定的」 | 全部書き換え |

推し: **`render-all` の意味（CPU・build/shots）は替えない**。GPU の全場面は別の口（例 `bin/fge render --all --gpu`・`make render-all-gpu`・
置き場 `build/shots-gpu/`）にして、それを使うのは `reference-check` と pre-commit だけにする。
人の決めた「普段は GPU」は reference-check の中で満たせる。こうすれば diff・baseline-check・render-par・new-game・release は 1 行も触らずに済み、
`reference-update` が GPU の絵を拾う事故も型（口の分離）で起きない。

### 3. 【重大】鍵の選び方が engine のリポでの開発と合わず、絵を変えうる物が抜けている

- **engine の版は鍵に入れない方がよい**。engine のリポのテンプレは版の字を替えずに render_gl・engine を直す（版は鍵で変わらない）。
  逆にリリースで版だけ上がると、絵が同じでも全ゲームの GPU の基準が冷え、CPU の全描き（3D は cache 次第で 9 分台）を払う。
  古さは「CPU の SUMS の SHA の写し」と「GPU の SHA の不一致」で拾えるので、版は鍵でなく記録（メタ）に置く。
- **抜けている物**:
  - Dawn（WebGPU のネイティブ）と lwjgl の版（flix.toml の `[mvn-dependencies]`）。Dawn の更新で WGSL の訳し方が変わる。
  - JVM の版。`GpuShot.writeFastPng` は ImageIO の PNG の書き手でバイト列を作る。SHA は**PNG のバイト列**なので、
    画素が同じでも JDK の更新で全部違って見える。字のアトラスを AWT で作るならその分も JVM に依る。
    render-cache が鍵に `java.runtime.version` などを入れているのと同じ理由（docs/render-cache.md の表）。
    別案: SHA を PNG のバイトでなく復号した画素（幅・高さ・RGBA）に取る。こちらなら JVM の PNG 書き手には依らない。
  - 実際に塗った backend（WebGPU か GL か）。`painterOf` の字に入っているなら足りるが、計画に「GL へ落ちた回は鍵が別」と明記する。
- **ドライバの版は取れる**（Mac は `painterOf` の字に `Metal driver on macOS Version 27.2 (Build …)` が出ている）。
  Windows・Linux の Dawn の adapter info の `driverDescription` は vendor 任せで空のこともある。空なら OS の版で代え、それも無ければ鍵を作らず CPU、と決めておく。
- 鍵は字のまま置き場のパスに使わず、SHA-256 に畳んだ短い字 + 中身を `key.txt` に残す（パスに空白・括弧が入る）。

### 4. 【重大】GPU の道の中で黙って CPU へ落ちる所がある

`GpuShot.renderShots` は Mode.Auto で GPU が開けない・塗る途中の例外・WebGPU の誤りがあると None を返し、呼び手が **同じパスへ CPU で描き直す**。
GPU の基準を作る回・比べる回にこれが起きると、shots-gpu に CPU の絵が入る（作る回なら CPU の絵が GPU の鍵で基準になる）。
直し: GPU の全場面の口は **Mode.On 固定**（落ちたら JVM ごと失敗）にし、CPU へ落とすかは go の側（reference）で決めて 1 行言う。
あわせて「1 つの JVM の中で一部の場面だけ CPU」が起きない事を確かめ方に入れる。

### 5. 【中】GPU だけ変わった時・CPU だけ変わった時の流れが無い

- **GPU だけ変わった**（render_gl の WGSL を直した・Dawn を上げた。CPU の SUMS は同じ）: 今の計画では reference-check が GPU の SHA で赤になり、
  CPU 基準は変わっていないので reference-update しても意味が無い。`GPU_BASELINE=rebuild` が出口だが、その時に
  **古い GPU の基準との画素の差（場面・px・最大差）と debug/ の左右の図**を出して人に見せる、と書く。これは今まで誰も止めていなかった
  「実機の絵だけの退行」を止められる新しい価値なので、計画の利点として書き足してよい。
- **CPU だけ変わった**（SoftRaster＝engine_tools の直し・テンプレの `SceneRender.sceneOf` の直し）: GPU の道は SoftRaster も sceneOf も通らない
  （GPU は App の view を `paintOnce` で塗る）。普段の確かめが GPU だと、これらの退行は**リリースまで見えない**。
  直し: pre-commit / `make verify SUITE=affected` の選び（gates.json・test-select）で、engine_tools の塗る道と `src/render/` を触った時は CPU の reference-check を選ぶ。
  これは 3 節で退けた「振り分け」を**場面の中身でなく変えたファイルで**やる形で、退けた理由（全場面に差がある）に当たらない。

### 6. 【中】揺れ 0 の根拠と、揺れが出た時の止め方

- 根拠は「同じ機械・数分の間・負荷の無い時・JVM 3＋単独 2」。窓の有無・別の GPU の仕事（画面・ブラウザ）と並ぶ時・
  電源（低電力）・2 台目は未測定。Dawn の pipeline の作り直し（初回と 2 回目）は JVM を替えているので見た事になる。
  前の場面の TileCache を持ち越す（`paintAll` の foldLeft）ので、並びを替えた追試をしたのは良い。
- 段 1 の追試に「`make render-par` のように 4 本の GPU の JVM を同時に」を足す（pre-commit と並びで実際に起きる形）。2 台目の機械が無いなら「無い」と書いて段 1 を閉じる。
- 揺れが出た時の止め方が「許容幅比べへ落とす」だけ。許容幅は退行を見ないので、それは黙って緑にするのと同じ。推し:
  GPU の SHA が違ったら**その場面だけ新しい JVM で 1 回描き直す** → 基準と同じなら「揺れ」として 1 行言い `build/gpu-reference/flaky.tsv` に足し、
  そのゲームはその回 **CPU の SHA 比べへ落とす**（緑にはしない）。同じ鍵で揺れが 2 回記録されたら、その鍵では GPU の基準を使わない。

### 7. 【中】許容幅 1.5% を一律にせず、作った時の差を場面ごとに記録して比べる

main・walk は CPU との差が 0.003%（20 px）なのに、一律 1.5% だと 8640 px（字なら数行）まで通る。
GPU の基準を作る時に場面ごとの `>2/255 の割合・差 px・最大差` を基準の横（`stats.tsv`）に記録し、作り直す時は
「前の記録の 2 倍＋0.05% を超えたら止める」のような ratchet にする。1.5% は記録の無い初回だけの上限に残す。
GPU だけの退行（5 節）を作り直しで焼き込む穴も、これで大きく狭まる。

### 8. 【中】左端の 20 px（全場面・最大差 96）を基準を作る前に突き止める

全場面に出る・字ではない・GPU と CPU で組み立てが違う（CPU は sceneOf・GPU は App の view）ので、
gpu-cpu-content-diff の帯（HUD を持ち上げ忘れた）と同じ種類の**中身の食い違い**の疑いがある。
片方の道の不具合なら、許容幅は永久にそれを隠す。段 1 に入れる（見積もり +0.25 日）。

### 9. 【中】reference-check の中で誰が何を描くかが決まっていない

今は make の依存（`reference-check: render-all`）が描き、go の `reference check` は読むだけ。計画の「無ければ CPU で描く」
「古ければ CPU 比べへ落とす」は go が描く事を求める。決める事:
- 描くのを go（`reference check`）の中へ移すか、make が GPU を描いて go が足りない時だけ CPU を起こすか。
- CPU へ落ちた時の budget（`check-render-budget`）はどちらの記録で見るか。
- `RESIDENT_STOP`・`render-cache prune` を GPU の道でも呼ぶか（GPU の回は cache を使わないので prune は不要）。
推し: 描く順の判断は go の `reference` に集め（テストを go で書ける）、make は `fge reference check` を呼ぶだけにする。

### 10. 【小】budget（.items.tsv・.json）

GPU の道は App の view を塗るので、CPU の `sceneOf` の組み立ての数とは**数える物が違う**。GPU の RenderList から数えると ITEMS.tsv が全部ずれる。
推し（問い 3）: `allGpu` が CPU の組み立て（`sceneOf`）を**塗らずに**組んで `.items.tsv`・`.static.tsv`・`.json` を書く
（組むのは 10 ms 前後・docs/render-cache.md）。budget の数は今と同じ物のまま、GPU の回でも欠けない。

### 11. 【小】二重の入口・置き場

- `bin/reference-check.sh`・`reference-update.sh` と go の `reference` の二重は、この計画の前に片方へ寄せる（呼び手を確かめて sh を消すか、sh を go の薄い包みにする）。でないと GPU の分岐を 2 回書く。
- 「Windows・Linux は fgehome の既存の置き場」は名前が無い。問い 4 の推しで build/ にすれば要らなくなる。
- shotsdir の Pick に shots-gpu を足すと gallery との新旧判定と混ざる。GPU の置き場は shotsdir に足さず、gpuref 側で持つ方が単純。

### 12. 【小】段・見積もり

4.5 日は軽い。2 節の波及を避けても、go の描く順の移し替え（9 節）・Mode.On の口（4 節）・場面ごとの記録（7 節）・
左端 20 px（8 節）・選びの配線（5 節）・agents-pack と skills の書き換えが乗る。**6〜7 日**と見る。
段 3 の確かめ方に、go のテストで「未コミットの絵の変更がある時は GPU の基準を作らない」（1 節）・「GPU が CPU へ落ちた回は基準を作らない」（4 節）・
「SUMS が替わった時の作り直し」の 3 本を足す。段 4 の「どちらで比べたかが 1 行で出る」は良い。

## 余計な作業

- `make diff` の GPU 版（2 節の 2.）は要らない。GPU だけ変わった時の左右の図（5 節）で足りる。
- 古い鍵のフォルダを古い順に消す仕組みは、置き場を build/ にすれば要らない。

## 問いへの推し

1. **初回の作り方**: どちらでもなく「CPU の描き出しが git の SUMS と SHA で全一致 → GPU と CPU を許容幅で比べる」の 2 段（1 節）。
   CPU は render-cache が効くので普段は 15〜17 s。cold（3D で 9 分台）は engine の塗る道を直した直後だけ。許容幅だけで作るのは退行を焼き込むので不可。
2. **古い時**: CPU 比べへ落とすのは賛成。ただし 1 の規則で作るなら、**CPU が git と SHA で全一致した回は GPU の基準をその場で作り直してよい**
   （初回と同じ安全さ）。「自動で作り直すと壊れた絵を受け入れる」は、作り直しの条件に CPU の完全一致を入れれば当たらない。
   手で `GPU_BASELINE=rebuild` が要るのは「GPU だけ変わった」時（5 節）だけにする。
3. **budget**: `allGpu` が CPU の組み立てを塗らずに組んで記録を書く（10 節）。GPU の RenderList から数えるのは数える物が変わるので不可。
4. **置き場**: ゲームの `build/gpu-reference/<鍵の SHA>/`。worktree ごとに閉じる（OS の cache だと、render_gl を直している worktree の作り直しが
   main の基準を上書きする）。消えても render-cache が共有なので作り直しは 20 s 前後。prune の仕組みも OS ごとの置き場も要らない。
5. **release の門**: 門は git の CPU 基準との SHA 比べのまま（機械に依らない唯一の物）。加えて、今の鍵の GPU の基準が手元にあれば GPU の比べも流し
   （2 s）、無ければ 1 行言って飛ばす。GPU だけの退行（5 節）を出す前に止める唯一の所になる。
