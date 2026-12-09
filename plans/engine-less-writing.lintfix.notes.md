# lintfix notes
- 3d TestRules: hold/holdWith は frames(Int32)、cm は Float64、feet は Option、walkedZ/feetY 追加。TestShippedLevel は Map.map へ。
- rules.flix: test-calc/test-branch の allowIn を削除。pub-no-caller 案内を remove-dead --only unreferenced --apply へ（2D も）。
- 確認: 作ったゲームで check OK・test 32 pass・lint-flixlint rc=0。TestRules 置換でも rules.flix はコンパイルされる。
