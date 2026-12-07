# plans/layer-split.md レビュー 1 回目（12-06・読むだけ）

確かめに使った物: 計画・notes・棚卸し、Makefile（25〜56・120〜260・1187〜1240・1529〜1565 行）、`.layers/engine_world/`、
docs/flix-conventions.md 193〜221 行、docs/performance.md §14、go/internal/testselect/env.go、go/exportweb_fullweb.go、go/internal/apidiff/apidiff.go、
bin/check-external.sh、engine_tools/flix.toml、refactor の索引 `build/refactor/spans-resolved.tsv`（12-06 05:19。awk で辺を数えた。.flix は grep していない）。
make・flix・java は流していない。

## 点数: 62 / 100

良い所:
- 「段 1 だけで止めても得がある」形（案 B の核を先に置く）と、「Mod 名は変わらない」の根拠（Makefile の束ね方）は正しい。
- 棚卸しの数字が付いていて、置き場の決めを「消す・消さない」の 2 択にせず a〜d に分けている。人の軸に沿っている。
- 段ごとに門と画素の確かめを並べている。

80 点に届かない理由は、**DAG と振りを機械で確かめずに層の数（16）を決めている**こと。索引から辺を数えると、計画の DAG に逆らう参照が
計画にある 3 つ（scene3d⇄shader・App⇄Flow・App⇄開発道具）のほかに 10 組以上ある。もう 1 つは **package 1 つ毎の固定費を数で出していない**こと。

---

## 必須の指摘（8 つ）

### M1. DAG を機械で確かめてから層を決める（段 0 に辺の検査を入れる）

計画の 4 節（205〜214 行）は「循環は 3 つ」として進めている。索引の def-use・type-use・case-construct を、計画の 3.2 の規則（156〜158 行）で層に振って数えると、
engine_world の中だけでも次の逆向きが出る（数は参照の数）:

| 向き（計画の DAG では逆） | 中身 |
|---|---|
| framework → app 15 | `Resources`→`App` 11・`InputMap`→`App` 3・`Loop`→`App` 1 |
| framework → drawing 8 | `Bezier`→`Render` 5・`RawDraw` 1・`Resources`→`Render` 2 |
| story → app 9 | `Tape`→`Flow` 9 |
| drawing → ui 5 | `TerrainDoc`・`LightDoc`→`UiDoc` 各 2・`FxDoc`→`UiDoc` 1（計画は ui を drawing の上に置く） |
| drawing → app 2・audio → app 1 | `SortingLayer`→`App`・`AudioMixdown`→`App` |
| drawing → physics 1 | `Shadow`→`Hit` |
| app → devtools 92 | M4 の devtools の行を見る |

render_gl の中にもある（M3）。どれも 1 件ずつなら直せるが、**「層の数・どれを同じ層に置くか」の決めそのものを変える量**。
直し方: 段 0 の `layer-assign.tsv` を作った時点で、辺を全部数える台本（索引 → ファイル → 層 → 向き）を流し、違反の表を計画に貼ってから層を決め直す。
今の 3.3 の「人が決める 11 項目」は、この表が無いと答えられない（例: 6 の story の独立は `Tape→Flow` 9 で崩れる）。

### M2. scene3d⇄shader の解き方（4 def を同じ mod 名で shading に置く）は成り立たない

計画 102・208 行は「Scene3d・Decal3d の 4 件はその def だけ shading のファイルへ移す」とする。索引で呼び手を引くと:

- `Scene3d.Internal.MaterialBuild.withShaderKeys` を呼ぶのは **`Scene3d.material`**（公開の入口）と MaterialBuild の 5 def（`withEmission`・`withMetallicRoughnessOf` ほか）。
  `withShaderHash` は `withSpecName` から、`StaticBatch.isSameMaterialTree` は `planFromKeysWith` から、`Decal3d.Internal.Merge.isSameTree` は `withCheckedKeys` から呼ばれる。
  4 def を shading に移すと、呼び手（`Scene3d.material` と材質の組み立て全部）が scene の単独の check で解けなくなり、連れて動かすと Scene3d の芯が shading へ行く。
- Flix の言語としては、束ねた木の中で 1 つの mod を複数ファイルで開くのは今も使えている（Render3d の 71 ファイル）。しかし各層の作業場（`.layers/<層>`・閉包だけを束ねる）では、
  **下の層のファイルから上の層に置いた同名 mod の def は見えない**。計画はこの点を確かめずに前提にしている。
