# 3D 剛体物理ソルバ（WASM-GC）パフォーマンス改善計画（v3.2）

> レビュー v1〜v3（`plans/physics3d-wasm-perf-plan.review*.md`）および設計原則を反映。
> **設計原則（Pit of Success）**:
> - **AI やゲーム作者が意識せず普通に `PhysicsWorld3d.settings()` を使うだけで既定のまま速い** 作りにする。
> - `fastSettings()` のような「速くするための選択肢・モード切替」は作らない（選択肢を増やさず、むしろ狭める・無くす）。
> - **「推測で工程を書き換えず、engine を純粋のまま保った計測で内訳を確定し、指紋（`stateHash`）不変の最適化から順に入れる」**。

---

## 1. 現状の実測と基準ベンチマーク

### 1.1 ライブエディタ Telemetry（参考値・一時デモ）
一時デモ（`/tmp/fge_live_physics3d`）の `GET /diag` 計測で、処理落ちの主因は Web / エディタ UI（`ui 0.1〜0.2ms`）や GPU 描画（`sub 1.3〜3.0ms`）ではなく **エンジン側の `updateMs`（`PhysicsWorld3d.step`）** であることが確認できた。

| タイミング | FPS | `upd`（物理） | `bld`（3D 構築） | `sub`（GPU） | `scrub` | `ui` |
|---|---:|---:|---:|---:|---:|---:|
| 開始 3 秒（約 750 体） | **60 fps** | 3.8 ms | 11.6 ms（※初回ウォームアップ含む） | 1.3 ms | — | 0.2 ms |
| 12 秒（約 1,650 体） | **42 fps** | **19.5 ms** | 2.7 ms | 2.2 ms | — | 0.2 ms |
| Space×3 後（約 2,200 体） | **31 fps** | **29.8 ms** | 1.7 ms | 3.0 ms | 15〜19 ms | 0.1 ms |

### 1.2 再現可能な公式ベースライン（本リポジトリ内）
数値の前後比較は一時デモではなく、リポジトリ内の **`bench/physics3d`**（`bench/physics3d/src/PhysicsBench.flix`・2,000 体 α / β シナリオ）だけで行う。

---

## 2. 想定ボトルネック候補（コード照合済み・優先度見込み順）

正確な比率は Step 1 の計測で確定する。

1. **ソルバ反復コスト（接触点数 × `solverSubsteps`）**（`PhysicsWorld3d.Internal.Solver.solveStep` / `substepLoop`）
   - 2,000 体規模の山積みでは接触点が数千〜1 万点に達し、既定 `solverSubsteps = 4` で毎フレーム `solve + relax` を 4 往復する。最も寄与が大きい見込み。
   - `Settings#solverSubsteps` は既に公開レコード欄として存在するため（`PhysicsWorld3d.flix`）、呼び出し側で `2` を選ぶことは既存 API のまま可能。
2. **巨大な 1 つの島が眠れない**（`PhysicsWorld3d.Internal.Step.markBusy` / `markSleeping` / `touchedGroups`）
   - スリープ判定が島（連結成分）単位のため、山積みされた 2,000 体が 1 つの巨大島になり、上層の 1 個でも揺れていると下層全体が起きたまま毎フレーム全計算される可能性が高い。
3. **ホットループ末尾の非自己末尾呼び出し（Thunk 化）**（`docs/performance.md`、`PhysicsWorld3d.Internal.Step.pairOf` など）
   - `pairOf` の本文末尾が `pushPoints(...)` 呼び出しで終わっており、Thunk 返しになり JIT が効きにくくなる既知の落とし穴に当たる。`Step` / `Solver` 全体の同形箇所を洗い出し、JVM・TeaVM WASM 両方で効き目を測る。
4. **Broadphase（X 軸 SAP の AABB 判定回数）**（`PhysicsWorld3d.Internal.Step.sweepFrom` / `overlapsAabb`）
   - `sweepFrom` は `overlapsAabb` で 3 軸チェックしてから `collideBoxes`（SAT）へ進むため、SAT 判定は増えない。増えるのは安価な AABB 判定回数のみ。
