# render-all を GPU で回し、基準との比べを手元の GPU の基準へ寄せる計画

状態: 計画（コードは未変更）。レビュー 1（68 点・review1.md）・レビュー 2（80 点・plans/gpu-render-compare.review2.md）を受けて直した版。engine の拡張にあたるので、実装の前に人と相談。
測った日: 2026-12-07・Apple M5 Pro（Dawn Metal・macOS 27.2 Build 26B8119）・game-starter と game-starter-3d だけ。

## 方向（人が決めた・変えない）

- 普段の確かめは「手元の GPU の基準（git に入れない）」と、GPU で描いた絵を **SHA で厳密に**比べる。
- git の CPU の基準（reference/SHA256SUMS.txt）との比べは、リリース前・機械が替わった時・GPU の基準が無い時だけ。
- GPU が使えない機械は今のまま CPU。
- 絵の中身が変わった時（鍵が同じで SHA が違う）は、**自動で取り直さず止めて人が決める**。
  自動で作り直してよいのは、描き手（鍵）が替わった時だけ（その時も 4-2 の 2 段の条件を通ってから）。

## 0. レビュー 1 の取り込み（要点）

| 指摘 | この版での直し |
|---|---|
| 1 基準を作る条件に「CPU が git と全一致」が無い | 4-2 の 2 段（CPU が git と SHA で全場面一致 → GPU と CPU を許容幅で比べる） |
| 2 render-all を替える波及 | `render-all` は CPU のまま。GPU の全場面は別の口（4-1・波及の表） |
| 3 鍵 | engine の版は記録へ。Dawn・lwjgl・JVM・塗った backend を足す。SHA は復号した画素に取る（4-2） |
| 4 黙って CPU へ落ちる | GPU の全場面は Mode.On 固定。CPU へ落とすかは go が決める（4-1） |
| 5 GPU だけ・CPU だけ変わった時 | 4-4 の 2 つの流れ。変えたファイルで CPU の reference-check を選ぶ |
| 6 揺れ | 4-5（その場面だけ新しい JVM で描き直し → 記録 → CPU の SHA 比べへ。許容幅では通さない） |
| 7 許容幅 | 場面ごとの ratchet（2 節） |
| 8 左端 20 px | 段 0 の作業（5 節・まだ描かない） |
| 9 誰が描くか | go の `reference check` が描く順を決める（4-3） |
| 10 budget | `allGpu` が CPU の組み立てを塗らずに組んで書く（4-1） |
| 11・12 二重の入口・置き場・見積もり | sh は go の薄い包みへ・置き場は build/・6〜7 日（6 節） |
| R2-1 新しい worktree は基準が空で退行が素通り | 作る前に主の checkout の同じ鍵の基準を写す（4-2） |
| R2-2 ratchet の記録が自動の道で効かない | 前の鍵の stats.tsv を引き継ぐ・rebuild で通す打ち方を決める（2 節・4-2・4-4） |
| R2-3 揺れの判定 | 「2 回目 = 1 回目か」を足して 3 つに分ける（4-5） |
| R2-4 meta.txt の食い違い・鍵の素 | 古さ用は別ファイル `source-sums.tsv`・鍵の素は allGpu が key.txt へ書く（4-2） |
| R2-5 game.mk は全ゲームへ配られる | allGpu を持たないゲームは CPU の道・`$(PALETTE)`・sh の互換（4-3・5 節） |
| R2 任意 | 左右の図をいつも出す・pre-commit は描かず読むだけ・budget の口は engine 拡張の相談・allGpu の中の順・画素 SHA の形を縛る（4-1〜4-4・5 節） |

## 1. 測った数

### 1-1. 同じ GPU の揺れ（最優先）

JVM を 2 つ替えて（`bin/fge render` を 2 回）描いた。**9 場面すべて SHA が同じ**（揺れ 0）。

| ゲーム | 場面 | 2 回の SHA |
|---|---|---|
| game-starter | title・main・walk・quit | 4 / 4 同じ |
| game-starter-3d | title・main・walk・ramp・quit | 5 / 5 同じ |

- 追試も同じ: game-starter-3d を 3 つ目の JVM（場面の並びを替えた）で描き、main と quit を 1 場面だけの JVM で描いた。どれも先の SHA と同じ（JVM を替えた 3 回と単独 2 回で揺れ 0）。cold の CPU で描いた SHA も git の基準と一致。
- 時刻・並列の順・乱数は、場面が決めた時刻（`Shots.initialWorld` の renderTime）と整数の hash（noise-int-hash 後）で固定されており、揺れの原因は見つからなかった。
- 注意: これは「同じ機械・同じドライバ・同じ engine」の内の話。ドライバ（OS の更新）や GPU が替われば画素は変わる前提で、基準の鍵に入れる（4 節）。
- 注意: 負荷が高い時（別の java が走っている時）・窓が出ない環境・ディスプレイの有無での揺れは測っていない。

### 1-2. GPU と CPU の差（同じ場面を CPU の SoftRaster と比べた）

ゲーム・場面は 960×600。「差 px」は 1 成分でも違う画素・「>1」「>2」は成分の差の最大が 1/255・2/255 を超える画素の割合。

