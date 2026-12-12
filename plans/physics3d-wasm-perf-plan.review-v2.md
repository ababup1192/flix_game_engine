# レビュー v2: 3D 剛体物理ソルバ パフォーマンス改善計画（v2）

対象: /Users/abab/Desktop/flix_game_engine/plans/physics3d-wasm-perf-plan.md
前回: /Users/abab/Desktop/flix_game_engine/plans/physics3d-wasm-perf-plan.review.md

## 総評

前回の指摘は全部反映されている。計測を先にする流れ、指紋が変わる物と変わらない物を分ける形、API を足す前に相談する点、どれも良い。
`Settings#solverSubsteps` が既に公開の欄だという指摘（2 節の 1）は正しい（/Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d.flix:15）。
採点は 75 点ほど。下の 1〜3 を直せば 85 点以上になる見込み。

## 直す所

### 1. 4.2 の擬似コードは直す所を取り違えている（指紋も変わりうる）

- `sweepFrom` の中の `pairOf` 呼び出しは、後ろに `;` と自分への再帰が続くので、もともと末尾呼び出しではない。Thunk になるのは `pairOf` の方で、本文の最後が `pushPoints(...)` で終わっている所。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:429（`sweepFrom`）
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:447（`pairOf`）
- 直し方は `pairOf` の末尾を呼び出しでない式にする（`pushPoints(...); ()`）だけで良い。`sweepFrom` を書き直す必要はない。
- 擬似コードは打ち切りの条件を `leftOf(box, b) > rightA`（Float64 の比較）に替えている。今の打ち切りは左端を刻んだ Int64 の鍵（`leftStep`）で比べていて、Float64 に替えると拾う組が変わりうる。そうなると指紋が変わり、「指紋不変」の節に入らない。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:385（`leftStep`）
- 組を挙げる順番もソルバ（Gauss-Seidel）の結果に効く。順番は 1 つも変えないと書いておく。

### 2. 4.3 の「遅い接触は島をつながない」は、起きると眠るを繰り返す危険がある

- 起きている動く体の AABB が眠った体の AABB に触れると、その眠った島を丸ごと起こす（`touchedGroups`）。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:291
- 山の下の方だけを先に眠らせると、上に載って起きている体は下の体に触れ続けているので、次の刻みですぐ起こす。眠らせては起こすのを毎刻み繰り返し、遅くなる恐れがある（`movingStep` は起こした後に自分をもう一度呼ぶので、その分も重い）。
- 案として残すなら、次のどれかと組で書く:
  - 起こす判定を「触れている」から「近づく速さがしきい値を超えた」に替える。
  - 眠った体を、起きている体から見て動かない体として扱う（Box2D・Bullet などで一般的なやり方）。ただし `activeIndices` と `touchedGroups` の両方を替えることになり、大きな変更。
- その前に Step 1 で「1 秒に起こした回数」も測っておくと、繰り返しが起きているかが分かる。

### 3. 4.4 の空間ハッシュは「指紋変化あり」へ移す

- 鍵を `(min << 32) | max` にそろえても、ソルバへ渡す組の順番は SAP の走査順と変わる。Gauss-Seidel は順番で結果が変わるので、JVM と WASM は一致したままでも、今の指紋とは一致しない。
- 3 節の表の「100% 維持（JVM/WASM ビット一致）」も、「JVM と WASM の一致は守る。今の指紋と一致し続けるのは 4.2 だけ」と書き分ける。

## 小さい所

- **4.1 の測り方**: `PhysicsWorld3d.step` は純粋な関数なので、中に時計（IO）を入れると公開の型が変わる。次のどちらで測るかを書いておく。
  - (a) JVM は JFR か async-profiler、WASM はブラウザの DevTools の Performance で、関数ごとの時間を見る（engine を触らない）。
  - (b) bench の中で `Internal.Step` の工程を 1 つずつ呼ぶ、測るための写しを作る（engine の外）。
  - 規模の数（`awake`・`maxIsland`・`contacts`）は bench が `Internal.Data` から直に読めるので、engine を替えずに出せる。
- **4.4 の着手の条件「15% 以上」**: 根拠を 1 行書く（例: 15% を消しても 29.8 ms → 25 ms で 60 fps に届かない、など）。そもそも 60 fps に要る `upd` の目標（前の版にあった 14 ms 未満）が v2 で消えているので、完了の条件として戻す。
- **1.1 の `/tmp/fge_live_physics3d`**: 消える場所なので、参考値だと書いてあるのは良い。数字を比べるのは `bench/physics3d` だけにする、と 5 節にも書いておく。
- **2 節の行番号**: `Step.flix:47-48` は `solveActive` の中なので、名前（`PhysicsWorld3d.Internal.Step.solveActive`）で書く方が、コードが動いても辿れる。
