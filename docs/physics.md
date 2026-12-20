# 物理（2D の剛体・決定性の決まり）

engine の剛体の物理は Flix で自前で書いた物で、物理の World は**不変の値**（`PhysicsWorld2d`）。ゲームの World の欄に 1 つ置き、
App が固定刻みで進める。体の id は ECS の `EntityId`。3D は `PhysicsWorld3d` を使う。

## 決定性の決まり

約束するのは「**同じ入力を与えた物理の World は、JVM と wasm（ブラウザ）で同じビットになる・足す順によらない・巻き戻しても同じ**」まで。
ゲーム全体のテープを機種をまたいで流せるかは、入力の側（角度から向きを作る所など）にも同じ決まりを当てた時だけで、約束しない。

守り方は 3 つ:

1. **物理の中は足し引き掛け割りと平方根だけ**。向きは `Rot2`（cos・sin の組）のまま回し、角度は持たない。角度から作るのは
   `Rot2.fromDegrees`・`fromRadians`（`PortableMath.sin`・`cos` を通る）だけ。物理のファイルで `Num.sin` などを書くと
   lint-forbid の `physics-portable-math` が止める。
2. **回る順は `EntityId` の順**。体は id の順に並べて持ち、並べ替えは安定な物（`Sort.sortStableWith`）か `long` の並べ替えだけ。
3. **指紋はビットから**。`StateHash` が Float64 のビットを 64 bit の FNV-1a へ流す（数を字にしない）。

穴: `Rot2.fromCosSin(c, s)` は組をそのまま信じる口で、`Num.cos`・`Num.sin` で作った組を渡すと型は止めない
（lint の `rot2-from-num` が知らせるだけ）。

## 道具（engine/src/core）

| 名前 | 何か |
|---|---|
| `Rot2.identity`・`fromCosSin`・`fromDegrees`・`fromRadians`・`cos`・`sin`・`mul`・`inverse`・`rotate`・`nlerp`・`toRadians`・`toDegrees` | 2D の向き（Box2D 3 の `b2Rot`） |
| `PortableMath.sin`・`cos`・`atan2`・`sqrt`・`pi` | JVM と wasm で同じビットを返す数の道具 |
| `StateHash.start`・`combineFloat64`・`combineInt64`・`combineInt32`・`combineBool`・`toInt64` | 状態のビットの 64 bit の指紋 |

描くだけの計算（色・画面の揺れ・カメラ）は `Num` のままでよい。ずれても絵が数画素違うだけで、World は分かれない。

## 2D の剛体を使う（PhysicsWorld2d）

置き場は engine_world。体の id はゲームの `EntityId`。積む・転がす・押し合う剛体はこれを使う（今ある `Physics2D`・`CollisionShape2D` は、自分で動かす物の重なりと押し出しを聞く小さな道具で、積み重ねと眠りを持たない）。単位は m・秒・kg で、y は下が正（画面と同じ向き）。
描く時は 1 m あたりの画素（ゲームが決める）を掛ける。形は円・箱・凸多角形（8 頂点まで）。関節・CCD・凹んだ形は無い。

