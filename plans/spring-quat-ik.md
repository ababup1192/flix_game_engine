# 向きの計算・目標を追うばね・2 本骨の IK をエンジンへ足す

元の実装は `~/flix-games/dim-hall/src/`（`Turn`・`Spring`・`Rig`）。人の承認: 「計算 3 つを移す」（2026-12-25）。

## なぜ

- `Quat` に合成・逆・ベクトルの回転・2 つの向きをつなぐ回転が無い。`plugins/gait-motion` と dim-hall が同じ `mul` を自作している。
- 角度を -π〜π に収める同じ式が `third-person` プラグイン・UNDERROOT・EmberMarch・dim-hall に別々にある。
- `Curve.dampedSpring` は時刻から値を出す形。途中で動く目標を、速さを保ったまま追えない。
- IK の公開関数が無い。世界の向きから局所の姿勢を作る処理も `gait-motion`（`localPose`）と dim-hall（`Rig.poseOf`）が別々に持つ。
- 同じ計算はほかに `Vfx3d.shortestRotation`・`SpringBone.rotation`（向きから向き）・`Rig2d.stepSpring`（ばね）にもある。

## 足す口（どれも純粋。既存の口は変えない）

### 1. `Num`（engine/core）

```flix
/// 角（ラジアン）を −π 以上 π 未満へ折り返す。
pub def wrapAngle(a: Float64): Float64
/// 角 a から b への近い側の回り（ラジアン。−π 以上 π 未満）。a + angleDelta(a, b) は b と同じ向き。
pub def angleDelta(a: Float64, b: Float64): Float64
```

式: `let r = wrapTo(tau, a + pi) - pi; if (r >= pi) -pi else r`。素の `a − τ·floor(…)` は大きい角で端を数 ulp はみ出す。

名前: Unity `Mathf.DeltaAngle`・Godot `angle_difference`。`wrapTo(period, x)` は 0 以上 period 未満なので代わりにならない。

### 2. `Quat`（engine/scene3d）

```flix
/// b で回してから a で回す回転（toMat4(mul(a, b)) = Mat4.mul(toMat4(a), toMat4(b))）。
pub def mul(a: Quat, b: Quat): Quat
/// 逆の回転。q は長さ 1 として読む（toMat4 と同じ約束）。
pub def inverse(q: Quat): Quat
/// ベクトル v を q で回す。
pub def rotate(q: Quat, v: Vec3.Vec3): Vec3.Vec3
/// 向き a を向き b へ最短で回す回転（長さは問わない）。どちらかが長さ 0 なら identity。真逆なら a に垂直な軸で半周。
pub def rotationArc(a: Vec3.Vec3, b: Vec3.Vec3): Quat
```

名前: `mul` は `Mat4.mul` と同じ。`rotationArc` は Bevy の `from_rotation_arc`（Unity `FromToRotation`）。
長さ 1 に直した a・b で `1 + dot(a, b) < 1e-10` の時だけ真逆として扱う（ゆるいと、手前で軸が飛ぶ）。その時は長さ 1 に直した軸で `{ 軸, w = 0 }` を直に返す。
軸は、a の成分の絶対値が一番小さい座標軸との外積（どの向きでも長さが 0 にならない）。
`Rot2.mul` は先に回す方が左だが、`Quat.mul` は `Mat4.mul` に合わせて右が先。doc に 1 行書く。
四則と平方根だけなので JVM と wasm で同じ値になる。

yaw・pitch・tilt・forward は入れない。`fromAxisAngle` で書け、「どちらが前か」はゲームの約束。

### 3. `Spring`（engine_world・`Curve` の隣）

