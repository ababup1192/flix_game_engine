### ブラウザ版の公開
summary: ブラウザ版の公開（書き出し・GitHub Pages・起動の速さ・実機の測り）
keywords: export-web, gh-pages, wasm, 4G, 後回し, web-check, ホーム画面
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

詳しくは engine の `docs/web-export.md`（後回しと起動の画面は `docs/startup.md`）。行の「」はその節の名前。

| やりたいこと | 使う道具 |
|---|---|
| ブラウザで字が出ない・フォントアトラスを先に作る | `bin/fge font-bake <ゲーム> <出力>`（字を手で数えない） |
| 書き出しを小さくする | `bin/fge export-web` が WebP・Opus に替える・強さは `web.compress` |
| ドット絵・字・法線マップが lossy で崩れないか | 既定で lossy は写真寄りの png（48 KB 以上・1,024 色超）だけ・見比べは `bin/fge web-image-diff <ゲーム>`・外すのは `web.compress.losslessImages: [{glob, why}]`（assets/** のような全部に当たる glob で既定を外さない） |
| 外の回線（4G）で遊べるまでの秒を見る・減らす | `bin/fge export-web` の表の「遊べるまで（すぐ押した時・4G）」（予算 `web.startupBudget`・既定 16 秒）・減らすのはタイトルより後の素材を `web.deferred`・`web.deferredFonts` へ（フォントを取る位置は列の `"font:<名前>"`・「遊べるまでの量を見る」） |
| GitHub Pages（gh-pages の枝）のサブフォルダに出す | `make web-pages-stage DEST=<サブフォルダ>`（中で `bin/fge web-check` も流す・配ってよい音だけなら `AUDIO=ok`・push は人が最後の 1 行を打つ・手で gh-pages の worktree を作って写さない・「GitHub Pages に出す」） |
| 書き出しが「遊べるまでが予算を超えた」で止まった | 出た「次に打つ手」（`--apply-deferred` など）・それでも要るなら `web.startupBudget` に `seconds` と `why`・公開の前は `bin/fge web-check`（`--draft`・`startupBudget` を消す・`wasmBrotli: false`・`--no-browser-check` は逃げ道にならない） |
| 1 コマの CPU が重くなったら公開の前に止める | project.json の `web.frameBudget`（`ratio`・4 超は `why`・`scenes`・`inputs`）→ リリース前に `bin/fge web-check <書き出したフォルダ> --browser`（ms で予算を書かない・「1 コマの CPU の予算」） |
| 書き出したフォルダを手で gh-pages の根・site/・別のリポに写す | 写す前に `bin/fge web-check <書き出したフォルダ>`（hook の無いリポは pre-commit で守れない・「手で置く時」） |
| 4G の確かめが ★ で飛んだ | Chrome のある機械で `bin/fge web-check <書き出したフォルダ> --browser` |
| web-check が `sums.json` と合わない | 束を手で直さず書き出し直す・CRLF にしない（`.gitattributes` に `* -text`） |
| シナリオを開発者ツールで読まれにくくする | `web.embed: [glob]`（wasm へ）・`web.omit: [glob]`（配らない） |
| 動く時に読む `*.schema.json` が書き出しに入らない | `web.keep: [glob]` で戻す |
| 「作業フォルダかホームのパスが残った」で止まった | 「次:」の行に従う・字は `--show-leaks`（ログに字を貼らない） |
| 「押して始める」までに取る量を減らす（重い背景・BGM） | `web.deferred: [glob]`（待ちを手で書かない・タイトルの背景は後回しにしない・`docs/startup.md`「ブラウザで素材を後から取る」） |
| 後回しの素材を届く前に使った時の扱いを替える | `web.deferredPolicy: [{ "match", "onMissing": "wait\|placeholder\|skip", "group" }]`・押した後のロゴは `web.splash`・4G で確かめるのは `?fge=4g` |
| 押してから最初のコマまでが長い | 何もしなくてよい（コードは変えない）・前の順は `?fge=tapfirst` |
| 「4G で押してから 10 秒より後に届く」・押すと前の場面で止まる | 早く使う物を `web.deferred` の頭へ・描かずに進む絵は `deferredPolicy` で `onMissing: "placeholder"`（`why`）・後で使うなら `why` で許す（待ちを手で書かない・「遅く届く待つ物」） |
| どの素材を後回しにしてよいか分からない | `bin/fge export-web` の終わりの「後回しの候補」・足すなら `bin/fge export-web . --apply-deferred`（押した時だけ鳴る音は外すか `downloads#missing()` で待つ・grep で素材の名前を集めない） |
| 「押して始める」「タッチして開始」の文言を替える | `web.startPrompt`（頁の HTML や fge-web.js を書き替えない） |
| 2 回目からの起動を速くする・古い版が出る | 頁が Service Worker（`sw.js`）を登録する・止めるのは `web.serviceWorker: false`・利用者は `?sw=0`（自前の Service Worker を書かない） |
| 「ホーム画面に追加」で全画面のアプリとして開く・アイコン | 書き出しが manifest とアイコンを置く・アイコンは `web.appIcon`・名前は `title`・向きは `web.orientation`（manifest や meta を手で書き足さない） |
| 同じ Wi-Fi のスマホの実機で fps・CPU・誤りを見る | `bin/fge export-web . --telemetry` → `bin/fge web-serve build/web-telemetry --lan [--tls]`（WebGPU は `--tls`・出す版に付けない・engine の `docs/live-device.md`） |
| 実機に場面と操作を指定して測らせる（スクショを頼まない） | `bin/fge web-serve push --wait 30 '{"op":"rd","raw":"GET /state"}'`・`{"op":"keys","steps":[{"s":3,"code":"ArrowUp"}],"measure":8}`・`{"op":"measure","seconds":8}`・`{"op":"reload","query":"?…"}`（`--sid`）・流れは `web-serve tail --k sample` |
| ブラウザで描いた canvas の画素を PNG に撮る | `bin/fge web-capture <URL> <出力.png> [--wait 秒] [--size WxH] [--dir <書き出したフォルダ>] [--dev <語,…>]`・n コマ目は `--dev capture:<n>`（WebGL2 は `--dev capture:<n>,webgl2`・URL に旗を付けない・engine の `docs/web-capture.md`） |