| 名前 | 何か |
|---|---|
| `PhysicsWorld2d.empty(settings, stepSeconds)`・`settings()` | 空の World（刻みは `App.withFixedStep` と同じ値） |
| `PhysicsWorld2d.insert(id, body, w)`・`remove(id, w)` | 体を足す・消す（同じ id の insert は置き換え。出来事は出さない） |
| `RigidBody2d.dynamic`・`kinematic`・`fixed`・`withRotation(Rot2)`・`withLinearVelocity`・`withAngularVelocity` | 体の作り |
| `Collider2d.circle`・`box`・`convex(頂点)`・`withMaterial(名前)`・`withSensor`・`withCollisionLayers(layer, mask)`・`withMass` | 体の中の形 |
| `PhysicsWorld2d.applyImpulse`・`applyImpulses`・`setLinearVelocity`・`setAngularVelocity`・`setKinematicTarget`・`setPosition`・`wakeUp` | 外から動かす（World を最後に） |
| `PhysicsWorld2d.positionOf`・`rotationOf`・`linearVelocityOf`・`bodies`・`isSleeping`・`colliderOf`・`interpolatedPoseOf(id, alpha, w)` | 読む（render-from-World） |
| `PhysicsWorld2d.events(w)`・`CollisionEvent2d`・`SensorEvent2d` | 直前の 1 刻みの出来事 |
| `PhysicsWorld2d.castRay`・`queryPoint` | 光線・点の当たり（当たり層の mask で絞る） |
| `PhysicsWorld2d.stateHash` | 状態のビットの指紋（体・触れている組・warm start の控え） |
| `PhysicsMaterial`・`PhysicsWorld2d.withMaterials`・`withSettings`・`PhysicsDoc2d.load`・`loadOr`・`applyTo` | 材質と `physics2d.kind.json` |
| `App.addPhysics2d({ physicsOf, withPhysics, clockOf, onEvents })`・`ViewCtx#physicsAlpha`・`fixedAlpha` | App が固定刻みで回す・補間の割合（物理の体・系で動かす主役とカメラ） |

### 手本: 同じ大きさの石が触れたら 1 つ上の石に合わせる

```flix
// World の欄: physics = PhysicsWorld2d.PhysicsWorld2d・play = Clock.Clock[Play]・paused = Bool
//             stones = Map[EntityId, Int32]（大きさの段）・nextId = EntityId
//             hits = Emit.Events[CollisionEvent2d.CollisionEvent2d]（onEvents が積む）・seen = 同じ型（系が前に読んだ所）
def stoneBody(at: Vec2.Vec2, rank: Int32): RigidBody2d.RigidBody2d =
    RigidBody2d.dynamic(at, Collider2d.circle(0.15 + 0.05 * Int32.toFloat64(rank)) |> Collider2d.withMaterial("stone"))

/// 系: 前に読んだ所から後に積まれた Started だけを読み、同じ段の組を 1 つ上の石へ合わせる。
def mergeTouches(_f: App.Frame, w: World): World =
    let fresh = Emit.since(w#seen, w#hits) |> List.filterMap(CollisionEvent2d.startedPair);
    fresh |> List.foldLeft((acc, pair) -> mergeIfSameRank(pair, acc), { seen = w#hits | w })

def mergeIfSameRank(pair: (EntityId, EntityId), w: World): World =
    let (a, b) = pair;
    match (Map.get(a, w#stones), Map.get(b, w#stones), PhysicsWorld2d.positionOf(a, w#physics), PhysicsWorld2d.positionOf(b, w#physics)) {
        case (Some(ra), Some(rb), Some(pa), Some(pb)) if ra == rb =>
            let mid = { x = (pa#x + pb#x) / 2.0, y = (pa#y + pb#y) / 2.0 };
            let physics = w#physics |> PhysicsWorld2d.remove(a) |> PhysicsWorld2d.remove(b) |> PhysicsWorld2d.insert(w#nextId, stoneBody(mid, ra + 1));
            { physics = physics, stones = w#stones |> Map.remove(a) |> Map.remove(b) |> Map.insert(w#nextId, ra + 1), nextId = w#nextId + 1 | w }
        case _ => w
    }

// 材質 "stone" は Doc から入れる: PhysicsWorld2d.empty(..) |> PhysicsDoc2d.applyTo(PhysicsDoc2d.loadOr("assets/data/physics2d.kind.json"))
app |> App.withFixedStep(1.0 / 60.0)
    |> App.addSystem(mergeTouches)
    |> App.addClock({ clockOf = w -> w#play, withClock = (c, w) -> { play = c | w },
                      paceOf = w -> Clock.paceOf(if (w#paused) Clock.Run.Paused(Pause.Menu) else Clock.Run.Running) })
    |> App.addPhysics2d({ physicsOf = w -> w#physics, withPhysics = (p, w) -> { physics = p | w }, clockOf = w -> w#play,
                          onEvents = (evs, w) -> { hits = snd(Emit.collectInto(() -> List.forEach(Emit.emit, evs#collisions), w#hits)) | w } })
```