| ゲーム | 場面 | 差 px | >1/255 | >2/255 | >8/255 | 最大差 | 差の出る場所 |
|---|---|---|---|---|---|---|---|
| game-starter | title | 4049 (0.70%) | 0.688% | 0.674% | 0.553% | 162 | 画面中央の枠の中の字（"My Game"・"Press Enter or tap"）と左端の 20 px |
| game-starter | main | 20 (0.003%) | 0.003% | 0.003% | 0.003% | 96 | 左端 x8〜28・y200〜243 の 20 px だけ |
| game-starter | walk | 20 (0.003%) | 同上 | 同上 | 同上 | 96 | main と同じ 20 px |
| game-starter | quit | 3096 (0.54%) | 0.533% | 0.509% | 0.462% | 96 | 画面中央の枠の中の字＋左端の 20 px |
| game-starter-3d | title | 58304 (10.1%) | 0.749% | 0.718% | 0.584% | 148 | 全面に ±1 の散り（階調の丸め）＋字・影の縁 |
| game-starter-3d | main | 55447 (9.6%) | 0.441% | 0.425% | 0.371% | 94 | 同上 |
| game-starter-3d | walk | 72889 (12.7%) | 0.431% | 0.419% | 0.370% | 94 | 同上（床の面に多い） |
| game-starter-3d | ramp | 50376 (8.7%) | 0.494% | 0.479% | 0.372% | 94 | 同上 |
| game-starter-3d | quit | 49160 (8.5%) | 0.959% | 0.922% | 0.822% | 94 | 同上 |

- 3D の「差 px」が 9〜13% なのは、ほぼ全部が ±1（>1/255 は 0.4〜1.0% だけ）。階調（グラデーション）の丸めの違い。見て分かる差ではない。
- title と quit の残りの差の原因（位置からの当て。目では箱の字の縁だけ確かめた）:
  - 差は枠の中の字の位置に集まる（title は 4×4 の格子で中段の中 2 マスに 2081+1948 = 全体の 99.5%・quit は枠の中の字の行）。
    字のアトラスのドット字を CPU はそのまま置き、GPU は拡縮のサンプリングで縁の画素が混ざる、と見立てる。画面の字を持たない main・walk は 20 px だけ。
  - 最大差 162 は字の縁の 1 画素（字の色と枠の色が反対の側へ寄る）。
  - 左端の 20 px（x8〜28・y200〜243）は全場面に出る小さな物。何かは未調査。CPU は `sceneOf`・GPU は App の view と組み立てが違うので、字ではない中身の食い違いの疑いがある（5 節の段 0 で突き止める。片方の道の不具合なら許容幅は永久にそれを隠す）。
- 3D の影（CPU がぼかし GPU がくっきり）の差は、今の 3D の 5 場面では >8/255 が 0.4〜0.8% の中に入っており、割合では見分けられない。
- 結論: 割合の上限（>2/255 が 1.5% 以下）で CPU と GPU を比べると、今の 9 場面はすべて通る（最大 0.92%）。
  ただし字の縁の 1 画素や影の縁は割合に埋もれるので、上限は初回の粗い門だけに使い、場面ごとの記録の ratchet（2 節）で狭める。

### 1-3. 時間

| 道 | game-starter（4 場面） | game-starter-3d（5 場面） |
|---|---|---|
| CPU・render-cache あり（2 回目以降） | 約 15 s | 約 17 s |
| CPU・cold（`FGE_RENDER_CACHE=off`） | （未測定・2D は軽い） | 約 9 分 36 秒（1 場面 約 2 分・11 コア使い切り・CPU 時間 5657 s） |
| GPU（JVM 起動を含む 1 回） | 0.9〜1.4 s | 1.6〜2.2 s |

- GPU は 1 回が JVM 起動を含んで約 1〜2 秒。render-cache が効いても CPU は 15 s 前後で、GPU の 10 倍。
- GPU の道は render-cache を通らない（docs/render-cache.md は SoftRaster 専用）。通す必要もない（1 回 2 秒なので）。


## 2. 許容幅（GPU の基準を作る時の健全性と、作り直しの ratchet だけで使う）

普段の比べは SHA の厳密比べなので許容幅は要らない。許容幅を使う所は次の 2 つだけ。

1. **GPU の基準を作る時の健全性**（「GPU の絵が、git と一致した CPU の絵と同じ絵か」）。4-2 の 2 段目。
2. **作り直す時の ratchet**（レビュー 1 の 7）。

| 見る物 | 案 | 根拠（今の測定） |
|---|---|---|
| 記録の無い初回の上限 | >2/255 の割合が 1.5% 以下 | 最大 0.92%（3D quit）。約 1.6 倍の余裕。1.5% は 960×600 で 8640 画素・字 1 行が埋もれる穴があるので、**初回だけ**の粗い門 |
| 場面ごとの記録 | 基準を作った時の「>2/255 の割合・差 px・最大差」を `stats.tsv` へ場面ごとに書く | main・walk は 0.003%（20 px）なのに一律 1.5% は緩すぎる |
| 作り直す時（ratchet） | 前の記録（無ければ前の鍵の `stats.tsv`・4-2）の 2 倍 + 0.05% を超えたら止める（**この倍率は案。段 3 で測って決める**）。超えたら人が見て決める | GPU だけの退行（4-4）を作り直しで焼き込む穴が狭まる |
| 最大差 | 縛らず参考に出す | 字の縁で 162 まで出る |

