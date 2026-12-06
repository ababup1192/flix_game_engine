# ScreenPassKind・ScenePassSpec の match を網羅へ（case を足したら型で止める）

調べた日: 2026-12-07（main df310231c）。レビュー 1（80 点）の必須 3・推奨を入れて直した（段 A）。人の決め（第 9 節）済み。測った数と未決は `plans/screen-pass-exhaustive.notes.md`。
元: `plans/code-audit.ext.md` の 7 行目（ScreenPassKind）・13 行目（ScenePassSpec）（監査表 10 番）。手本: `plans/render-item-exhaustive.md`（Render.Item）。

## 1. 目的

`ScreenPassKind`（8 case）と `ScenePassSpec`（2 case）の match が「その他」の腕（catch-all）で受けているので、case を足してもコンパイルが止まらず、静かに既定の動きになる。
全 case を見るべき所は腕を全部書き、足したらコンパイルが止まるようにする。残してよい所は `// catch-all-ok: 理由` の印にする（`bin/fge enum-catch-all`）。

## 2. 今の数（取り直した）

`bin/fge refactor match-sites <型> --all`。監査の値と同じ（増減なし）。

| 型 | case | match | ファイル | catch-all |
|---|---|---|---|---|
| `Render3d.ScreenPasses.ScreenPassKind` | 8（AoMask・AoBlurH・AoBlurV・ShowAo・OpaqueCopy・OpaqueCopyMs・DepthFromBuffer・DepthFromBufferMs） | 9（src 9） | 5 | 7 |
| `Render3d.ScenePlan.ScenePassSpec` | 2（Color・DepthOut） | 13（src 12・test 1） | 8 | 1 |

### 2.1 ScreenPassKind の catch-all 7（全部 src）

| # | ファイル:行 | def | 腕 | 中身 | 案 |
|---|---|---|---|---|---|
| 1 | GlScreenPasses.flix:74 | `GlScreenPasses.drawMask` | 2（`_` 1） | `AoBlurH => (b, a)`・`_ => (a, b)`（ぼかしの往復の向き） | 書き出す（7 腕に `(a, b)`） |
| 2 | WebGpuScreenPasses.flix:123 | `WebGpuScreenPasses.encodeMask` | 2（`_` 1） | 1 と同じ形（`masks#b/#a`） | 書き出す |
| 3 | GlScreenPasses.flix:144 | `GlScreenPasses.programOf` | 2（変数 1） | `AoBlurV => AoBlurH`・`other => other`（ぼかしの縦は横と同じプログラム） | 書き出す（7 腕が自分自身） |
| 4 | WebGpuScreenPasses.flix:200 | `WebGpuScreenPasses.sharedKindOf` | 2（変数 1） | 3 と同じ写し | 書き出す |
| 5 | ScreenPasses.flix:112 | `ScreenPasses.wgslBindingsOf` | 5（`_` 1） | 写し 4 種は OpaqueCopyPass の宣言・`_ => wgslBindings()`（SSAO の宣言） | 書き出す（AoMask・AoBlurH・AoBlurV・ShowAo の 4 腕） |
| 6 | ScreenPasses.flix:273 | `ScreenPasses.fragment`（body の match） | 5（`_` 1） | 4 種の AO の body・`_ => Nil` | 6 と 7 を 1 本の match へまとめる（下） |
| 7 | ScreenPasses.flix:280 | `ScreenPasses.fragment`（入口の match） | 5（`_` 1） | 写し 4 種の入口・`_ =>` SSAO の入口 record | 同上 |

網羅済みで触らない 2: `ShaderSourceKey.screenPassName`（8 腕）・`Render3dShaders.glslSourceOf`（17 腕・内側の match）。

