# plans/layer-split.md レビュー 3 回目（第 3 版・最終回・12-06・読むだけ）

確かめに使った物: 計画 第 3 版・review2・spike・notes、索引（build/refactor/spans-resolved.{decl,refs}.tsv と spans-{resolved,typed}.tsv・12-06 05:19）、
第 2 版の台本（scratchpad/v2/run2.py を import して数え直し。今回の台本は scratchpad/r3/{a,b,c}.py）、bin/lint-rules/max-lines.json、docs/performance.md の view-perf の節、
plans/cell-lod-engine.md 第 3.1 版（読むだけ）。make・flix・java は流していない（lock も取っていない）。

## 点数: 84 / 100（GO。ただし下の「段 0 の前に直す 5 行」を入れてから）

良い所:
- N1〜N6 はどれも計画の本文に入った。特に「動かせる単位はファイル」を前提に、段 3 を合計から外し、名前が変わる所を 11 節に並べた筋が通った。
- 役 × package の表（1.1）で、はみ出し 9 本を寄せる順（ProcessEnv を先に）まで書いた。段 2 が型検査で通らない穴は塞がった。
- 13 節の「型 → lint → docs」の順と、凍結リストで新しい違反だけ止める形は人の問い（linter 強化？）への答えになっている。

80 点を超えた理由と、満点に届かない理由: 計画の骨はもう動かない。残る穴は **lint の細部 3 つ（effect の辺が索引に無い・L3 の物差し・engine_world の登録）** と、
**5.1 の「82 の pub def を testkit へ」が N1（def を動かすと名前が変わる）と食い違う**事。どれも 1〜3 行の直しで、段 0 の中で決められる。

---

## N1〜N6 の判定

| # | 判定 | 一言 |
|---|---|---|
| N1 Flix の事実 | **直った** | 「1 mod 1 ファイル・動かせる単位はファイル・alias は record だけ」。11 節の条件付けもある |
| N2 段 3 | **直った** | 合計から外し後回し。record alias 23 / enum 5・case 23（211 参照）/ def 34 の内訳と 9 節 #5・#8 |
| N3 役 × package | **直った（訂正 2 つ）** | 表・寄せる順・devtools の a/b/c はある。訂正: AudioStreamPlayer の理由が違う（下の確かめ 4）。devtools 5 本の振り先は索引で決まる（確かめ 3） |
| N4 lint の作り方 | **ほぼ直った（穴 3 つ）** | 索引を読む・規則＋例外表は入った。穴: effect の宣言と使う所が索引に無い（L1 が見落とす）・L3 の Java import の物差しが合わない・engine_world は接頭辞の規則が実質「名前の表」になる（確かめ 1・5） |
| N5 testkit | **直った（1 行食い違う）** | `engine/testkit/` と sync-layers の 1 行は良い。ただし「src から出す 82 の pub def」は def の移動＝名前が変わる（N1）。下の穴 4 |
| N6 区画 LOD | **直った（古い 1 行）** | 14 節の順番は cell-lod 3.1 と食い違わない。14 節の「cell-lod 7.2 は第 1 版の段を前提」は古い（3.1 は条件で書き直し済み）。下の穴 5 |

---

## 第 3 版が「未確認」と残した 5 つの確かめ

1. **L3 で effect の有無を索引の宣言の欄から取れるか → 取れない。**
   decl.tsv の 9 列目にあるのは `pub`・`ann=`・`arity=`・`fields=`・`ext=`（宣言の行の範囲）・`inst`・`syn` だけ。spans-typed.tsv の `param` に `type=` はあるが、戻りの effect は無い。
   さらに **effect の宣言（`eff X`）そのものが索引の宣言に無い**（decl の種類は def・enum・case・alias の 4 つだけ）。engine の src に `eff` は 17 本（Platform 9・GameEngine・RenderTarget・LoadProgress・WebGpuDevice・Loop・GameLogger・Emit・Sfx）。
   → L3 は `ext=` の行の範囲を使って「宣言の頭から `=` までの字」に `\ IO` があるかを見る形で組める（字の検査だが範囲は索引が決める）。
   → **Java import は物差しにならない**: 今の振りで純粋とした役に Java import を持つファイルが 25 本ある（base 8・scene 7・shading 6・physics 4。Num・Vec2・ContentHash・SpecKey・物理の Solver など、数学と配列のための import）。`\ IO` を持つファイルは 10 本（base 2・scene 8）。L3 (a) は `\ IO` だけにする。
