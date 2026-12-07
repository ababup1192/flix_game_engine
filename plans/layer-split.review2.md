# plans/layer-split.md レビュー 2 回目（第 2 版＋スパイク・12-06・読むだけ）

確かめに使った物: 計画 第 2 版・plans/layer-split.spike.md・review1・notes、索引（build/refactor/spans-resolved.{decl,refs}.tsv・12-06 05:19）、
第 2 版の台本（scratchpad/v2/run2.py を流し直した）、Makefile 25〜40・1551〜1565 行、go/internal/testselect/env.go、plans/cell-lod-engine.md（読むだけ）。
make・flix・java は流していない（lock も取っていない）。

## 点数: 76 / 100

良い所:
- **M1 の数を流し直すと一致した**（run2.py で 9 組・166 参照。Render3d 根の 85 シンボル・692 参照も索引から同じ数が出た）。辺の表に解き方の行が付いている。
- 「役」と「package」を別に決める形にして、人の軸は役で答え、package は固定費と比べて決める、という筋が通った。
- 置き場の決め（5 節）が人の意図（消す・消さないでなく置き場を決め直す）に沿う形になった。c1 / c2 の分けは正しい。

80 点に届かない理由: スパイクが見つけた Flix の制約（同じ名前の mod は 2 ファイルに書けない）が計画の「Flix の事実」と段 3 に反映されていない。
もう 1 つは、**役と今の 4 package の重なり**を確かめていないので、段 2 の直しの 1 つが型検査で通らず、devtools の依存が実現できない。

---

## M1〜M8 の判定

| # | 判定 | 一言 |
|---|---|---|
| M1 DAG の機械検査 | **直った** | 9 組 166 を流し直して一致。ただし数えた DAG は renderer を 4 つに割った 18 役の物（区画の境の違反を含む）で、test は数に入っていない。そう 1 行書く |
| M2 scene⇄shading | **直った** | SpecKey は `pub mod ShaderGen.Internal.SpecKey`（子の mod・ファイルごと動かせる）。TexData は record の alias なので alias で旧名が通る。Mip の書き方だけ迷いが残る（4.1 の 2 は「shading に置いたまま」→「振り直し: scene」と 2 案が並ぶ。1 節の表は Mip を scene に入れ、3.2 の 166 は Mip を shading として数えている）。1 案に絞る |
| M3 backend の向き・根 | **半分** | 向きと段の順は直った。しかし段 3 の「根の型を `Render3d/Types.flix` へ」は名前が変わる（N2）。そもそも段 3 はどの案でも package の境にならない（N2） |
| M4 固定費 | **直った（数に小さなずれ）** | 表はある。ずれ: 6.1 の役ごとの閉包の framework 6.0k は 1 節の依存（base・scene・platform）だと 22.7k。この依存で数え直すと A' は約 539k（表は 517k）。結論は変わらない。C' の書き方は S2 |
| M5 test の振り | **半分** | 393 本の振りは入った。抜け: 別 package の test が使う「テストの道具」の置き場（N5） |
| M6 置き場の決め | **直った** | c1/c2 の分け・engine_web・外のゲーム・段 7a〜7d。c1 の 852 のうち別 package の test が使う物の行き先だけ N5 |
| M7 問いごとに 1 役 | **直った** | 表・性能の重なりの決め・「層」の言葉の断りがある |
| M8 相談の一覧 | **半分** | 1 か所に並んだ。ただし各行に「選択肢とおすすめ」が無く、案の選び・devtools の割り・段 3 の要否・区画 LOD との順番が載っていない（S6） |

---

## 推す案: **B**（package は今の 4 のまま・manifest＋lint。package は効きが数で出た所だけ後から）

1. **人の軸は B で全部足りる**。スパイク 3 節のとおり「性能はここ・表現はここ」の答えは役の名前 1 語で、フォルダか package かで変わらない。
2. **今の 4 package はもう C' の境とほぼ同じ**。索引で数えると、renderer の 135 ファイルは全部 render_gl に、backend_cpu の 33 ファイルは全部 engine_tools にある（render_gl ＝ renderer＋ShaderAst 4 本）。
   C' と今の差は「devtools を別 package にする」と「engine と engine_world を 1 つにする（engine 単独の 28.7k の check を失う）」だけ。C' の段 4a は実質 render_gl の改名。