**案の理由**: 印で残せるのは「問うのは 1 つの種類か」のように理由が型で言える時だけ（手本の Clipped）。
7 つとも新しい種類が来たら**何をするか決めるべき所**（往復の向き・どのプログラムを共有するか・どの宣言を使うか・body をどうするか）で、静かに既定へ落ちると描きが壊れる。印の理由にできる文が無い。全部書き出す。
- 1・2: 7 腕が同じ右辺で冗長だが、Flix に or パターンが無いので並べる（Render.Item の段 3 と同じ）。**8 か所とも手で書く**（`expand-wildcard` は使わない: 変数の腕は書き出されず、6・7 は統合で手になり、任せられるのは 3 か所だけで dry-run と確かめの方が手より長い）。
- 1・2 の `(a, b)` を 7 腕に並べる意味: 今の腕は `passesOf` の後なので届くのは AoMask・AoBlurH・AoBlurV の 3 種だけ（ShowAo は scaled=false・写しの 4 種は passesOf に出ない）。届かない 5 腕も、新しい種類が来た時に何をするか決めさせるために書く（`bug!` にはしない: 毎コマの道）。
- 3・4: `case other => other` は変数の腕。手で 7 腕を書く（AoBlurV 以外は `case X => X`）。
- 6・7: 2 つの match を 1 本（8 腕）にする。AO の 4 腕は `aoEntry(bindings, body)` のような非 pub の小さな def で入口 record を作り、写しの 4 腕は今の `OpaqueCopyPass.*` を呼ぶ。`let p = ShaderAst.pixelFromTopLeft(targetRef())` は **match の前に置いたまま**にして差分を小さくする。写しの 4 腕は今の `OpaqueCopyPass.*`、AO の 4 腕は非 pub の小さな def（`ssaoEntry(bindings, body)`）を呼ぶ。

### 2.2 ScenePassSpec の catch-all 1

| ファイル:行 | def | 腕 | 中身 | 案 |
|---|---|---|---|---|
| WebGpuRenderer/Internal/SceneGroup.flix:84 | `SceneGroup.clearOf` | 2（`_` 1） | `DepthOut(_) => (1,1,1,1)`・`_ => ground` | `Color => ground` に書き出す |

ほかの 12 match は全腕（`LitPipelines.fragmentOf` は Color に guard を持つが `Color` の無 guard 腕があり網羅）。test の 1 は `TestSceneList` で lint は見ない。

## 3. lint（go）の直しは要るか

**要らない見込み**（段 0 で確かめる）。
- `bin/lint-rules/enum-catch-all.json` の `enums` は `{"enum": "<Mod.型>"}` の 1 行ずつ。足すのは `Render3d.ScreenPasses.ScreenPassKind` と `Render3d.ScenePlan.ScenePassSpec`（match-sites が引数にした名前をそのまま受ける）。
- `go/cmd_enumcatchall.go` は `match-sites <enum> --catch-all --json` の site（ファイル・match の範囲）から腕を拾うだけで、層（engine_world・render_gl）には依存しない。ファイルは symlink を `canonicalFile` で実体へそろえる（render_gl は `src/render_gl`・`render_gl/src` の 2 つの名前で見える）。test の除外は `isTestPath`（`render_gl/test/…` も除く）。
- precommit.json の `enum-catch-all` は prefix に `render_gl/src/` を持ち、`.flix` の変更で走る。
- **足すタイミング**: 先に catch-all を全部書き出してから enums へ足す（足した瞬間は 8 か所が「印なし」で止まるので、同じコミットか後ろ）。
- go を読んだ（レビュー 1）: `catchAllArmRe` は `case _ =>`・`case 変数 =>`（guard つきも）を拾い、大文字の腕は拾わない。fragmentOf の guard 付き Color 腕で誤って止まることは無い。
- 確かめ方: 段 3 で 2 つの enum それぞれに**一時の `case _` を足して止まるかを見て戻す**（Render.Item の段 6 と同じ）。「足した直後に 8 か所」の dry-run はやらない（fragment の 2 match が並ぶと 9 と出うる）。
- ドキュメント: `docs/engine-verify.md`「enum の match の「その他」の腕」の「広げる時」の列から 2 つを消し、48 行目・53 行目あたりの「`Render.Item` の match」を「`enum-catch-all.json` の enums の型の match」の一般の形へ直す。

## 4. 絵に効くか