- 系は物理の step を呼ばない（lint-forbid の `physics-step-direct`）。App が系の後に、`clockOf` の遊びの時計で貯めた固定刻みで 0〜5 回 step し、
  刻みごとに `onEvents` を呼ぶ。1 フレームに 2 刻み回っても出来事を落とさない。系は `Emit.since(前に読んだ所, w#hits)` で読み、
  読んだ所を World に持つ（`Emit.Events` は collectInto 64 回分を残す。毎フレーム読む系なら読み落とさない）。
  系は物理より先に回るので、系が読むのは前のフレームの刻みの出来事（1 フレーム遅れる）。この手本は `TestAppPhysics2d` の `testMergeExample` で動かしている。
- `App.addPhysics2d` は `App.withFixedStep` の後に呼ぶ（先に呼ぶと組み立てで止まる）。`PhysicsWorld2d.empty` の刻みが
  `withFixedStep` と違っても止まる。時計は `App.addClock` で進めている物を渡す（進めていない時計では物理が動かない）。
- 遊びの時計が止まっている間（ポーズ）は物理の貯めが貯まらず、系は回り続ける。`Scaled(k)` は物理だけが k 倍で進む。
- 貯めは遊びの時計のナノ秒の整数で数え、5 刻みを超えた分は捨てる。F8 の巻き戻し（記録に `rewind` の行が残る跳び）では 0 に戻し、flow の再生の `rewind` も同じく 0 に戻す。

### 描く（補間）

固定刻みと画面のフレームはずれる（120 Hz の画面・揺れる間隔）。物理の体は
`PhysicsWorld2d.interpolatedPoseOf(id, ctx#physicsAlpha, w#physics)` が前の刻みと今の刻みの間をなめらかにつないだ姿勢を返す
（描くだけに使う・決定性は要らない）。向きを描く口が角度を受けるなら `Rot2.toRadians`。
`ViewCtx#physicsAlpha` は物理の貯め（遊びの時計）の端数、`ViewCtx#fixedAlpha` は系の貯め（実時間）の端数。主役やカメラも系の固定刻みで動かすなら、
前の刻みの位置をゲームの World に持ち、`fixedAlpha` でつなぐ（ポーズやヒットストップで遊びの時計だけが止まると、2 つの端数はずれたままになるので混ぜない）。
`setPosition`（瞬間移動）は補間の前の姿勢もそろえる。

### 出来事の決め方

- `CollisionEvent2d.Started(a, b)`: 離れが 1 cm（食い込みを許す幅の 2 倍）以下になった刻み。`Stopped(a, b, removed)`: 2 cm を超えた刻み。
  組は小さい id が先で、出来事は組の鍵の順。判定は刻みの頭（解く前）の離れで見るので、見た目で触れた次の刻みに出ることがある。
- 眠った島の組は触れたままと見て `Stopped` を出さない。体を消すと、その体の組に `removed = true` の `Stopped`（次の刻みの出来事）。
- sensor の形（`Collider2d.withSensor(true)`）は押し返さず、`SensorEvent2d.Started(sensor, 体)`・`Stopped` だけを出す。
  Fixed の体と sensor どうしは出さない。眠った体は中に居るままと見る。
- 押し合う組み合わせ: Dynamic と Dynamic・Kinematic・Fixed。Kinematic どうし・Kinematic と Fixed・Fixed どうしは押し合わない。
  当たり層は「a の layer が b の mask に入り、かつ b の layer が a の mask に入る」時だけ当たる（既定は layer 1・mask 全部）。

### 誤った使い方と止め方

