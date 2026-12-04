# guide-3d-2 引き継ぎメモ
- 3d.md に 5 行: 色(Color.hex/rgb8)・環境光/霧/太陽の影(environment・fog・directionalShadow)・orbit(口は無い・forward から eye を組む)・三角形の向き(表は外から時計回り)・Mesh 作り直し(鍵は中身の hash)。test-flow.md に Doc の色の欄(DocField.hex/int/range/label)。
- bin/fge guide の短い問い(3 語以下)は synonym(色→グラデーション等)で空の行が先に出る。色・カラー・Color を行に足して 2 位へ。「Mesh 作り直し」は 16 位(作り直しの仮名切りで負ける・Mesh rebuild/更新 cache なら 1 位)。
- staticGroup の行は 3d-perf に既にある(動かない物・毎コマ呼ばない・外す物は withoutItems)ので足さず。
