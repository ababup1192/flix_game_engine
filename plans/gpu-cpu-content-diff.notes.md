# CPU / GPU の描き出しで中身が違う件（原文は main 側 plans/ の同名メモ）

## 直した（12-06）
- game-starter-3d の SceneRender.sceneOf と retro3d-horror-starter の SceneRender.sceneOf が、HUD を ZBand.liftHud で持ち上げず並べていた。
  どちらも App.composeScene(None, 1.0, design(), { world, hud }) を通す形へ（実機と同じ道）。hd2d-starter は別リポジトリへ移すので未着手。
- game-starter-3d main: CPU 前後の差は 33479 px、すべて画面下の帯（y 564-600）。帯より上は差 0。
  帯の色は GPU と同じ (20,43,38)。帯の中の GPU との差は 33851 px → 2119 px（残りは字の縁の揺れ）。帯の上の GPU との差は前後同じ（雲など別件）。
- reference/SHA256SUMS.txt を 5 枚とも更新（帯は全場面に出るため。main 以外は前後の画素差を測っていない）。
- retro3d の reference は title.png と ITEMS.tsv だけ（SHA 一覧なし）のため更新なし。retro3d の描き出しは未撮影。
- 雲の差（件 2）は未対応（受け入れるか engine の hash 変更かの相談待ち）。