退行を見つける役は SHA の厳密比べが持つ。許容幅は「GPU が壊れて別の絵になっていないか」の粗い門で、揺れを通すためには使わない（4-5）。
`make diff` の GPU 版は作らない（4-4 の「GPU だけ変わった」の左右の図で足りる）。

## 3. 他の案の評価（短く）

| 案 | 評価 | 測った数 |
|---|---|---|
| (1) 場面の中身で GPU/CPU を振り分け | **推さない**。描き方が違う物（字・影）は全場面に出る。game-starter は字を持たない main・walk でも左端 20 px が違い、3D は 5 場面とも差が全面に出る。振り分けの条件が「全場面」になる | 9 場面すべてで CPU と GPU の SHA が違う |
| (2) GPU で先に流し、差の出た場面だけ CPU で確定 | **推さない**。GPU と CPU は 9 場面すべて違うので「差の出た場面」は常に全部。差の基準を GPU の基準にすると (3) と同じ。許容幅でふるうと、割合より小さい変化（字 1 行・影の縁）を見落とす | 字の縁の変化は割合 0.5% に収まる |
| (3) 手元の GPU の基準と SHA 比べ（人の決定） | **推す**。GPU の 2 回が 9/9 同じ SHA で成り立つ。小さい変化も見落とさない | 揺れ 0・1 回 1〜2 秒 |
| (4) render-cache との組み合わせ | GPU は cache 不要。CPU の cold（リリース前・基準が無い時）にだけ cache が効く | CPU cache あり 15〜17 s・cold は 3D 1 場面 約 2 分 |

## 4. 設計（(3) の中身）

### 4-1. 口の分け方（`render-all` の意味は替えない）

`render-all` と `build/shots/` は make diff・baseline-check・render-par・new-game・status など多くの所で「CPU の決定的な絵」として読まれている。
意味を替えず、GPU の全場面は**別の口**にする。人の決めた「普段は GPU」は reference-check の中で満たす。

- 新しい口: `bin/fge render --all --gpu`（`make render-all-gpu`）。置き場 `build/shots-gpu/`。使うのは `reference-check` と pre-commit だけ（debug/ へ出る見る 1 枚の道 `SceneRender.one` とは別）。
- GPU の全場面は **Mode.On 固定**。`GpuShot` の Auto の「GPU が開けない・塗る途中の例外・WebGPU の誤りで None を返し、呼び手が同じパスへ CPU で描き直す」を使わない。落ちたら JVM ごと失敗にし、CPU へ落とすかは go の `reference` が決めて 1 行言う（shots-gpu に CPU の絵が混ざらない）。
- `SceneRender.allGpu`（2 テンプレ）: 1 JVM が全場面を GPU で塗る。**CPU の組み立て（`sceneOf`）を塗らずに組んで** `.items.tsv`・`.static.tsv`・`.json` も書く（組みは 10 ms 前後）。GPU の RenderList から数えると数える物が変わって budget がずれるので不可。
  - **順は「GPU で全場面を塗る → その後で CPU の組み立て」**。CPU の組み立て（`HeadlessFont.buildUiAtlas`）は AWT を使い、GL へ落ちる機械では AWT の後に GL の文脈を作れない（GpuShot の WhyNot）。
  - `oneJob` の `case None => shotsWith(...)`（Auto の CPU 落ち）は allGpu へ写さない（Mode.On なら `bug!` で JVM ごと落ちる）。
  - 鍵の素（adapter・backend・ドライバの字・Dawn と lwjgl の実際に載った jar の版）は allGpu が `build/shots-gpu/key.txt` へ書く（4-2）。
  - 組み立ての記録（`.items.tsv` 等）を**塗らずに書く口**は今の engine_tools に無い（`renderPngSoft` → `renderPngFull` が塗りと一緒に書く）。engine 拡張の相談（5 節の後ろ）。

波及の表（○＝触らない）:

| 口 | 今の前提 | この計画での扱い |
|---|---|---|
| `make render-all`・`render-changed`・`render-par` | CPU・build/shots | ○ 触らない（release の前の全量も CPU のまま） |
| `make diff`（Makefile 336） | build/shots を CPU の reference と並べる | ○ 触らない（render-all が CPU のままなので古い絵を並べる事故が起きない） |
| `bin/baseline-check.sh`（`SHOTS_CHECK=1`・705〜722） | テンプレの render-all の CPU の SHA | ○ |
| `new-game` の産声の確認（1832・1918） | render-all を通す | ○（機械で道が分かれない） |
| `go/internal/status`（shotsdir.Pick） | build/shots の新しさ | ○。GPU の置き場は shotsdir に足さず gpuref が持つ（gallery との新旧判定と混ざる） |
| `make reference-update`（game.mk 252） | 依存 `render-all`（`FGE_RENDER_CACHE=verify` の CPU） | CPU のまま。GPU の絵を拾う事故が口の分離で起きない。終わりに GPU の基準を 4-2 の規則で作り直す |
| `make reference-check`（game.mk 246）・`bin/reference-check.sh` | 依存の render-all が描き、go は読むだけ | go の `reference check` に描く順を集める（4-3）。sh は go の薄い包みにする（二重の分岐を書かない）。game.mk は全ゲームへ配られる（4-3・5 節） |
| pre-commit の refdrift | build/shots と SHA256SUMS.txt | **描かない**（今の WhyNot どおり・前のコミットより後に描いた絵だけ見る）。**新しい方の置き場を、それぞれの基準と比べる**: build/shots は git の SUMS・build/shots-gpu は GPU の基準（画素 SHA を取るだけで 9 枚 0.5 s 以内）。二択にしない（CPU へ落ちた回の build/shots の差を見落とす）。GPU だけの意図した変更（WGSL）は SUMS が動かないので、`GPU_BASELINE=rebuild` で基準を合わせてからコミットする |
| `make compare`・`make diff` の `FGE_GPU=off`（compare.go:355） | CPU | ○ |
| `bin/fge resident verify`・resident（protocol.go:200） | GPU の入口を断る | ○。GPU は毎回 JVM を起こす（1 回 1〜2 s） |
| `make render-budget`・`check-render-budget` | build/shots の `.items.tsv`（`shotsdir.Pick`） | GPU の回は `allGpu` が build/shots-gpu へ書く物を見る。`check-render-budget` へ置き場を渡す口を足す（5 節）。CPU へ落ちた回は今まで通り |
| `make release` の門 | CPU の全場面と git の SHA | CPU を残す。加えて、今の鍵の GPU の基準が手元にあれば GPU の比べも流し（約 2 s）、無ければ 1 行言って飛ばす（4-4。GPU だけの退行を出す前に止める唯一の所） |
| agents-pack/AGENTS.core.md（74 行）・skills（release・render-loop・critique-render・add-template）・docs 約 10 本 | 「render-all = CPU・決定的」 | 意味が変わらないので書き換えは「reference-check は普段 GPU」の 1 節と新しい口の追記だけ |