**効かない見込み・効いたら止める。** 書き出しは同じ値を返す腕へ割るだけ（1〜5・clearOf）。6・7 の統合は ShaderAst の木を同じに作る。GLSL・WGSL の出力は 1 文字も変わらない見込み（下の字の test の前後で初めて言える）。

### 4.1 字の確かめ（TestShaderDump の別の @Test）
今の `make shader-dump` は screen pass を含まない。足す形は**レビュー 1 必須 1**のとおり:
- `Render3dShaders.makeRuntimeProvider()`（pub）の `#glsl`・`#wgsl` に `ShaderSourceKey.ScreenPassFragment(k)` を 8 種渡し、`Some` の物だけ（13 本: GLSL は OpaqueCopyMs・DepthFromBuffer・DepthFromBufferMs が `None`）を `screen/glsl/<kind>.frag`・`screen/wgsl/<kind>.wgsl` へ書く**別の @Test**（`testScreenPassSourcesAreBuilt`・数 13 を 1 アサート）。
- **`allSources` には入れない**。既存の `testEverySourceIsBuiltAndCounted`（2727）と `testEveryGlslUniformIsInTheHandleTable`（screen pass の uSsao* は表に無い）を壊さない。
- `make shader-dump` は同じフォルダを `diff -r` するのでそのまま拾う。この test は計画の後も残す。

### 4.2 画素の確かめ（レビュー 1 必須 2）
- WebGPU・AO・写しの絵は `bench/gl_parity` の場面（`ambientOcclusion3d`・`ambientOcclusionMask3d`・`ambientOcclusionSkyDepth3d`・`opaqueCopy3d`・`opaqueCopyMsaa3d` ほか）。**段 0 で `make gl-parity` と `make webgpu-v1-check` が出す PNG（`debug/gl`・`debug/webgpu`・`debug/gl-screen`）の SHA を控え、段 4 で同じかを見る**（「OK」では足りない: webgpu は許容表で差を許す）。
- game-starter-3d の reference は AO も写しも使わない。前後が同じでも根拠にならず、「コンパイルと配りが通る」の確かめとだけ位置づける。`bin/fge render` の AO 1 枚は gl_parity で置き換えて消す。
- **reference は撮り直さない**。画素や字の差が 1 つでも出たら入れる前に止めて報告。

### 4.3 画素にも字にも出ない所は diff を自分で読む（必須 3）
- programOf・sharedKindOf: 「AoBlurV の 1 腕だけが AoBlurH・ほかは自分自身」（AoBlurV=>AoBlurV の書き間違いは字も画素も変わらない）。
- drawMask・encodeMask: 届かない ShowAo と写し 4 腕は何を書いても画素が変わらない。3 腕（AoMask・AoBlurH・AoBlurV）の向きは diff で読む。

## 5. 1200 行の lint

実測: ScenePlan.flix 1024 行・StaticRows.flix 1054 行・上限（`bin/lint-rules/max-lines.json` の maxLines）は **1200**。
- **ScenePlan.flix も StaticRows.flix もこの計画では触らない**。ScenePassSpec の唯一の catch-all は SceneGroup.flix（88 行）で、直す行は 1 つ（腕が 1 増える）。
- ScreenPassKind の直しは ScreenPasses 287・GlScreenPasses 213・WebGpuScreenPasses 409 行で、増えは合わせて 40 行ほど。どれも上限に遠い。
- よって分割も exempt の追加も不要。もし ScenePlan に腕を足す形が出たら（`match-sites` の ScenePlan 4 か所は全腕で触らない）、その時に役ごとに分ける。

## 6. layers

- layers.json に例外は足さない。新しい `use`・呼び先も足さない（書き出す腕は今の呼び先だけ。6・7 は同じ Mod の中の非 pub の def を 1 つ足す）。
- ゲームから見える Mod 名を変えない（pub の名前・型・引数は動かさない。`ScreenPasses.wgslBindingsOf`・`fragment`・`programOf`・`encodeMask`・`clearOf` の署名はそのまま）。
- 表 14 番（`renderer:plan → gl` の逆向き 134 件）との重なり: 触るファイルは ScreenPasses・GlScreenPasses・WebGpuScreenPasses・SceneGroup。逆向きの辺の主な出所（Render3d→GlRows・Render3d→GlStatic・RenderPaint:Paint→Target など）は ScenePlan・Render3d.flix・StaticRows 側で、**この計画は辺を増やさず減らさない**。
  → 14 番の計画と同時に走らせても衝突は ScenePlan.flix 側だけ（こちらは触らない）。段 2 の SceneGroup.flix だけ、14 番が触る時に衝突しうるので、先に入れた方へ後が rebase する。