2. **TexData の alias で旧名が通るか → 通る見込みが高い（根拠つき）。**
   `ShaderEval.TexData` は索引で `alias-decl`・`fields=height:Int32;pixels:Vector[Int32];width:Int32`（record の型 alias）。参照 95 件は**全部 `type-use`**（組み立ては record の字で、名前の case を使わない）。
   なので `ShaderEval` に `type alias TexData = Mip.TexData` を残せば、型の注記 95 か所はそのまま通る。段 2 の先頭の 1 本のテストで確かめる手順は残す（alias から alias への参照が 0.80 で通るかの確認だけ）。
3. **devtools 5 本の振り先の引く数 → 決まる（どれも src の呼び手 0）。**

   | ファイル | 引く先（役・回数） | 呼び手 | 振り先 |
   |---|---|---|---|
   | PropertyTest | app（App）17・base 10・scene 7 | engine_world の test 43 だけ | **app** |
   | Scene3dCheck | base 34・physics（CharacterBody3d）17・scene 31 | test 13 だけ | **physics** |
   | RenderManifest | drawing（ViewProjection）27・base 7・framework（JsonCodec）3 | test 11 だけ | **drawing** |
   | AllocMeter | engine の宣言を引かない（標準と Java だけ） | test 26 だけ | **framework** |
   | GameLogger | base（Color）4。`eff GameLogger` を持つ | **0**（engine・テンプレの .flix に名前の出現も 0） | framework。ただし 5 節の (d) 消す候補（外のゲームを段 7 で確かめる） |

   どれも振り直しで逆向きは出ない（引く先が振り先と同じか下）。選択肢 a は「段 0 で 1 本ずつ決める」でなく**この表で決めてよい**。
4. **AudioStreamPlayer の呼び手と scene へ振り直して逆向きが出ないか → 出ない。ただし理由の行が違う。**
   索引では AudioStreamPlayer（enum 1・pub def 7）を**引くファイルは自分以外に 0**（src も test も）。引く先は `GameEngine.Audio` の effect だけで、GameEngine は scene。scene へ振って逆向きは出ない。
   1.1 の「engine の別ファイルが引く」「2D の node の宣言で `GameEngine.Audio` を引く」は、前者が誤り（引くのは AudioStreamPlayer の方で、引かれてはいない）。
   呼び手 0 なので 5 節の表では (a)〜(d) のどれか（テンプレか外のゲームが使うか）に入る物。役は scene で良い。
5. **engine_world/src の登録規則の大きさ → 接頭辞の規則は約 90 行になり、実質「名前の表」。**
   engine_world/src は平らな .flix が 140 本＋子のフォルダ 12（App・Flow・Render…・どれも同名の親の .flix がある）。名前の頭の語（`Yarn`・`Physics`・`Ui`…）でまとめると 91 語、そのうち 87 語は 1 役だけ、4 語（Render・Flow・Input・Hit）が 2 役にまたがる。
   つまり接頭辞の規則は 1 語 1 行に近く、**新しいファイルを engine_world に足す時は、頭の語が既にある時（例: `Yarn*`・`Ui*`・`Px*`）を除いて 1 行足す手が残る**。
   ほかの package: engine はフォルダ 6 つの規則で外れが 31 本（core 13・scene3d 10・platform 5・shader 2・render2d 1）、engine_tools は既定の役から外れが 10 本、render_gl は区画の正規表現（第 2 版の台本の 7 本の式）。合計で規則と例外は 140〜150 行の見込み。
   区画 LOD の `engine/src/scene3d/LodGroup.flix` はフォルダの規則で scene に自動で入る（ここは計画どおり）。

---

## 13 節 L1〜L7 は索引で組めるか

