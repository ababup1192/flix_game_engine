# 塗った PNG のキャッシュ（DrawHash・RenderCache）

reference-check・make compare・動画のコマで、**前に塗ったのと同じ絵は塗らずに写す**ための仕組み。
1 枚の塗り（SoftRaster → PNG）は 200 ms 前後かかるが、描く命令を組んでハッシュを取るのは 10 ms 前後で済む。

- `DrawHash.computeKey`（engine_tools・純粋）: 1 コマの描く命令と、命令に出ない描き出しの入力を 1 本の SHA-256 に畳む。
  `computeKeyCached` は同じ鍵を、字のアトラスを畳んだバイト列を覚え（`AtlasCache`・RenderCache の Session が持つ）から
  引いて作る（数千字のアトラスをコマごとに畳むと、それだけで鍵の時間の大半を占める）
- `RenderCache`（engine_tools・IO）: その鍵で、塗った PNG を `~/.cache/flix-render-cache/` にキャッシュに入れる。
  同じ鍵が来たら塗らずに PNG を写す（バイト列は塗った時と同じ）
- 塗る道（SoftRaster）は残る。鍵を作れない時（下の「鍵を作らない時」）は今まで通り塗る

## 誰が通るか

| 口 | 何もしなくても効くか |
|---|---|
| `SoftRaster.render` / `renderFonts` / `renderWithSurfaces` / `renderFull`（= `HeadlessRender.renderPng*`） | **効く**。雛形の render-all はこの口なので直さなくてよい |
| 動画・自前のギャラリーで `Filmstrip.renderFrame(SoftRaster.renderToImageCached(…), path)` と書いている所 | 効かない。下の `RenderCache.writeFramePng` へ置き換える |
| `HeadlessRender.renderGif*` | 効かない（GIF を組むのに全部のコマの画像が要る） |

```flix
// コマ列（動画 1 本）の前に 1 本作って持ち回る（ファイルの指紋を 1 回だけ読む）
let session = RenderCache.freshSession();
// …コマごとに（引数は SoftRaster.renderToImageCached と同じ + session。書き先は req#outPath）
RenderCache.writeFramePng(session, req, surfaces, extraFonts, Map.empty(), warnLog, textures);
// …終わったら
println(RenderCache.statsLine(session))   // [render-cache] 塗った 12・写した 940・鍵なしで塗った 0（置き場 …）
```

`writeFramePng` は `Filmstrip.renderFrame` と同じバイト列（256 色以下なら PNG-8）、`SoftRaster.render*` は今まで通りのフルカラー。

## 鍵の中身

1 つでも抜けると「絵が変わったのに同じ」と言う偽の緑になる。抜けは型で止める:
`DrawHash` は描き出しの入力の record を**閉じた形で全部の欄を名前つきで** match し、enum は全引数で受ける。
`RasterReq`・`SurfaceCmd`・`FontEntry`・`FontAtlas`・`GlyphMetrics`・`PolygonRenderCmd`・`Drawable`・`BoxStyle` に
欄を足すと `DrawHash.flix` がコンパイルで止まる。鍵と塗りは `RenderCache.writePng` の 1 か所で同じ値から作る。

