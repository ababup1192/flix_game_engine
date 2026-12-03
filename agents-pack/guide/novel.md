### ノベル
summary: ノベル（縦が基本・立ち絵・演出コマンド・枠・選択肢・台本）
keywords: novel, 立ち絵, 演出コマンド, 選択肢, ルビ, シナリオ
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| ノベルを縦（スマホ）を基本に作る・PC でも同じ縦の画面を出す・背景の写真を縦の構図で作る | 手本 sound-novel-starter（`AGENTS.local.md` の「縦が基本」）・design は縦の 540×1170・写真は縦で生成し 720×1560 に切って photos に `aspect`（engine の `docs/novel.md` の「縦が基本」・横から移すのは `docs/migrations/0.101.0.md`） |
| ノベルに立ち絵と小物を出す（表情・位置の替え・消す・クロスフェード・セーブとバックログから戻っても残る） | 手本 sound-novel-starter: `<<show>>`・`<<hide>>`・`<<move>>` + `assets/novel.cast.json`・絵は textures の `cast_<名前>_<表情>`（engine の `docs/novel.md` の「立ち絵と小物」） |
| ノベルに演出コマンドを 1 つ足す（シナリオの `<<名前 …>>`・引数は build が検査・セーブと settle と素材待ちを書かない） | 手本 sound-novel-starter: `GameCommands.all()` に `Commands.Command` を足し、残る値は `Stage` の `props`（`game.` の鍵）・描くのは `GameView.draw`・3D の背景と歩いて替わる切り替えは `GameView.backdrop`・`GameCommands.backdropSwitch`・`make talk-vocab`（Saves や WorldRead に case を足さない・engine の `docs/novel.md` の「演出コマンドを 1 つ足す」） |
| ライターにシナリオを読ませて直してもらう（Yarn を読めない人・AI に・直しを .yarn へ反映する） | `bin/fge yarn script <フォルダ>`（原稿の Markdown）・直しは `--diff <直した.md>`（engine の `docs/novel.md` の「ライターにシナリオを読ませる」） |
| ノベルの演出の既定をゲーム全体で替える（暗転の止まり・背景の切り替えの秒と曲線・立ち絵の出入りの濃さの曲線・文字の枠を消す秒・型ごとの字の揃え・地の文の明るさ・小物の重なり） | 手本 sound-novel-starter: Doc の欄で変える（暗転は `novel.backdrops.json` の `black` の `fadeOut`・`hold`・`fadeIn`。Flix は直さない・欄の表は engine の `docs/novel.md` の「演出の既定をゲーム全体で替える」） |
| ノベルの画面の演出（背景の替え方・覆い・寄り・揺れの強さ・音楽と環境音の重ね・効果音の後に送れない秒・粒の演出） | 手本 sound-novel-starter: `<<bg>>`・`<<overlay>>`・`<<camera>>`・`<<shake>>`・`<<audio>>`・`<<fx>>`（値は `Stage` の `props`・engine の `docs/novel.md` の「画面の演出」） |
| ノベルのメッセージ枠と話し手（枠の型・字の置き場と大きさ・話し手を明るく・字を出さずに話す・絵の中の点から粒） | 手本 sound-novel-starter: `<<window>>`・`<<text>>`・`<<speak>>`・`<<fx 名前 on=絵.点>>` + `novel.theme.json` の `windows`（engine の `docs/novel.md` の「メッセージ枠と話し手」） |
| ノベルの払い・タップで選ぶ選択肢（入力の案内・スマホの縦のノベル） | 手本 sound-novel-starter: 組の全部に `#act:up\|down\|left\|right\|tap` を付けた選択肢 + `novel.prompts.json`（flow は `until gate=`・engine の `docs/novel.md` の「払い・タップで選ぶ選択肢」） |
| ノベルのゲームのコマンドで続きを待たせ、押せば待たずに先へ進めるようにする（コメントを順に出す・歩いて替わる背景を押して飛ばす） | 手本 sound-novel-starter: apply が `Commands.Out.WaitOrTap(秒)` を出す（押しても明けないのは `Wait`・次の台詞だけ待たせるのは `LineWait`・engine の `docs/novel.md` の「待たせる」） |
| ノベルのゲームだけの値（場所・視聴者数・配信中か）を flow の問い（`until`・`expect`）と移行の記録に載せる | 手本 sound-novel-starter: `<ゲーム>/src/GameE2e.flix` の `GameE2e.probes()` に足す（テンプレートの `E2e.flix` は直さない・engine の `docs/novel.md` の「ゲームだけの値を flow の問いに載せる」） |
| ノベルのゲームの絵（状態バー・コメント欄など）に、本文と別の字（ゴシックなど）で字を描く | 手本 sound-novel-starter: `GameView.draw`・`backdrop`・`hud` が受ける env（View の Env）の `env#fonts#atlas`（本文の本）・`env#fonts#fontOf("gothic")`（project.json の fonts[].name で引く本）を `Render.textTinted` などに渡す。名前の本を引くには `GameBoot.app` で `App.withFonts("gothic" :: Nil)` を宣言する（宣言していない名前は、実機でも描き出しと flow でも本文の本） |
| ノベルの縦の画面で、本文を画面の下の帯に今の行だけ出す（上の HUD やコメント欄を暗くしない） | 手本 sound-novel-starter: `assets/novel.theme.json` の windows の型に `"portrait": "band"` と `"bandHeight": 236`（画面の下端から px）を書く（`ThemeDoc.PortraitText`・描くのは `ViewText.portraitPage`）。覆いは帯の上にだけ敷く。書かない型は頁に上から積む |
| ノベルの台本の決まった字（主人公の名前の ×××× など）を、台本を書き換えずに画面の字へ置き換える | 手本 sound-novel-starter: `assets/novel.story.json` の `replace`（`{ "××××": "ユウキ" }`。台本の字 → 画面の字）。台詞・選択肢・話し手の呼び名・バックログに当たる（`WorldRead.shownLineOf`・`StoryDoc.nameOf`）。移行の記録の字は台本の字のまま |
| ノベルでゲームだけの言葉（結末の名前・ゲームが足した画面の見出しなど）を、コードに直書きせず Doc で直せるようにする | 手本 sound-novel-starter: `assets/novel.story.json` の `gameLabels`（鍵はゲームが決める・`{ "endingTrue": "春の便り" }`）を `StoryDoc.gameLabelOf(鍵, 既定の言葉, res#story)` で引く。テンプレートの `StoryDoc.Label` の enum には足さない（追随のたびにぶつかる）。replace は当たらないので、要る時は `StoryDoc.replaceText` で包む |
| ノベルのルビ・セーブとロード・実写の背景をぼかす | `[ruby=よみ]字[/ruby]` → `RichText.placeRuby`・`YarnRunner.bookmarkOf` / `resume`・ShaderDoc の `blur` 場（手本 `sound-novel-starter`） |
| ブラウザ版で素材が届くまで黒で待つ間に出す印を替える（隅の点・真ん中の回る輪と「読み込み中」のラベル・何も出さない） | 手本 sound-novel-starter: `novel.theme.json` の `loadingMark` = `dots` / `ring` / `none`（ラベルの字は `novel.story.json` の labels の `waiting`・engine の `docs/novel.md` の「ブラウザ版で素材が届くまで待つ間の印」） |