5. **補助的（寄与は小さい見込み・< 1ms）**:
   - `PhysicsWorld3d.Internal.Step.solveActive` 内の `MutList.toVector` 中間コピー（`d#state` / `d#prev` の `Vector <-> Array` 往復は不変 `Data` と巻き戻し維持のため必須）。
   - Warm Start の `PhysicsWorld3d.Internal.Solver.sortedKeys` / `warmOf`。
   - ~~`refreshInertia` スキップ~~ → **不採用**（球・低速体で浮動小数点丸めが変わり `stateHash` がずれる割に効き目が < 1ms）。

---

## 3. 解決アプローチの比較（⭐️ が推し案）

| 案 | 概要 | 決定論（JVM/WASM 一致・現行指紋） | 実装コスト | ブラウザ制約 |
|---|---|---|---:|---|
| **⭐️ 案 A（推し）** | **純 Flix のまま計測駆動で最適化（内訳計測 → 末尾 Thunk 解消・島スリープ改善・ソルバ調整・必要時 Broadphase）** | **JVM/WASM 一致は 100% 維持**（※現行 `stateHash` と一致し続けるのは 4.2 のみ） | 中 | なし |
| **案 B** | **Web Worker 並列化（物理ステップを別スレッドへ）** | 維持可能（同期設計が必要） | 高 | **COOP/COEP ヘッダ必須** |
| **案 C** | **WebGPU Compute / 外部 WASM 物理（Rapier3D 等）委譲** | **低下**（スナップショット肥大・JVM 不一致） | 非常に高 | WebGPU / 外部バイナリ依存 |

---

## 4. ⭐️ 案 A の具体的アプローチと擬似コード

変更は **「現行の指紋（`stateHash`）が 1 ビットも変わらない最適化（4.2）」** と **「JVM/WASM ビット一致は守るが現行指紋とは変わりうる改善（4.3・4.4）」** に厳格に分離して別コミットで入れる。

### 4.1 Step 1: 工程別プロファイル計測（engine を純粋のまま保つ）
`PhysicsWorld3d.step` は純粋関数なので中に時計（`IO`）は入れず、以下の 2 本立てで計測する：
- **(a) 関数別の時間内訳（engine 無変更）**:
  - JVM: JFR または `async-profiler` で `bench/physics3d` の関数別 CPU 時間を採取
  - WASM: ブラウザ DevTools の Performance プロファイラで関数別時間を採取
  - （必要なら `bench/physics3d` 側に `Internal.Step` の各工程を呼ぶ計測用写しを置く。engine 本体は触らない）
- **(b) 規模指標（`bench/physics3d` が `PhysicsWorld3d.Internal.Data` から直接出力・engine 無変更）**:
  - `awake`（起きている体数）・`maxIsland`（最大島サイズ）・`contacts`（接触点数）
  - **`wakesPerSec`（1 秒に起こした回数）**: `Data` に専用カウンタ欄は足さず、`bench/physics3d` が 1 刻み前後の `d#asleep` を比較して `true -> false` の遷移数を数える。

### 4.2 【現行指紋と完全一致】ホットループの末尾 Thunk 解消・中間コピー削減
- `sweepFrom` の打ち切り条件（`leftStep` の `Int64` 鍵比較）や **ペアを挙げる順番は 1 つも変えない**（Gauss-Seidel の結果と現行 `stateHash` を完全維持）。
- 直す対象は **`pairOf` の末尾で `pushPoints(...)` を直接返している箇所**（および `Solver` 内の同形の非自己末尾呼び出し）で、末尾を `Unit` 値で終えて Thunk 化を防ぐ。

```flix
// PhysicsWorld3d.Internal.Step.pairOf（末尾 Thunk 解消のみ・走査順も leftStep も一切変えない）
def pairOf(..., a: Int32, b: Int32): Unit \ r =
    ...
    // 変更前: pushPoints(out, ...)          ← 非自己末尾呼び出しで Thunk 化
    // 変更後: 末尾を () で終えて Thunk を防ぐ
    pushPoints(out, ...);
    ()
```