| # | 組めるか | 一言 |
|---|---|---|
| L1 | **組める（穴 1 つ）** | run2.py がそのまま芯（refs 5 列目 → decl のファイル → 役）。Python で 21 MB を読んで 2 秒弱。穴: **effect を使う辺（`\ Platform.X`・`with`・handler）は索引に無い**。effect の宣言は 17 本だけなので、その 17 の名前をファイルの字で探す補いを L1 に足す（約 0.5 h）。`use` の行は refs.tsv に無いが、使った所が解決済みの名前で出るので困らない |
| L2 | 組める | 上の確かめ 5。規則 140〜150 行。新しいファイルが規則に当たらない時に「引く先の一番上の役」を候補に出す所は、索引にまだ載っていないファイルなので**字の `use`・`Mod.` で候補を出す**（索引が作り直されるまで）と書く |
| L3 | **組める（物差しを直す）** | (a) は `ext=` の範囲で `\ IO` を見る。Java import は外す（確かめ 1）。凍結は 10 ファイル |
| L4 | 組める | decl の `pub` と refs の件数（test を含む）。`publicApi` に無い新しい pub で参照 0 を止める。テンプレ・外のゲーム・engine_web は索引外なので、ゲーム向けに足す pub は必ず `publicApi` に 1 行要る（意図どおりの摩擦） |
| L5 | 足りる | max-lines.json（4 package の src・1,200 行・exempt 0）がそのまま使える |
| L6 | 組める | 参照先の名前に `.Internal.` を含み、参照元の役が宣言の役と違う物。字の処理だけ |
| L7 | 組める（索引の外） | 役の循環と `questions`・`exceptions` の実在は manifest だけで済む。`packages` 列と閉包の照合は Makefile の閉包（engine＋X）を manifest にも持たせて比べる（索引は使わない） |

**precommit の重さ**: 索引の作り直しは view-perf が既にコミット時にやっている（温まって 1 秒・作り直し数秒〜20 秒）。layers check は**同じ作り直しを共有**し、自分では作り直さない（2 回 java を起こさない）と 13.2 に 1 行。
読むだけなら 2 秒前後。java を起こす作り直しは「重い処理は同時に 1 人」に当たるので、lock が取られている時は `--cached` で古い索引を読んで「古い索引で見た」と知らせる形にする（飛ばすより弱いが、止まらない）。

---

## 残る穴（最終回なので「この行をこう直せば届く」まで）

1. **13.2 L1 に effect の辺の補い**。L1 の「何を読むか」に足す:
   「effect の宣言と使う所は索引に無い（`eff` 17 本）。manifest に effect の名前と宣言の役を持ち、src の字で `\ <名前>`・`with <名前>` を探して辺に足す」。段 1 の見積もりに +0.5 h。
2. **13.2 L3 の (a) を直す**: 「Java の import か `\ IO`」→「`\ IO` を持つ宣言（索引の `ext=` の範囲の字で見る）。Java import は数学・配列で純粋な役にも 25 本あるので物差しにしない」。凍結の初期は 10 ファイル。
3. **13.2 L2 と 1.1 の engine_world**: L2 の行に足す: 「engine_world は平らな 140 本なので、規則は名前の頭の語（約 90 行）。頭の語が無い新しいファイルは lint が候補を出して止め、`bin/fge layers add <ファイル>` が候補の役で 1 行書く」。
   「layer-assign.tsv の 1 手が無い」という書き方は engine と render_gl だけに当てはまる、と直す。フォルダを役で切る（ファイルの移動・mod 名は変わらない）のは B では採らない（lint-rules の skip のパス 17 本と根の symlink が全部動く）と 1 行。
4. **5.1 の「src から出す 82 の pub def」を直す**: 82 の def を testkit のファイルへ動かすと `Mod.名前` が変わる（N1）。数えると test の 133 ファイル・**897 参照**の書き換え。しかも 29 本は `Scene3d.*`（c2 の公開 API に近い物）。
   → 「82 は段 7a で (c2) と同じ審査に掛け、本当にテストの道具と決まった物だけ testkit へ（名前が変わる書き換えとして件数を段に書く）。**段 0 で testkit へ入れるのは test のファイル（TestGltf・TestDecoder など、ファイルごと動く物）だけ**」に。段 0 の門は変わらない。
5. **14 節の 1 行目の後半を直す**: 「cell-lod の 7.2 は第 1 版の段を前提」→「cell-lod 3.1 の 7.2 は条件で書かれていて食い違いは無い。ただし 7.2 の 1 の `plans/layer-assign.tsv` はこの計画では作らない（規則で自動）ので、cell-lod 側で 1 行消す。7.2 の 6 の『相談 8』はこの版の 9 節 #12」。

小さな直し（点には効かない）:
- 1.1 の devtools の行の「9 節 #2」は #3。
- 14 節の見出しの「第 3 版」は「第 3.1 版」。
- 1.1 の devtools の割り a の「引く先を段 0 で数えて 1 本ずつ決める」は、確かめ 3 の表で置き換えてよい。
- 1 節の役の表の base は「純粋（Log のみ effect）」だが、L3 の凍結の初期に base 2 ファイルが入る事と合わせて書く。