```flix
pub type alias State = { value = Float64, velocity = Float64 }
pub type alias State2 = { value = Vec2.Vec2, velocity = Vec2.Vec2 }
pub type alias State3 = { value = Vec3.Vec3, velocity = Vec3.Vec3 }
/// stiffness = 目標へ引く強さ（1/秒²）/ damping = 速さを抑える強さ（1/秒）。
pub type alias Settings = { stiffness = Float64, damping = Float64 }

pub def atRest(value: Float64): State      // atRest2・atRest3 も
/// 行き過ぎずに最も早く着く設定。halfLife = 止まった所から目標まで残り半分になる秒。
pub def critical(halfLife: Float64): Settings
/// 揺れの速さ hertz（1 秒の往復）と、収まりやすさ dampingRatio（1 で行き過ぎない・0 で揺れ続ける）から作る設定。
pub def fromFrequency(hertz: Float64, dampingRatio: Float64): Settings
pub def step(cfg: Settings, dt: Float64, target: Float64, s: State): State      // step2・step3 も
/// 角（ラジアン）を近い側から追う。value は折り返さず連続のまま返す。
pub def stepAngle(cfg: Settings, dt: Float64, target: Float64, s: State): State
```

- 引数順は `CameraRig.followDelta`・`SpringBone.step` と同じ（設定 → dt → target → 状態）。
- 運動方程式 `x'' = stiffness (target − x) − damping x'` を、1 コマの中で目標は動かないとして厳密に解く。
  行き過ぎる・ちょうど・行き過ぎない の 3 つを判別式で分ける。
- `step`・`step2`・`step3` の約束: 目標が同じなら dt を分けても値も速さも同じ（丸めを除く）。大きい dt でも発散しない。
  `stepAngle` は約束しない（途中で差が ±π をまたぐと回る側が変わる）。真後ろの目標では、わずかな揺れで回る側が入れ替わりうることも doc に書く。
- `critical(h)`: w = 1.6783469900166605 / h（(1 + u)e^−u = 1/2 の根）、stiffness = w²・damping = 2w。
- `fromFrequency(f, r)`: w = τf、stiffness = w²・damping = 2rw。
- 境目: `|stiffness − (damping/2)²| ≤ 1e-9 × (damping/2)²` ならちょうどの式。行き過ぎない側は根を −(d+h) と −k/(d+h) で求める。
- dt ≤ 0 なら元の state。stiffness・damping・hertz・dampingRatio の負は 0 と読む。halfLife は 0.0001 秒より短くしない。
- 目標が NaN・無限大なら、そのコマは動かさず元の state を返す（1 回入ると状態に残り続けるため。step2・step3 は成分ごと）。dt が NaN・無限大の時も同じ。
- 機種をまたいだビット一致は約束しない（`Float64.exp` が wasm で最下位ビットずれる）。`PhysicsWorld` へ渡す値に使わない、と doc に書く。sin・cos は `PortableMath`。

### 4. IK

`Ik3d`（新しい mod・engine/scene3d）:

```flix
/// root = 根元 / target = 先を届かせたい点 / upper・lower = 上と下の骨の長さ /
/// bend = 真ん中の関節を出す向き（長さは問わない）/ maxExtension = 伸ばしてよい割合（1 でまっすぐまで）。
pub type alias TwoBone = { root = Vec3.Vec3, target = Vec3.Vec3, upper = Float64, lower = Float64, bend = Vec3.Vec3, maxExtension = Float64 }
/// 真ん中の関節 mid と先 tip。届かない時は target の方へ伸ばせる所まで伸ばす。骨の長さは必ず保つ。
pub def solveTwoBone(i: TwoBone): { mid = Vec3.Vec3, tip = Vec3.Vec3 }
```

- 余弦定理。total = upper + lower として、root から先までの長さは `[max(|upper − lower|, 1e-6 × total), total × maxExtension]` へ収める。
  上限が下限を下回る時は下限を取る（骨の長さを保つ方を優先）。maxExtension は 1 より大きければ 1。
