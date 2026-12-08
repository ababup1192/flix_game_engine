# 新部品が使われなかった原因（調べ）
- ベンチの engine は tpl-m0 12424c779（3 部品とも入っている）。使われなかったのは engine の版のせいではない。
- Mesh3dShapes: agents-pack/AGENTS.core.md:68 の表 1 行に名前があり、記録 96（00:11:51）で `bin/fge api Mesh3dShapes` を引いた。
- hitPlane: 記録 101（00:11:55）の `bin/fge api Ray3d` に出た。升の高さが 0〜2 段なので hitBox の列で引く（BoardCamera.pick）。使う場面が薄い。
- UiButton: 常駐の案内（AGENTS.md）に名前が無い。担当は guide ボタン・module を一度も引かず Hud.flix を自作（記録 376・00:23:03）。
- doc new: ゲームの AGENTS.md:101（templates/game-starter-3d/AGENTS.local.md 由来）が古い手順「GameDoc を写す」のまま。担当は LookDoc.flix を Write・json を手書き（記録 295）。