### 4-2. 基準の絵の持ち方

- git の基準（reference/SHA256SUMS.txt）: **今のまま CPU**。機械が違っても同じ値になる唯一の基準。
- GPU の基準: git に入れず、**ゲームの `build/gpu-reference/<鍵の SHA>/`** へ置く（問い 4 の推し・worktree ごとに閉じる）。
  OS の cache に置くと、render_gl を直している worktree の作り直しが main の基準を上書きする。消えても render-cache が共有なので作り直しは 20 s 前後で、prune の仕組みも OS ごとの置き場も要らない。
  - 中身: 場面ごとの画素の SHA（`pixel-sums.txt`）・`stats.tsv`（2 節）・`key.txt`（鍵の素の字・allGpu が書いた物の写し）・`source-sums.tsv`（作った時の**場面ごとの CPU の SHA**＝古さの判定用）・`meta.txt`（記録だけ・下）。絵（PNG）も同じ所に置く（4-4 の左右の図用）。
  - 画素の SHA の形: 「幅・高さ・8 bit の NRGBA を行の順に」へ揃えてから取る（go の `image/png` は色の型で返す型が違う）。go のテストに「同じ画素を RGB と RGBA で書いた PNG が同じ SHA」を足す（ImageIO の書き手が色の型を替えても基準が冷えないため）。
  - **新しい worktree**: 置き場が worktree ごとに空だと、毎回「基準が無い」で自動作成になり、GPU だけの退行（render_gl の直し）が最初の check で基準へ焼き込まれる。
    そこで、基準が無い時は作る前に**主の checkout（`git rev-parse --git-common-dir` の上）の `build/gpu-reference/<同じ鍵>/` を写す**（読むだけ・写した先にだけ書く。主の物へは書かない）。
    写せたら「主の基準を写した」と 1 行言い、普通の SHA 比べへ進む（絵が変われば止まる）。`make worktree-seed` でも写す（seed の時点で写せば、最初の check で迷わない）。
    **写せる物が無い worktree**（主にも基準が無い）は、下の 2 段で作る。ここは「GPU だけの退行を見られない」穴が残るので、作った時に「主に基準が無く新規に作った」と 1 行言い、release の門（主の checkout・4-1）で最後に拾う。

**鍵（描き手が替わると替わる物）**:

| 入れる | 理由 |
|---|---|
| GPU の adapter 名・backend・ドライバと OS の版（`GpuShot` が出す `[render] GPU で塗る（…）` の字。Mac は `Metal driver on macOS Version 27.2 (Build …)`）・OS の種類と arch | 描き手そのもの。機械の名前（ホスト名）は入れず、同じ型の 2 台で共有できるようにする |
| Dawn（WebGPU のネイティブ）と lwjgl の版（flix.toml の `[mvn-dependencies]`） | Dawn の更新で WGSL の訳し方が変わる |
| **実際に塗った backend**（WebGPU か GL か） | GL へ落ちた回は鍵が別。字（`painterOf`）に入っていれば足りるが、入っていなければ足す |

- **鍵の素は誰が読むか**: 字（adapter・backend・ドライバ）も Dawn・lwjgl の版も、JVM の中の `allGpu` が `key.txt` へ書く（実際に載った jar の版が取れる）。go はそれを SHA に畳むだけ。go は鍵を知るのに GPU の JVM を 1 回起こす事になる（1〜2 s）。
- **engine の版は鍵に入れず `meta.txt` へ記録する**。engine のリポのテンプレは版の字を替えずに render_gl・engine を直すので、版は鍵として働かない。逆にリリースで版だけ上がると、絵が同じでも全ゲームの GPU の基準が冷えて CPU の全描き（3D は cache 次第で 9 分台）を払う。古さは `source-sums.tsv`（場面ごとの CPU の SHA の写し）と「GPU の SHA の不一致」で拾う。
- ドライバの版が取れない時（Windows・Linux の Dawn の adapter info の `driverDescription` は空のことがある）: OS の版で代え、それも無ければ鍵を作らず CPU。
- 鍵は字のまま置き場のパスに使わず、SHA-256 に畳んだ短い字にして、中身を `key.txt` に残す（パスに空白・括弧が入る）。