| 誤り | 止め方 |
|---|---|
| 可変の dt で物理を進める | 型: `step` が dt を受けない。`withFixedStep` の無い `addPhysics2d` は組み立てで `bug!` |
| ゲームが `PhysicsWorld2d.step` を直に呼ぶ | lint-forbid の `physics-step-direct` |
| 物理のファイルで三角関数 | lint-forbid の `physics-portable-math` |
| `Rot2.fromCosSin(Num.cos(..), ..)` | lint-forbid の `rot2-from-num`（知らせるだけ） |
| 位置をゲームの store に写して 2 か所に持つ | docs（位置の持ち主は物理の World だけ。読むのは `positionOf`・`bodies`） |
| NaN・無限大の速さ・衝撃・位置 | 捨てて最初の 1 回だけ言う。中で NaN になった体は消し、`removed` の `Stopped` と 1 行 |
| 材質の値が負・0・NaN | `PhysicsDoc2d.load` が `Err`・`loadOr` は既定で続けて 1 行。`withMaterials` に渡した使えない材質は既定の材質で 1 行 |

### 代金

- `insert`・`remove`・`set*`・`applyImpulse` は 1 回で体の数ぶんの写しがかかる（不変の Vector）。多くの体へ毎フレーム衝撃を掛けるなら
  `applyImpulses` で 1 回にまとめる。数百個を足すのは起動・面の切り替え・合わさった時に。
- 眠りのしきいの既定は 0.01 m/s・0.02 rad/s（積んだ山は数十秒で眠る。山の端で転がる円が止まるまでかかる）。
  早く眠らせたいゲームは `withSettings` でしきいを上げる（転がる石が早く止まり、隣まで届かないことが起きる）。
- 材質と設定は Doc（`physics2d.kind.json`）に出す。読み直すと、もう居る体の摩擦と跳ね返りにも次の刻みから効く。
  重さは体を作った時に出すので、密度の読み直しは新しく作る体からだけ効く。

### 重さの予算

`make physics2d-same CPU=4` が bench/physics2d の 4 場面を PC とブラウザ（ヘッドレスの Chrome・CPU 4 倍に絞る）で流し、指紋を比べて 1 刻みの平均を出す。
予算と、2026-11-26 に Apple M4 Pro で測った値（機械の負荷 8〜15 の中・`make physics2d-same CPU=4` を 3 回流し、PC はそれぞれの 2〜3 回目・ブラウザはそれぞれの 2 回目）:

| 場面 | PC（JVM）の予算 | 測った値 | ブラウザ CPU 4 倍の予算 | 測った値 |
|---|---|---|---|---|
| 物 100 個が落ちて積もる 600 刻み（`fall100`） | 0.3 ms | 0.11 ms | 0.8 ms | 0.68〜0.70 ms |
| 物 500 個の起きた山（`awake500`・眠り無し） | — | 0.69〜0.70 ms | — | 3.9〜4.1 ms |
| 物 1,000 個の起きた山（`awake1000`・眠り無し） | 4 ms | 1.55〜1.56 ms | 20 ms | 8.8〜9.1 ms |
| 眠った物 1,000 個（`asleep1000`） | 0.2 ms | 0.02 ms | 1 ms | 0.40〜0.41 ms |

ブラウザ版（wasm-GC）には JIT もエスケープ解析も無いので、1 刻みの中で組・点・頂点ごとに作る入れ物がそのまま時間に出る。
内側の輪に置かない形は docs/performance.md の「それ以外（JIT されていても 1 個ごとに払う物）」の表
（fall100 の 1 刻み 1.14 ms のうち、細かい当たり 354 µs・解き手 313 µs・world の頂点 158 µs・warm の控え 129 µs がこれだった。直して 0.68 ms）。
fall100 の残りは細かい当たりと掃く所（約 210 µs）・解き手（約 190 µs）・warm の控えを作る所（約 80 µs）。
眠った体だけの刻みは当たりも解き手も回さない（全部が眠っている時だけ。1 つでも起きていれば全部を詰めて掃く）。

## 3D の体をまとめて動かす

1 体だけ読むときは `PhysicsWorld3d.bodyOf(id, world)` を使う。id がなければ `None` を返す。
複数の変更は `PhysicsWorld3d.updateBodies` にまとめて渡すと、体ごとに World 全体をコピーする手間を省ける。