- 呼ばれている `ShaderGen.hashMaterial`・`eqMaterial` の中身は `ShaderGen.Internal.SpecKey`（481 行）で、外への依存は `ShaderDoc` 52・`Color` 5・`Vec2` 3 と標準ライブラリだけ。
  **SpecKey（材質の木の同一性とハッシュ）を scene の ShaderDoc の隣へ下ろす**方が、4 def を上げるより素直で、mod を 2 つの層に割らずに済む。
- `Mip` を shading へ移す案（208 行）は、`Texture3d`（scene）が `Mip` を 3 回引くので scene → shading の新しい逆向きを作る。`Mip` が引くのは `ShaderEval.TexData`（型 1 つ・5 参照）なので、**型の方を scene か math へ下ろす**。
- `ShaderGen.Wgsl.copyBinding` → `Scene3d.maxMaterialTextures` は scene へ下向きなので、引数へ直す必要は無い（計画は「引数で受ける形へ」としている）。

直し方: 4 節の表の該当行を「SpecKey と TexData を下ろす」に書き換え、同名 mod を層に割る規則（90〜91 行）は「同じ層の中でだけ」に絞る。

### M3. backend の向きが事実と逆。3a を単独で切ると package の循環になる

- `LwjglLayer`（計画は backend_gl）は `LwjglLayer.Internal.WebGpuWindowLayer`（39）・`RenderPaint.Internal.WebGpuPaint`（24）・`Render3d.WebGpuRenderer` を引く。
  docs/flix-conventions.md 200 行のとおり、PC の既定の描き手は WebGPU で GL は代わり。つまり**デスクトップの入口は 2 つの backend の上**にある。
- `engine_web` は `GlContext` 14・`GlConst` 18・`WebGl2` 2・`RenderFrame` 3 を引く（WebGL2 の代わりの道）。213 行の「engine_web は GL を引かない形が事実に近い」は逆。
- `Render3d.flix`（根のファイル）が `Render3d.GlRows` 24・`GlStatic` 17・`GlScreenPasses` 6・`RenderTargetGl` 9 などを直に引き、`ScenePlan` は `Render3d`（根）を 62 回引く。
  根を backend_gl に置けば render_core → backend_gl、render_core に置けば render_core → backend_gl。**根のファイルを先に割る段**が要る。
- `Render3dShaders`（計画は shading）は `Render3d.ProgramKey` 27・`Uniforms` 6・`ShaderLibrary` 4・`ScreenPasses` 4 を引く。shading は render_core の下なので置けない。
- 段 3a（render_gl → backend_webgpu）を先に切ると、backend_webgpu は残りの render_gl（ScenePlan・RenderList）を引き、残りの render_gl（LwjglLayer）は backend_webgpu を引く＝循環。

直し方: 3.3 の 5（`backend_desktop`）は「分けた方が良い」ではなく**分けないと DAG にならない**項目として、desktop と web の入口を両 backend の上に置く。
段の順は「根のファイルを割る → render_core → 両 backend → 入口」に入れ替える。

### M4. package 1 つ毎の固定費を数で出し、比べの表に入れる

- Makefile 36〜38 行の WhyNot のとおり、Flix 0.78 から fpkg を依存にできない（`use flix_engine_core::X` でしか届かない）ので、層は**閉包のソースを毎回組み直す**作りしか取れない。
  今の `make test` の型検査の量は engine 28.7k＋(engine＋render_gl) 63.9k＋(engine＋engine_world) 67.6k＋(engine＋engine_tools) 38.2k ≒ **19.8 万行**。
  計画の 16 層で閉包を足すと、粗い見積もり（3.2 の振りの行数で）で **60〜70 万行**（math は 16 回、scene は 15 回組まれる）。テストのファイル分は別。
  JOBS=8 では JVM 8 本が同時に大きな閉包を持つので、「重い処理は同時に 1 人」の決まり（RAM で Mac が落ちる）にも当たる。
- `build/` は閉包ごとに育つ（engine_world で 2.1GB の前例・Makefile 129 行）。16 本だとディスクも閉包の比で増える。
- 7 節（265〜272 行）は「直す層の check が速いか」だけを見ていて、**`make test` の総秒・ピーク RAM・build/ の容量**が無い。
- devtools は閉包が「app と下全部＋backend_cpu」になり、今の engine_tools（engine＋tools 38k）より重くなる（約 8 万行）。下がる層だけでなく上がる層も書く。

