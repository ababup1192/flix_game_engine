# 検証・門・測る道具（engine を直す人向け）

engine のリポでだけ打てる口の説明。入口は [docs/engine-dev.md](engine-dev.md) の「検証」。

## 新しい仕組みを入れた時

**新しい仕組み（API・make の口・lint）を入れたら**、`agents-pack/guide/<節>.md` に 1 行（核の `agents-pack/AGENTS.core.md` へは足さない。
核は毎回の入力に載るので 10 KB が上限で、足すのは人と相談。節の一覧は `bin/fge guide`・1 ファイルの上限は 16 KB・行は 80 字までを目安）と
`agents-pack/agent-eval/engine.json` にお題を 1 本足し、ゲームの足元で `make agent-eval ONLY=<お題>` が当たるのを確かめる。
**足すのと対で、まとめられる行はまとめ、使われなくなった行は消す**（行はどれか 1 つの節に置く）。
ただし engine のリポでだけ打てる口（門をまとめて流す `make verify`・`bin/fge gates` のような）はゲームへ配る早見表とお題に入れず、
この節に 1 行と `testdata/agent-eval/engine-repo.json` にお題を 1 本足し、engine の根で
`bin/fge agent-eval --tasks testdata/agent-eval/engine-repo.json --only <お題>` が当たるのを確かめる。
古い書き方は `bin/lint-rules/forbid.json`（1 行の正規表現 + 代わりの物）で止める。
リリースの後は、ゲームを追随させてから `make agent-eval-release`（全部のお題を 3 回・約 20 分・`docs/agent-eval.md`）で前の版と比べる。ゲートではない（知らせるだけ）。

## 門とテスト

門（テスト・検査）の一覧は根の `gates.json`。差分から流す門を選ぶのは `bin/fge test-select`（流さない。`--explain` でファイル → パッケージ → 下流 → 門・
`--since <ref>` で枝の差・`--files <パス…>`）。パッケージの表と依存の向き（engine → 3 層 → engine_full → テンプレート・bench。層どうしは互いを見ない）も gates.json。
まとめて流すのは `make verify SUITE=<名前>`（`affected` = 差分から選んだ門（`SINCE=<ref>`・画面を開く門は `GUI=1`）／`quick` = 作業中の型検査・precommit の素振り・lint／
`test` = テンプレートを含む全部のテスト／`release` = リリースの門／`gui` = 画面を開く門（release の前に手元で）。`SUITE` 無しで一覧・`DRY=1` で何を流すかだけ）。
作業中の確かめは `make verify SUITE=affected` を既定にしてよい（絞るのはパッケージの単位だけ・release の全量の門は絞らない）。答え合わせは薄く済ませてあり、
外れ（選ばなかった門で赤）に気づいたら、そのコミットを `make test-select-replay COMMITS=<sha>` で流して台に足し、gates.json の表を直す（plans/test-selection.md の 12 節）。
テストの口は `make test`（`ALL=1` でテンプレートとテストを持つ bench（bench/hd2d_town）も・`JOBS=<数>` で並べる数を替える・既定 8・逐次は `JOBS=1`）。絞る旗は `make gl-capture-check SCENES=<テンプレートか場面>`・`make go-test PKG=<名前>`。go のテストの全部を cache なしで 1 回流すのは `make go-test-full`（リリースの門。作業中の go-test は tape を cache に任せる）。

ウィンドウを開かない java（check・build・test・描き出し・動画・カタログ）のメモリの上限は、物理メモリの 50% と 6 GB の小さい方（`bin/java-resolve.sh` の `fge_headless_ram_percent`）。足りないと終了コード 3 で止まるので、`FGE_MAX_RAM_PERCENT=50` を付けて流し直す（ゲームの `bin/fge check`・`bin/fge test` と jar 作りは自動で 1 回だけ広げて流し直し、描き出しと動画は止まる）。遊ぶ時（`run`・`--window`）と、jar を作れずに `flix run` で描く時は物理メモリの 50% のまま。`headless-run` の終了コード 3 は「jar を作れない」でも出る。bash を使わない Windows の口（`mk/game.mk` の `FLIX`）には掛からず、JVM の既定（25%）のまま。

