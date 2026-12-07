# starter-sample-folder 第 2 版 レビュー 1 回目（2026-12-04・読むだけ）

見た物: plans/starter-sample-folder.md（第 2 版）・v1・notes・templates/game-starter の src 15 本・test 5 本・e2e・assets・lint/rules.flix・project.json・Makefile:1777〜（new-game-check）・go/internal/flow/run.go:70・go/internal/scaffold/scaffold.go:353。
refactor の索引は game-starter に無い（notes の段 1 と同じ。`__W__` が残っていて組めない）ので、全文を Read した。

## まとめ（先に）
- 狙い（探す手を消す・エラーを数か所に集める）は良い。人の決め（エラー 0 を求めない）にも沿う。
- ただし §3 の 3 つの作業は **World の中と View の 1 欄しか減らさない**。Res・Controls・E2e・Starts・View・TestRules に残る参照は手つかずで、数えると **残りは 20 前後・7 ファイル**。「8 以下・5 手以内」は今の §3 では届かない（必須 1）。
- §3-2 は書いたままだと module-cycle に当たる（必須 2）。避け方は「Sample は骨組みの何も引かない葉のモジュール」にすること。これは将来の Plugin の道にもそのまま効く（観点 7）。
- 軽くする案: 3 つの作業より「Doc の束を 1 欄に」「Docs を綴る所を 1 か所に」「残る所に目印」の方が効きが大きい（推奨 6・7）。

## 指摘

### 1. 残る参照の数（観点 1・5）

**[必須 1] §3 では残りが 8 以下にならない。Res・Controls・E2e・Starts の手当てが計画に無い。**
§3 を全部やった後に、`rm -r src/sample` で壊れる骨組みの所を数えた（Sample が葉で、World は `hero` の 1 欄を持つ前提）:
| ファイル | 残る所 | 根拠 |
|---|---|---|
| World | `SessionRec.hero` の型・`initial`・`heroAt`/`placeHero`/`heroBox` の包み・`step` の中の移動（speed も） | World.flix:36-39, 65-67, 74-76, 95-101, 109-120 |
| Res | `Docs.sample`・`Docs.keys`・`Res.sample`・`Res.keys`・`build` の 2 欄・`withSample`・`withKeys` | Res.flix:10-11, 19-20, 34, 72, 74 |
| Controls | `inputOf`（KeysDoc）・`step` の `res#keys`・`loadDocs` の 2 欄・`reloadSample`・`reloadKeys`・`docTable` の 2 行 | Controls.flix:11-17, 31, 46, 54-58, 81-82 |
| View | `In.hero`・`In.heroBox`・`inputOf` の 2 欄・`layers` の halo・hero の 2 葉 | View.flix:37, 42, 49-50, 59-60 |
| Starts | `at`（と、消すと未使用になる `coordOf`） | Starts.flix:10-20 |
| E2e | `heroCoord`・問い x・y・指紋の `hero=` | E2e.flix:31-32, 38-39, 45-46 |
| DocSchemas | SampleDoc の 1 行（quitPrompt を外しても speed が残る） | DocSchemas.flix:8 |
| test/TestRules | `res()` が Docs の sample・keys を綴る・`heroX`・`testHeroStaysWhileAskingQuit`（終了の確認のテストだが主人公を見る） | TestRules.flix:9-11, 15, 58-61 |

ファイル 8・所 20 前後。§3-2 で減るのは World の中の `x`/`y` の 2 欄が 1 欄になる所だけで、World の外は減らない。§3-3 で減るのは View.flix:50 の 1 か所。
→ 合格線を「所 20・ファイル 8 だが全部に目印があり、一覧と一致」に下げるか、推奨 6・7 を足して本当に減らすか、どちらかを §1 に書く。

