# novel-baseline 実装 A（engine_world 本体 §1・§2・§3）— 引き継ぎメモ

ブランチ: worktree-agent-a204f752816b6a41f

## 作った口
- `Yarn.mapLines`・`YarnLines`（Row・rowsOf・fileRowsOf・textHashOf・startLineOf・sayLineBefore）
- `YarnPatch`（Patch・none・fromArgs・applyLine・applyTo・isEdited・isQuiet・skippedOf）
- `YarnStorage.statusWordOf`・`VarsAccess`・`varsHandler`、`YarnRunner.statusWordsOf`
- testdata/yarn-lines/hash.json（7 組）。Flix の TestYarnLines と Go の page_test.go（TestYarnLinesHashTableMatchesGoHash）が読む
- テスト: engine_world/test/TestYarnLines・TestYarnPatch・TestYarnStatus（`make test-engine_world` 2354 件緑）・`go test ./internal/tape/` 緑
- docs/live-device.md「talk の始まりの引数」・docs/modules/ui.md の索引の行・api-digest の再生成

## 計画から変えた所
- YarnPatch の鍵は `Map[Yarn.Source, String]` でなく `(String, Int32)`（record は Order を持たず Map の鍵にできない）。
- template.html の fnv1a の横のコメントは足さなかった（`TestSampleRenderEqualsMockExceptListedFixes` が plans の mock.html と 1 行ずつ比べる。足すなら mock.html も同じに直す）。
- `banner=off` は isQuiet（isEdited とは別）。ゲームの旧 `edited` は `isEdited and not isQuiet`。
- `Row`・`Patch` の欄の名前は計画どおり。status の語の引数は計画どおり。

## 残り
- Tape の頁の `l.cmd` の字と rowsOf のコマンドの字は同じ形（`<<名前 引数…>>`）と Tape の testdata で目視確認。突き合わせるテストは未追加。
- /duck（§4）・plugins・§7 は他の担当。