ゲームの `bin/fge test`（`make test`）は、テストを 4 件ずつ同時に流す（`bin/flix-test-runner`。`FGE_TEST_JOBS=<数>` で替える・`1` で 1 件ずつ）。
ヒープの上限が小さい機械では、1.5 GB につき 1 件まで減らす。並びと表示は 1 件ずつの時と同じ。赤になったテストは、ほかが終わってから 1 件だけで流し直す。
そこで通れば合格にして「1 件だけの流し直しで通った」と名前を出すので、同じファイルや大域の値を取り合っていないかを見る。テストが互いを待って終わらない時は `FGE_TEST_JOBS=1` で確かめる。
engine のパッケージ（`make test`）とリリースの門は `bin/flix test` を直に流し、1 件ずつのまま。Windows も 1 件ずつ。

## 測る道具・個別の門

ベンチのブラウザ版をスマホの代わりに CPU を絞って測るのは `make bench-web BENCH=<名前> ARGS='…' CPU=4`（`bin/fge web-bench --cpu <倍>`・出す JSON の `cpuThrottle` に倍率が入る）。
押す前後の起動（「押してから最初の絵」と「押してから次に描かれる」・押す前の longtask・押した時に残っていた glb）は `bin/fge web-startup <書き出したフォルダ> --tap ready|waiting|<秒> --cpu 4 --backend webgpu|webgl2 --runs 3 [--dev tapfirst] [--profile <file>]`（押す前に main を回す頁と `?fge=tapfirst` の前の順を並べて測る。engine のリポだけの口・知らせるだけで門ではない・[docs/live-device.md](live-device.md) の「起動の止まりの内訳」と同じ欄）。
書き出したゲームの頁（ベンチでなくてよい）の毎コマの固定費は `bin/fge web-perf <書き出したフォルダ> [--query …] [--cpu 4] [--uncapped] --profile <file.cpuprofile>`（rAF の間隔と rAF の中の CPU・`classes.names` で wasm の関数名を引いた自分の時間の多い関数。engine のリポだけの口・知らせるだけで門ではない）。`--ref` で同じ回の前と後に engine の基準の頁を測り比（`ref.ratio`・機械の混み具合を割り引く）・`--inputs "2 | Space:0.5 1.6"` で測る間にキーの列を流す（門にするのはゲームの `web.frameBudget`）。
JVM（PC・テスト・コンパイル）側のプロファイルは `bin/fge jvm-profile [--out <dir>] [--top N] [--thread <名前>] [--alloc] -- <コマンド…>`（`--alloc` で割り当てた場所と型の上位も・例 `-- make -C templates/game-starter-3d render SHOT=title`・`-- make test-engine`）。コマンドの JVM 全部に JFR を付けて流し、Flix の名前（`Mod.fn`）に直した自分の時間と含む時間の上位・`collapsed.txt`（flame graph 用）・`summary.json` を出す。engine のリポだけの口・知らせるだけで門ではない。ブラウザ版は web-perf の役目（JIT は inline するので JVM と wasm で重い所が違う）。
エージェントの会話の記録（`~/.claude/projects/*/<session>.jsonl` とサブエージェントの記録）を読んで、入力トークン（@10 分・@22 分）・最初の 5 呼び出しの後の文脈・20 KB 超の結果・.flix の丸読み・refactor と grep の比・guide などの回数・hook が効いた印・`Undefined name` と既定値で読んだ行・時間の分け方（道具・モデル・人の待ち・不明・サブエージェント待ち）を数えるのは `bin/fge transcript-audit <session.jsonl…>` か `--marker <最初の依頼の字>`（`--at 10m,22m`・`--json`。engine のリポだけの口・知らせるだけで門ではない。計画は plans/agent-docs-diet.md の 6 節）。
3D の材質の中身のハッシュ（`MaterialFields#shaderHash`）で引いた表が、ぶつかった時に別の材質を取り違えないかは、`FGE_HASH_COLLIDE=1` を付けて `make test-engine`・`make test-render_gl`・`make gl-parity` を流し、付けない時と同じ答え・0 px かを見る（鍵を下位 4 bit に絞って中身の違う材質をわざとぶつける・口は `HashCollisionTest.maskHash`・PC の門だけでブラウザ版では効かない・描き出しのキャッシュ DrawHash は絞らない）。
2D の物理（PhysicsWorld2d）の指紋が PC とブラウザで同じかと 1 刻みの重さは `make physics2d-same CPU=4`（bench/physics2d の 4 場面・画面を開く門で release の前に手元で・予算は docs/physics.md の「重さの予算」）。
点光源の影の面は前のコマと中身が同じなら描き直さない（持ち越し）。持ち越しを切って毎コマ全部描くのは PC が `FLIX_GE_SHADOW_CACHE=off`・ブラウザが頁の旗 `?fge=shadowcache-off`（`bin/fge web-capture … --dev webgl2,shadowcache-off`）で、持ち越した 60 コマと切った 60 コマが GL と WebGPU の両方で 0 px か・持ち越す回に省いた面があり切った回に無いかは `make shadow-carry-check`（bench/webgpu_v2 の `carry` の行だけ。engine のリポだけの口・画面を開く門で `make verify SUITE=gui` に入る・画素の差が出たら基準を更新せず止めて報告）。
3D のブラウザ版が書き出せて（TeaVM に無いメソッドで落ちないか）ヘッドレスの Chrome の WebGPU と WebGL2 で数コマ描け、console の誤りが 0 件か、wasm（classes.wasm.br）が testdata/web-size.tsv の記録から 3% を超えて増えていないかは `make web-load-check`（game-starter-3d・約 1 分 45 秒・release の門・`WEB_LOAD_GAMES=<ゲーム…>` で替える・2D の game-starter は `make web-load-check-2d`・増えを受け入れるのは `make web-size-update`・docs/web-capture.md）。
実機の頁と開発の機械をつなぐ口（`bin/fge export-web --telemetry`・`bin/fge web-serve`・頁の `engine_web/js/fge-telemetry.js`）を直したら `make web-telemetry-check`（`--telemetry` で書き出し → 受け手の中でヘッドレスの Chrome 2 頁を開き、hello・sample（backend・F3・World・コマ番号）・`rd GET /state`・`keys` と `measure` の結果・`--sid`・鍵の無い POST と Origin 付きの push の 403 を確かめる・約 2 分・画面を開く門で `make verify SUITE=gui` と release の門に入る・[docs/live-device.md](live-device.md)）。出す版の wasm に telemetry の組が入っていないかは `make web-load-check` の名前の 0 本の検査。
tape の頁（`go/internal/tape` の template.html とその JS・`go/internal/tapecheck` の表）を直したら `make tape-check`（GPU オフの本物の Chrome を view ごとに 1 つ起こし、fork の分岐・グラフ・チャプター・`#t=`・キー・シートの形などの表の確かめを流す・約 45 秒・ffmpeg が要る・本物の ffmpeg で strip のコマの並びと縮める旗も確かめる・release の門・`ARGS=--dry` は Chrome を起こさず頁の組み立てだけ）。表は `go/internal/tapecheck/cases.go`（Case）と `uitables.go`（uiCase）に 1 行足すだけで増える。
3D の描き手のシェーダー（render_gl の Render3dGlsl・Render3dWgsl・Render3dShaders・Render3d/）は入口の字（`"#version 330"`・`"@fragment"`・`"@vertex"`）を手で書かず、本文を Render3dShaders に ShaderAst の木で書いて `FragmentEntry` / `VertexEntry` で GLSL と WGSL を出す（forbid の `render3d-shader-entry-by-hand` が止める・手書きで残すのは置いた物の頂点の `Render3dGlsl.MeshVertex` / `Render3dWgsl.MeshVertex` と、WebGPU の backend の道具の pass の `Render3d.WebGpuMipmaps`・`Render3d.WebGpuShadowCache` で、forbid の skip と同じ）。

