# test-doc-expected 引き継ぎメモ（読むだけの担当・java を回していない）

## 段 1: 事実（数えた物）

数え方: scratchpad の ex2.py（test/*.flix の `assertEq(expected = …)` を括弧の釣り合いで切り出し、数のリテラルを assets/*.json の数と照らす）＋目で分類。
.flix へ grep を打った所: ゲームの test/（engine-bench の rpg・platformer・spike/b・s1end-b、templates の 2 本）だけ。engine の .flix には grep していない。
refactor は java なので使っていない（フックが 1 回「索引で引け」と止め、同じ grep の 2 回目は通った）。

(a) Doc の値に依存する数 / (b) Doc に無い直の値で正しい / (c) Doc から読む式 / (d) その他（真偽・Some/None・Nil・文字列・状態どうしの比べ）

| ゲーム | assertEq | (a) | (b) | (c) | (d) |
|---|---|---|---|---|---|
| flix RPG | 24 | 8（本物 4 + 出荷物の釘 4） | 2 | 3 | 11 |
| flix プラットフォーマー | 61 | 1（釘） | 18 | 7 | 35 |
| スパイク B（S1 の終わり同じ） | 4 | 0 | 1 | 0 | 3 |
| game-starter | 22 | 0 | 3 | 1 | 18 |
| game-starter-3d | 23 | 0 | 1 | 3 | 19 |

RPG の (a) の中身:
- 本物 4: TestRules:29 `24 + 7`（hero.hp + growth.hp）・43 `Some(50 - 30)`（hero.gold・weapons[club].price）・49 `… + 10`（bronze の atk）・71 `25`（`51` と wipeGoldRate 0.5 から決まる数。値 25 は ether の price 25 とたまたま同じ）。
- 出荷物の釘 4: TestContent:19 `(20, 15)`・27 `(32, 24)`・35 `4`（敵の数）・46 `4`（コマンドの数）。マップの大きさ・行の数を出荷した Doc に固定する検査。調整で変わるのが当然の値ではなく SPEC の約束なので、読む式にしても意味が薄い。
- 入力側にも Doc の数が写っている: `gainExp(r#rpg, 8, …)` の 8（levels[1]）・`gold = 239`（steel 240 − 1）・`gold = 51`。期待値だけ直しても、入力の 8 は Doc を調整すると狂う。

(b) の正当な場面（Doc に出さない・出せない数）:
1. 純関数の境界: `Battle.damage(10, 4, 0.0)` の `6`（入力 3 つから決まる。Doc を読むと本体と同じ式を写すだけ）。
2. テストが自分で書いた地図・足場の座標: platformer の `Some(48.0)`・`160.0`・`128.0`（`flat()` の行から決まる）。
3. 個数・順序・回数: `Some(1)`（コイン 1 枚）・`Vitals` の `2`・`3`（Plugin の defaults を呼ぶ側の入力）。
4. 入力の echo: TestStarts の `Some((60.0, 160.0))`（`"x" => "60"` を渡した値）。
5. 写してはいけない側: 表（`Res.docRows()` の長さ 3・4）は Doc の値ではなくコードの表の個数。
6. Doc から読むと本体と同じ式になる場面（`speed * 0.5` を期待値にして本体も同じ式、は良いが、`damage` の式そのものを期待値に書くのは同語反復）。

誤検知の実測（数のリテラルが Doc の数と一致した行 = 一致で止める規則を引いた場合）:
- 14 行（RPG 9・platformer 2・starter 2・3d 1・spike 0）のうち、直すべき本物 4・出荷物の釘 4・たまたま一致 6（RPG の `6`・platformer の `4`（表の長さ）と `3`（Vitals の入力）・starter の `3` と `4.0 * scale`・3d の `4.0`）。
- 逆に取り逃す: `25`（導かれた数）は一致で当たるが、読む先を誤案内する（ether の price 25 を指す）。

## 段 1 で見つけた原因（人の見立ての補足）

1. 決まりの食い違いは 2 か所ではなく 4 か所:
   - quality-assurance/SKILL.md:34「数のリテラルを貼らず Doc 経由の式」
   - 同 skill の 71〜75 行「入力も期待値も直接書いた具体値」・88 行「Doc に由来しない入力と期待値は区切りの良い数」（Doc 由来かどうかで分かれるのだが、読むと食い違って見える）
   - templates の lint/rules.flix（game-starter・3d・hd2d・tidepool・retro3d・rpg-starter の 6 本が同じ文）の test-calc「期待値は Doc の既定値か直の値で書き」
   - wire-doc/SKILL.md:35「Doc の既定値（コード側の defaults）から導き」・AGENTS.core.md:43「Doc の既定値から導く」
2. **「既定値（defaults）」と「出荷した JSON」が混ざっている**のが本当の原因。
   - starter・3d・platformer の規則テストは `Res.defaults()` / `GameDoc.defaults()`（コード側の既定値）から読む。Studio で JSON を調整しても defaults は変わらないので、テストは落ちない。
   - RPG のテストだけ `res() = Controls.loadDocs()`（出荷した JSON を読む）。さらに RpgDoc.defaults() は rows（levels・weapons・items・foes）が空なので、店・成長を試すには出荷物を読むしかなく、読んだ値を直に書き写した。TestRules.flix の頭の注に「期待値は出荷している Doc の値を直に書く」と書いてあり、lint の文を忠実に守った結果。
3. test-calc は List の加工だけを止めるので、`24 + 7` は当たらない。止められた担当が「Doc から式で組む」代わりに「直の値」を選ぶ道しか残らない（読む式を作る口を本体に足す手間が重い）。

## 段 2・3 の置き場

設計は plans/test-doc-expected.md。

## 第 2 版（レビュー 1 の反映）

- fixture は Doc の record 更新（`X.Doc.Doc({ … | X.rec(X.defaults()) })`）。fromText 案は外した。入力側の 8・239 もこれで消える。
- 出荷物を読んでよい所は def の allowIn でなくファイル単位（TestShipped*.flix・TestStarts・TestGame）。`X.load(X.path())` の直呼びも拾う。
- 測りは打ち手あり 2 本・写しから .git・注・NOTES を除く・規則 A は写しの rules.flix へ手で入れる・(a) は defaults の数とも照らす。
- rules.flix:17・:20 の書き換え、文と見本の食い違い（置いた数は直）は 1・3・4 節。第 1 版は scratchpad の test-doc-expected.v1.md。

## 第 3 版: 拾い方を effectOf の 1 本・測りに合否の線・名前渡しは確認済み扱い・3d の見本を WalkDoc.defaults() まで。v2 は scratchpad の test-doc-expected.v2.md。

## 実装（worktree-agent-a30084d659e04753b・commit は branch 上。本線へは未 merge）
- 規則 A `test-shipped-doc`（effectOf の Fs.FileRead 1 本・effName "Fs.FileRead"）を game-starter・game-starter-3d の lint/rules.flix へ。許しは isShippedTestFile（TestShipped*・TestStarts・TestGame）。test-calc の文・:17・:20 も計画どおり。
- 実測の赤は starter 1（TestDocRow.testLoadAllReadsEveryRowOnTopOfTheSeed → 新ファイル TestShippedDocRow へ移した）・3d 1（TestHero の glb 読み → TestShippedHero へ改名。TestLevel の docs は先に TestShippedLevel へ分けた）。橋渡しの 2 ファイルは許しで赤にならない。
- 名前渡し（`HeadlessLoad.handle(Controls.loadDocs)`）は 3d の probe で数えられると確認（赤→消して緑）。starter の直呼び `Controls.loadDocs()` も赤→緑。
- 見本: starter TestHero.testHeroWalksTheFixtureSpeed・3d TestRules.testHeroWalksTheFixtureSpeed（hold を holdWith(res) へ分けた。allowIn も holdWith へ）。make(Rec) は不要だった。
- skill: quality-assurance（agents-pack と .claude 同じ中身）・wire-doc:35・critique-code:43。AGENTS.core.md は触っていない。
