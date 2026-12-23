# make にしかないコマンドを fge に（plans/fge-unify.md の 3 段目）

状態: 第 2 版（第 1 版 72 点の指摘を全部反映）。対象は mk/game.mk と mk/tape.mk のゲーム向けターゲット。engine の開発者だけが使う Makefile・bench/ と、そこからしか呼ばれない bin/*.sh は触らない。
使い手: ~/flix-games の 54 本は TAPE_* を Makefile に書いていない。その外の home-tape・flix-novel-editor/game は `TAPE_AFTER_EXPORT = $(PYTHON3) … "$(TAPE_WEB)/out"` を書き、`$(TAPE_NAME)`・`$(HEADLESS_RUN)`・`$(call flow-mp4,…)` を呼ぶ。window-run.pl は bin/{determinism,gl-capture,smoke-devtools}.sh も使う。

## 決まり
- 引数は `K=V` でも位置でも受ける。**空の K=V と空の環境変数は書いていない物とみなす**（make の `export` は未定義の変数を空で渡す）。知らない K=V は環境変数として子へ渡す。終了コードと画面の文は今の make の物を保つ。
- make のターゲットは fge を呼ぶ 1 行。ゲームの bin/fge が古ければ engine の bin/fge（FGE_RUN の見分けの語を `tape-publish` に替える）。make に残す名前と変数: 今あるターゲット名の全部・FLIX・HEADLESS_RUN・FGE_RUN・FGE_PICK・TAPE_NAME・TAPE_X264・TAPE_AAC・TAPE_WEB・flow-mp4。
- 子は headless-run・flix を shellrun で起こし、fge 自身は l.Self。長く走る子は proctree。
- **止め方**: proctree に `Stop` を足す = 組へ TERM → 5 秒待つ → KILL（Windows は Job を閉じる）。export-web が起こすヘッドレスの Chrome は別の組にいて、fge が TERM を受けた時に片付けるため。taperun と tasks の steps が使う。
- **親の見張り**: make から呼ばれた時（MAKELEVEL がある）だけ、親が替わったら割り込みと同じに扱う（macOS・Linux）。直に打って裏へ回した時は親が死んでも続ける。windowrun と taperun が使う。

## 1. windowrun（`fge run --seconds N`・`fge debug --seconds N`・`fge replay`）
- 子は l.Self の `run` / `debug`（shape・prebuild・jar 作りも秒数に入る。今と同じ）。一時フォルダを FGE_WINDOW_CONTROL で渡し、秒数か割り込みで `stop` を置き、子の終わりを待つ。0 以下の秒は 2。
- 124 になるのは 2 つ: stop を置いて 30 秒待っても子が終わらない（**子は止めずに**離れる）／子は終わったが、stop を置いた後か `started` があるのに `done` が無い（stop を置いてから）。それ以外は子の終了コード（コンパイルの失敗・started を書かない古いゲームの正常終了）。割り込みは 130（INT）・143（TERM・HUP・親の死）。
- 子は端末の Ctrl-C を受けない組で起こす（setpgid・Windows は CREATE_NEW_PROCESS_GROUP で Job に入れない）。proctree の `Separate(cmd)`。
- --timeout・--marker は作らない。window-run.pl は bin/*.sh 用に残す。window-run.t の old・missing・failed・late を Go のテストへ移す。
- replay `<flow> [PERF=1] [PORT=8765]`: DEBUG_HTTP_PORT を渡した debug を windowrun の下に起こし、/help が返るまで 1 秒おきに 300 回。`/flow?path=…&apply=1&halt=1`（PERF=1 は `/perf?path=…&halt=1`）へ POST し、応答の本文と操作の 1 行を出して、窓が閉じるまで待つ。起動の途中で終わった・開かない時は 1、Ctrl-C は 130。

## 2. taperun（`fge tape <flow>…`・`fge tape-publish <flow>…`）
見分け: 引数が全部 `.flow` か `K=V` なら録画。それ以外（--dir・--group・publish・check）は今のまま。flow が 1 つなら `--dir`、2 つ以上は `--group`（FLOWS に 1 つだけの時も `--dir`。今は撮り終えてから落ちる）。
設定の順: K=V → 環境変数 TAPE_* → project.json の `"tape": {"TAPE_VIEWS": "pc", …}` → 既定。make に既定を残す TAPE_X264・TAPE_AAC・TAPE_WEB は、既定と同じ値なら書いていない物とみなす。
1. 検査（どれも 2）: commit がある・FLOW と FLOWS の片方だけ・同名が無い・TAPE_VIEWS は phone と pc・ffmpeg がある。
2. jar を作る（失敗は 1）→ 指紋。
3. 書き出し（TAPE_PLAY=1 の時）: 子 `fge export-web . --draft --out <TAPE_WEB>/out --work <TAPE_WEB>/work [--reuse]`。
   - TAPE_JOBS=1: 録画の前に済ませる。書き出しか TAPE_AFTER_EXPORT が失敗したら録画せず 1。
   - 並べる時: 裏で走らせログは <TAPE_WEB>/export.log。失敗は録画中に 1 度だけ知らせ（ログの末尾 8 行）、**録画は続け、終わった後に頁を作らず 1**。成功なら TAPE_AFTER_EXPORT（失敗は頁を作らず 1）。
4. 録画: 書き出しを含めて同時に TAPE_JOBS 本まで（既定 2）。行の頭に `[名前] `。
   - 使い回す条件: TAPE_FRESH でない・指紋がある・.shot が `<指紋> <flow の道>`・その画面の tape.json と video.mp4 がそろっている。
   - 撮る前に debug/video/<名前>・debug/video/<名前>-phone・debug/tape/<名前> を消す。
   - 画面ごとに FLOW・FLOW_OUT・FLOW_VIEW・FFMPEG を渡し FlowVideo.play。コマの置き場は phone なら 1 画面でも `<名前>-phone`、pc は `<名前>`。tape*.json・video*.mp4 の `-phone` は 2 画面の時だけ付く。
   - 終わり: 0 撮れた（.shot を書く）／1 flow が途中で止まった（mp4 まで作り、.shot は書かず、コマも残す）／2 tape.json が無い・ffmpeg の失敗。
   - **1 本が 2 でも、ほかの録画は撮り終えさせる**（.shot が残る）。その後で裏の書き出しを止め、頁を作らず 1。
   - コマは束ねたら消す（TAPE_KEEP_FRAMES=1 か途中で止まった時は残す）。
5. 頁 → 途中で止まった flow があれば 1、無ければ 0。
- 指紋 = SHA-256: HEAD・`git diff HEAD --binary -- . ':!debug' ':!build'`・追跡していないファイルの道と中身・headlessjar.Path の中身（Windows の「名前を書いた小さなファイル」も解く）・作り方の版（Go の定数）・views と旗。作れない時はいつも撮る。版が替わるので最初の 1 回は撮り直す。
- mp4 の引数は flow-mp4 と同じ並び。TAPE_X264・TAPE_AAC は引用符を解いて割る。mk/tape.mk の `TAPE_X264 ?= `・`TAPE_AAC ?= ` の行はそのまま（TestShrinkArgsMatchTapeMk が読む）。
- TAPE_AFTER_EXPORT は shellrun.Shell で流し、FFMPEG・TAPE_WEB・ENGINE を渡す。シェルを使わない書き方は project.json の `"tape": {"afterExport": "<task の名前>"}`（TAPE_AFTER_EXPORT があればそちら）。
- TAPE_WEB の既定は /tmp/fge-tape-web/<フォルダ名>、Windows は %TEMP% の下。Windows でも jar・指紋・並列を使う。
- tape-publish: tape.json が 1 つでも無ければ 2 → ffmpeg → 書き出し（失敗は 1）→ TAPE_AFTER_EXPORT → 頁。

## 3. 小さい物
| fge | 中身 |
|---|---|
| gallery-sounds | assets/sfx/*.wav を debug/sounds/ へ写して waveform、assets/music・bgm があれば music.png。sfx が無ければ 1 |
| web-pages-stage DEST= [SRC=] [AUDIO=ok] [BRANCH=] [PAGES_WT=] [NO_BROWSER_CHECK=1] | internal/webpages。sh の 6 段をそのまま Go に。rsync の代わりに `<DEST>/` を空にして写す（.git は写さない・SRC と置き先が同じか中にあれば止める）。手元で開く案内は今と同じ `python -m http.server`（toolfind の python）— fge web-serve は記録を worktree に書き、次の回が未コミットで止まる。sh は SRC を絶対パスにしてから fge を呼ぶ数行に（bench が呼ぶ） |
| lint | text-audit・z-audit・video-entries --check・doc-refs・record-wrap・forbid・（lint/rules.flix があり flixlint/bin/flixlint が無ければ）lint-flixlint を全部流し、落ちた名前を並べて 1。最後に project.json の `lint` の作業。engine の templates/ では先に無い規約をリンクする（張れない Windows では写す） |
| check-docs-sync | game.mk の 3 点。precommit は make を起こさず直に呼ぶ（ゲームに自前のターゲットが無い時） |
| build | bin/flix build |
| dist <os> | --jar が無ければ headless-run --build-only → font-bake --if-stale --no-gate（失敗は知らせて続ける）を先に。DIST_* の K=V も受ける |

新しい名前を作らない物: doc-refs・forbid・record-wrap・check-render-budget・huge-methods（jar が古ければ先に作るのは make の側に残す。道は headlessjar.Path を通す）・`fge headless E2e.vocab`・`fge headless Talk.vocab`。make のターゲット名はどれも残す。
make の lint は `lint: lint-engine`（中身は `fge lint`）にする。ゲームが `lint: lint-view` と足した前提は今と同じく engine の検査の後に走る。

## 確かめ方
- Go のテスト（子はテストの実行ファイル自身）: windowrun 6 通り・taperun（0/1/2・使い回し・書き出しの失敗を並べる時と並べない時・1 本が 2・割り込み・空の値・旗の割り方）・webpages（一時の git。音で止まる・未コミットで止まる・消えたファイルが消える・2 回目はコミットしない・SRC が置き先と同じ）・lint の並び。
- 前後の比べ: game-starter の写しで `make tape FLOW=… TAPE_PLAY=0` の tape.json・video.mp4 のハッシュ、`make run RUN_SECONDS=5` の終了コード、`make lint` の結果。home-tape の Makefile の形（TAPE_AFTER_EXPORT・flow-mp4・TAPE_NAME）を `make -n` で前後比べ。
- 書き出しの Chrome の確かめ中に Ctrl-C を送り、Chrome・java・ffmpeg が残らない。
- 実機で確かめられない物（報告に書く）: Windows の Ctrl-C と CREATE_NEW_PROCESS_GROUP・stop → done。配った engine の stage-engine --windows は headless-run を入れないので、対象は bundle-zip の engine だけ。

## 最後のレビューで足した決まり
- `proctree.Stop` は組が空になるまで待ち、先頭のプロセスが終わっていても残りへ KILL を送る（録画の ffmpeg や書き出しの Chrome が残らない）。
- `fge dist` の前段（jar 作り・font-bake）は `--dir` のフォルダを根にして流す。
- `flixlint/bin/flixlint` を自前で持つゲームだけ、make の lint の前提に lint-flixlint を残す（`fge lint` の方では流さない）。
- taperun の割り込みは INT も TERM も 130 で終わる。
- `project.schema.json`（game-starter 2D・3D）に `tape`。
- web-pages-stage は、置く元と置き先の一方が他方の中にある時も止める。