## 門の結果の記録（ledger）

門の結果は `bin/fge gates` が、作業ツリーがきれい（追跡していない新しいファイルも汚れ。gates.json の `ledgerIgnoresUntracked` の場所（`plans/`・`debug/` など）の物は数えない）で緑の時にledger `build/gates/passed.tsv` へ書く（木のハッシュ・門・引数・時刻・秒）。同じ木・同じ門・同じ引数の緑があれば `make verify` と `make release` は流さず「済み」にする（汚れた木では読みも書きもしない）。`SUITE=affected` は同じ木の緑が無い時、ledgerの最近の木のうち今の木との差が一番小さい木を前の木にして、その差で選び直す（前の木で緑の門は、差で選ばれなければ「済み」・選ばれれば差の分の引数だけ流す。release は同じ木の緑だけ）。流し直すのは `FRESH=1`（例 `make verify SUITE=affected FRESH=1`）、使い回さない門（副作用が目的・木の外で決まる）は gates.json の `noReuse` に理由つきで書く。門は `GATE_JOBS`（既定 3）まで、gates.json の `writes`（書く場所）を宣言して重ならない門が続く所だけ同時に流れる（窓を開く・時間を測る門は `solo`。`GATE_JOBS=1` で全部順に）。`make check-pkgs` は `CHECK_PKGS_JOBS`（既定 5）本ずつ並べ、export-web の wasm の brotli（q11・約 35 秒）は同じ中身なら `build/br-cache` から使う（新しい 6 個だけ残す）。流した門の秒が同じ門・同じ引数の前の緑（木は問わない）の 1.5 倍以上かつ 30 秒以上延びると、まとめの表の後に `[gates] 延びた: …` と調べる口（`bin/fge jvm-profile -- make …`）を知らせる（止めない・ledgerから使った門は比べない）。`make release` は画面を開く門（`SUITE=gui` の中身）も含み、ledgerから使った門と流した門を `release/verified.txt` の `used` `ran` に分けて書く。

