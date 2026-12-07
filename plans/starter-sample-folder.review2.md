# starter-sample-folder 第 3 版 レビュー 2 回目（2026-12-04・読むだけ）

見た物: plans/starter-sample-folder.md（第 3 版）・.review1.md・.v2.md・.notes.md・templates/game-starter の src（World・View・Starts・E2e・Res・Controls・DocSchemas・SampleDoc・Shots・Game・Main・render/SceneRender の頭）・test 5 本・e2e/walk.flow・e2e/vocab.json・AGENTS.local.md の「見本の部分」・lint/rules.flix（game-starter の物。engine 直下に lint/ は無い）・go/internal/scaffold/scaffold.go:340-360・hooknote_test.go:35-49・bin/lint-rules/jargon.json・Makefile の new-game-check。
game-starter は `__W__` が残っていて索引が作れないので、.flix は Read で全文を読んだ。

## まとめ（先に）
- 第 3 版は「移す＋目印」に絞って、1 回目の筋の悪い所（World の 1 欄・輪の危うさ・src のテスト）を全部外した。方向は良い。
- 葉の形は lint の 3 規則に当たらない（§2 で確かめた）。ただし SampleView が引数で受ける物の一覧が足りず、そのまま書くと Res・World を引いて葉でなくなる（必須 B）。
- 合格線 2「目印の数 = 一覧の行数」は §1 と §3-6 で一覧の中身が食い違っていて、数えられない（必須 A）。
- TestDocs を丸ごと移すと、骨組みの ThemeDoc の schema の検査も一緒に消える（必須 C）。
- quitPrompt を View へ移すと、SampleDoc の欄が中身の無いまま Studio に残る（必須 D）。
- 試しの比べは「どこで終わりか」をそろえないと公平にならない（必須 E）。

## 1. 1 回目の必須 7 つ

| 必須 | 判定 | 一言 |
|---|---|---|
| 1（残りが 8 以下にならない） | △ | 減らすのをやめ、目印と一覧の一致に直したのは筋が通る。ただ一致の数え方が定まっていない（必須 A） |
| 2'（未使用の検査で 2 周以上） | ○ | §2 に 2〜3 周と書き、目印に「消すと未使用になる物」を書いて畳む案が入った |
| 2（World ↔ Sample の輪） | ○ | Sample は骨組みを引かない葉。盤の大きさ・倍率・入力・speed を引数で受ける、と書けている |
| 3（描きを規則の側に置く） | △ | SampleView に分けたのは ○。受ける物の一覧が足りない（atlas・アトラスの名前・倍率・t・色。必須 B） |
| 4（@Test を src に置く） | △ | test/sample へは ○。TestDocs の分け方が無い（必須 C） |
| 5（refactor は game-starter で動かない） | ○ | build/new-game-check の上で流す・段 1 を重い担当にした |
| 6（手の数え方） | ○ | 1 手 = ツールの呼び出し 1 回・jsonl の tool_use・今の数も同じ形で測る。数え方は決まった。比べの公平さは必須 E |

## 2. 指摘

### 必須

**[必須 A] 「目印の数 = 一覧の行数」の一覧が、§1 と §3-6 で別の物を指している。**
§1 は「全部に目印を付け、目印の数 = AGENTS.local.md の一覧の行数」。§3-6 では AGENTS.local.md の一覧は「目印を書けない所」（project.json・vocab・README・sprite.json）だけで、.flix の目印は `grep -rn '見本:'` で引く。これだと一覧の行数と目印の数は別の物で、一致しないのが正しい。
→ どちらかに決めて §1 の合格線 2 を書き直す。おすすめ: 合格線 2 を「`grep -c` で数えた目印の数を notes に書く＋目印を書けない所の一覧が漏れていない（段 1 の usages の表と照らす）」にする。数える単位（1 行に 1 つか、def ごとに 1 つか）も決める（下の推奨 4）。

**[必須 B] SampleView の引数の一覧が足りない。今の `heroSpriteAt` は `Res.atlasName()`・`World.spriteScale()`・`w#atlas`・`w#t`（上下の揺れ）を使う。**
§3-1 は「位置・大きさ・theme・sprites」だけ。書かれた通りに作ると担当は中で `Res.atlasName()`・`World.spriteScale()` を呼ぶことになり、葉でなくなる（輪にはならないが、§7 の「欄の付け替えだけで Plugin へ」が崩れる。SampleView → World は view-no-world には当たらない — あの規則は引数の型しか見ない — ので lint では気付けない）。
→ 受ける物を全部書く: 位置（Option[Vec2]）・大きさ・t・sprites（PxSpriteDoc.Doc）・atlas（PxSpriteAtlas.Baked）・アトラスの名前（String）・倍率（Int32）・色。
色は `ThemeDoc.Doc` を受けると SampleView → ThemeDoc（骨組みのファイル）の向きができる。輪ではないが葉の条件に反するので、halo の色（bg を暗くした物）と fail-open の四角の色（accent）を `Color` で受ける形をおすすめする。Sample.flix の側も同じく「heroBox は sprites と倍率を受ける」と書いておく。