| 入れる物 | どう入れるか |
|---|---|
| 描く命令: `Drawable` の全欄（テクスチャ名・位置・倍率・傾き・色・濃さ・中心・UV・z・style・clip・blend・mask） | 値そのまま（Float64 はビット列。**丸めない**） |
| `PolygonRenderCmd` の全欄（`grad` の `None` と `Some(Nil)` は別の物） | 値そのまま |
| シェーダー面 `SurfaceCmd`（置き場・Spec・時刻・mask・z・blend） | Spec は `ShaderJson.toJson` の字（往復テストのある正規の形） |
| 3D の場面 `RasterReq#scenes`（at・size・clip・カメラ・置いた物・ビルボード・光・環境・Resolution・Output・z） | メッシュは `Mesh3d.contentSha256` の字だけ（64 bit の `contentHash` は確かめの道が無いので使わない）・場面の絵は `Texture3d.contentSha256`・行列は `Mat4.toColumns` の 16 個・材質は Spec の JSON と Param。**場面が空なら何も入れない**（3D を使わない絵の鍵は欄を足す前と同じ）。ビルボードの絵は下のテクスチャの行で入る |
| 描き出しの設定（design・scale・背景・`shapeAntialias`・`textAntialias`） | 値そのまま |
| テクスチャ（そのコマの命令が引く名前だけ） | 名前 + 塗る時に使う `TextureCache` の中の画像の画素の SHA-256（パスは入れない — compare の基準は別の場所の worktree。画素は塗りと同じ物を見るので、読む間に保存されても鍵と絵がずれない） |
| フォント（`fontTtf` の中身・`fontAtlas`・`extraFonts` の名前・TTF の中身・atlas） | TTF はファイルの中身の SHA-256（session で 1 回）、atlas は全欄 |
| pass などの描き出し済み画像（`extraImages`。命令が引く名前だけ） | 画素の SHA-256（型・幅・高さつき）。Keep で前のコマを持ち越す絵もこれで拾う |
| `HeadlessRender.renderPngFull` の pass（`Scene#passes`） | 画素ではなく **pass の鍵**（その pass の命令の鍵に、前の pass の鍵と label = 名前・クリア・ターゲットの倍率と基準と形式・書き出しの倍率を混ぜた SHA-256）を、pass の名前・`@texels`・`@history` の名前で本編の鍵へ入れる（`RenderCache.Internal.PassChain.chainKey`）。本編の鍵が当たれば pass を 1 枚も塗らない。外れた時は pass を全部塗ってから本編を塗る（pass の絵そのものはキャッシュに入れない）。`PassSpec` の欄は `HeadlessRender.passLabelOf` が全欄名前つきで受けるので、欄が増えると止まる |
| SoftRaster の版 | エンジンの fpkg（flix.toml が指す版）の中の、塗る道のソース（`src/engine/` と `src/engine_tools/` の .flix）と、flix.toml の `[mvn-dependencies]` の行（画像を読む lwjgl-stb・WebGPU の版）の SHA-256（`RenderCache.Internal.PaintDigest.paintDigestOf`）。engine_world・render_gl・engine_web を直しても鍵は変わらない — 外の層から塗りへ入る値（命令・字のアトラス・画像・TTF）は上の行で全部鍵に入るため。ゲームの `lib/` にある fpkg から取り、`lib/` が無い作業場（`bin/fge jar`）だけ `packages.lock` の fpkg 全体の記録で代える（鍵が違ってよい）。JVM の中で 1 回だけ取り、lock か fpkg が JVM の起動より新しければ鍵を作らない（起動したままのゲームの裏で組み直した時に、古いコードの絵を新しい鍵でキャッシュに入れない） |
| JVM と OS | `java.vendor`・`java.runtime.version`・`java.vm.version`・`os.name`・`os.version`・`os.arch`・`java.awt.headless`・`sun.java2d.uiScale`・JVM の起動旗のうち絵を変えうる物（`-Dsun.java2d.*`・`-Dawt.*`・`-Djava.awt.*`・`-Dswing.*`・`-Dsun.font.*`。`RenderCache.paintFlagsOf`）。ヒープ・GC の旗（`-Xmx`・`-XX:MaxRAMPercentage`・`-Xlog`）は入れない — `migrate shoot` は並べる本数で MaxRAMPercentage を変えるので、入れると `--jobs` を変えただけで全部のコマが冷える |
| PNG の書き方 | `Plain`（SoftRaster.render*）と `Filmstrip`（PNG-8 にしうる）は別の鍵 |

入れない物: 書き先のパス（`outPath`）・欠け名の控え（`warnLog`）。どれも画素に効かない。
命令が引かないテクスチャも入れない（画像 1 枚の描き直しで、それを使わない絵まで塗り直さない）。

鍵だけ欲しい時（ゲームの側で同じ絵をまとめる・調べる）は `RenderCache.keyOf(session, encoding, frame, extraImages, textures)`。
writeFramePng と同じ鍵が返る（指紋の取り方を写さない）。

### 鍵を作らない時（いつも塗る）

- `FGE_RENDER_CACHE=off`（または `0`）
- エンジンの fpkg が見つからない（エンジンのリポの中で足元のソースから組んで流す時。flix.toml に依存の行が無い）
- TTF のファイルが読めない（無いファイルは「無い」として鍵に入る。読めない時だけ鍵を作らない）
- エンジンの fpkg（か、記録を取った packages.lock）が JVM の起動より新しい
- 鍵づくりで例外が出た（シェーダーの Spec に NaN がある等）
- `FGE_RENDER_CACHE` が相対パス

どれも理由ごとに JVM で 1 回だけ `[render-cache] …` を出して、塗って続ける。

### 突き合わせ（verify）

`FGE_RENDER_CACHE=verify`（置き場を変えているなら `verify:<絶対パス>`）はキャッシュを写さず毎回塗り、同じ鍵のキャッシュがあればバイト列を突き合わせる。
違えば `[render-cache] キャッシュと塗った絵が違う` を出して塗った方で置き換える（鍵に入っていない入力があるという印）。
**`make reference-update` はいつもこれで流れる**（写した絵を基準として固めない）。
キャッシュには塗った画像を符号化したバイト列を直接入れ、書き先はそこから写す（書き先を読み直してキャッシュに入れない）。

## 絵でない書き出し（効果音の一式・動画の音）

効果音のように、出来上がりを決める入力が描く命令に出ない書き出しは、**入力の字と動いているプログラムの指紋**を鍵にする。