3. **A' は固定費だけが増える**: `make test` の CPU が今の 2.6 倍（約 +450 CPU 秒・1 本 4 GB 級の JVM）。スパイクの 5 題で B より良かったのは「逆向きがコンパイルで止まる」だけで、それは索引を読む lint（N4）で代わる。
   しかも A・C' の逆向きは「直した役自身の check」でしか落ちない（スパイク 2 節の 6）。

6.4 の空欄はこの 3 点で埋める。package を足す候補は devtools だけ（測りの「affected が選んだ package 数」で効きが出た時）。

---

## 新しい必須（N1〜N6）

### N1. 「Flix の事実」の 1 行目が事実と違う（スパイクの制約が反映されていない）

29 行「1 つの mod を複数ファイルで開くのは今も使える（Render3d の 71 ファイル）」は誤り。
- 索引で `Mod.名前` の Mod 部分と宣言ファイルを突き合わせると、`Render3d` の名前で宣言を持つファイルは `src/render_gl/Render3d.flix` 1 本だけ。ほかの 70 本は `mod Render3d.ShaderSourceKey {` のような**子の mod**（2 ファイルに出るのは `Render3d.ShaderSourceKey` だけで、これは根の enum の名前空間と子の mod の重なり）。
- スパイク 2 節の 1: 同じ `mod X {` を 2 ファイルに書くと `Duplicate module`。
直し方: 「動かせる単位は**ファイル（＝子の mod 1 つ）**。def や型をファイルの間で動かすと名前が変わる」と書き直し、31 行の「mod の境 ≦ 役の境」の根拠もこれにする。11 節の「Mod 名は変わらない」は「ファイルごと動かす時だけ」と条件を付ける。

### N2. 段 3（根の割り）は名前を変える。しかもどの案でも package の境にならない

- ① 「根の型を `Render3d/Types.flix` へ」は N1 により `Render3d.State` → `Render3d.Types.State` になる。外のファイルが引く 85 シンボルの内訳（索引）:
  record の alias 23（360 参照）・enum 5 と case 23（211 参照）・def 34（121 参照）・ほかに render_gl/test から 180 参照。
  record の alias は元の場所に `type alias State = Render3d.Types.State` を残せば旧名が通るが、**enum と case は alias で運べない**（211 参照は書き換え）。`Render3d.State` 自体も `GlStatic.StaticCache`・`GlScreenPasses.Data`・`RenderTargetGl.Entry` を欄に持つので、② の欄分けをしないと plan → gl は消えない。
- 4.2 の最後に「package に割る場合だけ必須」とあるが、**C' も A' も renderer は 1 package**。plan → gl の 134 はどの案でも区画の中の話で、型検査は今のまま通る。
直し方: 段 3 を C'・A' の合計から外し（C' は約 20〜28 h、A' は約 39〜56 h になる）、「区画 gl の答えを正確にしたい時だけやる後回しの段」にする。やる時は enum の書き換え数と alias の残し方を段の中に書く。人へは「後回しでよいか」を相談に載せる。

### N3. 役が package をまたいでいる。段 2 の直し 1 つが型検査で通らない

v2 の振りを今の package に重ねると、6 つの役が 2〜3 package にまたがる（索引のファイルのパスで数えた）:

| 役 | 主な package | はみ出し |
|---|---|---|
| base | engine 28 | engine_world 1 |
| scene | engine 86 | engine_world `Hit` |
| platform | engine 13 | engine_world `ProcessEnv`・engine_tools `AtomicFile`・`ToolsProcessEnv` |
| shading | engine 27 | render_gl `ShaderAst` 4 本（引く先は自分と標準だけ・使うのは render_gl だけ） |
| audio | engine_world 6 | engine 1 |
| devtools | engine_tools 11 | engine_world 5（PropertyTest・AllocMeter・GameLogger・Scene3dCheck・RenderManifest） |