### 4.3 【指紋変化あり・JVM/WASM 一致は維持】巨大島スリープ改善・ソルバ調整
Step 1 で `awake` / `maxIsland` / `wakesPerSec` や `substepLoop` が支配的だった場合に実施する。

- **島スリープ改善の注意点（すり抜け防止＋起きる↔眠るの振動防止）**:
  - 現行の `activeIndices` は眠った体を除外し、`touchedGroups` は AABB 接触だけで眠った島を丸ごと起こす。
  - **「速い時だけ起こす」単独は不可**: 眠った体が `activeIndices` から外れたまま起床条件だけを厳しくすると、ゆっくり降りてきた体が眠った体を起こさず当たり判定も取られずに**すり抜けて沈む**。
  - したがって、島スリープへ手を入れる場合は必ず **土台（静的扱い）＋その上の起床条件** の 2 段構成で設計する：
    1. **土台（必須）— 眠った体の静的扱い（Box2D / Bullet 流儀）**: 起きている体から見て眠った体を「動かない体」として当たり判定・ソルバへ参加させ、すり抜けを防ぐ（`activeIndices`・`touchedGroups` の変更を伴う大変更）。Broadphase 対象が増える分のコストは、既存の眠った体 AABB 控え（`PhysicsWorld3d.Internal.Step.buildCache`）の活用を検討する。
    2. **上乗せ — 起床判定の厳格化**: 土台 1 によりすり抜けを防いだ上で、接近する相対速度がしきい値を超えた接触だけ島を起こす（振動防止）。
- **ソルバ反復の扱い（選択肢を増やさない）**:
  - `fastSettings()` のような別プリセットや新規の `Settings` 欄は作らない。
  - 既定の `PhysicsWorld3d.settings()` のままで目標（`1〜4 s` 区間 WASM p50 < 14 ms / p95 < 16.6 ms）を達成することを最優先とし、どうしても既定 `solverSubsteps` の見直しが必要な場合も「設定を増やす」のではなく**既定値自体の妥当性・内部実装の効率化**で解決する。

```flix
// 土台（眠った体を動かない体として当たりへ入れた状態）の上に乗せる起床判定のイメージ
def shouldWakeSleeper(bs: Array[Float64, r], dynIdx: Int32, wakeSpeedSq: Float64): Bool \ r =
    let o = dynIdx * bStride();
    let vx = Array.get(o + 7, bs);
    let vy = Array.get(o + 8, bs);
    let vz = Array.get(o + 9, bs);
    // 遅い接触は「静的な床」として衝突解決のみ行い、速い衝突だけ眠った島を起こす
    vx * vx + vy * vy + vz * vz > wakeSpeedSq
```

### 4.4 【指紋変化あり・条件付き】3D 空間ハッシュ Broadphase
- **位置づけ**: ペアの走査順が SAP と変わるため、Gauss-Seidel の結果が変わり **現行 `stateHash` とは一致しない**（JVM と WASM の一致は `(min(a,b) << 32) | max(a,b)` ソートで維持）。
- **着手条件**: Step 1 で Broadphase（`sweepFrom` / `overlapsAabb`）が全体の **20% 以上** を占め、かつ 4.2・4.3 だけでは完了目標に届かない場合のみ着手する（Broadphase が **20% 未満** なら、仮に全削減しても 29.8 ms → 24 ms 前後で 60fps に届かず費用対効果が低いため）。

---

## 5. 実装ロードマップと完了条件

- **完了条件（数値比較は `bench/physics3d` の 2,000 体 α・β のみで判定）**:
  - `bench/physics3d` が出力する区間別 1 刻み時間（`0〜1 s` / `1〜4 s` / `4 s 以降`）のうち **最重区間（`1〜4 s`）で WASM p50 < 14 ms かつ p95 < 16.6 ms**（60fps 予算内）。
  - 全シナリオで **JVM と WASM の `stateHash` が完全一致** すること。

