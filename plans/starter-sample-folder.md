# game-starter の見本を 1 フォルダに集める（計画 第 3 版・2026-12-04）

第 1 版（Plugin の record・つなぎ・エラー 0）は `.v1.md`、第 2 版（3 つの作業）は `.v2.md`、そのレビューは `.review1.md`（58 点・必須 7）。
人の決め（12-04）: 簡易なコンパイルエラーは担当が少ない手で直せるので、エラー 0 は求めない。高く付くのは「どれが見本で、どこから引かれているかを探す手」。
第 3 版（レビュー 2 回目 76 点の必須 A〜E を直した）はレビュー 1 回目の推奨 8「一番軽い形」に寄せる: **見本をフォルダへ移す＋骨組みに残る所に目印を付ける**だけ。第 2 版の §3-2（主人公を World の 1 欄に）はやめる（効きが小さく、module-cycle の危うさが一番大きい）。

## 1. 目的と合格線
- 見本（歩く主人公・SampleDoc・KeysDoc・見本のテスト・walk.flow の主人公の分）を `src/sample/`・`test/sample/` に集める。
- 骨組みに残る参照は減らさなくてよい（レビューの数えで 8 ファイル・20 か所前後）。代わりに .flix の参照には**全部に目印 `// 見本:` を付け**、目印を書けない所（JSON・md・flow の語彙）は AGENTS.local.md に一覧で書く。探す手を 0 にするのが狙い。
- 合格線:
  1. 試しで、§5 段 3 の終わり（見本を外す・お題の 1 行・check が緑）までの**ツールの呼び出しの数（2 本の平均）が、今の game-starter の 2 本の平均の半分以下**。今の数も同じ担当の形で測る（「9〜10 手」は数え方が残っていないので使わない）。
  2. 段 1 の `refactor usages` の表の所が、全部「目印」か「一覧」のどちらかに載っている（段 2 の終わりに照らし、`grep -c` の目印の数と一覧の行数を notes に書く）。
  3. 見本ありの絵は 1 画素も変わらない（直す前の PNG を取っておき byte で比べる。差が出たら入れる前に止めて報告）。
- 目標から外す: コンパイルエラー 0・参照を減らすこと・見本なしの門・Plugin の形。

## 2. 1 手の数え方（必須 6・2'）
- 1 手 = 担当のツールの呼び出し 1 回（Bash・Read・Edit・Write どれも 1）。transcript の jsonl の tool_use を数える。
- Flix は使われなくなった def・use・変数もエラーにするので、直しは 2〜3 周になる見込み（1 周 = `bin/fge check` 1 回＋Edit 数回）。目印の行に「消すと未使用になる物」も書いて 2 周目を 1 周目に畳む（例: `// 見本: at を消すと coordOf も未使用`）。

## 3. やること
1. **見本のコードを `src/sample/` へ（葉にする）**
   - `src/sample/Sample.flix`: 主人公の規則（今の World の `heroAt`・`placeHero`・`moveHero`・`heroBox` の中身）。**骨組みのファイルを 1 つも引かない**（必須 2）。盤の大きさ・絵の倍率・入力の軸・speed・sprites（`PxSpriteDoc.Doc`。heroBox 用）は引数で受ける。型は素の record か Sample の中の物。
   - `src/sample/SampleView.flix`: `halo`・`hero` の描き（必須 3。`*View.flix` なので lint は View の層に数える）。View.In・`Res.atlasName()`・`World.spriteScale()`・ThemeDoc を中で呼ばず、**全部を引数で受ける**: 位置（Option[Vec2]）・大きさ・t（上下の揺れ）・sprites（`PxSpriteDoc.Doc`）・atlas（`PxSpriteAtlas.Baked`）・アトラスの名前（String）・倍率（Int32）・色 2 つ（halo の色・fail-open の四角の色。`Color` で受ける）。lint（view-no-world は引数の型しか見ない）では中の呼び出しに気付けないので、段 2 の終わりに Sample・SampleView の `use` と `Res.`・`World.`・`View.` の字が 0 かを目で見る。**葉は 2 つのまま・順も同じ**（`SampleView.halo`・`SampleView.hero` の 2 関数で返し、View の layers の今と同じ位置に並べる）。
   - SampleDoc・KeysDoc を `src/sample/` へ移す（中身は §3-4 の quitPrompt の欄を消すだけ。Sample.flix を引かない）。
   - World・View に残る包み（`World.heroAt` など）は、中身が Sample の関数を呼ぶだけにする。包みと呼ぶ所に目印。
   - 名前は将来の Plugin の欄にそろえられる物だけそろえる（`Sample.init`＝初めの位置・`Sample.step`＝動かす）。描きは葉 2 つなので `draw` にまとめない（Plugin の時に決める）。
2. **見本のテストを `test/sample/` へ**（src に置くと rule-to-view・test-calc がずれる）。テストの名前で仕分ける:
   - TestStarts: 丸ごと見本へ。
   - TestDocs: sample の 2 本・keys の 2 本を見本へ。`testShippedDocsMatchTheirSpec`（DocSchemas.files() 全体＝ThemeDoc も照らす）は test/TestDocs に残し、DocSchemas の SampleDoc の行に目印。
   - TestRules: speed・clamp・heroBox・`testHeroStaysWhileAskingQuit` の 4 本を見本へ。quit の 3 本・tapAt の 2 本・layers の 1 本は残す（`res()` が Docs を綴る所に目印）。