**[必須 C] TestDocs を丸ごと test/sample へ移すと、骨組みの `testShippedDocsMatchTheirSpec`（ThemeDoc の schema も照らす）が見本と一緒に消える。**
TestDocs の 5 本のうち sample 2 本・keys 2 本は見本、`testShippedDocsMatchTheirSpec` は `DocSchemas.files()` 全体（ThemeDoc を含む）を照らす骨組みのテスト。
→ §3-2 を「TestDocs は sample・keys の 4 本だけ test/sample へ。checkFiles の 1 本は test/TestDocs に残し、DocSchemas の SampleDoc の行に目印」と書く。TestRules も同じ書き方で、移す 4 本（speed・clamp・heroBox・HeroStaysWhileAskingQuit）と残す 5 本（quit 3 本・tapAt 2 本・layers）を名前で並べる。

**[必須 D] quitPrompt を View の定数へ移すのに「SampleDoc の中身は変えない」とあり、SampleDoc に使われない欄 `quitPrompt` が残る。**
残すと sample.kind.json と schema に欄があり、Studio のフォームで直せるのに画面は変わらない。また今は Doc で直せる文言がコードの定数になる（doc-design の「ゲームの値を Doc へ」から一歩下がる）。今の AGENTS.local.md:39 は「quitPrompt は見本でない」と書いている。
→ どちらかを §3-4 に書く: (a) SampleDoc の spec・defaultRec・sample.kind.json・schema から quitPrompt を消す（`make doc-schema`・check-docs-sync が通ること・TestDocs の checkFiles で照らす）、(b) 文言を骨組みの Doc（ThemeDoc か、新しい小さな Doc）へ移して Doc で直せるまま残す。おすすめは (a)＋§6 の人の決めに「終了の文言は定数でよいか」を 1 行。(b) は新しい Doc が要り計画が太るので今回は避けたい。どちらでも画素は変わらない（字をコピーする限り）。

**[必須 E] 試しの「終わり」が決まっていない。終わりがずれると呼び出しの数を比べられない。**
「〇〇を 1 行書くまで」だと、check を通さずに止めた担当ほど数が小さく出る。今の形は直しの周が多いので、早く止めた担当が得をする。
→ 終わりを「見本を外し、〇〇の 1 行を書き、`bin/fge check` が緑」の 3 つにそろえ、3 本とも同じお題・同じ model・同じ始まり（`make new-game` で産んだ直後・索引あり）・サブエージェント禁止にする。数えるのは本人の tool_use だけ（TodoWrite のような作業管理の呼び出しも入れるか外すかを先に決める）。

### 推奨

**[推奨 1] 今の形が 1 本だけだと、半分の線の分母が揺れる。**
新しい形 2 本に対して比べる相手が 1 本で、その 1 本が運よく少ないか多いかで合否が変わる。今 2 本・新 2 本（約 $1.3）にし、「新 2 本の多い方 ≤ 今 2 本の少ない方の半分」か、中央値どうしで比べる、のどちらかを先に書く。3 本の試しは java を回すので、同時に 1 本ずつ流す（重い担当は同時に 1 人）。check の回数と実時間も一緒に notes へ書くと、呼び出しの数だけで決めない材料になる。

**[推奨 2] 段 1 で `src/sample/` も確かめる。**
§5 段 1 は「test/sample/ を flix が拾うか」だけ。src/render/ が既にあるので src の下のフォルダは組めるはずだが、`bin/fge refactor`・lint の isViewFile（`src/sample/SampleView.flix` は `View.flix` で終わるので View に数わる）・render の prebuild の deps が src/sample を見るかも、同じ担当に 1 行ずつ確かめさせる。

**[推奨 3] 回すたびに new-game-check を通すと遅い。直しの周は産んだフォルダの中で回す手を書く。**
game-starter は `__W__` があって素で組めないので、2〜3 周の直しを毎回 `make new-game-check`（check・test・lint・render-all）で回すと 1 周が重い。産んだフォルダで `bin/fge check` を回して直し、最後に templates へ戻して new-game-check を 1 回、の手順にする。戻す時に `__W__`・`__NAME__` を埋め直す所（World.width・SceneRender・sprite.json のパス）を間違えないよう、Sample・SampleView は置き換えの字を持たない（盤の大きさを引数で受けるので持たずに済む）と書いておく。