1. **Step 1（工程別計測 — 最優先）**: `bench/physics3d`（2,000 体 α/β）で p50 / p95 / `stateHash`、関数別プロファイル（JVM: JFR or async-profiler / WASM: DevTools Performance）、および `awake`・`maxIsland`・`contacts`・`wakesPerSec` を採取する。 → **完了**
2. **Step 2（優先順位の確定）**: Step 1 の実測表から実際に効く順を確定する（見込み順: ソルバ回数 ＞ 島の眠り ＞ 末尾 Thunk 解消 ＞ Broadphase ＞ 中間コピー削減）。 → **完了**
3. **Step 3（現行指紋不変の最適化）**: 4.2（`pairOf` 等の末尾 Thunk 解消・中間コピー削減）を実装し、`make test-engine_world` と `bench/physics3d` の **現行 `stateHash` 完全一致** を確認する。 → **完了（`ec9572983`・JVM -13〜16%、`stateHash` 100% 一致）**
4. **Step 4（指紋変化ありの内部最適化）**: 実測で必要と判断された 4.3（島スリープ 2 段構成）を**公開 API・選択肢を一切増やさずエンジン内部のみで**実施する。改善後の `bench/physics3d`（既定 `settings()` のまま）p50 / p95 と JVM/WASM 指紋一致を記録して完了する。 → **完了（下記実測で目標達成のため 4.4 空間ハッシュは不要）**

---

## 6. 完了実測（`bench/physics3d`・2,000 体・既定 `PhysicsWorld3d.settings()`）

### 6.1 JVM 比較（Before → Step 3 → Step 4）
| シナリオ・区間 | Before (p50 / p95) | Step 3 Thunk 除去 | **Step 4 2 段階ローカル眠り** | `awake720` (Before → After) |
|---|---:|---:|---:|---:|
| `alpha` `1-4s` | 5.31 / 8.72 ms | 4.67 / 7.58 ms | **4.79 / 8.10 ms** | `1,917 → 0`（step 474） |
| `alpha` `4s-` | 8.91 / 9.57 ms | 7.62 / 8.02 ms | **0.0001 / 7.01 ms** | — |
| `beta` `1-4s` | 8.25 / 9.08 ms | 7.31 / 7.74 ms | **6.02 / 7.91 ms** | `1,914 → 0`（step 489） |
| `beta` `4s-` | 8.60 / 9.24 ms | 7.38 / 7.79 ms | **0.041 / 1.03 ms** | — |
| `gamma2` `1-4s` | 8.48 / 9.14 ms | 7.25 / 7.63 ms | **0.088 / 0.39 ms** | `awake60: 1,915 → 2` |

### 6.2 WASM-GC（Headless Chrome）実測と JVM/WASM 決定論一致
| シナリオ | 最重区間 (`1-4s`) WASM p50 (目標 `< 14 ms`) | 最重区間 (`1-4s`) WASM p95 (目標 `< 16.6 ms`) | `4s-` WASM p50 / p95 | JVM == WASM `stateHash` |
|---|---:|---:|---:|---|
| **`alpha`** | **9.50 ms** ✅ | **15.60 ms** ✅ | 0.00 / 13.10 ms | `-8482586906876043086`（完全一致 ✅） |
| **`beta`** | **11.20 ms** ✅ | **15.40 ms** ✅ | 0.00 / 2.20 ms | `-2966851751167725443`（完全一致 ✅） |
| **`gamma1`** | **0.10 ms** ✅ | **0.20 ms** ✅ | 0.10 / 0.20 ms | `-459071649785248616`（完全一致 ✅） |
| **`gamma2`** | **0.20 ms** ✅ | **0.90 ms** ✅ | 0.00 / 0.00 ms | `-6971469703882039514`（完全一致 ✅） |
| **`small`** (300/600/900) | — | — | — | 全 3 地点完全一致 ✅ |
