# render-all を GPU で回し、基準との比べを手元の GPU の基準へ寄せる計画

状態: 計画（コードは未変更）。engine の拡張にあたるので、実装の前にレビュー役と壁打ち（80〜90 点）→ 人と相談。
測った日: 2026-12-07・Apple M5 Pro（Dawn Metal・macOS 27.2 Build 26B8119）・game-starter と game-starter-3d だけ。

## 方向（人が決めた）

普段の確かめは「手元の GPU の基準」と SHA で厳密に比べる。git の CPU の基準（reference/SHA256SUMS.txt）は
リリース前・機械が替わった時・GPU の基準が無い時だけ SHA で比べる。GPU が使えない機械は今のまま CPU。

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
  - 左端の 20 px（x8〜28・y200〜243）は全場面に出る小さな物。何かは未調査（ヘッダ側の小さな図形の縁と見る）。
- 3D の影（CPU がぼかし GPU がくっきり）の差は、今の 3D の 5 場面では >8/255 が 0.4〜0.8% の中に入っており、割合では見分けられない。
- 結論: 割合の許容幅（>2/255 が 1.5% 以下）で CPU と GPU を比べると、今の 9 場面はすべて通る（最大 0.92%）。
  ただし字の縁の 1 画素や影の縁は割合に埋もれる（4 節の「許容幅で見落とす穴」）。

### 1-3. 時間

| 道 | game-starter（4 場面） | game-starter-3d（5 場面） |
|---|---|---|
| CPU・render-cache あり（2 回目以降） | 約 15 s | 約 17 s |
| CPU・cold（`FGE_RENDER_CACHE=off`） | （未測定・2D は軽い） | 約 9 分 36 秒（1 場面 約 2 分・11 コア使い切り・CPU 時間 5657 s） |
| GPU（JVM 起動を含む 1 回） | 0.9〜1.4 s | 1.6〜2.2 s |

- GPU は 1 回が JVM 起動を含んで約 1〜2 秒。render-cache が効いても CPU は 15 s 前後で、GPU の 10 倍。
- GPU の道は render-cache を通らない（docs/render-cache.md は SoftRaster 専用）。通す必要もない（1 回 2 秒なので）。

## 2. 許容幅の案（GPU の基準を作る時と、GPU と CPU の突き合わせだけで使う）

普段の比べは SHA の厳密比べなので許容幅は要らない。許容幅が要るのは次の 2 つだけ。

1. **GPU の基準を新しく作る時の健全性**（「GPU の絵が CPU の基準と同じ絵か」）。作る前に CPU の基準と突き合わせる。
2. 動かない・見落とす場面を探す時の補助（`make diff` の GPU 版）。

案（`bin/fge pixel-diff --tolerance` を 2 列に広げる）:

| 見る物 | 案 | 根拠（今の測定） |
|---|---|---|
| >2/255 の画素の割合 | 2D・3D とも 1.5% 以下 | 最大 0.92%（3D quit）。約 1.6 倍の余裕 |
| 最大差 | 縛らない（参考で出すだけ） | 字の縁で 162 まで出る。縛ると毎回上書きが要る |
| 場面ごとの上書き | 要らない（今の 9 場面） | 3D quit が 0.92% と上限に近いので、上書きが要る場面は 3D の字が多い場面から出る |

穴: 1.5% は 960×600 で 8640 画素。画面の字 1 行が全部変わっても割合に埋もれて通る。
だから許容幅は「GPU が壊れて別の絵になっていないか」の粗い門で、**退行を見つける役は SHA の厳密比べが持つ**（3 節）。

## 3. 他の案の評価（短く）

| 案 | 評価 | 測った数 |
|---|---|---|
| (1) 場面の中身で GPU/CPU を振り分け | **推さない**。描き方が違う物（字・影）は全場面に出る。game-starter は字を持たない main・walk でも左端 20 px が違い、3D は 5 場面とも差が全面に出る。振り分けの条件が「全場面」になる | 9 場面すべてで CPU と GPU の SHA が違う |
| (2) GPU で先に流し、差の出た場面だけ CPU で確定 | **推さない**。GPU と CPU は 9 場面すべて違うので「差の出た場面」は常に全部。差の基準を GPU の基準にすると (3) と同じ。許容幅でふるうと、割合より小さい変化（字 1 行・影の縁）を見落とす | 字の縁の変化は割合 0.5% に収まる |
| (3) 手元の GPU の基準と SHA 比べ（人の決定） | **推す**。GPU の 2 回が 9/9 同じ SHA で成り立つ。小さい変化も見落とさない | 揺れ 0・1 回 1〜2 秒 |
| (4) render-cache との組み合わせ | GPU は cache 不要。CPU の cold（リリース前・基準が無い時）にだけ cache が効く | CPU cache あり 15〜17 s・cold は 3D 1 場面 約 2 分 |

## 4. 設計（(3) の中身）

### 4-1. どこを GPU に替え、どこを CPU に残すか

