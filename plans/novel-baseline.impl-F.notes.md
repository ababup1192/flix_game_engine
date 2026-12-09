# novel-baseline 実装 F（message-page）— 引き継ぎメモ

ブランチ: worktree-agent-a2f9bc2a9186179fe。`plugins/message-page`（`Plugin.MessagePage`・requires=[]）と `bench/dialogue_sample` への plugin add。

## 計画から変えた所
- `Page` は `lines・current・next・mode・style`。字送り（reveal）は持たない。
- ADV は「置き換え」でなくゲームどおり `latestFitting`（入り切るまで古い行から落とす）。1 行だけにしたい時は `fits = lines -> List.length(lines) <= 1`（doc に書いた）。ゲームの TestRules の場合を写すため。
- `clear` は mode・style を残す（Page に mode が入ったため。ゲームは empty() へ戻していた）。
- 足した口: `defaultStyle`・`defaultConfig`・`plainLine`・`choiceLine`・`textSpec(docPath, extra)`（lock= などをゲームが足せる）。`withMode` は替わる時だけ clear。
- `size` の引数は docPath の textSizes を `DocRef.Keys` で指す。`styleOfArgs` は名前だけ読む。
- `fromJson` は Option。mode・style の無い古い形は ADV・既定。`configOf` の Err は `Util.Json.JsonError`・`configOr` は `Log.fellBackThen`。

## テスト
- 39 本。bench/dialogue_sample の make test: 139 本緑。
- `configOr` の fallback 経路は、Log の警告が stderr に出るとテストが落ちるので試していない（正常の読みだけ）。

## 衝突の見込み
- bench/dialogue_sample/project.json の plugins と src/Plugin・test への写しが portraits の担当と重なる。親が両方足した形にまとめる。
- 指示の置き場（main の plans/）へは worktree の制限で書けず、worktree の plans/ に置いた。
