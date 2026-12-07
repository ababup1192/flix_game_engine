# game-starter の見本を 1 フォルダに集める（計画 第 2 版・2026-12-04）

第 1 版（Plugin の record・つなぎのファイル・コンパイルエラー 0・見本なしの門）は `starter-sample-folder.v1.md`。
人の決め（12-04）: 「簡易なコンパイルエラーなら少ない手数で直せるので、そこまで完璧にしなくてよい」→ 軽い形に縮める。
高く付くのは「どれが見本で、どこから引かれているかを読んで探す手」。数か所のエラーを担当が直すのは許す。
調べの記録は `starter-sample-folder.notes.md`。前の計画 `starter-trim.md`（a+ の節・案内・実在の検査）は入り済み。

## 1. 目的と合格線
- 見本（歩く主人公・KeysDoc・SampleDoc・見本のテスト・walk.flow）を `src/sample/` に集め、骨組みが見本を引く所を約 25 か所から **数か所（目安 8 以下）** に減らす。
- 合格線:
  1. `fge new` の後、見本を外して自分のゲームを書き始めるまで **5 手以内**（今 9〜10 手）。内訳の目安: `rm -r`（1）・出たエラーの直し（2〜3）・project.json（1）。
  2. 残る参照の一覧が AGENTS.local.md の「見本の部分」の節にあり、コンパイルエラーの場所とほぼ一致する（探す手が要らない）。
  3. 見本ありの絵は 1 画素も変わらない（`make render-all` の差が 0。出たら入れる前に止めて報告）。
- 目標から外す: コンパイルエラー 0・見本なしでの門・Plugin の形（後の `fge add` の話で、この上に足せる）。

## 2. 今の依存（第 1 版 §2 の表。担当が目で読んだ物で、機械で確かめていない → 段 1 で `refactor usages` で確かめ直す）
骨組み → 見本（約 25 か所・9 ファイル）:
| 骨組みの所 | 見本を引く中身 |
|---|---|
| World | `Screen.Play(Session)`・`SessionRec`・`initial`・`heroBox`・`heroAt`・`placeHero`・`moveHero`（`SampleDoc.speed`）・`step`・`Input` |
| Res | `Docs`・`Res` の欄 sample・keys・`build`・`withSample`・`withKeys`・`shadeRamp` |
| Controls | `inputOf`（KeysDoc）・`step`・`loadDocs`・`reloadSample`・`reloadKeys`・`docTable` の 2 行 |
| View | `In.hero`・`In.heroBox`・`halo`・`hero`・`heroSpriteAt`・`layers` の積み・`inputOf`・`quitPrompt`（SampleDoc の欄を読む） |
| Starts・E2e | `at`・`coordOf`・probe の x・y・指紋 `hero=` |
| DocSchemas・project.json | sample の 1 行・editor.resources の sample・keys |

制約（第 1 版から）: lint の module-cycle（ファイルどうしの輪・型の参照も数える）・flow は `e2e/*.flow` だけを引く（go/internal/flow/run.go:70）。

## 3. やること（3 つだけ）
1. **見本のコードとテストを `src/sample/` へ**: `Sample.flix`（主人公の状態・`heroAt`・`placeHero`・`moveHero`・`halo`・`hero` の描き）・SampleDoc・KeysDoc・見本のテスト（TestStarts・TestDocs と TestRules の見本の分）。
   - World・View にある主人公の関数は `Sample` へ移す。骨組みは `Sample.xxx` を呼ぶ形になる（呼ぶ所が「残る参照」）。
   - テストの置き場は `src/sample/` が第一候補。`@Test` が src で拾われなければ `test/sample/`（消すフォルダが 2 つになる）。段 1 の最初に確かめる。
   - walk.flow は `e2e/` に残す（flow は e2e/ しか引かない）。片付けの手に「`e2e/walk.flow` を消す」を入れる。
   - assets（sample.kind.json など 4 本）は動かさない（Studio・Doc の path が assets/ 前提）。片付けの rm に載せる。
2. **主人公の状態を World の 1 欄に**: `SessionRec` の主人公の欄（位置など）を `hero: Sample.Hero` の 1 欄にまとめる。World の他の所は `Sample` の関数に渡すだけにする。
   - 見本を消した時のエラーが「この 1 欄と、Sample を呼ぶ数か所」に集まるのが狙い。
3. **`quitPrompt` を骨組みへ**: 見本の Doc（SampleDoc）から外し、View の定数にする（終了の確認は骨組みの機能）。SampleDoc の欄・schema・TestDocs が 1 つずつ減る。

あわせて: AGENTS.local.md の「見本の部分」の節を書き直す（`rm` の 1 行と、残る参照の一覧 = エラーが出る所と直し方を 1 行ずつ）。

## 4. 大きさ
- 修正: World・View・Controls・Res・Starts・E2e・DocSchemas の約 7 ファイル。新規 `src/sample/Sample.flix`。移動 SampleDoc・KeysDoc・テスト 3 本。AGENTS.local.md・README。
- 合計 約 12 ファイル・**1〜1.5 時間**（第 1 版は約 28 ファイル・3〜4 時間）。

## 5. 段・テスト・門
段（担当は段ごとに替え、段の終わりに notes へ書く。java・go・make は同時に 1 人）:
1. **確かめ**（sonnet・15 分）: `refactor usages` で §2 の表を機械で確かめ直す・`@Test` を `src/sample/` に置けるか試す。
2. **実装**（sonnet）: §3 の 1〜3。見本ありで `bin/fge check`・`make new-game-check`・`make render-all` の差 0。
3. **試し**（sonnet・捨て作業場・約 $0.3）: AGENTS.local.md の節だけを頼りに見本を外し、自分のゲームの 1 行目を書くまでの手数を数える。合格は 5 手以内。

門: `make new-game-check`（見本あり）・`go test ./go/internal/scaffold`（節の実在の検査が今の節を見るか）・`make lint ONLY=jargon`・`make check-docs-sync`。画素差が出たら止める。見本なしの門は足さない。

## 6. 人に決めてほしい事（おすすめ付き）
1. 合格線 5 手以内（おすすめ）でよいか。
2. `quitPrompt` を View の定数へ（おすすめ）。
3. 試し 1 本（約 $0.3）を流す（おすすめ）。

## 7. やらない事
- Plugin の record・つなぎのファイル・trait（第 1 版の A・B）。`fge add` / `fge new --with`（後で相談・この形の上に足せる）。
- 見本なしの門・コンパイルエラー 0 の保証。シンボリックリンク。
- 他のテンプレートへの展開（第 1 版 §6 と同じ理由）。Studio・reference の絵の変更。SampleDoc・KeysDoc の改名。