直し方: 10 節の比べに「型検査の総量・RAM・ディスク・Makefile/go の書き換えの数」を足す。そのうえで**案 C'（package の境は今 flix-conventions.md 201 行に既にある `RenderList`/backend の境目だけ。
ほかは B のフォルダ＋manifest＋lint）**を比べに入れる。「性能はここ・表現はここ」の問いは manifest と lint で答えられるので、package にする理由は check・test の範囲だけ。
その効きは M1 の検査と 7 節の測りで数を見てから決める、が公平。

### M5. 振りの表が src の 544 ファイルだけ。test の 393 ファイル（62,633 行）と資料が抜けている

- 段 0 の門（240 行）は「表が全 544 ファイルを覆う」。test は棚卸し 1 節の 393 ファイル・62,633 行。test は複数の mod を引く（例: `Scene3d.material` を engine・engine_tools・render_gl・engine_world の 4 層の test が使う）ので、
  各 test が「どの層の閉包で通るか」を決めないと、層ごとの `make test-<層>` が組めない。
- test の資料の道: `.layers/<層>/test/{assets,gen}`、engine_tools の test が読む `../templates`、engine_world の test が読む `../docs`（Makefile 1548〜1549 行）、`engine_world/test/RenderStub.flix` のような test の共有部品。
- 直し方: 表に test の行を入れ、test → 層の決め方（引く物の一番上の層）を 1 行で書く。共有部品の置き場（今の testkit の話と同じ所）も決める。

### M6. 置き場の決め（a〜d）の分類と数え方を作り直す