**SHA の取り方（PNG のバイト列か・復号した画素か）**:

| 案 | 長所 | 短所 |
|---|---|---|
| PNG のバイト列（git の CPU の基準と同じ形） | go が既存の `sha256File` で済む | `GpuShot.writeFastPng` は ImageIO の書き手で、JDK の更新で画素が同じでも全部違って見える → **JVM の版を鍵に入れる**ことになり、JDK の更新のたびに全ゲームの基準が冷える |
| 復号した画素（幅・高さ・RGBA）の SHA | JVM の PNG の書き手に依らない（render-cache が鍵に `java.runtime.version` を入れる理由が要らなくなる） | go で PNG を復号する小さい口が要る（標準の `image/png`・半日） |

**画素の SHA を推す**（JVM の版は鍵でなく `meta.txt` に記録だけ）。字のアトラスを AWT で作る分が JVM に依る疑いは、段 0 の追試（JVM の版を替えた場合）で確かめる。依ると分かったら JVM の版を鍵へ足す。
git の CPU の基準は PNG のバイト列の SHA のまま（形を替えない）。

**作る条件（2 段・どちらも通ってから）**:

1. **今の作業ツリーの CPU の描き出しが git の SHA256SUMS.txt と SHA で全場面一致**。ここで未コミットの絵の変更（字 1 行の退行を含む）が止まる。render-cache が効けば 15〜17 s（cold は 3D で 9 分台だが、engine の塗る道を直した直後だけ）。通らなければ GPU の基準は作らず、CPU 比べの結果（NG）をそのまま返す。
2. その CPU の絵と GPU の絵を 2 節の許容幅で比べる（ここは「GPU が壊れていないか」だけを見る）。通れば GPU の絵を基準に置く（「基準を置いた」と 1 行言う）。通らなければ置かずに止める。

**ratchet の記録の引き継ぎ**: 新しい鍵の基準を作る時（自動の道はここだけ）は、同じゲームの**一番新しい別の鍵の `stats.tsv`**（無ければ上で主から写した物）を前の記録として 2 節の ratchet にかける。
ドライバの更新で字の縁が大きく変わった時は、ここで止まって人が見る。記録はゲームごとに `build/gpu-reference/stats-latest.tsv` も持つ（最後に置いた基準の写し・鍵が替わっても残る）。

1 を抜くと、退行入りの CPU の絵と GPU の絵が許容幅で通って GPU の基準に焼き込まれ、「作った時の CPU の SUMS の SHA」は git の物なので古さの検出も通り、以後その退行は GPU の SHA 比べで永久に緑になる。

**基準が見つからない・古い時の振る舞い（人の決めに合わせる）**:

| 状況 | 振る舞い |
|---|---|
| 鍵が替わった（機械・ドライバ・Dawn・backend が替わった）/ 基準が無い | 上の 2 段が通れば**自動で作る**（鍵が替わった時だけの自動） |
| 鍵が同じで GPU の SHA が違う（絵の中身が変わった） | **自動で取り直さず止める**。4-4 の流れで人が決める |
| 鍵が同じで CPU の SUMS が更新された（`source-sums.tsv` の場面ごとの写しと git の SHA が違う） | **止めて CPU 比べへ落とし**（1 行言う・古い場面の名前と、今 CPU が git と一致した時は打つ字 `GPU_BASELINE=rebuild` をそのまま出す）、GPU の基準は作り直さない。作り直しは `make reference-update` が終わりに 2 段の条件で行うか、明示の `GPU_BASELINE=rebuild`（レビューの推し「CPU 全一致なら自動で作り直す」は人の決めと合わないので採らない。問い 2 に残す） |
| GPU が使えない機械（CI など）・鍵を作れない | CPU 比べ（今のまま）。CI の既定は `FGE_GPU=off` |

`meta.txt` は記録だけ（engine の版・JVM の版・作った時刻）。比べには使わず、止めた時の説明に出す。古さの判定は `source-sums.tsv`。`git pull` で他人の reference-update を取り込むと毎回 CPU へ落ち続けるので、`make status` に「GPU の基準が古い（rebuild で直る）」を 1 行出す。

### 4-3. reference-check の中で誰が描くか

今は make の依存（`reference-check: render-all`）が描き、go の `reference check` は読むだけ。上の「無ければ作る・古ければ落とす」は描く順の判断を要る。
**描く順の判断は go の `reference check` に集める**（go のテストで書ける）。make は `fge reference check` を呼ぶだけにする。

go の `reference check` の順:
0. **そのゲームが GPU の全場面の口（`allGpu`）を持つか**を先に見る（`fge render --list` に `--gpu` の印・または project.json の印。決めは段 2）。持たないゲーム（テンプレ 7 本・人のゲーム）は黙って今の CPU の道（3）へ。allGpu を足すのは game-starter 2 本だけ。
1. GPU が使えるなら `render --all --gpu`（1〜2 s）→ `key.txt` を読んで鍵を決め、基準を探す。あれば画素の SHA で比べる。同じなら終わり（普段の道）。
2. 基準が無い（鍵が替わった）: 主の checkout の同じ鍵の基準を写す（4-2）。無ければ CPU の描き出し（cache 有）→ git と全一致 → GPU 描き → 許容幅（前の鍵の stats.tsv の ratchet つき）→ 置く（4-2 の 2 段）。
3. `REFERENCE=cpu`・`make release`・GPU が無い: CPU の描き出しと git の SUMS の SHA 比べ（今の道）。
4. 揺れ・CPU へ落とす時は 1 行言う（どちらで比べたかが毎回 1 行で出る）。

