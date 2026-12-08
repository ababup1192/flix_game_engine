## 12-08 調べ（web3d_stress）
- 本体は plans/web3d-stress.md。読むだけで、コード・門・Makefile は触っていない。
- 要点: 検査の道具（budget・startup・size・tree）は retro3d の名前を持たない。bench/scene3d に glb 6 本（skinned・MASK・doubleSided が全部そろう）と web.deferred・Worker 解き・+psx の web 版が既にあるが門に入っていない（query 無しの部屋だけ・記録の materialShapes は 2 つで glb の形が無い）。よって新しい glb は不要（symlink で 0 MB）。
- 未確認: web-capture の URL の query・的を書いた時の wasm の大きさ・記録に skinned が入るか。
- 次: 人が plans/web3d-stress.md §7 を決める → 実装（3.5〜4.5 h）。