| 口 | 今 | 新しい姿 |
|---|---|---|
| `make render-all`・`bin/fge render --all` | CPU・build/shots | **GPU が使えれば GPU で build/shots-gpu/ へ**（無ければ CPU・build/shots）。`FGE_GPU=off` で今まで通り CPU |
| `make reference-check` | CPU の絵と reference/SHA256SUMS.txt | GPU の基準があれば GPU の絵とその基準を SHA 比べ（普段）。`REFERENCE=cpu` か `make release` では CPU 比べ |
| `make reference-update` | CPU の絵で SHA256SUMS.txt を更新 | CPU（git）を更新したら、続けて GPU の基準も作り直す（GPU が使えれば）。基準を作る前に 2 節の許容幅で CPU と突き合わせる |
| pre-commit の refdrift | build/shots と SHA256SUMS.txt | build/shots-gpu が新しければ GPU の基準と、無ければ今まで通り |
| `make compare`・`make diff` | CPU（compare.go が `FGE_GPU=off` を付ける） | 今のまま CPU。前後を並べる図は SHA 比べでなく目で見る物で、CPU の決定性（機械が違っても同じ）が要る |
| `bin/fge resident verify` | CPU | 今のまま（常駐は GPU の入口を断る） |
| `make render-budget` | build/shots の `.items.tsv` | **今のまま CPU の `render --all` から**（GPU の道は `.items.tsv` を書かない。描く物の数は描き手に依らない）。または GPU の道にも書かせる（問い 3） |
| `make release` の門 | CPU の全場面 | CPU を残す（GPU の基準は使わない・git の CPU 基準と SHA 比べ） |

### 4-2. 基準の絵の持ち方

- git の基準（reference/SHA256SUMS.txt）: **今のまま CPU**。機械が違っても同じ値になる唯一の基準。
- GPU の基準: git に入れず、手元に置く。
  - 置き場: `~/Library/Caches/flix_game_engine/gpu-reference/<鍵>/<ゲームの名前>/SHA256SUMS.txt`（OS ごとの cache 置き場。Windows・Linux は fgehome の既存の置き場に合わせる）。絵（PNG）も同じ所へ置く（`make diff` 相当の GPU の差を見る時用）。
  - 鍵: `engine の版（project.json の engine）` + `GPU の adapter 名と backend（"webgpu Dawn Metal IntegratedGPU Apple M5 Pro" の部分）` + `ドライバと OS（"Metal driver on macOS Version 27.2 (Build 26B8119)"）` + `OS の種類と arch`。
    `GpuShot` が 1 行出している文字列そのもの（`[render] GPU で塗る（…）`）を鍵の素にすると足りる。機械の名前（ホスト名）は入れない（同じ型の 2 台で共有できるように）。
  - GPU の基準の中に「作った時の CPU の SHA256SUMS.txt の SHA」を 1 行持つ。
- 無い時の作り方: `reference-check` が GPU の基準を見つけられなければ、その場で次の順に進める。
  1. GPU で全場面を描く。
  2. 描いた絵と git の CPU 基準の絵を 2 節の許容幅で突き合わせる（CPU の絵が手元に無ければ CPU で描く＝初回だけ遅い・cache が効く）。
  3. 通れば GPU の絵を基準に置く（初回は「基準を置いた」と 1 行言う）。通らなければ置かずに止める（GPU が壊れているか、絵が本当に変わったか）。
- CPU 基準が更新された時: GPU の基準が持つ「CPU の SHA256SUMS.txt の SHA」と今の git の物が違えば、**GPU の基準は古い**として止め、`make reference-update` で一緒に作り直す。
  `reference-check` は「GPU の基準が古い（CPU 基準が更新されている）」と言って CPU 比べへ落とし、GPU の基準は作り直さない（自動で作り直すと壊れた絵を受け入れてしまうので、作り直しは reference-update か明示の `GPU_BASELINE=rebuild`）。
- 機械が替わった時: 鍵が替わるので GPU の基準が見つからない → 上の「無い時」で作る。古い鍵のフォルダは `render-cache prune` のように古い順で消す。
- GPU が使えない機械（CI など）: 鍵を作れない（adapter が無い）→ CPU 比べ（今のまま）。CI の既定は `FGE_GPU=off`。

### 4-3. 見落とす穴と手当て

| 穴 | 手当て |
|---|---|
| 初回の GPU の基準を「その場で描いた絵」から作ると、壊れた絵が基準になる | 作る前に CPU の基準と許容幅で突き合わせる（4-2 の 2.）。それでも割合より小さい変化は入る → リリース前の CPU の SHA 比べで最終的に止める |
| GPU の基準が前の engine・前の絵のまま古い | CPU の SHA の写しで検出（4-2）。engine の版も鍵にある |
| 揺れ（負荷・別の JVM・ドライバの更新） | ドライバは鍵。負荷と窓の有無の揺れは未測定 → 段 1 の追試・段 3 の結果で、揺れが出た場面は許容幅比べへ落とす |
| GPU で描く道が debug/ に出る見る 1 枚の道（`SceneRender.one`）で、`render --all` の道（`SceneRender.all`・SoftRaster 固定）と別 | 新しい GPU 版の「全場面」の入口が要る（5 節） |

## 5. 触る所（名前つき）

