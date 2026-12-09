# engine-less-writing 引き継ぎ
段 1（確かめる）: search prism/cylinder/pyramid/hitPlane/heightfield/tilemap3d = 0 件。Mesh3d は fromPolygons/fromArrays のみ。Ray3d は hitBox/Sphere/Capsule/Triangle/Mesh/Instance・pickNearest。UiWidget/UiMenu/Flex はあるが button 1 行は無い。notes の行数は合っている（Shapes 76・BoardCam 32・GameDoc 76）。
doc-schema の生成元は grep で見つからず（段 2 で実装担当が `bin/fge task doc-schema` から辿る）。
段 2: plans/engine-less-writing.md を書いた。次はレビュー役が点数を付ける。
段 2b（レビュー 68 点を受けた改訂）: 必ず直す 1〜5・直すとよい点を反映。box/cylinder(radiusTop)/annulus/plane・transformed（鏡で巻き反転）・Doc M0（JSON を seed から）＋ scaffold（docdef なし）・雛形 3D Shapes 載せ替え・synonyms は既存の組へ足す・見込みを 10〜12k tok へ。transcript の語は notes 由来で、実装担当が実測で足す。
段 2c（レビュー 84 点）: 原点は y 真ん中・plane の向き・M0 の中身の見積り・scaffold は Res が見つからなければ止める・見込み 9〜10k tok・薄い包みは消す。

## M1 実装（worktree less-writing-m1・commit 前）
- した事: `Ray3d.hitPlane(r, maxDistance, point, normal): Option[RayHit]`（engine/src/scene3d/Ray3d.flix）。新 mod `Mesh3dShapes`（engine/src/scene3d/Mesh3dShapes.flix・src/engine/scene3d へ symlink）: box・cylinder・cone・plane・transformed。テスト: TestRay3d に hitPlane 6 本・engine/test/TestMesh3dShapes.flix に 19 本。`bin/fge check` OK・`make test-engine` 1772 通過 0 失敗。
- 決めた事: 面の向きは hitTriangle と同じく来た側。cylinder の radius と radiusTop が両方 0 以下なら Nil（半径が負なら 0 扱い）。radius=0 の逆さ円錐も出せる（cone を 180° 回す形も doc に書いた）。transformed は 3 軸の行列式が負なら頂点の並びを逆にする。
- 残り: M2 annulus・M3 案内（guide の語・modules/engine.md・api-digest）。`make lint ONLY=layers` は索引（spans-resolved.refs.tsv）が無く落ちる（環境。覆いの検査は src 561 本・規則 38/38 で通っている）。
