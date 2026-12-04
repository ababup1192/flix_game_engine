### 会話（Yarn）
summary: 会話（Yarn）の台本・変数・分岐の全体・画面での確かめ
keywords: yarn, talk shot, 台詞, 選択肢, 分岐
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 会話の台本を書く・台詞と選択肢を出す・変数で分ける | `*.yarn`（`<<declare>>` `<<set>>` `<<if>>` `{$x}` `visited`）を `bin/fge yarn build` → `Yarn.loadOr` + `YarnRunner.start` / `step` |
| 会話の変数を読む・渡す | `YarnRunner.valueOf` / `startWith` / `YarnStorage` |
| 選べない選択肢 | `DialogueOption` の `available` |
| 話し手・変数の表示名・最初のノードを Doc に置き台本と照らす | vocab.json の版 2 の `from`・`bin/fge yarn check <Doc>`（engine の `docs/novel.md`「名前を Doc に置いて build で照らす」） |
| 台本のコマンドの引数の誤りを実行前に止める・型付きで読む | `YarnCommands.spec` / `Param` → `YarnCommands.toJson` を vocab.json へ・実行時は `YarnCommands.parse`（`c#args` を手で読まない） |
| 会話の分岐の全体（たどり着けないノード・行き止まり） | `bin/fge yarn graph <シナリオのフォルダ>`（HTML）・中身は `--json -`・演出の色は vocab.json の `"graph": {"categories": …}` |
| 会話の行を本物の画面で見る・起動中のゲームをその行へ | `bin/fge talk shot` / `goto`（`talk node= line=`・`'$名前=値'` は `YarnStorage.withArgs` → `YarnRunner.startAtWith`） |