- 遠すぎる時は target の方へ伸ばす。近すぎる時は、target の方向のまま届く一番近い所に先を置く。どちらも骨の長さは変えない。
- upper・lower の負は 0 と読む。どちらかが 0 なら mid は root から上の骨の長さだけ target の方（total が 0 なら mid = tip = root）。
- root = target（差が 1e-9 × total 以下）なら、bend に垂直な向きを骨の向きに取る。bend も 0 なら下向き（−Y）。
- bend は長さ 1 に直してから骨の向きの成分を引く。残りの長さが 1e-6 以下なら平行とみなし、骨の向きに垂直な向きを 1 つ選ぶ。
- 結果は骨の長さを何倍しても同じ形になる（しきい値は全部が割合）。
- maxExtension は、伸び切る直前の膝の急な動きを抑える（1 でまっすぐまで。dim-hall は 0.998）。
- 点はどれも同じ座標なら何でもよい。ジョイントに使う時は rootTransform を掛ける前の座標で、ワールドの目標は `inverse(インスタンスの行列 × rootTransform)` で写す（doc に書く）。

`Skin3d`（既存）へ 2 つ:

```flix
/// ジョイントごとの「根からの向き」（回転だけを親から重ねた物。rootTransform と倍率は入らない）。
pub def jointWorldRotations(parents: Vector[Int32], local: Vector[JointPose]): Vector[Quat.Quat]
/// rotationOf が向きを返すジョイントの「根からの向き」がその値になるように、局所の姿勢 local の回転を直す。
/// ほかのジョイントは局所の回転のまま親に付いて回る。平行移動と倍率は変えない。
pub def withWorldRotations(parents: Vector[Int32], rotationOf: Int32 -> Option[Quat.Quat], local: Vector[JointPose]): Vector[JointPose]
```

- 式: 指定あり `local_i = inverse(W_親) × R_i`・`W_i = R_i`。指定なし `local_i` はそのまま・`W_i = W_親 × local_i`。根は `W_親 = identity`。
- R は入口で normalized する。`Map` で受けない（毎コマ・1 体ごとに呼ぶ。lint の core-tree-collections）。
- 返す長さは parents と同じ。local が短い分は単位の姿勢で埋め、親が自分より後ろなら親を identity とする（どちらも `jointWorlds` と同じ約束）。
- `jointWorlds` の行列の向きと一致するのは、祖先の倍率が一様で正の時だけ（非一様はせん断、負は鏡になる）。doc とテストに条件を書く。

アニメーションの上に IK をかける使用例（doc とテストに同じ物を 1 本）:

```flix
let world = Skin3d.jointWorlds(parents, local);          // 位置
let turns = Skin3d.jointWorldRotations(parents, local);  // 向き
let at = i -> Mat4.apply(Vector.get(i, world), Vec3.zero());
let r = Ik3d.solveTwoBone({ root = at(thigh), target = foot, upper = Vec3.length(Vec3.sub(at(shin), at(thigh))), lower = Vec3.length(Vec3.sub(at(ankle), at(shin))), bend = forward, maxExtension = 0.998 });
let q1 = Quat.mul(Quat.rotationArc(Vec3.sub(at(shin), at(thigh)), Vec3.sub(r#mid, at(thigh))), Vector.get(thigh, turns));
let q2 = Quat.mul(Quat.rotationArc(Vec3.sub(at(ankle), at(shin)), Vec3.sub(r#tip, r#mid)), Vector.get(shin, turns));
Skin3d.withWorldRotations(parents, i -> if (i == thigh) Some(q1) else if (i == shin) Some(q2) else if (i == ankle) Some(Vector.get(ankle, turns)) else None, local)
```

## 入れない物

- 骨 3 本以上の IK・足の接地・歩き・ロックオン（別の話）。
- 既存プラグイン（`gait-motion`・`third-person`）の書き換え。プラグインは古い版のエンジンへも入るので、新しい口に頼ると古い版で型検査が落ちる。次の版が出た後の別作業（`gait-motion`・`third-person`・`mesh-motion`・`rig2d`）。
- `Vfx3d.shortestRotation` の差し替え。しきい値と真逆の軸が違い、エフェクトの絵が変わりうるので、絵の比べを伴う別作業にする。
- `PortableMath.exp`。`docs/physics.md` はゲーム全体のビット一致を約束していないので、Spring は doc の明記で足りる。