**[必須 2'] Flix の重複の検査（未使用の def・use・変数はエラー）で、直しが 2 周以上になる。手数の見積もりに入っていない。**
型検査が通るまで重複の検査は出ないので、1 周目を直すと 2 周目が出る。例: Starts の `at` を消すと `coordOf`（Starts.flix:18）が未使用、E2e の `heroCoord` を消すと `use fge::Vec2`（E2e.flix:5）が未使用、Controls の `inputOf` を消すと `held`/`axis` ごと消えて `World.Input` も未使用。1 周 = `bin/fge check` 1 回 + 直しの Edit 数回なので、§1 の内訳「エラーの直し 2〜3 手」は楽観的。手の数え方（下の必須 6）と合わせて見積もり直す。

**[推奨 1] 片付けの rm に載っていない物。**
- `e2e/vocab.json` に問い x・y と start `at` が残る（e2e/vocab.json の probes・starts）。flow は古い語彙を言う（run.go の `suggest.Stale`）。片付けに `make flow-vocab` を入れる。
- `README.md:3, 31, 51`（主人公・`src/SampleDoc.flix` の場所）。
- `assets/__NAME__.sprite.json:13` の hero と、同じファイル :4 の note（`World.shaded` は今すでに古い。正しくは `Res.shaded`）。hero の絵は `heroBox` の元なので消すかは任意だが、一覧に載せる。
- `Res.shadeRamp`（Res.flix:47）は 'a' 1 色の見本の絵用。残してもエラーにはならない（一覧に「残してよい」と書く）。
- `go/internal/scaffold/scaffold.go:353` の案内文「外す順は」— 新しい節の言い方に合わせる。見出し `## 見本の部分` は scaffold.go:352 と hooknote_test.go:35 が字で見ているので変えない（§3 の「あわせて」に一言）。

### 2. module-cycle（観点 2）

**[必須 2] §3-2 のままだと World ↔ Sample の輪になる。**
World が `hero: Sample.Hero` を持つ（World → Sample）。今の主人公の関数は `World.width()`・`height()`・`spriteScale()`・`World.Input` を使う（World.flix:56-60, 105-111）ので、そのまま Sample へ移すと Sample → World で輪（lint/rules.flix:100-132。型の参照も数える）。
直し方を計画に書く: **Sample は骨組みのファイルを 1 つも引かない葉**にする。盤の大きさ・絵の倍率・入力の軸は引数（`{ x, y }` の record か Float64）で受け、型 `Input` は Sample の中に自分の物を持つか素の record にする。
- Sample → Res は輪にならない（Res → SampleDoc/KeysDoc は別ファイルで、どちらも Sample.flix を引かなければ）が、Res を受けると葉でなくなり観点 7 に悪い。`res#sprites` でなく `PxSpriteDoc.Doc` を受ける。
- SampleDoc・KeysDoc が Sample.flix を引かないことも条件に書く（引くと Res → SampleDoc → Sample → Res の輪の芽）。

**[必須 3] 描く関数（halo・hero）を規則の側のファイルに置くと層の決まりが崩れる。**
lint は `src/View*.flix` か `*View.flix` だけを View の層に数える（lint/rules.flix:62-65）。`src/sample/Sample.flix` に描きを入れると「規則の側が描く」になり、Sample の描きが View.In を受けると Sample → View で輪。
→ `src/sample/Sample.flix`（状態と規則）と `src/sample/SampleView.flix`（描き・`*View.flix` なので View の層に数わる）に分ける。SampleView も View.In を受けず、位置・大きさ・theme・sprites・atlas を引数で受ける。

### 3. @Test を src/ に・walk.flow を e2e/ に（観点 3）

**[必須 4] `@Test` を src/sample/ に置くと lint の 3 つの規則が狂う。第一候補を test/sample/ にする。**
- `rule-to-view`: src のテストは「規則の側」に数わる（lint/rules.flix:72-73）。TestStarts は `Controls.loadDocs` を呼ぶ（TestStarts.flix:7）ので「規則の側 → 入力の境目」で止まる（lint/rules.flix:91-93）。
- `test-calc`・`test-branch` は `test/` で始まるファイルだけを見る（lint/rules.flix:197-198）。src に置くとテストの形の検査が黙って外れる。
- 出荷物（jar・ブラウザ版）にテストが入る。
test/sample/ なら消すフォルダは 2 つでも rm は 1 行（`rm -r src/sample test/sample …`）で手は増えない。段 1 では「test/ の下のフォルダを flix が拾うか」だけを確かめればよい。

**[推奨 2] walk.flow は骨組みの確認（終了の確認）も兼ねている。分ける。**
e2e/walk.flow:5-10 は quit の行き来を見ている。見本と一緒に消すと骨組みの flow が 0 本になる（run.go:70 は 0 本でも成功で返すので、穴に気付けない）。
→ `e2e/quit.flow`（`start play`・`expect quit=…` だけ。x・y と `start at` を使わない）を骨組みに残し、walk.flow は主人公だけにする。片付けは `e2e/walk.flow` を消すだけで、残る flow はそのまま通る。

**[推奨 3] テストの仕分けをはっきり書く。**
`testHeroStaysWhileAskingQuit`（TestRules.flix:57-61）は終了の確認と主人公の両方を見る。見本へ移す（主人公が無ければ意味が無い）。`TestRules.res()`（:9-11）は骨組みの quit テスト（tapAt）が使うので残るが、Docs を綴るので壊れる → 推奨 7。

### 4. 絵の差 0（観点 4）

**[推奨 4] 守れるが、条件を計画に書く。**
- halo と hero は今 2 つの葉（View.flix:59-60）。SampleView から 1 つのリストで返して 1 葉にまとめると、葉ごとの z の積みが変わる恐れがある。**葉の数と順を変えない**（`Sample` から葉 2 つ、または halo と hero を別の関数で返す）。
- quitPrompt の定数は assets/sample.kind.json と SampleDoc の既定が同じ字（`"Quit?  Enter: yes  /  Esc: no"`・空白 2 つ）なので、その字のまま写せば差は出ない。字を打ち直さずコピーで、と書く。
- 「差 0」の比べ方が無い。`make render-all` は描くだけ。**直す前に描いた PNG を取っておき、後で byte で比べる**手を段 2 に書く（どこに置くか・何で比べるか。Makefile の diff の口があればそれ）。
- 指紋 `hero=…|quit=…` の字の形（E2e.flix:46）は変えない。StatusLine と記録の再生が見る。

### 5. 縮めすぎ・縮め足りない・もっと軽く（観点 5）

**[推奨 5] §3-2（World の 1 欄）は効きが小さく、輪の危うさが一番大きい。**
減るのは World の中の 2〜3 か所（x・y の 2 欄 → 1 欄）。World の外の参照は 1 つも減らない。やるなら必須 2 の葉の形が前提。やらない（x・y のまま・目印だけ付ける）でも合格線 2（一覧とエラーが一致）は満たせる。

**[推奨 6] 効きが大きいのは「Doc の束を 1 欄に」。**
`Sample.Docs = { sample = SampleDoc.Doc, keys = KeysDoc.Doc }`（置き場は src/sample の Doc 側のファイル）にして、Res の `Docs`・`Res` の欄を `sample = Sample.Docs` の 1 つにする。これで Res.flix:10-11, 19-20, 34, 72, 74 の 7 か所が 3 か所に、Controls の loadDocs の 2 欄が 1 欄になる。docTable の 2 行も Sample 側の `docRows(get, set)`（r の型を引数にした多相の関数。Res を引かないので輪にならない）で `::: Sample.docRows(…)` の 1 行にできる。
（KeysDoc を骨組みに残す案もある: 矢印で動かす割り当てはどのゲームにも要る。hd2d-starter も KeysDoc を持つ（templates/hd2d-starter/src/Res.flix:11）。残せば Controls の `inputOf`・Res の keys の参照が丸ごと消える。§7 で「見本」と決めているので任意。）

**[推奨 7] Docs の record を綴る所を 1 か所に。**
Docs の欄を綴る所が Controls.loadDocs（Controls.flix:46-48）と TestRules.res()（TestRules.flix:10-11）の 2 か所ある。骨組みに `Res.defaultDocs()`（読まずに既定を返す）を足し、TestRules はそれを使う。欄を消す時の直しが 1 か所減り、テストが見本を知らなくなる。

**[推奨 8] 一番軽い形を比べに出す: 「フォルダに移す＋残る所に目印」だけ。**
§3-1（移す）だけをやり、骨組みに残る参照の行に字の目印（例 `// 見本:` 。jargon の検査に当たらない語で）を付け、AGENTS.local.md は「`rm -r …` → `grep -rn '見本:' src test` の行を直す」の 2 行にする。探す手が 0 になるのが計画の高く付く所（§冒頭）なので、§3-2 を飛ばしてもほとんど取れる。目印の数 = 一覧の数になり、節と字がずれる心配も減る（scaffold の実在の検査に目印の数を照らす行を足せる）。目印は .flix のコメントなので grep で引いてよい種類。

### 6. 段・門・合格線（観点 6）

**[必須 5] 段 1 の「`refactor usages` で確かめる」は game-starter では動かない。**
game-starter は `__W__` などが残っていて組めない（Makefile:1778・notes の段 1）。索引は `make new-game-check` が産んだ build/new-game-check の上で作る、と書く。そこで流す java は「同時に 1 人」の決まりに入る（段 1 も重い担当になる）。

**[必須 6] 「手」の数え方が無い。今の 9〜10 手と同じ物差しで比べられない。**
1 手 = ツールの呼び出し 1 回か、Edit 1 回か、check 1 回か。今の 9〜10 手をどう数えたか（どの記録か）を書き、段 3 の試しを同じ数え方にする。重複の検査の 2 周目（必須 2'）が入ると、ツールの呼び出しで数えれば 5 は難しい。合格線を「ツールの呼び出し 8 以下」などに直すか、数え方を「片付けの種類」にするか決める。

**[推奨 9] 門に足す物。**
- `make new-game-check` は check → test → lint-flixlint → render-all（Makefile:1777）なので lint-flixlint は入っている。§5 の門の行に「module-cycle・rule-to-view・view-no-world が通ること」と明記する（必須 2・3・4 の守り）。
- `make flow`（walk.flow と、推奨 2 の quit.flow）が門に無い。new-game-check の中で flow が流れるかを確かめ、流れなければ足す。
- 画素の比べ（推奨 4）を門の行に。

**[推奨 10] 段 3 の試しは 1 本だと揺れる。**
$0.3 なら 2 本流して両方 5 手以内（または新しい数え方の線以内）を合格にする。試しの担当には AGENTS.local.md の節だけを渡し、計画は渡さない、と書く（計画を読むと手が減って見える）。

**[任意 1] 大きさの見積もり。** 必須 2・3 の葉の形と SampleView の分けで、1〜1.5 時間は少し足りない。2 時間を見ておく。

### 7. 将来の Plugin の道（観点 7・追加）

**[推奨 11] 第 2 版の形は道をふさがない。ただし次の 3 つを今決めておくと、後で record に包むだけで済む。**
1. **Sample と SampleView を葉にする**（必須 2・3）。骨組み（World・Res・View・Controls）を引かない関数は、別のゲームへ写してもそのまま組める。逆に `Res.Res` や `World.Input` を受ける形で入れると、Plugin にする時に引数を全部書き直すことになり、`fge add` で写せない。
2. **口の名前を Plugin の欄の名前にそろえる**: `Sample.init`・`Sample.step`・`SampleView.draw`（葉の並び）・`Sample.loadDocs`・`Sample.docRows`・`Sample.starts`・`Sample.probes`。後の Plugin の record は `{ init = Sample.init, step = Sample.step, … }` と並べるだけになる（第 1 版 §3.1 の A 案の `Part` の欄と同じ並び）。Bevy の Plugin が束ねる物（初期化・system・描き・asset の読み込み）とも合う。
3. **状態と Doc を見本の型 1 つずつにまとめる**: `Sample.Hero`（状態）と `Sample.Docs`（推奨 6）。骨組みが持つのは `hero` の 1 欄と `sample` の 1 欄だけになり、後で `plugins = …` の形へ移す時も欄 1 つずつの付け替えで済む。
ふさぐ恐れがあるのは「主人公の関数を World に包みとして残したまま、中身が World の型を受ける」形。包み（World.heroAt など）は残してよいが、中身は Sample の葉の関数を呼ぶだけにする。

## 点数
**58 / 100**
- 方向と、人の決め（エラー 0 を求めない）への縮め方は良い（+）。
- 合格線の数字（8 以下・5 手）を §3 が支えていない（必須 1・2'・6）。
- §3-2 と @Test の置き場が lint に当たる（必須 2・3・4）。
- 段 1 の道具が game-starter で動かない（必須 5）。
必須 6 つ（2' を含めて 7）が直り、推奨 6〜8 のどれかで残りを本当に減らすか、合格線を目印の一致に直せば 80 点を越える。