**[推奨 4] 目印の書き方の決まりを 3 つ足す。**
- 単位: 1 行に 1 つ。複数行の record（Res.Docs・Res.Res・loadDocs・docTable）は欄の行ごと。def を丸ごと消す所は def の頭の行に 1 つで、本文に「この def ごと」と書く。
- 字: `見本:` は半角のコロンに決め、全角の `見本：` を grep が拾わないことを AGENTS.local.md に書く（担当が全角で書くと漏れる）。jargon の WORDS に「見本」は無く、「印」単独は warn（目印と書けば当たらない）ので、`// 見本:` の形は検査を通る。消し方の文に「印」を単独で書かないことだけ担当に言う。
- 2 周目を畳む書き方は、例（`at を消すと coordOf も未使用`）のように「消す物 → 一緒に未使用になる物」の向きで書く。1 回目の §1 の表と必須 2' の例（Starts の coordOf・E2e の `use fge::Vec2`・Controls の `held`/`axis` と `World.Input`）を段 2 の依頼文に貼る。Controls.inputOf を消すと World.Input も未使用（pub なので pub-no-caller の警告になる）まで行くので、そこまで書く。

**[推奨 5] 目印の外の古い説明が残る。**
World・View の頭のコメント（「主人公を矢印キーで動かすだけ」・層の表の halo・hero）、Game.flix の説明、Starts の doc 文は .flix の中だが目印の対象外。コンパイルには効かないが、見本を外した後の担当が読んで迷う所（探す手の元）になる。頭のコメントの行にも目印を付けるか、一覧に「コメントの書き直し」を 1 行足す。

**[推奨 6] `SampleView.draw` の名前と「葉は 2 つのまま」が合わない。**
1 つの draw は 1 つのリストを返す名前に読める。葉を 2 つ保つなら `SampleView.halo`・`SampleView.hero` のまま（Plugin の時に `draw = halo :: hero` へ束ねる）が素直。§3-1 の「名前は将来の欄にそろえる」から draw を外すか、`draw` が葉のリスト（List[List[PlacedItem]]）を返すと書く。

### 任意

**[任意 1] 見積もり。** 実装 2 時間は、必須 B〜D の分と推奨 3 の手順を入れてやっと届く程度。段 1（20 分）と試し 3〜4 本（逐次で 30〜45 分）を足すと全体は 3 時間前後。計画の「2 時間」が実装だけか全体かを書く。

**[任意 2] 目印を将来の `fge add` の差し込み口に使える。**
骨組みに残る所が `// 見本:` で全部引けるなら、Plugin の時に同じ所へ `// plugin:<名前>` の目印を置けばよい（どこへ足すか・どこから消すかの表が同じ物になる）。今は書式を変えなくてよいが、§7 に「目印の位置 = Plugin が触る所の一覧」と 1 行書いておくと後で使える。

## 3. 観点ごとの答え（短く）
1. 必須 7 つ: 上の表。○ 4・△ 3・× 0。
2. 葉の形と lint: Sample（規則の側）→ 何も引かない・World → Sample の一方向で module-cycle に当たらない。SampleView は `*View.flix` で View に数わり、World.World を受けないので view-no-world にも当たらない。rule-to-view も Sample が View・Controls を呼ばないので当たらない。test/sample は `test/` で始まるので test-calc・test-branch が効き、rule-to-view の外。lint で止まらないのは「SampleView が Res・World の関数を呼ぶ」形で、これは輪にもならず規則にも当たらない。だから一覧で止める（必須 B）。
3. 合格線の公平さ: 数え方は決まったが、終わりの条件（必須 E）と分母 1 本（推奨 1）で揺れる。
4. 目印: jargon は通る。漏れは全角コロンと頭のコメント（推奨 4・5）。2 周目を畳む書き方は例を依頼文に貼れば現実的。数の照らし方は必須 A。
5. Plugin の道: ふさがない。Sample・SampleView が本当に葉なら（必須 B）、後で record に並べるだけ。World の包みは Plugin の時に消せばよい。
6. 見積もり: 任意 1。

## 点数
**76 / 100**
- 1 回目の重い必須（輪・層・src のテスト・数え方）は直った（+）。一番軽い形に寄せて、計画が小さく読める（+）。
- 合格線 2 が数えられない（必須 A）・葉の一覧の抜け（必須 B）・テストの分け方（必須 C）・quitPrompt の欄（必須 D）・試しの終わり（必須 E）は、どれも数行で直る。
必須 A〜E が直れば 85 点を越える見込み。3 回目のレビューは要らず、親の確認で GO にしてよい程度の残り。
