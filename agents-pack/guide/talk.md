### 会話（Yarn）
summary: 会話（Yarn）の台本・変数・分岐の全体・画面での確かめ
keywords: yarn, talk shot, 台詞, 選択肢, 分岐
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 会話を人が書く・台詞と選択肢を順に出す・会話の中で数えて分ける | `*.yarn`（`<<declare>>` `<<set>>` `<<if>>` `{$x}` `visited`）を `bin/fge yarn build` → `Yarn.loadOr` + `YarnRunner.start` / `step`・値は `YarnRunner.valueOf` / `startWith` / `YarnStorage`・選べない選択肢は `DialogueOption` の `available` |
| 会話の話し手・変数の表示名・最初のノード・描き出しの場面のノードを Doc に置き、台本の名前と build で照らす（名前を足すのに Flix を走らせない） | vocab.json の版 2 の `from`・`bin/fge yarn check <Doc>`（engine の `docs/novel.md` の「名前を Doc に置いて build で照らす」） |
| 台本のコマンドの引数の誤り（型・範囲・知らない鍵・Doc に無い名前）を実行の前に止める・コマンドの引数を型付きで読む | `YarnCommands.spec` / `Param` → `YarnCommands.toJson` を vocab.json へ・実行時は `YarnCommands.parse`（`c#args` を手で読まない・engine の `docs/novel.md` の「引数を型付きで読む」） |
| 会話の分岐の全体をつかむ（シナリオを全部読まずに・たどり着けないノードと行き止まりを見る） | `bin/fge yarn graph <シナリオのフォルダ>`（1 ファイルの HTML: ノード = 箱・jump = 矢印・押すと全部の行）・`--json -` で中身（ノード・矢印・演出の並び・検査）。演出の色は vocab.json の `"graph": {"categories": …}` |
| 会話の行を本物の画面で見る・起動中のゲームをその行へ（変数の値を決めて） | `bin/fge talk shot` / `goto`（始まり `talk node= line=`・`'$名前=値'` は `YarnStorage.withArgs` → `YarnRunner.startAtWith`） |