go（引いた物）:
- `go/internal/launcher/launcher.go` `Launcher.RenderAll`（build/shots を空にして `SceneRender.all` を流す）→ GPU の分岐と build/shots-gpu を足す
- `go/cmd_launch.go` `runRender`（`--all`・SHOT）・使い方の文
- `go/internal/reference/reference.go` `Check`・`Update`・`sha256File`・`readSums`（GPU の基準の読み書き・古さ検出・CPU へ落とす）
- `go/internal/shotsdir/shotsdir.go` `Pick`・`Dir`（build/shots-gpu を足すか、別のパッケージにするか）
- `go/internal/precommit/refdrift.go` `checkReferenceDrift`・`shotsDrift`（GPU の基準との比べ）
- `go/internal/compare/compare.go:355`（`FGE_GPU=off`・今のまま）・`go/internal/resident/protocol.go:200`・`verify_run.go:255-270`（今のまま）
- `go/cmd_pixeldiff.go`（`--tolerance` を割合の列へ広げる）
- 新: GPU の基準の置き場と鍵を作る小さい go のパッケージ（例 `go/internal/gpuref`）
- `bin/reference-check.sh`・`bin/reference-update.sh`（もう 1 つの入口。go の `reference` と二重なので片方へ寄せる確認が要る）
- `mk/game.mk`: `render-all`（206 行）・`render`（212）・`reference-check`（246）・`reference-update`（252）・`compare`（264）・コメント 27 行（HEADLESS_RUN）
- `Makefile`: `render-all`（258〜）・`render-changed`・`render-par`・`diff`（336）・`baseline`（705・722）

flix（`bin/fge refactor search --cached` で引いた名前）:
- `App.Headless.gpuJob`・`App.Headless.JobKind`（`src/engine_world/App/Headless.flix:97,121`）— GPU の道の入口。全場面を 1 JVM で GPU 描きするには、1 つの入口が複数の場面を流す形が要る
- `engine_full/src/full/GpuShot.flix`（`modeOf` 34 行・Mode.On/Auto/Off・GPU を使えない時の 1 行）— `refactor` の索引に載っていない（full の mod）ので go 側の grep と同じ引き方。全場面を書く口と、鍵の素になる adapter の文字列を返す口（既に println している）を足す
- `App.Internal.Paint.paintOnce`（`engine_world/.../Paint.flix:703`）— GPU と実機が同じ view を通る本体
- 各テンプレの `SceneRender`（`templates/game-starter/src/render/SceneRender.flix`・`templates/game-starter-3d/...`）の `all`・`one`（今 `all` は SoftRaster 固定・`one` は `gpuJob` で包む）→ `allGpu` を足す。触るテンプレは game-starter と game-starter-3d だけ

## 6. 段・見積もり・確かめ方

| 段 | 内容 | 見積もり | 確かめ方 |
|---|---|---|---|
| 0 | 本計画のレビュー（レビュー役 → 80〜90 点）→ 人と相談 | 0.5 日 | レビュー役の指摘に答える |
| 1 | 追試（3 回目の JVM・1 場面だけの JVM は済み）: 別の負荷（並列の java）・窓の無い環境・2 台目の機械で SHA が揺れないか | 0.5 日 | 9 場面 × 各条件で SHA が同じ |
| 2 | `SceneRender.allGpu`（2 テンプレ）と `render --all` の GPU の分岐・build/shots-gpu | 1 日 | GPU で 9 場面が 10 秒以内・2 回の SHA が同じ |
| 3 | `gpuref`（置き場・鍵・古さ検出）と `reference check/update` の GPU の道 | 1.5 日 | go のテスト（鍵が替わると別の置き場・CPU 基準が替わると古い）＋手で 1 周 |
| 4 | pre-commit・`make release`・CI（`FGE_GPU=off`）の配線 | 0.5 日 | 3 つの口で CPU/GPU のどちらを使ったかが 1 行で出る |
| 5 | docs（headless-render-recipe 9 節・backend-parity・render-cache・engine-verify・agents-pack の skills）を直す | 0.5 日 | `make lint ONLY=docrefs`・`bin/fge jargon` |

## 7. 人に決めてほしい問い

1. 初回の GPU の基準は「CPU の基準と許容幅で突き合わせて通れば作る」でよいか（許容幅 1.5% は 2 節の案）。それとも初回は必ず CPU の cold 描きの SHA 比べを通す（初回だけ game-starter-3d で約 9 分 36 秒）か。
2. GPU の基準が古い時（CPU 基準が更新された）は、止めて CPU 比べへ落とす（案）でよいか。自動で作り直す案は、壊れた絵を受け入れる穴があるので推さない。
3. `render-budget` の `.items.tsv`・`.json` は GPU の道でも書かせるか（`SceneRender.allGpu` で 1 JVM が両方出す）、`render-budget` だけ CPU の描きを残すか。
4. GPU の基準の置き場は OS の cache（`~/Library/Caches/...`）でよいか。ゲームの `build/`（clean で消える・ゲームごとに閉じる）の方が良いか。
5. make release の門は、git の CPU 基準との SHA 比べだけ（今の姿）でよいか。GPU の基準も併せて見るか。