3. **flow を分ける**（推奨 2）: `e2e/quit.flow`（終了の確認だけ・x・y を使わない）を骨組みに残し、`e2e/walk.flow` は主人公だけにする。
4. **`quitPrompt` を View の定数へ**: 字は assets/sample.kind.json からコピーする（空白 2 つ）。**SampleDoc から欄を消す**（spec・既定・sample.kind.json・schema。`make doc-schema` と check-docs-sync を通す）。使われない欄を Studio のフォームに残さないため。終了の文言を Doc で直せなくなる（§6 の 4）。
5. **目印を付ける**（書き方: 1 行に 1 つ・半角コロンの `// 見本:`（全角 `：` は grep から漏れる）・「消す物 → 一緒に未使用になる物」の向き。ファイルの頭の層の表などのコメントも見本を言う所は直す）: 骨組みに残る参照の行（レビュー §1 の表: World・Res・Controls・View・Starts・E2e・DocSchemas・test/TestRules）に `// 見本: <消し方>`。project.json・e2e/vocab.json・README・assets（JSON・md）は目印を書けないので一覧にだけ載せる。
6. **AGENTS.local.md の「見本の部分」の節を書き直す**（見出しは変えない。scaffold.go:352・hooknote_test.go:35 が字で見る）:
   - 1 行目: `rm -r src/sample test/sample e2e/walk.flow assets/sample.kind.json …`
   - 2 行目: `grep -rn '見本:' src test` の行を直す（.flix のコメントなので grep でよい）。
   - 続けて目印を書けない所の一覧（project.json の editor.resources 2 つ・`make flow-vocab`・README の 3 行・sprite.json の hero）。
   - scaffold.go:353 の案内文をこの言い方に合わせる。

## 4. 大きさ
- 新規 2（Sample・SampleView）・移動 5（SampleDoc・KeysDoc・テスト 3）・新規 flow 1・修正 約 9（World・View・Controls・Res・Starts・E2e・DocSchemas・TestRules・scaffold.go）・AGENTS.local.md・README。
- 実装 約 **2 時間**・段 1 と試しを入れて全体 **3 時間前後**。

## 5. 段・テスト・門
担当は段ごとに替える。notes は `plans/starter-sample-folder.notes.md`。java・go・make は heavy.lock を取って同時に 1 人。
1. **確かめ**（sonnet・20 分・重い）: `make new-game-check` が作る build/new-game-check の上で `bin/fge refactor usages` を流し、レビュー §1 の表を機械で確かめる（game-starter そのものは `__W__` があって組めない・必須 5）。`test/sample/` と `src/sample/` を flix・refactor の索引・lint（View の層の数え方）・prebuild が拾うかを試す。new-game-check の中で flow が流れるかを見る。直す前の PNG を scratchpad に取る。
2. **実装**（sonnet）: §3 の 1〜6。直しの周は産んだフォルダで `bin/fge check`、最後に `make new-game-check` を 1 回。合格線 2 を照らす。
3. **試し**（sonnet・捨て作業場・4 本・約 $1.3・java を回すので 1 本ずつ）: 今の game-starter で 2 本、新しい形で 2 本。比べは 2 本の平均どうし。そろえる物: 同じお題・同じ model・始まりは `make new-game` で産んだ直後（索引あり）・サブエージェント禁止・担当には AGENTS.local.md の節だけを渡し計画は渡さない。**終わりは「見本を外す・お題の 1 行を書く・`bin/fge check` が緑」の 3 つ**。数えるのは本人の tool_use（作業管理の呼び出しは外す）。

門: `make new-game-check`（check・test・lint-flixlint・render-all。module-cycle・rule-to-view・view-no-world が通ること）・flow（quit.flow と walk.flow）・PNG の byte 比べ・`go test ./go/internal/scaffold`・`make lint ONLY=jargon`・`make check-docs-sync`。見本なしの門は足さない。

## 6. 人に決めてほしい事（おすすめ付き）

**12-05: 人が 4 つともおすすめで了承。**

1. 合格線を「ツールの呼び出しが今の半分以下」に（おすすめ）。
2. 試しを 4 本・約 $1.3 で流す（おすすめ）。
3. 目印の数と一覧の行数を照らす検査を scaffold のテストに足すか（検査を強める話なので相談。おすすめは**今回は足さず**、段 2 で手で数えるだけ）。

4. 終了の確認の文言を Doc から外し View の定数にする（おすすめ。Doc に残すなら骨組みに新しい Doc が要り、計画が太る）。

## 7. やらない事
- 主人公の状態を World の 1 欄に（第 2 版 §3-2）・Doc の束を 1 欄に（推奨 6）・Docs を綴る所を 1 か所に（推奨 7）。Plugin の時にまとめてやる（Sample・SampleView が葉なら、その時に欄を付け替えるだけ）。
- Plugin の record・`fge add`・見本なしの門・エラー 0・シンボリックリンク・他のテンプレートへの展開・Studio と reference の絵・SampleDoc・KeysDoc の改名。