## 直す場所

| ファイル | 中身 |
|---|---|
| `engine/src/core/Num.flix`・`engine/src/scene3d/Quat.flix`・`Skin3d.flix` | 関数を足す |
| `engine/src/scene3d/Ik3d.flix`・`engine_world/src/Spring.flix` | 新規 |
| `engine/test/`・`engine_world/test/` | テスト |
| `bin/lint-rules/layers.json`（要れば `scopes.json`） | `Spring`・`Ik3d` を並べる |
| `docs/modules/`・`docs/api-digest.md`・次の版の移行メモ | 逆引き・生成物・知らせ |

## テスト（What）

- Num: 端（π・−π とその隣の値・奇数 × π の近く）で必ず範囲内・angleDelta の近い側と符号。
- Quat: mul が行列の積と同じ・rotate が行列と同じ・inverse で元に戻る・rotationArc（任意・同じ・長さ違い・真逆を 3 軸・真逆の手前 1e-3〜1e-9 rad で b との差が 2e-5 rad 以内・長さ 0）。mul・rotate・rotationArc は値のビットを固定する（`TestPortableMath` と同じ流儀）。
- Spring: critical が halfLife で半分・行き過ぎない・dt を分けても値も速さも同じ（3 つの型）・大きい dt で発散しない・境目の前後で連続・dt ≤ 0・負の設定・halfLife ≤ 0・stiffness 0 と damping 0・NaN の目標・fromFrequency の 1 周期・stepAngle が近い側へ連続で進む・step2 / step3 が成分ごとと同じ。
- Ik3d: 届く・骨の長さを保つ・遠すぎる・近すぎる（上下の長さが違う時も）・bend の側へ曲がる・100 倍しても同じ形・maxExtension が 1 超と 0 以下・骨の長さ 0・退化した入力で有限。
- Skin3d: 往復（jointWorldRotations → withWorldRotations）・指定した向きになる・指定しない子は付いて回る・空なら同じ姿勢・祖先に一様な倍率・local が短い・長さ 1 でない回転。
- 通し: 回転のあるレストポーズの骨に使用例のとおり IK をかけ、`Pose3d.jointTransform` の先が目標に着く（rootTransform に回転がある場合も）。

## 確かめ

1. `make test-engine`・`make test-engine_world` の関係分、`flix check`。
2. dim-hall の `Turn`・`Spring`・`Balance`・`Rig` を新しい口へ置き換え、既存のテスト 79 件と flow を通し、置き換え前後の動画を比べる。
   - `follow` 系: `Spring.critical` の halfLife を今の `half × 1.2106665` にする。同じ動き（丸めの差だけ）。
   - `swing` 系と `Balance`: 今は 1 コマを 4 分割した足し込みなので、厳密解とは少し違う（試算で目標まで 1 に対し最大 0.02）。
     許す差は、骨の世界の位置で最大 2 cm。超えたら止めて人に見せる。テストの上限は緩めない。
3. 既存の絵は変わらない（既存の口を変えない）。

## 実装での変更（設計案との差）

- `Vec3.anyPerpendicular(v)` を足した。`Quat.rotationArc` と `Ik3d.solveTwoBone` の両方が、向きに垂直な軸を 1 つ選ぶのに使う。
- `Skin3d.withWorldRotations` は向きを `Map` でなく `Int32 -> Option[Quat]` で受ける（lint の core-tree-collections）。
- 次の版の移行メモはリリースの時に書く（足しただけで、直す所は無い）。

## 実装後の確かめ

- レビュー 91 点。必須 3 件（ばねの「行き過ぎない」の条件・IK の案内の向きの重ね方・角の差の逆引き）は直した。
- dim-hall の写しでの骨の差: 歩き・構え・前転で最大 0.21 cm、敵に 1 発当てた時で最大 1.95 cm（許す差は 2 cm）。
  続けて 3 発当てた時は敵の手が最大 3.02 cm ずれる（旧 `Balance` の 4 分割の足し込みとの差）。