- `RESIDENT_STOP` は GPU の道では要らない（常駐を使わない）。CPU へ落ちた時だけ今の呼びを通す。`render-cache prune` も CPU の道でだけ。
- `reference-check: render-all` の make の依存は外す。外すと `render-all: $(PALETTE)`（project.json へ移す前のゲームの色票の作り直し）が通らなくなる。
  go の CPU の道は `Launcher.RenderAll`（`RunPrebuild` は通る）を使う。project.json に prebuild がある今のゲームは困らない。
  `$(PALETTE)` が要る古いゲームだけ、game.mk の `reference-check` に `$(PALETTE)` の依存だけを残す（render-all は外す）。
- CPU へ落ちた時の budget（`check-render-budget`）は CPU の `render --all` が書く `.items.tsv` で今まで通り見る。GPU の回は `allGpu` が書いた物を見る（組み立ては同じ `sceneOf` なので数は同じ）。

### 4-4. 流れ 2 つ（GPU だけ変わった・CPU だけ変わった）

**GPU だけ変わった**（render_gl の WGSL を直した・Dawn を上げた。CPU の SUMS は同じ）: reference-check が GPU の SHA で赤になる（鍵が同じなので自動で取り直さない）。
止めた時にいつも（rebuild を待たず）、基準の PNG と今の PNG の**差（場面・px・最大差）と debug/ の左右の図**を出す（数十 ms）。人が「意図した変更か」を決める材料がその場で揃う。
出口は `GPU_BASELINE=rebuild` で、2 節の ratchet を超えたらさらに止める。**ratchet を超えた時に人が通す打ち方は `GPU_BASELINE=rebuild ACCEPT=1`**（人が差を見たあとの印。エージェントは自分で付けず、人へ打つ字を出して止まる）。
今まで誰も止めていなかった「実機の絵だけの退行」を止められる、この計画の新しい利点。

**CPU だけ変わった**（SoftRaster＝engine_tools の直し・テンプレの `SceneRender.sceneOf` の直し）: GPU の道は SoftRaster も `sceneOf` も通らない（GPU は App の view を `paintOnce` で塗る）。
普段の確かめが GPU だと、これらの退行はリリースまで見えない。
直し: **変えたファイルで選ぶ**。pre-commit / `make verify SUITE=affected` の選び（gates.json・test-select）で、engine_tools の塗る道と `src/render/` を触った時は**CPU の reference-check**（3 の道）を選ぶ。
3 節で退けた振り分け（場面の中身で）ではなく、変えたファイルでの選びなので、退けた理由（全場面に差がある）に当たらない。配線は 5 節の段 3。

### 4-5. 揺れが出た時

揺れ 0 の根拠は「同じ機械・数分の間・負荷の無い時・JVM 3 つ＋単独 2」。窓の有無・別の GPU の仕事（画面・ブラウザ）と並ぶ時・電源（低電力）・2 台目は未測定。

- GPU の SHA が基準と違ったら、**その場面だけ新しい JVM で 1 回描き直す**（2 回目）。3 つに分ける:
  - 2 回目 = 基準 → 「揺れ」として 1 行言い、`build/gpu-reference/flaky.tsv` へ足し、そのゲームはその回 **CPU の SHA 比べへ落とす**（緑にはしない）。
  - 2 回目 = 1 回目 ≠ 基準 → 絵の中身が変わった扱い（4-4 の「止めて人が決める」）。
  - 2 回目 ≠ 1 回目 → 揺れ（flaky.tsv へ足し CPU 比べへ）。基準とも 1 回目とも違うので「中身が変わった」と人に説明しない。
- 注意: 描き直しは「その場面だけの JVM」で TileCache が空から始まる（`paintAll` は前の場面の TileCache を持ち越す）。単独と全場面の 1 回目が並びのせいで違えば、揺れに見える。段 0 の追試（並び替え・単独）で同じと測ってあるのが根拠。
- 同じ鍵で揺れが 2 回記録されたら、その鍵では GPU の基準を使わず CPU 比べにする（1 行言う）。
- **許容幅で通さない**（許容幅は退行を見ない。通すと黙って緑にするのと同じ）。

### 4-6. 見落とす穴と手当て

| 穴 | 手当て |
|---|---|
| 退行を GPU の基準へ焼き込む | 4-2 の 2 段（CPU が git と全一致）が先。未コミットの絵の変更では作らない |
| shots-gpu に CPU の絵が混ざる（GPU が落ちて CPU で描き直す） | Mode.On 固定（4-1）。確かめ方に「1 JVM の中で一部の場面だけ CPU」が起きない事を入れる |
| GPU の基準が古い（CPU 基準が更新された） | `source-sums.tsv` の場面ごとの写し（4-2）。止めて CPU 比べへ・古い場面の名前を出す |
| 新しい worktree で GPU だけの退行が焼き込まれる | 主の checkout の同じ鍵の基準を写す（4-2）。写せない時は 1 行言い、release の門で拾う |
| 実機の絵だけの退行が見えない | GPU の SHA 比べが止める（4-4）。release の門も手元に基準があれば GPU を流す |
| CPU の道だけの退行が見えない | 変えたファイルで CPU の reference-check を選ぶ（4-4） |
| 揺れ | 4-5 |
| 左端の 20 px が片方の道の不具合のまま基準になる | 段 0 で基準づくりの前に突き止める |

