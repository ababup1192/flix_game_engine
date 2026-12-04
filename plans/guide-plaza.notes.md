# guide-plaza 引き継ぎ

## 段 2 まで（書いた）
- 3d-perf.md: staticGroup 行に「建物・柱・静的」・群れ行に「3D の群れ・人 500 体」と 500 体は毎コマ instances + meshInstance(形, Mat4.translate(位置))（下書き 1・2 は既存行を直した）
- 3d-shape.md: 人形・カプセル行を新規（下書き 3。cylinder + sphere を group・Mesh3d.capsule は無い）
- 3d.md: 太陽が傾く行・斜め見下ろしカメラ行・たいまつ 16 本中 4 本の影の行を新規。既存の点光源 2 行に「たいまつ・torch」を足した（下書き 4・5・6）
- input-platform.md: 窓 1280x720 の行を新規（下書き 7）。project.json の windowWidth/windowHeight（ProjectLoader.resolveWindow）は確認済み。FLIX_GE_WINDOW_SIZE は LwjglEnv.withWindowSize が config の窓を替える旗（doc に「試しの旗」）なので試しの旗として書いた
- 下書き 6 の誤り: pitch は負でなく正で下（Camera3d.forward の y = -sin pitch）。正に直した
- 検証した名前: Scene3d.directionalLight / directionalLightOf / directionalShadow / withSkySun / skySun / withPointShadows / pointShadowMap / meshInstance / staticGroup・Camera3d.camera / forward・Model3d.load・Mat4.translate・LwjglEnv.withWindowSize（refactor show --cached）

## 段 3・4
- 語の順位は guide の結果の位置。たいまつ（ひらがな）は検索が当たらない（hiragana のみの語。synonyms は触らない約束）ので「松明」「torch」を行へ足した。群れ 3D は 3D が glb に広がり 22 番目（未達）
- check-docs-sync OK
