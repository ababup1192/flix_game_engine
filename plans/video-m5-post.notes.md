# video-m5-post 引き継ぎメモ

## 段 1 実装（済）
- VideoOut: tapeCode の scene=None で scene=buildFrame#items+static・passes=buildFrame#plan・bare=sceneLayers の world+hud+static を渡す。
- 非 pub の writeTapeWith・BareOf・writeSoftBare を足し、writeTape は passes=None・bare=None で委ねる。writeFramesWith は bare を受け、Soft へ落ちる 4 か所で writeSoftBare を呼ぶ。
- 方針変更（人の決定）: SoftRaster の道では Pass と ps_ を外し bare の絵で塗る。外す時は `[video] GPU で塗らないので後がけ（PostStack）を載せずに撮る` を 1 行。
- 雛形 3D の FlowVideo は scene=None。docs/flow.md・TapeSpec#scene の doc・計画 3 節を更新。
## 段 2 確かめ・測り
- GPU(make tape ffv1) の ramp コマ(236): 前 YAVG133.44/SAT23.87 → 後 112.01/22.96。静止画 112.61/22.96。
- --cpu: 知らせ 1 行が出る。前後差 YAVG 平均 3.7（下の HUD 帯が後で出る。静止画にも有る帯で、前の手組み scene が HUD の visible を持たず出ていなかった）。
- 時間: GPU make tape 前 4 秒・後 6 秒。--cpu clip 前 2 秒(キャッシュ当たり)・後 19 秒(冷え)。2D tape.flow 30 コマ前後同じ。