```flix
use fge::PhysicsWorld3d.BodyUpdate

let edits = List#{
    BodyUpdate.SetVelocity(ballId, velocity, spin),
    BodyUpdate.Translate(platformIds, offset),
    BodyUpdate.SetPose(targetId, position, rotation)
};
PhysicsWorld3d.updateBodies(edits, world)
```

リストの先頭から順に適用する。同じ id を複数回指定するとその順で変更が重なる。
存在しない id と固定体への速度指定は無視する。線速度は m/s、角速度は rad/s。
`Translate` は相対移動、`SetPose` は絶対位置と回転を指定する。どちらも補間の始点も移し、移動前後に触れていた眠った体を起こす。
固定体の移動から速度は計算しない。移動途中の衝突も検出しないので、速く動く足場などは物理の刻みごとに小さく動かす。

動いている剛体が 1 体だけのときは、エンジンがその体と接触し得る候補だけを並べる。
通常の探索と接触順をそろえるため、候補は AABB の左端の刻みと体の番号で並べる。

## 3D の外力と衝突

`PhysicsWorld3d.updateBodies` に `PhysicsWorld3d.BodyUpdate` のリストを渡す。世界座標で指定し、リストの順に速度へ反映する。
固定体と未登録の id は無視する。眠っている動体は起きる。

| BodyUpdate | 引数と使い方 |
|---|---|
| ApplyForce / ApplyTorque | (id, Vec3) で重心への力 (N) またはトルク (N·m) を固定ステップ 1 回分だけ与える。風やドラッグは毎ステップ呼ぶ |
| ApplyImpulse / ApplyAngularImpulse | (id, Vec3) で力積 (N·s) または角力積 (N·m·s) を一度与える |
| ApplyForceAt / ApplyImpulseAt | (id, {point = 作用点, value = 力または力積})。重心からの距離と向きに応じて回転する |

`RigidBody3d.withMaterial({friction = 0.4, restitution = 0.55}, body)` は摩擦係数（非負）と反発係数（0〜1）を指定する。
両体に指定があれば摩擦は幾何平均、反発は最大値。片方だけならその値、双方未指定なら World 設定を使う。
`RigidBody3d.withDamping({linear = 0.1, angular = 0.2}, body)` は非負の減衰率（毎秒）。サブステップ幅 h ごとに速度を 1 + h × 減衰率で割る。
ヒンジとスライダーがなく、材質か減衰率を変更した World はスナップショット v3 で保存する。v1 と v2 は材質未指定、減衰率 0 として読める。

`PhysicsWorld3d.impacts(w)` は直近の解決で法線力積が正のペアを {a, b, impulse} で返す。
`PhysicsWorld3d.collisionEvents(before, after)` は連続するステップの差分を started と stopped に分ける。
接触を維持したまま力積が消える場合やスリープ時のキャッシュ保持があるため、形状の重なり検出には使わない。
衝突音には started のうち十分に強いものを使う。

## 固定ステップと検索

`App.addPhysics3dWith(spec, hooks, app)` の spec は `App.addPhysics3d` と共通。
`hooks = {before = (dt, w) -> ..., after = (prev, w) -> ...}` の両関数はゲームの World を返す。
before は物理を進める秒数を受け、after は解く直前の PhysicsWorld3d と更新済みのゲームの World を受ける。
1 描画フレームに 0〜5 回呼ばれる。ポーズ中は物理時計を止める。風やドラッグの連続入力は before、
破断の判定と解除や衝突の記録は after に置く。単発の力積は最初の before で処理し、保留中の入力を消す。

- `PhysicsWorld3d.raycast(ray, maxDistance, w)` は最も近い `Some({id, hit})` または None。hit は Ray3d.RayHit。内部から出るレイは Ray3d の仕様に従う。
- `PhysicsWorld3d.overlapSphere(center, radius, w)` は検索球と体積が重なる剛体の id を昇順で返す。固定体とスリープ中の動体も含む。
- 両方とも現在の姿勢で球と回転箱を全件走査する。物理ステップ間の軌道や描画用メッシュは調べない。

