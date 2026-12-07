# 9c10bbfee 実装レビュー（読むだけ・実行なし）

## 計画との照らし
- 文のそろえ: quality-assurance の節・51 行付近・81 行（Doc に出さない数は）・wire-doc・critique-code 反映済み。agents-pack と .claude/skills の quality-assurance・critique-code は cmp で 1 字も違わない（wire-doc は .claude 側に無い）。
- 規則 A: 2 テンプレの testShippedDoc・isShippedTestFile・hint・test-calc の文・先頭注は本文が同じ（diff で差は行番号だけ）。許しはファイル単位で、allowIn は足していない。
- 見本: starter TestHero.testHeroWalksTheFixtureSpeed・3d TestRules.testHeroWalksTheFixtureSpeed あり。
- TestShipped への移し: 3d TestLevel の docs 検査 → TestShippedLevel、3d TestHero → TestShippedHero、starter TestDocRow の loadAll → TestShippedDocRow。
- holdWith は hold と見本の 2 か所から呼ばれる（pub-no-caller にならない）。hold の allowIn を holdWith へ付け替え済み。
- 触らないテンプレは触っていない。

## 必ず直す物
なし。

## できれば
1. templates/game-starter/test/TestDocs.flix:8・templates/game-starter-3d/test/TestDocs.flix:8
   `testShippedDocsMatchTheirSpec`（DocSpec.checkFiles）は skill の文で「出荷物の検査は TestShipped*」と書いた物そのもの。
   規則は src の FileRead を呼ぶ時だけ止めるのでここは赤にならないが、文と置き場が食い違う。TestShippedDocs へ改名するか、skill の文を「DocSpec の照らしは TestDocs でもよい」に寄せる。
2. templates/game-starter/test/TestShippedDocRow.flix:2-3 `mod TestShippedDocRow {` の直後に空行（同じ形の TestDocs には元からある。TestShippedLevel・TestShippedHero は無い）。そろえるなら消す。
3. templates/game-starter/lint/rules.flix:20-21・3d 同:21-22 の注「他のテンプレートは古い文のまま」は今の状態の記述（旧実装の話に近い）。WhyNot にするなら「テンプレートごとに先へ進める理由は無いが、人の決めで 2 本だけ先」の形。重くはない。
4. 見本の注（starter TestHero.flix:49・3d TestRules.flix:48）は WhyNot として良い。テスト名は What として足りるが、`FixtureSpeed` の fixture は業界語（問題なし）。
5. jargon: 造語・比喩は見当たらない。

## 確かめられていない物
- check・test・lint-flixlint は流していない（読むだけ）。Fn.TestShippedLevel_testEveryPlaceStandsOnTheFloor・Fn.TestRules_holdWith が Names に出るか、名前渡しが当たるかは実装担当の実行結果を見る。