## 5. 触る所（名前つき）

go（引いた物）:
- `go/internal/launcher/launcher.go` `Launcher.RenderAll`（build/shots を空にして `SceneRender.all` を流す）→ `--gpu` の分岐と build/shots-gpu（既存の道は替えない）
- `go/cmd_launch.go` `runRender`（`--all`・SHOT）・使い方の文
- `go/internal/reference/reference.go` `Check`・`Update`・`sha256File`・`readSums`（4-3 の描く順・画素の SHA・古さ検出・CPU へ落とす・揺れの記録）
- `go/internal/precommit/refdrift.go` `checkReferenceDrift`・`shotsDrift`（GPU の基準との比べ）
- pre-commit・`make verify SUITE=affected` の選び（gates.json・test-select）: engine_tools の塗る道と `src/render/` で CPU の reference-check を選ぶ配線
- `go/internal/compare/compare.go:355`（`FGE_GPU=off`・今のまま）・`go/internal/resident/protocol.go:200`・`verify_run.go:255-270`（今のまま）
- `go/internal/gpuref` には、画素 SHA（NRGBA へ揃える）・ratchet の前の鍵からの引き継ぎ・主の checkout からの写し・`make worktree-seed` からの呼び口も入れる
- `go/cmd_pixeldiff.go`（`--tolerance` を割合の列へ広げる・場面ごとの記録 `stats.tsv` を読む ratchet）
- 新: GPU の基準の置き場・鍵・画素の SHA・`stats.tsv` を作る小さい go のパッケージ（`go/internal/gpuref`）
- `bin/reference-check.sh`・`bin/reference-update.sh`（go の薄い包みにする。呼び手を確かめてから）。**ゲームへ配られている**（check-refs・stage-engine.json）ので: Windows で飛ばす扱い（`bundleSkipOnWindows`）を保つ・古いゲームの Makefile が直に呼んでも今の引数で動く（sh は残し中身だけ go を呼ぶ）。
- `mk/game.mk`（全ゲームへ配られる）: `reference-check`（246・`render-all` の依存を外し、`$(PALETTE)` が要るゲームの分だけ残す・4-3）・`reference-update`（252）・`render-all-gpu` を足す・コメント 27 行（HEADLESS_RUN）。`render-all`（206）・`render`（212）・`compare`（264）は触らない
- `Makefile`: `render-all`・`render-par`・`diff`・`baseline` は触らない

flix（`bin/fge refactor search --cached` で引いた名前）:
- `App.Headless.gpuJob`・`App.Headless.JobKind`（`src/engine_world/App/Headless.flix:97,121`）— 全場面を 1 JVM で GPU 描きするには、1 つの入口が複数の場面を流す形が要る
- `engine_full/src/full/GpuShot.flix`（`modeOf` 34 行・Mode.On/Auto/Off）— `refactor` の索引に載っていない（full の mod）ので go 側と同じ引き方。全場面を **Mode.On 固定**で書く口と、鍵の素になる adapter の文字列（実際に塗った backend を含む）を返す口を足す
- `App.Internal.Paint.paintOnce`（`engine_world/.../Paint.flix:703`）— GPU と実機が同じ view を通る本体
- `HeadlessRender`（engine_tools・`renderPngSoft` → `renderPngFull`）— 組み立ての記録だけを書く口（engine 拡張の相談・下）。`check-render-budget`（`shotsdir.Pick`）へ build/shots-gpu を渡す口
- 各テンプレの `SceneRender`（`templates/game-starter/src/render/SceneRender.flix`・`templates/game-starter-3d/...`）の `all`・`one` → `allGpu` を足す。触るテンプレは game-starter と game-starter-3d だけ

### engine 拡張の相談事項（実施前に人と相談・判断軸は汎用性）

- **engine_tools に「組み立ての記録だけを書く口」を足す**: 今 `.items.tsv`・`.static.tsv`・`.json` は `HeadlessRender.renderPngSoft` → `renderPngFull` の中で塗るのと一緒に書かれる。
  GPU の回で「CPU を塗らずに組んで書く」には、記録だけを書く口が要る。budget を GPU の道でも見たい（render-budget の門）なら必須。汎用性: 塗りと記録を切り分けるだけで、他のゲームの budget にも使える。
  代案: GPU の回は budget を飛ばして CPU の回だけで見る（口は足さない・budget が CPU の道でだけ効く）。
- `GpuShot` の「全場面 Mode.On の口」と「鍵の素を返す口」（full の拡張）。
- `check-render-budget` が build/shots-gpu も見られる口。

## 6. 段・見積もり・確かめ方

