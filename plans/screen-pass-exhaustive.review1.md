# screen-pass-exhaustive レビュー 1（2026-12-07・main 628ac0813）

対象: `plans/screen-pass-exhaustive.md`・`.notes.md`。読むだけ（コードは直していない）。
手本との比べ: `plans/render-item-exhaustive.md`・`.review1.md`・`.review2.md`・`.notes.md`。

## 点: 80 / 100

catch-all 7+1 の場所・腕の中身・案は、`refactor show` で 8 def を全部読んで合っていた。「印 0・全部書き出す」の判断も、
lint（go）の直しが要らない見込みも正しい。減点はほぼ確かめ方の所: 段 0 で足すという shader-dump の 16 本は、
**今の書き方だと既存の test を 2 つ赤にする**（必須 1）。WebGPU の絵を見る口が段 4 に無く、代わりに挙げた
game-starter-3d の reference は AO を使っていない（必須 2）。

### 読んだ所（`bin/fge refactor show --cached`）

| def | 計画の案 | 読んだ結果 |
|---|---|---|
| GlScreenPasses.drawMask・WebGpuScreenPasses.encodeMask | 7 腕に `(a, b)` | 合う。ただ `passesOf(inputs) \|> filter(p#scaled)` の後なので、来るのは AoMask・AoBlurH・AoBlurV だけ（ShowAo は scaled=false・写しの 4 種は passesOf に出ない）。5 腕は届かない |
| GlScreenPasses.programOf・WebGpuScreenPasses.sharedKindOf | 7 腕が自分自身 | 合う。`case other => other` の恒等の腕は、書き出しても意味は同じ（other を本体で他に使っていない）。key は `ToString.toString(shared)` のままで変わらない |
| ScreenPasses.wgslBindingsOf | AO の 4 腕へ | 合う |
| ScreenPasses.fragment（2 つの match） | 1 本の 8 腕へ | 合う。body の match は写しの 4 種では `Nil` を作って捨てているだけ |
| SceneGroup.clearOf | `Color => ground` | 合う（`ScenePassSpec.Color` は引数なし） |

`==`・`!=` で ScreenPassKind・ScenePassSpec を比べる所（match-sites に出ない隠れた「その他」）は render_gl の src・test に無かった。

## 直すべき点（重さ順）

### 必須 1. shader-dump に足す 16 本は、そのまま `allSources` に入れると test が 2 つ赤になる。13 本を別の test で

- `TestShaderDump.testEverySourceIsBuiltAndCounted` は `Assert.assertEq(expected = 2727, List.length(sources))`。足すと数が合わない。
- `testEveryGlslUniformIsInTheHandleTable` は `glsl/` で始まる全部の字の uniform が `Render3d.Uniforms` の表にあることを見る。
  screen pass の `uSsaoEye`・`uSsaoDepth`・`uSsaoTarget` などは表に無い（GlScreenPasses は `getUniformLocation` を名前で直に引く）。入れると赤。
- 16 本ではなく **13 本**: `Render3dShaders.glslSourceOf` は OpaqueCopyMs・DepthFromBuffer・DepthFromBufferMs の GLSL を `None` にしている（WhyNot つき）。
  `ScreenPasses.fragment` を直に GLSL へ書くと、実際には GPU に渡らない字を 3 本比べることになる。
- 直し方の推し: `Render3dShaders.makeRuntimeProvider()`（pub）の `#glsl`・`#wgsl` に `ShaderSourceKey.ScreenPassFragment(k)` を 8 種渡し、
  `Some` の物だけを `screen/glsl/<kind>.frag`・`screen/wgsl/<kind>.wgsl` へ書く**別の @Test**（`testScreenPassSourcesAreBuilt` のような名前・数 13 を 1 アサート）にする。
  GPU に渡る字そのものを比べられ、`allSources` の数と handle の表の test に触らない。`make shader-dump` は同じフォルダを `diff -r` するのでそのまま拾う
  （log の `[shader-dump]` 行が 2 行になるのは害なし）。この test は計画の後も残る（screen pass の字を次に直す人の比べになる）。

### 必須 2. WebGPU の絵と AO on の絵は bench/gl_parity の口で、前後の PNG の一致で見る

- 計画は段 4 に `make gl-parity`（GL と SoftRaster）だけを挙げ、WebGPU の描きを見る口が無い。encodeMask・sharedKindOf・clearOf（SceneGroup は WebGPU の描き手）は WebGPU の毎コマの道。
- `bench/gl_parity` にもう両方の場面がある: `ambientOcclusion3d`・`ambientOcclusionMask3d`（ShowAo）・`ambientOcclusionSkyDepth3d` など AO の 8 場面、
  `opaqueCopy3d`・`opaqueCopyMsaa3d`（OpaqueCopyMs）・`screenReflection3d`・`water3d` など写しの場面。
  `make webgpu-v1-check`（中で gl_parity の `make webgpu`・V1_SCENES に AO 3 場面と写し 7 場面）が WebGPU と GL を pixel-diff する。
- 「OK が出た」では足りない: webgpu は `webgpu-tolerance.tsv` で差を許す（opaqueCopyMsaa3d は 110）。**段 0 で `debug/gl`・`debug/webgpu`・`debug/gl-screen` の PNG の SHA を控え、段 4 で同じ SHA か**を見る。
- game-starter-3d の reference（main・quit・ramp・title・walk）は AO も写しも使っていない（テンプレの JSON に ambientOcclusion が無い）。前後で同じでも根拠にならない。残すなら「コンパイルと配りが通る」の確かめとだけ書く。
  計画の「AO on の 1 枚を `bin/fge render` で」は gl_parity で置き換えられるので消してよい。