- **test_helper 979 は 2 つの物が混ざっている**: ① テストのための作り手・比べる道具（testkit へ行く物）と ② ゲーム向けの公開 API で、まだ engine の中から呼ばれずテストだけが確かめている物（例: Timeline の test だけ 40・Vec2 の演算）。
  ② を testkit へ移すと、テストは本番に無い関数を確かめる形になり、ゲームは API を失う。分け方の例: docs/api-digest.md・docs/modules/*.md に載っているかで ② と見る。
- testkit を「層ごとの package」にすると、test → testkit → 本番の src という向きになる。今の作り（test は層の閉包の中で組まれる）なら testkit は test/ の中のファイルで足り、新しい package は要らない。
  新しい package（testkit・benchkit）は「必要性と既存で済まないか」を示す決まりに当たるので、その 1 行を書く。
- 数え方の抜け: ① **engine_web**（索引外・engine へ 221・render_gl へ 93 の参照）が dead の判定に入っていない。② **外のゲーム**は「数えていない」（5 行・181 行）とあるが、
  bin/check-external.sh の既定の顔ぶれ（`~/Desktop/flix_ge_studio/server`・`~/Desktop/internet_dungeon`）は手元にあり、同じ字の数え方をすぐ当てられる。③ 字の出現は、テンプレの自前の同名 mod（例: テンプレの `Layout`）を拾い、`use X.{a => b}` の別名を落とす。
- 13 行・249 行が前提にする別計画 **plans/unused-pub-removal.md は存在しない**（plans/ に無い）。段 7 の「残った物だけ動かす」は、何と突き合わせるかが決まっていない。

直し方: 1 節の表に ①② の分けの列と engine_web・外のゲームの数を足す。別計画が無いなら、段 7 の前提を「この計画の 1 節の表」に替える。

### M7. 「表現はここ」を問いごとに 1 層へ。性能の重なりも解く。「層」の言葉を物差しと分ける

- 2 節 80 行「光・材質・ポスト・水の見た目の式を強化 → shading＋scene＋drawing」は、人の軸（表現ならここ、が一意）に反する。
  問いが 3 つ混ざっているので、行を割る: 「新しい種類の物を描けるようにする（欄・図形の宣言）＝scene」「見た目の式を強くする＝shading」「作家が呼ぶ口を足す＝drawing」。
  水は Water3d（drawing）と水の式（shading）の 2 層に分かれるので、例として 1 行書く。
- 性能の重なり: 「draw call の数」は drawing（29 行）と render_core（33・72 行）の両方にある。「GPU が重い」は shader の長さ（shading）だけでなく、パスの数・影の地図の数（render_core の `ScenePlan.ShadowCasters`）・ポストの段の数（drawing の PostStack）でも起きる。
  どちらを開くかの決め（「数を減らす＝render_core・1 つを軽くする＝shading」など）を 1 行で書く。
- docs/flix-conventions.md 193〜218 行の「層を置く物差し（実装が 2 つある所にだけ）」と、人の記憶の「層は実装が 2 つある所だけ」に対し、計画の 16 は抽象の層ではなく package の分け。
  同じ「層」の語を使うと、物差しに反して見える／物差しが package に効くのか分からない。計画の頭に「この計画の層は package（または区画）。抽象の境目は増やさない」と書き、物差しとの関係を明記する。

### M8. 事前相談が要る所を 1 か所に並べる

計画は App の開発の口（172・211・288 行）だけを相談の対象にしている。ほかにも engine の API・置き場を変える所がある:
- SpecKey・TexData を下ろす（M2）、`ShaderGen` の pub の居場所の変更。
- devtools の振り: `Annotate` は App の `Halt` 41・`Runner` 6・`Paint` 6・`RemoteDebug` 6 が引き、`ProcessEnv` は App 9・Flow 5、`Suggest` は Flow 6・App 2・Yarn 2、`PaletteExport` は `DocSpec` 1 が引く（計 92＋）。
  devtools を app の上に置く限り、この 4 つは devtools に置けない（framework か platform へ）。どこへ置くかは engine の形を変える判断。
- (a) ゲーム側へ移す 122・(d) 消す 286 は engine の公開 API を減らす（移行メモ・api-diff・外のゲーム）。
- 新しい package（testkit・benchkit・backend_desktop）。
直し方: 9 節の後ろに「相談の一覧」を置き、段ごとに「この段は相談済みが前提」と書く。

---

## 任意の改善

1. **人の軸を直接測る**: 段 0 の `layer-assign.tsv` ができたら、直近の性能・表現のコミット 30〜50 本を当てはめ、「1 つの層で収まった割合」を出す。
   物理の移動なしで「性能ならここ・表現ならここ」が当たるかを数で見られ、16 か 12 か（3.3 の 9）の決めの材料になる。
2. **書き換えの数え直し**: 5 節の「変わるのは内側」は Makefile・lint・testselect・docs だけを挙げるが、go にも層の名前を持つ所が多い
   （`go/exportweb_fullweb.go` 43 行の `fullWebSourceDirs`、`go/internal/apidiff`（`flixdecl.Packages` は render_gl を「ゲームが直接呼ばない層」として外す＝分けた後の境が変わる）、apidigest・doclookup・yarn・flow・f32・wasmsize。テスト込みで 54 本）。
   bin/ の 20 本・docs/*.md の 24 本も。stage-engine.json は 225 行で「パッケージ名を持たない」とあるが、`render_gl/lib/external` の道を持つ（277 行）。`GL_JAR` は `render_gl/java` から組む。Makefile 1222 行の ExprStage の rm は `engine/shader/...` の道に依る。
3. **toml の 3 種**（259 行）: engine_tools は `lwjgl`・`lwjgl-stb` と natives を持つ（engine_tools/flix.toml 16〜27 行）。backend_cpu・devtools 用に 4 種目が要るか、デスクトップの toml に寄せるかを書く。
   `[package]` の名前を 16 本で共有して困らないかも段 0 で確かめる。
4. **見積もり**: 各段の時間（1〜4 h）は移動だけなら近いが、M1 の違反の解消・M3 の根の割り・M5 の test の振り・2 の go の道具が入っていない。
   案 A は 30〜45 h 見当。段 0 の検査の後に出し直す、と書く。案 B の 6〜8 h は妥当。
5. **7 節の比べ方**: 「前」に今の 4 package の `make test` の総秒・ピーク RAM・build/ の容量と、根の `make check` の秒を足す（根は変わらない見込みだが、見ておけば退行が分かる）。
   affected の 5 種は、今の testselect が層の閉包を知らない（パッケージ単位）ので、段 1 で testselect を layers.json から引く形にする作業も段に入れる。
6. **段 2 の門**: `make lint ONLY=layers` の凍結リストの件数が減った事（段 2 の目的）を門に入れる。
7. **小さすぎる層の線**: story 約 3.5k 行（176 行）・audio・physics は小さい。層 1 つの下限（行数か「性能・表現の問いを独りで持つか」）を決めておくと、3.3 の 6・7・9 が同じ物差しで決まる。
8. **devtools の 2 つの顔**: engine_world の開発道具（ゲームの中で動く: Annotate・HitchDetector）と engine_tools の道具（描き出し・比べ: DrawHash・RenderCache）は、使う時も依存も違う。1 層にまとめる理由を書くか分ける。

## 進め方の提案

段 0（振りの表に test も入れる＋辺の全部の検査＋過去コミットの当てはめ）→ 段 1（manifest・lint・検索）まで進め、その数を見て
「package の境は render_core/backend だけ（C'）」か「A を 1 役ずつ」かを決め直す。段 0・1 は今の計画のままでも得があり、戻せる。