## enum の match の「その他」の腕（catch-all の印）

`enum-catch-all.json` の `enums` の型（`Render.Item`・`Render3d.ScreenPasses.ScreenPassKind`・`Render3d.ScenePlan.ScenePassSpec`）の match が `case _`（や変数の腕）で受けている所は、腕の行か直前の行に **`// catch-all-ok: 理由`** が要る。
`bin/fge enum-catch-all`（コミット時・`make lint ONLY=enum-catch-all`）が src の catch-all を `match-sites` で拾い、
印の無い腕・理由が空の印・catch-all でなくなった腕に残る古い印のどれでも `ファイル:行` を出して止める。test は見ない。
許している所の一覧は `bin/fge enum-catch-all --list`（ファイル:行・def・理由）。理由は WhyNot と二重に書かず、印の 1 行に書く。

- **新しい種類を `enums` の型に足す時**: コンパイラが「腕が足りない」と知らせる全腕の match へ腕を足す。`case _` で通さない。
- **`case _` を書きたくなった時**: まず腕を全部書く。「問うのは Clipped か」（Render.Item の例）のように理由が型で言える時だけ、直前の行に `// catch-all-ok: 理由` を書く。
- **catch-all を直して消した時**: その腕の印も消す（残すと「古い印」で止まる）。
- **別の enum（LightModel3d.LightKind など）へ広げる時**: `bin/lint-rules/enum-catch-all.json` の `enums` に 1 行足し、今ある catch-all に印を付ける。

## 絵の lint

lint 群（矩形だけの View・色票・画像の量・画素の並び・コマ間）は保存時とコミット時の
フックが自動で走らせる。手動で回す口の一覧は `make help`。

## 生成した絵は git に入れない

生成した絵（`debug/`・`build/shots/`）と `reference/*.png` は git 管理外。
見る絵は欲しい分だけ撮る: 直した場面を `make render SHOT=<場面>`（GPU が既定・`debug/<場面>.png`）で 1 枚、動きはその場面の動画かテープ。
`make render-all` は退行を止めるための比べる全場面（GPU が既定・`build/shots/`・人は見ない。登録した時と同じ機械で比べる。[docs/headless-render-recipe.md](headless-render-recipe.md)）。
人に見せる絵は [docs/gallery/](gallery/README.md) へ選んでコピー、退行検知は
`templates/*/reference/SHA256SUMS.txt`（例外は Studio が読む `reference/title.png` のみ）。
違反はコミット時に pre-commit ゲートが止める（配線 `make hooks`、理屈ごと `bin/fge precommit`）。