起きること:
- 3.2 の 9「ShaderLibrary → LwjglEnv を platform の ProcessEnv へ」は、**ProcessEnv が engine_world にある**ので render_gl から見えない（render_gl の木は engine＋render_gl だけ・Makefile 1557 行）。ProcessEnv を engine へ動かす事を段 2 に入れないと通らない。
- devtools の依存「app・backend_cpu」は、両方が見える package が engine_full しか無い（engine_world と engine_tools は兄弟）。manifest が許しても型検査が通らない。
- 1 節の前提「役の境 ≦ package の境」が今は成り立っていない。
直し方: manifest に役ごとの package の列を足し、lint は「役の向き」と「package の閉包」の両方を見る（後者はコンパイラも止めるが、manifest の答えと食い違わないため）。
段 2 に「はみ出しを主な package へ寄せる」行を足す（ProcessEnv・ToolsProcessEnv・AtomicFile・Hit・ShaderAst・base の 1 本を engine へ。どれも引く先は engine の中か標準だけ）。
devtools は package ごとに 2 つ（ゲームの中で動く物 / 描き出しの道具）に割るか、engine_world の 5 本を app・framework へ寄せるかを決める（相談）。

### N4. B の lint の作り方を書く（`use` の穴と新しいファイルの登録）

計画は「辺の検査の台本を bin/ へ」「`layers check`」とあるが、何を読んで止めるかが無い。スパイクの lint（`Mod.` の字だけを見る 40 行）の 2 つの穴が残る。
- **`use` の穴**: 索引の参照は `use` と別名を解いた後の名前（refs.tsv の 5 列目）なので、**索引を読む形にすれば塞がる**。そう明記し、スパイクの字の lint は採らないと書く。
  索引が古い時は view-perf と同じくコミット時に作り直す（docs/performance.md：温まっていれば 1 秒・作り直しは数秒〜20 秒）。型が通らず索引を作れない差分は飛ばして知らせる（その間はコンパイラだけが守る）事も書く。
- **新しいファイルの登録**: `layer-assign.tsv` をファイルの列挙にすると、新しいファイルのたびに 1 手増え、区画 LOD（`LodGroup.flix`）のような並行の作業とぶつかる。
  **パスの前方一致の規則（フォルダ → 役）＋例外の表**にし、どの規則にも当たらないファイルは「引く先の一番上の役」を候補に出して止める。段 0 の門「src と test を 1 度ずつ覆う」は規則で満たす。

### N5. 別 package の test が使う「テストの道具」の置き場が無い

索引で数えると、src の pub def のうち test からしか呼ばれない物が 836、そのうち **82 は別 package の test が使う**（engine の src を render_gl・engine_tools・engine_world の test が使う物が大半）。
今の `.layers/<pkg>/test` は自分の test だけを張る（Makefile 1557 行）ので、これらを engine/test へ移すと他の package の test から見えない。engine/test ごと張ると engine の @Test が全部の package で重ねて走る。
直し方: 5 節 c1 と 5.2 に「別 package の test が使う道具は `engine/testkit/`（package にしない）に置き、sync-layers が各作業場の test の木へ張る」を書き、Makefile の 1 行の変更を段 7 か段 0 に入れる（スパイクの題 4 と同じ形）。

### N6. 区画 LOD の計画との順番が layer-split 側に無く、cell-lod 側は第 1 版の段を見ている

- layer-split 第 2 版には区画 LOD の節が無い。plans/cell-lod-engine.md 7.2 は第 1 版の段（「段 2 はフォルダだけ」「段 4 は engine → math/scene/shading/platform の package 分割」「全 544 ファイル」）を前提にしている。
- ぶつかる所: (1) 新しいファイル `LodGroup.flix`・`TestLodGroup.flix` の登録（N4 の規則なら engine/src/scene3d → scene で自動）。(2) cell-lod の P が触る render_gl（WebGpuStatic・StaticRows・Preload）と、段 2 の GpuTimer・ShaderLibrary、段 3 の根の割り。
直し方: 10 節か 7 節に 3 行足す。「案 B は scene3d のファイルを動かさないので、区画 LOD の L1〜L3 は段 0 の前でも後でも入れてよい。P は段 2 と同時に走らせない（同じ render_gl）。段 3 は後回し」。cell-lod 7.2 の段の名前は次に cell-lod を直す時に第 2 版へ合わせる（このレビューでは触らない）。

