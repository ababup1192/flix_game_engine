# レビュー: 3D 剛体物理ソルバ（WASM-GC）パフォーマンス改善計画

対象: /Users/abab/Desktop/flix_game_engine/plans/physics3d-wasm-perf-plan.md
突き合わせたコード: `PhysicsWorld3d.Internal.Step`・`PhysicsWorld3d.Internal.Solver`・`PhysicsWorld3d.Internal.Data`・`bench/physics3d`

## 総評

- 方針（案 A = 純 Flix のまま、JVM と WASM の決定論を守る）は妥当。案 B・C を後回しにする判断も賛成。
- ただし「4 大原因」は工程ごとの実測ではなく推測で、コードと合わない所がある。工程を替える前に内訳を測るべき。

## コードと合わない所

### 1. Broadphase が Narrowphase を増やしている、という説明は当たらない

- `sweepFrom` は X 軸で候補を挙げた後、`overlapsAabb` で 3 軸とも AABB が重なるか確かめる。SAT 判定（`collideBoxes`）へ進むのは本当に重なっている組だけ。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:429（`sweepFrom`）
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:441（`overlapsAabb`）
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:447（`pairOf`）
- X 軸だけで絞る弱さが出るのは、安い AABB 判定の回数（ざっと見積もって 1 フレーム十数万回）だけ。3D 空間ハッシュに替えても、計画が言う程は速くならない見込み。
- 計画の「Narrowphase の OBB-OBB（SAT）判定が激増」は書き直す。

### 2. Step 2 で指紋（stateHash）が変わらないのは、箱だけの場面に限る

- 球の `refreshInertia` を飛ばすと、R·diag·Rᵀ の浮動小数点の丸めが変わって値がずれる。ベンチは箱だけなので指紋はそのままだが、球を含む場面では変わる。
- 「角速度がほぼ 0 の体は飛ばす」は、しきい値で結果が変わるので指紋が変わる。
- `refreshInertia` は 3×3 の掛け算で、2,200 体 × substep 4 回でも 1 ms に届かない見込み。効き目の割に決定論の危険の方が大きい。
  - 本体: /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Solver.flix:36
  - 呼ぶ所: /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Solver.flix:324（`integrateOne` の末尾）・/Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:127（`packAll`）

### 3. `sleepAfter` は設定ではなく固定値

- `def sleepAfter(): Float64 = 0.5` で、Settings の欄ではない。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:12
- `fastSettings()` や眠りの時間を出すと、公開 API が変わる engine の拡張になる。決まりどおり実装の前に相談する。
  - 既定の設定: /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Data.flix:56

### 4. A-2（コピーをやめる）の効き目は小さい見込み

- `MutList.toVector` のコピーは接触点 1 万点で約 10 万個の Float64。1 ms に届かない見込み。
- `d#state`・`d#prev` を Vector から Array へ戻す往復は、巻き戻しのために Data を不変に保つ所で、外せない。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:35（`solveActive`）
- やる価値はあるが、「主因の 1 つ」と書くのは言い過ぎ。

### 5. Warm Start のソートと二分探索も小さい見込み

- 組 3 千個のソートと、1 万点 × 約 12 回の比較。主因ではない。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Solver.flix:105（`sortedKeys`）
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Solver.flix:111（`warmOf`）

## 計画に書かれていない有力な原因

### A. 大きな島が眠れない

- 眠るのは島単位（`markBusy`）。山積みは全部つながって 1 つの島になりやすく、1 個でも揺れていると全体が起きたままになる。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:195（`markBusy`）
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:203（`markSleeping`）
- 2,200 体で `upd` が 29.8 ms から下がらないのは、これで説明が付くかもしれない。起きている体の数と、一番大きい島の大きさを Telemetry に出して確かめる。

### B. ループの末尾呼び出しの重さ

- ループの末尾で別の関数を呼ぶと、続き（Thunk）を返す形になって JIT が効かなくなる（既知の落とし穴）。
  - /Users/abab/Desktop/flix_game_engine/docs/performance.md:761
- `pairOf` は末尾で `pushPoints` を呼んでいて、この形に当たる。Solver の他のループも同じ形がないか見る。WASM（TeaVM）でも同じように重いかは確かめていない。

### C. ソルバの回数（接触点の数 × substep の回数）

- 一番効いていそうな所。`substeps = 2` を選べるようにするのが最も効く見込みだが、API が変わる（上の 3 を見る）。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Solver.flix:61（`solveStep`）
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Solver.flix:258（`substepLoop`）

## 実測データについて

- 750 体で `bld` 11.6 ms、1,650 体で 2.7 ms と、体が増えて下がっている。測り方がぶれていないか確かめる。
- 計画が使った `PhysicsDrop` デモはこのリポジトリの中に見つからなかった。再現できる測り方として `bench/physics3d`（2,000 体の α・β）を基準にする。
  - /Users/abab/Desktop/flix_game_engine/bench/physics3d/src/PhysicsBench.flix
  - /Users/abab/Desktop/flix_game_engine/bench/physics3d/Makefile
- ベンチの頭のコメントが指す `plans/physics3d.md` は無い。

## ロードマップの直し方（提案）

1. **Step 1 を広げる**: p50・p95・指紋に加えて、工程ごとの内訳（Broadphase・Narrowphase・`prepare`・substep のループ・控えの作成・眠りの処理）と、起きている体の数・一番大きい島の大きさ・接触点の数を JVM と WASM の両方で出す。
2. 内訳を見てから Step 2〜4 の順番を決め直す。候補の順番の見込み: ソルバの回数 > 島の眠り > 末尾呼び出し > Broadphase > コピーをやめる・慣性の作り直しを飛ばす。
3. 指紋が変わる変更（慣性の作り直しを飛ばす・substep・眠りのしきい値）と変わらない変更を分けて入れ、計画にもそう書く。
4. Settings に欄やプリセットを足す物は、実装の前に相談する。
