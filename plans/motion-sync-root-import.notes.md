# motion-sync-root-import 設計レビューの引き継ぎ

確かめに使った Python: `/private/tmp/claude-501/s/302084936507/scratchpad/review/`（sync.py・fk.py・st.py・survey.py。消えてよい）

## 調べる
- 手元のゲームの、動きが入った glb は全部、根のジョイントが腰（Mixamo の Hips・gait-gallery の pelvis）。移動だけの根を持つ物は無い。
- `CharacterBody3d.moveAndSlide` は motion の y を使わない。
- glb の読み込みは Worker 用の `Gltf.Internal.Codec` でも運ぶ。クリップに欄を足すなら両方。
- `World.walked` は動作の移動を毎コマ「今の向き − 動作の中で回った量」で回す。

## 数値で確かめる
- 100STYLE の歩き・走り 200 本: 左右交互 189、そのうち最初の印が右足 94。歩きと走りが両方交互の 93 組のうち 40 組で最初の足が食い違う。
- `World.walked` の移動と案の `between` の移動は同じ式（差 1e-15）。「横へ流れる」は起きない。
- 半々で混ぜた時の接地の滑り（足ごとの中央値の中央）: Walker 0.057 → 案 0.040 m/秒。0 にはならない。
- 書き出した後の足先の滑り: 369 本の足のうち 105 本で 90% 点が 0.05 m/秒を超える（一番低い所から 4 mm 以内を接地とした粗い測り）。

## 採点
- 56 点。先に直す物: 最初の足の指定・extract の前提と座標・上下の移動・duration・between の端。

# 2 回目のレビュー（84 点）

- 確かめた物: r2.py（first で回す make・timeSpanAt・compose と worldOffset の符号・float32 の長さ）・sens.py（混合の滑りが測り方でどう変わるか）。
- glb の時刻は float32。最後のキーを duration ちょうどに書くと、300 本中 132 本で float32 の長さをわずかに超え、`RootMotion.make` が断る。
- `first` の名前が 1 サイクルに 2 つあると、クリップの切り出し位置で組になるかが変わる（TogetherStep: first = left なら組になり、right なら断られる）。
- 混合の滑りの中央（案）は接地の幅で変わる: 4 mm で 0.050・10 mm で 0.040・20 mm で 0.037 m/秒。線 0.045 は測り方を固定しないと意味が無い。
- Model3d を組み立てている所の数え上げは未確認（usages は java を起こすので流していない）。

# 段 A の実装レビュー

- a.py で `SyncTrack.advance` を写して確かめた。位相が 1e16 以上・重みの和が無限大になる時は、区間の長さが 0 になり walk が終わらない（dt = 0 でも）。普通の値では問題なし。
- 印を duration 以上で Err にするのは妥当。案の「SyncTrack の印も同じ幅で丸める」の方を直す。