## 3D の質量とジョイント

`RigidBody3d.withMass(kg, body)` で動体の質量を、`withDensity(kgPerM3, body)` で密度を指定する。
後の指定が優先で、未指定なら密度は 1 kg/m³。箱と球の慣性モーメントも指定した質量から計算する。
動体の質量が 0 以下、非有限、または逆数が非有限なら登録しない。固定体は質量指定を無視する。

次の例では 2 kg の球をバネでつるし、ロープで最大長を制限する。ゲームではこの World を
`App.addPhysics3d` に渡して進める。

```flix
use fge::{Collider3d, Joint3d, PhysicsWorld3d, RigidBody3d, Vec3}

let support = RigidBody3d.fixed(Vec3.v3(0.0, 3.0, 0.0), Collider3d.sphere(0.05));
let ball = RigidBody3d.dynamic(Vec3.v3(0.0, 1.7, 0.0), Collider3d.sphere(0.2))
    |> RigidBody3d.withMass(2.0);
let spring = Joint3d.spring(1, 2, { restLength = 1.0, stiffness = 100.0, damping = 10.0 });
PhysicsWorld3d.empty(PhysicsWorld3d.settings(), 1.0 / 60.0)
    |> PhysicsWorld3d.insert(1, support)
    |> PhysicsWorld3d.insert(2, ball)
    |> PhysicsWorld3d.insertJoint(10, spring)
    |> PhysicsWorld3d.insertJoint(11, Joint3d.rope(1, 2, 1.5))
```

| API | 挙動 |
|---|---|
| `Joint3d.fixed(a, b)` | 両体の向きとアンカーを一致させる。取り付け位置は `withAnchors` で指定する |
| `Joint3d.distance(a, b, length)` | アンカー間を一定の距離に保つ。向きは固定しない |
| `Joint3d.rope(a, b, maxLength)` | 最大長を超える運動だけを制限する。たるんだ状態では押し返さない |
| `Joint3d.spring(a, b, settings)` | 自然長 (m)、バネ定数 (N/m)、減衰係数 (N·s/m) で伸縮を制御する |
| `Joint3d.withAnchors({ a = offsetA, b = offsetB }, joint)` | 各重心からのオフセットを各剛体のローカル座標 (m) で指定する。既定は両方とも重心 |

先に両方の剛体を登録する。ジョイントの id は剛体の id と別に管理する。
`insertJoint` は同じ id を置き換え、`jointOf` は設定を Option で返す。`removeJoint` で解除できる。
同じ剛体同士、固定体同士、存在しない剛体、非有限値を指定しても World は変わらない。
距離拘束の長さ、ロープの最大長、バネの自然長とバネ定数には正の値、減衰には 0 以上を指定する。
剛体を削除または同じ id で置換すると、関連するジョイントも解除される。支点の移動には `BodyUpdate.SetPose` を使う。

ジョイントでつないだ剛体同士も衝突する。両端の動体はジョイントがある間スリープしない。
距離や最大長は反復計算による近似で、大きな初期誤差は数ステップかけて補正する。
長いチェーンや極端な質量比では誤差が増える。ヒンジとスライダーがなく、材質と減衰が既定のままで質量指定やジョイントを含む場合は形式 2 で保存する。
指定のない World は形式 1 のままで、従来のデータも読み込める。


## 3D の駆動と荷重

ドアは `Joint3d.hinge` でアンカーを一致させて 1 軸の回転を許す。レールは `Joint3d.slider` で
相対姿勢を固定して 1 軸の移動を許す。両方のローカル座標で同じ axis を使い、姿勢が同じときが基準角 0。
スライダーは A から B へのアンカー間の変位を A の軸に投影する。下限・上限とも負の値も指定できる。
軸は 0 でない方向を指定し、lower ≤ upper、maxEffort ≥ 0 とする。
ヒンジの角度は −π〜π。多回転の角度は記録しない。両端を −π、π にするとストッパーなし。