---

## 任意の改善

- **S1 人の軸の測りの読み**: 「1 役に収まる割合」は粗いほど上がる（4 package が 38/50 で一番高い）。7 節の「細かく割るほど人の軸に反する」はこの偏りを読んでいない。
  当てた単位の大きさ（行数）を列に足す（例: 4 package は 1 単位あたり約 5 万行、14 役は数千〜3 万行）か、2 節の問いから当て先を予想して「変えた行の 8 割が予想の役に入った割合」で測る。renderer を 1 つにまとめる結論は変わらない見込み。
  ついでに 0 節の「まとめない 18 役」と 7 節の「17 役（第 1 版）」は同じ数字（台本 commits.py の 'v2 の 18 役'）なので 18 役に揃える。
- **S2 C' の書き方**: 12 節の C' を「今の 4 package ＋ devtools を package に」と書き直し、4a の見積もりを「render_gl の改名（任意）」に下げる。
- **S3 B の testselect**: 今の testselect は package 単位（env.go の `EngineSrcDirs`）。B は package が変わらないので、役から引く形にしても選ばれる test は変わらない。段 1 から外すか、package の中の test を役で絞って流す手段を書く（無ければ外して 1〜2 h 浮く）。
- **S4 数の書き方**: 0 節の「辺は 16,573 件」は役をまたぐ参照の数（同じ役の中は数えていない）。そう書く。
- **S5 SpecKey の名前**: scene に置くのに `ShaderGen.Internal.SpecKey` の名前のままだと、`search --layer shading` の答えと名前が食い違う。Internal で外のゲームに出ない（呼び手は ShaderGen 5・MaterialIntern 1・test 83）ので、`ShaderDoc.Internal.SpecKey` へ改名する案を段 2 に並べる。
- **S6 9 節の書き方**: 各行に「選択肢・おすすめ」を足し、行を足す: 0 案の選び（B）・devtools の割り（N3）・段 3 の要否（N2）・区画 LOD との順番（N6）・はみ出しの engine への寄せ（N3）・人の「ベンチ用のレイヤー」への答え（新しい package でなく bench/common）。
- **S7** ProcessEnv（engine_world）と ToolsProcessEnv（engine_tools）は同じ役の 2 本。N3 で engine へ寄せる時に 1 つにできるかを見る。

## 見積もり

- B 13〜18 h は妥当。N3 のはみ出しの寄せ（+1 h）・N5 の testkit（+0.5 h）が増え、S3 で testselect を外せば −1〜2 h。差し引きほぼ同じ。
- C' 24〜34 h・A' 43〜62 h は段 3（4〜6 h）を含むので、N2 のとおり外すと C' 約 20〜28 h・A' 約 39〜56 h。C' の 4a は S2 のとおりさらに下がる。

## 人が決める事（次の版の 9 節に並べる物）

1. 案 B を採る（おすすめ。package は devtools だけ後で測って決める）。
2. 役 14 ＋ 組み立て 1 の名前と数（renderer を 1 役・区画 4）。
3. devtools を package ごとに 2 つに割るか、engine_world の 5 本を app・framework へ寄せるか。
4. はみ出し 9 本を engine へ寄せる（ProcessEnv・ToolsProcessEnv・AtomicFile・Hit・ShaderAst 4 本・base の 1 本）。audio の engine にある 1 本はどちらへ寄せるか。
5. 段 3（根の割り・enum 211 参照の書き換え）を後回しにするか。
6. 9 節の 1〜6（SpecKey・TexData・Mip を scene へ・colorOf ほか 1 def ずつ・Annotate／ProcessEnv／Suggest／PaletteExport・Resources ほかを app へ・当たりの形を scene へ）。
7. 公開 API を減らす: 消す 257・ゲーム側へ 81・残す審査 127。
8. 「ベンチ用のレイヤー」は新しい package でなく bench/common で良いか。
9. 区画 LOD との順番（おすすめ: LOD の L1〜L3 は先に入れてよい・P は段 2 と重ねない）。

## 進め方

N1〜N6 を直した第 3 版で 80 点を超える見込み。6.4 を B で埋め、段 0〜2 から始めてよい形になる（段 0・1 は戻せる）。
