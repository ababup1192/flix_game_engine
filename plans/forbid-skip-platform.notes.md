# forbid.json の skip（ProcessEnv・AtomicFile）を消す — 引き継ぎメモ

## 段 1 調べた結果
- AtomicFile: 呼び手は engine_tools の 6 か所だけ（Filmstrip・RenderCache 3・SfxSynth・SoftRaster）。render_gl・engine_world・テンプレ・bench は 0。
  → engine_tools へ移せる（Mod 名・pub 関数はそのまま）。役は backend_cpu（呼び手の SfxSynth=devtools は backend_cpu へ依存してよい）。
- ProcessEnv: 呼び手は engine_world（App・Flow・RemoteDebug・Headless）・engine_tools（ReferenceDiff・RenderCache・RenderService）・render_gl（ShaderLibrary）・
  engine_full/full（GpuShot）・テンプレ hd2d-starter・bench/scene3d。層は engine と自分のソースしか見ない兄弟なので、
  engine_world・engine_tools・render_gl のどれへ移しても他の 2 つから見えない。audit の案 B の `engine_core`（JVM を呼んでよい共有 package）は存在しない。
  新しい package を作るのは engine 拡張の相談になるので、ここでは作らない。
- 案 A（platform/ のみ可へ規則を変える）は、platform の下に足す将来のファイル全部に例外が効く＝「規則を変えて通す」で、
  今の 1 ファイルずつの skip より広い。採らない。

## 結論
- AtomicFile: 案 B の小さい版（engine_tools へ移す）で engine-contract-import の skip を消した。
- ProcessEnv: engine に残す。skip（process-env-entry・process-exit-entry・engine-contract-jvm-call・engine-contract-system）は「環境変数を読む・プロセスを終える 1 か所」の
  ファイル名 1 つずつで、最小。消すには共有 package が要る → 相談事項。