```flix
let door = Joint3d.hinge(1, 2, {
    axis = Vec3.v3(0.0, 1.0, 0.0), lower = -1.2, upper = 1.2, speed = 0.8, maxEffort = 5.0
}) |> Joint3d.withAnchors({a = Vec3.zero(), b = Vec3.v3(-1.0, 0.0, 0.0)});
PhysicsWorld3d.insertJoint(7, door, w)
```

lower と upper はヒンジで rad、スライダーで m。speed は目標角速度 (rad/s) または目標速度 (m/s)。
maxEffort はトルク (N·m) または力 (N) の上限。0 でモーターを切る。上限はストッパーの反力にはかからない。
駆動中に設定を変える場合は次のように書く。軸、上下限、アンカーはそのまま残る。

```flix
w |> PhysicsWorld3d.setMotorSpeed(7, -0.8)
  |> PhysicsWorld3d.setMotorMaxEffort(7, 3.0)
```

速度 0 は停止を目標にする。上限 0 は駆動を切り、惰性や外力で動けるようにする。
解除済みの id、非有限値、負の上限、可動範囲がない軸への指令は無視する。
軸拘束の保存には形式 4 を使う。形式 1〜3 も読み込める。

車体に装甲を取り付ける場合、車体側の支点を重心から 1 m ずらす例は次のとおり。

```flix
Joint3d.fixed(1, 2)
    |> Joint3d.withAnchors({ a = Vec3.v3(1.0, 0.0, 0.0), b = Vec3.zero() })
```

固定は移動幅ゼロの `Slider` として保存・復元する。接続時の任意の相対角度は記録せず、両体を同じ向きにそろえる。
接続した剛体同士の衝突判定も続くので、コライダーが重ならない位置に支点を置く。

- `PhysicsWorld3d.setJointLength(id, length, w)` は距離・ロープ・バネの長さを変更する。巻き上げ量は固定刻みごとに速度 × 秒で決める。
- `PhysicsWorld3d.jointReactionOf(id, w)` はこの 3 種類に限り、直近の固定刻みの軸力 (N) を返す。meanForce は各サブステップ末の力積を合計して固定刻み秒で割った値。引張が正、圧縮が負。peak はサブステップごとの絶対軸力の最大。ジョイントを追加・変更・復元した直後は未計測のため None。測定値は保存とハッシュの対象外。破断を判定してから保存する。
- `PhysicsWorld3d.jointReactions(w)` で距離・ロープ・バネの id と反力を id 昇順でまとめて取得できる。未計測の id も含む。`removeJoints(ids, w)` は `List[Int32]` で指定した接続を一括解除する。
- ドラッグは `physics-grab3d`、連結は `joint-builder3d`、破断は [breakable3d](../plugins/breakable3d/README.md) を使える。`Breakable3d.watch` で監視を登録し、固定ステップ直後に `update` を 1 回呼ぶと、連続過負荷で破断した接続を解除して id を返す。固定・ヒンジ・スライダーの曲げやねじりは測定しない。
- 監視中の条件と経過秒は `Breakable3d.watchOf` で取得してゲーム側で保存し、`restore` で戻す。復元直後の未計測時は経過秒を維持する。

## 鎖と吊り橋の精度

重心同士を距離拘束で一列に結び、ジョイント id を鎖の順または逆順にすると、三重対角行列を使って全リンクの力積を一括で解く。
両端が固定のときは余った長さを位置補正で解消する。初期配置が一直線で余長があると、たわむ方向は重力や外力に依存する。
枝分かれ、閉路、ほかの種類の拘束との混在、特異な行列では通常の反復法を使う。全節を同じ位置に置くと方向が決まらないため、初期位置を分ける。
柔らかいバネでは数値減衰を抑え、刻みに対して硬いバネは安定性を優先して陰的に解く。旧版で調整済みのバネは減衰と破断荷重を再確認する。