- `webgpu-v1-check` は隠した窓を開き GPU を使う。java を回す担当 1 人の中で順に流す、と段の表に書く。

### 必須 3. 画素にも shader-dump にも出ない書き間違いがある。目で見る所を名指しする

- programOf・sharedKindOf で `AoBlurV => AoBlurV` と書き間違えても、AoBlurV の字は AoBlurH と同じ（向きは uniform）なので、dump も画素も変わらない（プログラムが 1 本増えるだけ）。
- drawMask・encodeMask の ShowAo と写しの 4 腕は届かないので、何を書いても画素は変わらない。逆に AoMask・AoBlurH・AoBlurV の 3 腕は gl_parity の AO 場面が拾う。
- 段 1 の確かめに「programOf・sharedKindOf の diff は AoBlurV の 1 腕だけが AoBlurH・ほかは自分自身」を目で見る、と書く。

### 推奨 4. fragment の統合は `p` を外に置いたままにする

`let p = ShaderAst.pixelFromTopLeft(targetRef())` を AO の腕の中へ入れるのは要らない動き（純粋なので害は無いが、差分が増える）。
match の前に置いたまま 8 腕の match 1 本にし、写しの 4 腕は今の `OpaqueCopyPass.*`、AO の 4 腕は非 pub の小さな def（`ssaoEntry(bindings, body)` 等）を呼ぶ形が一番小さい。

### 推奨 5. `expand-wildcard` の dry-run はやめ、8 か所とも手で書く

8 か所・腕は合わせて約 30。Render.Item の時（M2）と同じく変数の腕は書き出されず、6・7 は統合で手になる。道具に任せられるのは 1・2・5 の 3 か所だけで、
dry-run・`--apply` の後の確かめの方が手より長い。段 0・段 1 の dry-run の行を消し、見積もりを 0.3 h ほど縮める。

### 推奨 6. lint の確かめは「足した直後の 8 か所」より「直した後に止まるか」を

- go を読んだ: `catchAllArmRe` は `case _ =>`・`case 変数 =>`（guard つきも）を拾い、`case ScenePassSpec.Color if … =>` のような大文字の腕は拾わない。
  fragmentOf は今 `--catch-all` の site に出ない（数 1）ので、guard で誤って止まることは無い。symlink は `canonicalFile`、test は `isTestPath` で外れる。**go の直しは要らない**に同意。
- ただ段 0 の「足した直後に 8 か所が出る」の dry-run は、fragment の 2 つの match が同じ字下げで並ぶので、site の範囲次第で 9 と出うる（害は無いが読み違えの元）。
  代わりに段 3 で Render.Item の段 6 と同じ試しをする: 2 つの enum それぞれに一時的な `case _` を足す → 止まる → 戻す。
- docs/engine-verify.md は「広げる時」の列から 2 つを消すだけでなく、48 行目と 53 行目の「`Render.Item` の match」を「`enum-catch-all.json` の enums の型の match」に直す（3 つになるので）。

### 推奨 7. 要らない手順を外す

- `make sync-root-src-missing` は新しいファイルを作らないので要らない（作るのは test の 1 def だけで、test の symlink は無い）。
- `make sync-engine-full` は game-starter-3d の reference-check を残す時だけ要る。

### 小さな点

- 第 2.1 節の 1・2 の理由「新しい種類が来たら何をするか決めるべき所」は正しいが、「今の 5 腕は届かない（scaled の 3 種だけが来る）」を 1 行足すと、`(a, b)` を並べる意味が読み手に分かる。
  `bug!` にはしない（毎コマの道・Render.Item の M4 と同じ考え）。
- 第 4 節の「GLSL・WGSL の出力は 1 文字も変わらないはず」は、必須 1 の 13 本で初めて言える。それまでは見込みと書く。
- 見積もり 4 h は、必須 1 の test（0.3 h）と必須 2 の webgpu-v1-check の前後 2 回（窓・GPU・1 回 10 分前後）を足し、推奨 5 で引いて **約 4.5 h**。

## 問い 4 つへの推し

1. **書き出す（計画の推し）に賛成。** pub に寄せると engine の拡張の相談になり、得は小さい（3 行の def 2 本）。
   ただ GL の programOf と WebGPU の sharedKindOf は同じ判定の写しで、case を足すと 2 か所を同じに直す要がある。寄せは `plans/code-audit.dup.md` に候補として 1 行残す。
2. **印 0 に賛成。** 届かない 5 腕（drawMask・encodeMask の ShowAo と写し）も、印の理由を型で言えない（`scaled` は Bool の欄で型ではない）。書き出すのが安く安全。
3. **test を足すのは賛成、ただし形を変える**（必須 1）: `makeRuntimeProvider` 経由で 13 本・別の @Test・`allSources` に入れない。
4. **この計画を先に入れる。** 4 ファイル・約 4.5 h・Mod 名も層の辺も動かさない。`plans/layer-split.md` は GlScreenPasses を gl・WebGpuScreenPasses を webgpu・ScreenPasses を plan に分ける（74〜76 行の表）大きな動きなので、後から rebase する方が衝突が小さい。