- `SfxSynth.renderSetOnce(cfg, dir, inputs, () -> 音の一式)`: `renderSet` と同じ WAV を書くが、同じ `inputs`・同じプログラムで
  前に書いた一式が `dir` にそのままのバイト列で残っていれば、合成の関数を呼ばずに返す。`inputs` には音を決める値を全部入れる
  （ゲームなら読んだ Doc のバイト列。読み直しで鍵と中身がずれないよう、合成には鍵を作ったのと同じ 1 回の読みを渡す）
- 中身は `RenderCache.writtenFilesKept(inputs)` / `noteWrittenFiles(inputs, files)`。鍵 = inputs・動いている jar（Main.class を持つ物）の
  SHA-256・JVM と OS。控えは `<置き場>/files/<頭 2 字>/<鍵>.txt` に「書いたファイルの SHA-256 とパス」を 1 行ずつ。
  当たりは控えの全部のファイルが今もその SHA-256 の時だけ（消した・git で戻した・手で直した WAV があれば作り直す）
- jar から動いていない時（`flix run`・`flix test`）・`FGE_RENDER_CACHE=off` の時はいつも作る。`verify` は毎回作り、前の控えと違えば
  `[render-cache] 前に同じ鍵で書いた一式と違う` を出す
- `<ゲーム>/bin/mix-video-sfx.py` が動画のために重ねた音も、同じ置き場の `mix/<頭 2 字>/<鍵>.wav` に入れる
  （鍵は sfx.txt・bgm.txt・使う WAV のバイト列・コマ数・fps・旗・台本の中身）。`render-cache prune` は files/ と mix/ も PNG と同じ順に消す

## SoftRaster でない描き手の絵（画面なしの WebGPU）

移行の比べのコマを WebGPU で塗る時（`VideoOut` の `FGE_PNG_PAINTER=webgpu`）は、同じ置き場へ `RenderCache.painterKeyOf(鍵, 描き手の素性)`（`鍵 + "\n" + 素性` の SHA-256）の名前で入れる（`copyPaintedPng`・`storePaintedPng`）。鍵は描く命令から作るので描き手を含まず、そのままの名前だと SoftRaster の絵と入れ替わる。素性はアダプターの名前（Dawn が返す字。OS の版も入る）で、Dawn の版は鍵の engine の指紋（fpkg の flix.toml の `[mvn-dependencies]` の jWebGPU の版）に入る。`bin/fge migrate` の Go（`painterKey`）も同じ式で引く。

## 置き場

- `FGE_RENDER_CACHE`（既定 `~/.cache/flix-render-cache`・絶対パスだけ）。1 枚は `<置き場>/<鍵の頭 2 字>/<鍵>.png`
- 鍵に絵に効く物が全部入っているので、作業場・worktree・ゲームをまたいで共有してよい（compare の基準と今で共有するのが狙い）
- 写すたびに時刻を今にする。`bin/fge render-cache prune [--max-mb N]`（既定 16,384 MB・環境変数 `FGE_RENDER_CACHE_MAX_MB` で差し替え。compare の終わりの自動の prune も同じ上限）が古い順に消す。
  reference-check と compare の終わりに自動で流れる。消すのは鍵の形のファイルと 1 時間より古い書きかけだけ。様子は `bin/fge render-cache status`
  数えた大きさは置き場の `.fge-summary.json` に控え、8 GB を超えていれば `make status` が 1 行で知らせる（status は置き場を歩かない）。

## compare の基準の写し

`make compare` は、基準のコミット・基準側のエンジンの fpkg の中身・エンジンの mk と headless-run と fge-go の中身・描く口・
lib/external と lib/cache の名前と大きさと時刻・描き出しが使う java（`$JAVA` → PATH）と ffmpeg の版・描き出しが読む環境変数
（基準の Makefile・mk・src・bin とエンジンの mk・headless-run・src に出てくる名前で、今値がある物）が同じなら、前に描いた基準の出力（`~/.flix_ge_studio/compare-cache/`、新しい方から 20 個）を使い、
基準の worktree も描き出しも飛ばす。基準の描き出しに失敗した口があった回は取っておかない。`FGE_COMPARE_NO_CACHE=1` で使わない。

## 決まっている割り切り

- 1 本の動画の中で同じ絵をまとめる・座標を丸めて近い絵を同じに扱う、はしない（丸めは偽の緑になる）
- TTF は鍵（session の最初に読んだ中身）と塗り（`Font.createFont` が毎回読む）が別に読む。描き出しの最中に TTF を
  保存し直すとずれうる（テクスチャは塗りと同じ画像から指紋を取るのでずれない）
- reference-check と compare が「同じか」を決めるのは今まで通り PNG のバイト列。ハッシュは塗りを省く所にだけ効く:
  基準（reference の PNG・前の版の動画）の側にハッシュを書き残す代わりに、塗った時に鍵 → PNG をキャッシュ、
  次に同じ鍵が来たら写す。こうすると比べる描き出し（`build/shots/`）と動画のコマは毎回そろい、比べる側（reference-check.sh・compare）は直さずに済む
- 窓なしのゲームの常駐・GPU で塗る所はここでは扱わない
