# レビュー v3: 3D 剛体物理ソルバ パフォーマンス改善計画（v3）

対象: /Users/abab/Desktop/flix_game_engine/plans/physics3d-wasm-perf-plan.md
前回: /Users/abab/Desktop/flix_game_engine/plans/physics3d-wasm-perf-plan.review-v2.md

## 総評

v2 の指摘は全部反映されている。採点は 85 点ほど。Step 1〜3 はこのまま着手できる。
4.3 の擬似コードに 1 つ大きな穴があるので、Step 4 に入る前に直す。

## 直す所

### 1. 4.3 の「起こす判定の厳格化」だけだと、遅い体が眠った体をすり抜ける

- 眠った体は `activeIndices` から外れていて、組を挙げる対象にもソルバにも入らない。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:79（`activeIndices`）
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:291（`touchedGroups`）
- `shouldWakeSleeper` のように「速い時だけ起こす」と、ゆっくり降りてきた体は眠った体を起こさず、当たりも取られないまま、すり抜けて沈む。
- なので選択肢 1（起こす判定を厳しくする）は単独では使えない。選択肢 2（眠った体を動かない体として当たりに入れる）とセットにする必要がある。計画の「どちらか」を「2 を土台にして、1 はその上に足す物」に書き直す。
- 選択肢 2 を入れると、組を挙げる対象に眠った体が加わるので Broadphase の数が増える。眠った体の AABB の控え（`buildCache`）を使えるかも検討に入れる。
  - /Users/abab/Desktop/flix_game_engine/engine_world/src/PhysicsWorld3d/Internal/Step.flix:240（`buildCache`）

## 小さい所

- **完了の条件の「`upd`」**: bench が出すのは「1 刻みの ms」で、区間（0〜1 s・1〜4 s・4 s 以降）ごとの p50・p95・最大。どの区間の p50 か（山が崩れる 1〜4 s が一番重い見込み）を書く。処理落ちを見るなら p95 も条件に入れる方が良い。
- **`wakesPerSec` の出し方**: `Data` に起こした回数の欄は無い。bench が刻みの前後で眠りの欄を比べて数える、と書いておく（engine は触らない）。
- **4.4 の着手の条件**: 「20% 以上」と、理由の「10〜15% 未満なら」の数字がそろっていない。どちらかにそろえる。
- **1.2 のリンク**: `file:///` の形は他の人の手元では開けない。`bench/physics3d/src/PhysicsBench.flix` のような repo からの相対パスにする。