- `bin/fge layers check` は今 OK（L6 11 組・L3(a) 10 ファイル・凍結どおり）。段ごとに流して増えていないことを見る。

## 7. 段・見積もり・確かめ方

| 段 | 内容 | 見積もり | 確かめ |
|---|---|---|---|
| A | この計画の手直し（済） | - | - |
| 0 | `make worktree-seed`・`TestShaderDump` に別の @Test（13 本）・`make shader-dump OUT=before`・`make gl-parity` と `make webgpu-v1-check` の PNG の SHA を控える | 1 h | 該当 test だけ |
| 1 | ScreenPassKind の 7 を全部手で書き出す。6・7 は統合（`p` は match の前） | 1.2 h | `make test-render_gl`・`shader-dump OUT=after` と `diff -r` が空・4.3 の diff 読み |
| 2 | ScenePassSpec の clearOf を書き出す | 0.3 h | `make test-render_gl` |
| 3 | `enum-catch-all.json` の enums へ 2 行・docs/engine-verify.md 更新・一時の `case _` で止まるかを試して戻す・`bin/fge enum-catch-all` が 0 か所 | 0.3 h | `bin/fge enum-catch-all`・`bin/fge layers check`・`make lint ONLY=max-lines` |
| 4 | `make gl-parity`・`make webgpu-v1-check` の PNG の SHA が前と同じか・`make sync-engine-full` → game-starter-3d の `make reference-check`（配りの確かめ）・`cd go && go test ./...` | 1.2 h | SHA 一致・NG の枚数が増えない |

合計 約 4.5 h。java・GPU（webgpu-v1-check は窓を開く）を回す担当は 1 人で順に流す。`make verify` の全量は流さない。`sync-root-src-missing` は新しいファイルを作らないので要らない。
reference-check は game-starter の 4 枚（main・quit・title・walk）が前から NG なので「前と同じ」で比べる。

## 8. 危ないところ

- **shader-dump が screen pass を含まない**（第 4.1 節）。別の @Test を足さずに進めると fragment の統合（6・7）の字の同一が無根拠になる。段 0 を飛ばさない。
- **6・7 の統合**: 8 腕の match に 1 本化する時、AO の body を引く `occlusionAt()`・`blurAt()`・`screenMaskAt(...)` の呼び順を変えない（純粋なので字は同じだが、dump で確かめる）。
- **WebGPU の毎コマの道**: encodeMask は毎コマ。腕が 7 に増えるが match は定数時間で、割り当ては増えない（tuple は今も作っている）。bench は不要。
- **GL と WebGPU の二重の判定**（programOf と sharedKindOf・drawMask と encodeMask）は同じ判定の写し。case を足すと 2 か所を同じに直す要がある。寄せは `plans/code-audit.dup.md` に候補として 1 行（この計画では pub を足さない）。
- **別の worktree の編集**: Render3d 配下（ScenePlan・StaticRows）を直している担当がいれば、型検査が他人の赤で止まる。この計画の 4 ファイルは別の担当と重ねない。
- **今の main に `plans/layer-split*`（render_gl の層割り）の計画がある**。これが ScreenPasses・WebGpuScreenPasses を動かす（Mod 名を変える・ファイルを移す）なら、この計画を先に入れて、後ろがその上で rebase する。

## 9. 人が決めた事

1. 二重の判定は 7 腕へ書き出す（pub に寄せない）。
2. `// catch-all-ok:` の印は 0。
3. shader の字の test を足す（形は 4.1: `makeRuntimeProvider()` 経由の 13 本・別の @Test・`allSources` に入れない）。
4. `plans/layer-split.md` より先にこれを入れる。
