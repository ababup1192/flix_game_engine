### ノベル
summary: ノベル（縦が基本・立ち絵・演出コマンド・枠・選択肢・台本）
keywords: novel, 立ち絵, 演出コマンド, 選択肢, ルビ, シナリオ
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

下の行の手本はどれも sound-novel-starter（ゲームのテンプレート）。詳しい欄の表は engine の `docs/novel.md`。

| やりたいこと | 使う道具 |
|---|---|
| ノベルを縦（スマホ）を基本に作る・背景の写真を縦で作る | design は縦の 540×1170・写真は縦で生成し 720×1560 に切って photos に `aspect`（`docs/novel.md`「縦が基本」・横から移すのは `docs/migrations/0.101.0.md`） |
| ノベルに立ち絵と小物を出す（表情・位置・消す・クロスフェード） | `<<show>>`・`<<hide>>`・`<<move>>` + `assets/novel.cast.json`・絵は textures の `cast_<名前>_<表情>` |
| ノベルに演出コマンドを 1 つ足す（`<<名前 …>>`） | `GameCommands.all()` に `Commands.Command`・残る値は `Stage` の `props`（`game.` の鍵）・描くのは `GameView.draw`・`make talk-vocab`（セーブ・settle・素材待ちを書かない・Saves や WorldRead に case を足さない） |
| 3D の背景と歩いて替わる切り替え | `GameView.backdrop`・`GameCommands.backdropSwitch` |
| ライターにシナリオを読ませる | `bin/fge yarn script <フォルダ>`・直しは `--diff <直した.md>` |
| ノベルの演出の既定をゲーム全体で替える（暗転・切り替えの秒・字の揃え） | Doc の欄で変える（暗転は `novel.backdrops.json` の `black` の `fadeOut`・`hold`・`fadeIn`・Flix は直さない） |
| ノベルの画面の演出（背景・覆い・寄り・揺れ・音・粒） | `<<bg>>`・`<<overlay>>`・`<<camera>>`・`<<shake>>`・`<<audio>>`・`<<fx>>`（値は `Stage` の `props`） |
| ノベルの枠と話し手 | `<<window>>`・`<<text>>`・`<<speak>>`・`<<fx 名前 on=絵.点>>`・`novel.theme.json` の `windows` |
| ノベルの払い・タップの選択肢 | 組の全部に `#act:up\|down\|left\|right\|tap` + `novel.prompts.json`（flow は `until gate=`） |
| ノベルで待たせ押せば進める | `Commands.Out.WaitOrTap(秒)`（明けない `Wait`・`LineWait`） |
| ゲームだけの値を flow の問いに載せる | `GameE2e.probes()` に足す（`E2e.flix` は直さない） |
| ノベルの絵に本文と別の字（ゴシック）で描く | View の Env の `env#fonts#fontOf("gothic")` を `Render.textTinted` へ・`GameBoot.app` で `App.withFonts("gothic" :: Nil)` を宣言（しないと本文の本） |
| ノベルの縦の画面で本文を下の帯に今の行だけ出す | `assets/novel.theme.json` の windows の型に `"portrait": "band"` と `"bandHeight": 236`（`ViewText.portraitPage`） |
| 台本の字（主人公の名前）を画面で置き換える | `novel.story.json` の `replace`（`{ "××××": "ユウキ" }`） |
| ゲームだけの言葉（結末の名前）を Doc で直せるようにする | `novel.story.json` の `gameLabels` を `StoryDoc.gameLabelOf(鍵, 既定の言葉, res#story)` で（`StoryDoc.Label` の enum に足さない・置き換えは `StoryDoc.replaceText`） |
| ノベルのルビ・セーブとロード・実写の背景をぼかす | `[ruby=よみ]字[/ruby]` → `RichText.placeRuby`・`YarnRunner.bookmarkOf` / `resume`・ShaderDoc の `blur` 場 |
| ブラウザ版で素材を待つ間の印を替える | `novel.theme.json` の `loadingMark` = `dots` / `ring` / `none`（字は `novel.story.json` の labels の `waiting`） |
