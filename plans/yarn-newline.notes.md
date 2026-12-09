# yarn \n 改行 引き継ぎ
- 実装は commit 2e6d8e275（HEAD に入り済み）: go/internal/yarn/parse.go の台詞行の \ の解き（n は '\n'・\\ は \）。
- テストは go/internal/yarn/yarn_test.go:132 付近（\n・\\n・タグ・: の分け）。engine_world 側は RichText が '\n' を既に割る。
- 今回の差分は docs/novel.md に 1 行だけ。
