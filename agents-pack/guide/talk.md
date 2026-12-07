### 会話（Yarn）
summary: 会話（Yarn）の台本・変数・分岐の全体・画面での確かめ
keywords: yarn, talk shot, 台詞, 選択肢, 分岐
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| NPC の会話・台詞・名前つきの窓・複数ページ | `*.yarn` の `村長: …` → `YarnRunner.step` の `Event.Line` を `UiDialog.openWith`・決定キーで `advance`・View で `visibleBody` を描く（`apply` は ui.json 用） |
| 会話のはい／いいえ・選択肢の窓 | `-> はい` → `Event.Choices`。選んでいる番号はゲームが持って View で描き、決めたら `Action.Choose(番号)` で `step`（UiMenu は ui.json 用） |
| 会話中の歩く・！・よける | 台本には `<<walk npc x=3>>` と名前だけ書く。`Event.Command` を受けて動かすのはゲームのコード |
| 会話中のイベントを 1 つ終わるまで待って次の台詞へ | `Event.Command` を cut にして `SceneSeq.tick`（perform が歩き終わりで `Done`）。つなぎ方の例は無い |
| 会話中は移動の入力を止める | `YarnRunner.isOpen` の間は止める（`UiDialog.isOpen` でも同じ） |
| 会話の台本の最初の build（語彙 vocab.json が無いゲーム） | `bin/fge yarn build assets/talk --no-vocab`（無いと「語彙が無い」で止まる） |
| 会話の台本を書く・台詞と選択肢を出す・変数で分ける | `*.yarn`（`<<declare>>` `<<set>>` `<<if>>` `{$x}` `visited`）を `bin/fge yarn build` → `Yarn.loadOr` + `YarnRunner.start` / `step` |
| 会話の変数を読む・渡す | `YarnRunner.valueOf` / `startWith` / `YarnStorage` |
| 選べない選択肢 | `DialogueOption` の `available` |
| 話し手・変数の表示名・最初のノードを Doc に置き台本と照らす | vocab.json の版 2 の `from`・`bin/fge yarn check <Doc>`（engine の `docs/novel.md`「名前を Doc に置いて build で照らす」） |
| 台本のコマンドの引数の誤りを実行前に止める・型付きで読む | `YarnCommands.spec` / `Param` → `YarnCommands.toJson` を vocab.json へ・実行時は `YarnCommands.parse`（`c#args` を手で読まない） |
| 会話の分岐の全体（たどり着けないノード・行き止まり） | `bin/fge yarn graph <シナリオのフォルダ>`（HTML）・中身は `--json -`・演出の色は vocab.json の `"graph": {"categories": …}` |
| 会話の行を本物の画面で見る・起動中のゲームをその行へ | `bin/fge talk shot` / `goto`（`talk node= line=`・`'$名前=値'` は `YarnStorage.withArgs` → `YarnRunner.startAtWith`） |
