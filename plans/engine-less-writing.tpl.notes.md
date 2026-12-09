# 段 4 引き継ぎメモ（雛形 3D の載せ替え）

- 状態: 実装済み・未 commit・**画素の差で止めた**（reference は更新していない）。
- Shapes.flix 61 行 → 36 行。消した: frustum・box・slab。残した: v・color・jitter・facing・flat・disc（disc は Mesh3dShapes に無い扇。WhyNot 1 行つき）。
- Level.flix: 呼ぶ側が `Mesh3dShapes.transformed(at(...), cylinder/box(...))` で置く。`at`（translate × rotateY）と `shade`（Rgb→Color）を private で足した。frustum は yaw - pi/2 を渡す（ringPoint が +X 始まりで旧 +Z 始まりと 90° ずれるため）。
- md: agents-pack/AGENTS.core.md の「3D の形」行を直した。templates/game-starter{,-3d}/AGENTS.local.md の guide 行を汎用に直した。3D の AGENTS.local.md に shape.json の行は無かった。
- 確かめ: /private/tmp/claude-501/s/836985953111/scratchpad/tplcheck-3d（new-game）で check OK・test PASS・render --all 通った。基準の絵は同 scratchpad の basepng（HEAD の Level/Shapes で描いた物。reference の SHA と一致）。
- 画素差（旧→新 / 960x600）: main 86022・quit 68240・ramp 32274・walk 84099・title 88519。差が 24/255 を超える画素は 2〜13 だけ（位置・向きは合っている）。原因は旧の面ごとの明るさ（jitter・面の向き別 k）が Mesh3dShapes にはなく単色になる点。
- 次の手: 人が (a) 差を許して reference-update、(b) 単色が嫌なら Level 側で面ごとの色を足す、を決める。