| 段 | 内容 | 見積もり | 確かめ方 |
|---|---|---|---|
| 0 | **作業**: (a) レビュー 2 → 人と相談。(b) **左端 x8〜28・y200〜243 の 20 px（全場面・最大差 96）を基準づくりの前に突き止める**（今は描かない）。CPU の `sceneOf` と GPU の App の view の食い違い（gpu-cpu-content-diff の帯と同じ種類）か、どちらかの不具合か、描き方の差かを切り分ける。(c) 追試: `make render-par` のように 4 本の GPU の JVM を同時に・別の負荷（並列の java）・窓の無い環境・JVM の版を替えた時の画素の SHA。2 台目の機械が無ければ「無い」と書いて閉じる | 1.5 日 | 9 場面 × 各条件で画素の SHA が同じ・20 px の正体を 1 行で言える（不具合なら別の直しへ分け、この計画は待つ） |
| 1 | `SceneRender.allGpu`（2 テンプレ・budget の 3 ファイルも書く）・`GpuShot` の Mode.On の全場面の口・`render --all --gpu`・build/shots-gpu | 1.5 日 | GPU で 9 場面が 10 秒以内・2 回の画素の SHA が同じ・`.items.tsv` が CPU の `render --all` の物と同じ・1 JVM の中で一部の場面だけ CPU が起きない |
| 2 | `gpuref`（置き場・鍵・画素の SHA・`stats.tsv`・`meta.txt`）と go の `reference check/update` の描く順（4-3）・揺れの流れ（4-5）・sh を包みへ | 2 日 | go のテスト 7 本: ①未コミットの絵の変更がある時は GPU の基準を作らない ②GPU が CPU へ落ちた回は基準を作らない ③鍵が替わると別の置き場 ④SUMS が替わった時は止めて CPU 比べ・rebuild で作り直し ⑤揺れの再描き（3 つの分岐）→ flaky 記録 → CPU 比べ ⑥主の checkout に同じ鍵の基準がある worktree は作らずに写す ⑦同じ画素を RGB と RGBA で書いた PNG が同じ SHA（＋ratchet の前の鍵からの引き継ぎ）。＋手で 1 周 |
| 3 | pre-commit・`make verify SUITE=affected` の選び（4-4）・`make release` の GPU 追加比べ・CI（`FGE_GPU=off`）・ratchet の倍率を測って決める | 1 日 | 3 つの口で CPU/GPU のどちらで比べたかが 1 行で出る・`src/render/` の変更で CPU の reference-check が選ばれる |
| 4 | docs（headless-render-recipe 9 節・backend-parity・render-cache・engine-verify・agents-pack の skills）を直す（意味が変わらない分は短い） | 0.75 日 | `make lint ONLY=docrefs`・`bin/fge jargon` |
| 5 | レビュー役に仕様漏れ・リファクタの余地を見させる・全体で 1 周（GPU の基準が無い所から・GPU だけ変えた所・CPU だけ変えた所） | 0.75 日 | 3 つの流れの手順どおりに動く |

合計 約 **8〜8.5 日**（7.5 日に、worktree の写し・ratchet の引き継ぎ・allGpu を持たないゲームの道・engine_tools の記録の口を +0.5〜1 日）。段 0 の 20 px が不具合なら、その直しは別の計画に分け、この見積もりに含めない。

## 7. 人に決めてほしい問い（「推し」はレビュー 2 の推し。決めは人。方向の節の人の決めは覆さない）

1. **初回の GPU の基準の作り方**: 推し＝「主の checkout に同じ鍵の基準があれば写す → 無ければ CPU の描き出しが git の SUMS と SHA で全場面一致 → GPU と CPU を許容幅で比べる」の 2 段（4-2）。許容幅は前の鍵の `stats.tsv` で ratchet。許容幅だけでは退行を焼き込むので不可。cold の CPU 描き（3D で約 9 分 36 秒）は engine の塗る道を直した直後だけ。
2. **基準が古い時**（鍵が同じで CPU の SUMS が更新された）: 計画は人の決めどおり「止めて CPU 比べへ。作り直しは `make reference-update` の終わりか `GPU_BASELINE=rebuild`」。推し＝足すのは 3 つ: ①落ちた時の 1 行に打つ字（`GPU_BASELINE=rebuild`）をそのまま出す ②古い場面の名前を出す（`source-sums.tsv`）③ `git pull` 後に CPU へ落ち続けるのを `make status` の 1 行で知らせる。
   （「CPU が git と全一致ならその場で作り直す」は人の決めと違うので採らない。）
3. **budget**（`.items.tsv`・`.json`）: 推し＝`allGpu` が CPU の組み立てを塗らずに組んで書く（GPU の RenderList から数えると数える物が変わるので不可）。ただし engine_tools に記録だけ書く口が要るので engine 拡張の相談へ。順は GPU を塗った後。
4. **置き場**: 推し＝ゲームの `build/gpu-reference/<鍵の SHA>/`（worktree ごとに閉じる・prune 不要）。worktree では主の checkout の同じ鍵の物を写して始める（主の物へは書かない）。OS の cache は他の worktree が上書きする。
5. **release の門**: 推し＝git の CPU 基準との SHA 比べのまま（機械に依らない唯一の物）。加えて、今の鍵の GPU の基準が手元にあれば GPU の比べも流し（約 2 s）、無ければ 1 行言って飛ばす。release は主の checkout で流すので worktree の穴は当たらない。
6. **SHA の取り方**: 推し＝GPU の基準は復号した画素の SHA。形（幅・高さ・8 bit NRGBA）を決めてテストで縛る。git の CPU の基準は PNG のバイト列のまま。AWT の字のアトラスが JVM に依るかは段 0 の追試で見る。
