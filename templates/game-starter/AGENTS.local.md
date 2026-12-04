# このゲーム固有の設計原則

（ここに、このゲームだけの原則を書く。共通の作法はエンジン側の AGENTS.core.md が
sync で AGENTS.md に入るので、重複して書かない。書いたらこのゲームのフォルダで
`make sync-agents` を打って AGENTS.md に反映する。）

例:
- 画面に文字を出さない。すべて絵と音で伝える。
- プレイヤーは死なない。失敗は時間の損だけで表す。

## 状態の置き場

- 場面の値は場面の enum（`World.Screen` の case の payload）の中に・Doc と描く元は `Res` に。World の一番上の欄に足していかない。

## このゲームの画風

<!-- 直下の「最初に決めて…」の定型文は bin/fge status の未記入判定と結合している。Makefile の new-game が各テンプレへ注入する仮置き行も同じ定型句を使う。文言を直すなら 3 箇所とも直す（このコメント自身に全文を書かないのは、書き込み後も残って判定を誤らせるため） -->
（**最初に決めて、ここに 2〜3 行で書く。** 何を見て育った絵か・色は何色でいくか・
何をしないか。テンプレの見た目をそのまま引き継がない — 骨組みが持っている
「暗い空 + 光る地平 + 塵」は数ある画風の 1 つでしかない。）

例:
- 明るい紙に水彩。輪郭線は茶色の細線。加算のグローは使わない（白地では見えない）。
- 色は 4 色だけ（紙・空・主役・影）。階調はディザで作り、色を足さない。

## 見本の部分（外したらこの節を消す）

このテンプレートの主人公（歩く光）・`KeysDoc`（キー割り当ての Doc）・`SampleDoc`（値を Doc に出す見本）は見本。
見本は `src/sample/`・`test/sample/`・`e2e/walk.flow` に集めてあり、骨組みから見本へ向かう参照の .flix の行には全部 `// 見本:` の目印がある
（目印は「消す物 → 一緒に未使用になる物」の向き。Flix は未使用の def・use・変数もエラーにするので、目印に書いた物を一緒に消す）。
自分のゲームに要らなければ、**この順**で外す。

1. 先に骨組みの目印の行を前後ごと一覧にする（消した後は refactor の索引が組めず、grep の答えも回り道になる。目印の前後で直す所は足りるので、ファイルを丸ごと cat しない）: `grep -rn -B3 -A6 '見本:' src test`
   （World・Res・Controls・View・Starts・E2e・DocSchemas・test/TestRules・test/TestDocs に出る）。
2. 見本のファイルを消す（`-r` だけだと確かめ待ちで止まる）:
   `rm -rf src/sample test/sample e2e/walk.flow assets/sample.kind.json assets/sample.schema.json assets/player.keys.json assets/keys.schema.json`
3. 1 で一覧にした目印の行を、1 行ずつ目印のとおりに消す。`bin/fge check` が出す未使用・未定義のエラーは目印に書いた「一緒に未使用になる物」と同じ。
4. 目印を書けない所（JSON・md・flow の語彙）を直す:
   - `project.json` の `editor.resources` の `sample`・`keys` の 2 つ。
   - `e2e/vocab.json` の x・y の問いと `at` の始まり（`make flow-vocab` で作り直す）。
   - `README.md` の主人公の説明（3 行目・31 行目）と `assets/sample.kind.json` の行（51 行目）。
   - `assets/__NAME__.sprite.json` の `hero`（絵を替えるなら `Res.shadeRamp` の文字も）。
   - `make doc-schema` で schema を書き直す（`DocSchemas.files` から SampleDoc の行を消した後）。
5. 主人公の葉（`View` の `halo`・`hero` の 2 行）の代わりに何か 1 つ出すなら、字の葉の例（`TextDraw.centeredAt` は 1 つを返すのでリストに包む）:
   ```flix
   def title(ctx: App.ViewCtx, w: In): List[Render.PlacedItem] =
       TextDraw.centeredAt({ text = "はじめよう", atlas = ctx#atlas, size = 24.0,
                             color = ThemeDoc.rec(w#theme)#accent, z = 1,
                             center = { x = World.width() / 2.0, y = World.height() / 2.0 } }) :: Nil
   ```
   layers の `ZStack.leaf(halo(w))`・`ZStack.leaf(hero(w))` の 2 行を `ZStack.leaf(title(ctx, w))` の 1 行にする。
6. この `AGENTS.local.md` の主人公の説明を書き直し、この節を消す。外し終えたら `make check` → `make test` → `make lint` を通す。

- 終了の確認（`World.Quit`・`Press`・`askQuit`・`e2e/quit.flow`）と、その文言（`View.quitPromptText`）は見本でなく骨組み。
