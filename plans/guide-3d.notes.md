# guide-3d 引き継ぎメモ
- 足した 5 行: 3d.md に 3 行（場面の最小の組み方・地形/ブロック/チャンクを Mesh3d.fromArrays で・クリックで選ぶ screenPointToRay）、input-platform.md に run.sh、check.md に bin/fge task doc-schema。
- 担当の Island.pick は自前の格子の DDA。engine の口は Camera3d.screenPointToRay + Ray3d.nearestInstance/pickNearest/pointAt。
- guide は cwd の agents-pack を読む（engine 直下で引ける・出力は [guide:節] の行）。
- 確かめ: 前→後は voxel・チャンク・raycast・クリック・doc-schema・run.sh が 1 件目。