---

## 9 節（17 行）の判定

全行に選択肢とおすすめが揃った。review2 で求めた 6 行（案・devtools・段 3・区画 LOD・はみ出し・ベンチ）は全部ある。漏れは 2 つ:
- **engine_world の登録の形**（上の穴 3）: 名前の頭の語の表で持つ / engine_world に役のフォルダを切る。おすすめは表（ファイルを動かさない）。
- **AGENTS.md・engine-dev.md の文言**（13.3 D3 は「段 6 で人に見せて決める」とあるが 9 節に無い）。おすすめは段 6 で見せる。
ほか、#17（App の hook の record）は「足さない」で決まっているので、最終一覧からは外してよい。#4・#9・#10・#6・#7 は「居場所だけ・名前は変わらない」の同じ種類なので 1 行にまとめられる。

## 区画 LOD との順番

食い違いは無い。cell-lod 3.1 は「S は今すぐ・P は renderer のファイルを動かしている間は走らせない・L4・L5 は途中でもよい」で、この計画の 14 節（L1〜L3 先に可・P は段 2 と重ねない）と同じ向き。
`LodGroup` は純粋・effect なしで scene3d に置くので、L1〜L3 のどれにも当たらない（L4 は TestLodGroup が引くので参照 0 にならないが、`publicApi` に先に載せる決めで問題ない）。
1 つだけ: 段 2 の「SpecKey を scene へ・改名」と LodGroup はどちらも engine package を触るが、ファイルが重ならないので並べてよい（java・make を回す担当は同時に 1 人の決まりだけ守る）。

## 見積もり

- 段の足し算は合っている（4.5〜5.5＋4〜5＋5〜7＋1〜2＝14.5〜19.5）。
- **段 1 の 4〜5 h は薄い**: L1〜L7・`search --layer` の印・docs の生成と `check-docs-sync`・凍結リストの一方通行の書き換えを入れると、上の effect の補い（+0.5 h）と L2 の候補出し（+0.5 h）で **5〜6 h**。
- **B は 16〜21 h** と読む（段 0・1 だけなら 9.5〜11.5 h）。C'・A' の差は変わらない。段 3（5〜8 h）を外したのは妥当。

## 人が決める事（最終一覧・おすすめ付き・10 行）

1. 案: **B**（package は今の 4 のまま。devtools の package は段 0 の測りで効きが出たら）。
2. 役: **14 役＋組み立て**（renderer を 1 役・区画 4）。
3. devtools の割り: **a**（PropertyTest → app・Scene3dCheck → physics・RenderManifest → drawing・AllocMeter と GameLogger → framework。ファイルは動かさない）。
4. はみ出し 9 本を engine へ寄せる（ProcessEnv を先に・ToolsProcessEnv は 1 本化）。AudioStreamPlayer は **scene に振るだけ**（呼び手 0 なので段 7 の審査にも載せる）。
5. 段 2 の居場所の直し（SpecKey を `ShaderDoc.Internal.SpecKey` へ改名・TexData を alias つきで下ろす・colorOf ほか 1 def ずつ名前を変えない形・Annotate ほか・当たりの形を scene へ）: **全部その形で**。
6. 段 3（Render3d の根の割り）: **後回し**（合計に入れない）。
7. 守りの強さ: **新しい違反だけ止める**（凍結リスト・減る一方）。engine_world の登録は**名前の頭の語の表**（フォルダは切らない）。
8. テストの道具: **`engine/testkit/`**（package にしない）。段 0 は test のファイルだけ、src の 82 def は段 7a の審査の後。
9. 公開 API を減らす（消す 257・ゲーム側へ 81・残す審査 127・bench へ 145）: **1 モジュールずつ・bench は bench/common**（新しい package にしない）。
10. 区画 LOD: **L1〜L3 は先に入れてよい・P は段 2 と重ねない・LodGroup は `publicApi` に最初から**。

## 進め方

上の残る穴 1〜5 を第 3 版へ書き足した時点で GO（レビューはこれで終わり。直しは担当が入れて親が差分を見れば足りる）。
段 0 から始めてよい。段 0・1 は戻せる（ソースを動かさない）。段 2 の前に 9 節の相談（上の 10 行）を人に通す。
