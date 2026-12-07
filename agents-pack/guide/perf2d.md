### 2D の重さ・物理
summary: 2D の重さ・物理・近くの物だけ引く・毎コマの診断
keywords: MultiMesh2d, TaskPool, forEachChunk, withDiagnostics, SpatialGrid, FlowField, withStaticLayers, PhysicsWorld2d, DontInline, ヒッチ, Fx.isTouching
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| GPU と CPU の 1 コマの時間を debug 表示する | `app \|> App.withDiagnostics` → `ctx#diagnostics` → `FrameDiagnostics.summaryLines`（自前で nanoTime を測らない・毎コマ測るのは `FLIX_GE_GPU_TIMER_EVERY=1`） |
| F3 の診断の行を出す・出さないを切り替える | World には `Bool` だけ・行は View か HUD で `ctx#diagnostics`（系で `frame#diagnostics` を World へ写さない・`frame-diagnostics-in-system`） |
| 敵が多くて重い（計算と描くを重ねる） | `app \|> App.withPipelinedRendering`（`App[w, {}]` だけ・入力が 1 コマ遅れる・スレッドを立てない） |
| 60 fps より上を測る | `FLIX_GE_NO_VSYNC=1` |
| 同じ 2D の絵が 2,000 個以上いて毎コマ動く（群れ・弾・花びら） | 実例は engine の `bench/swarm2d_example/src/Swarm.flix`（描く・区間に分けて並べる・近い仲間を引く・書く前に読む）→ `MultiMesh2d.build(絵, None, xs, ys)` + `withRotations`・`withScales`・`withColors` → `Render.multiMesh2d(mm, z)`（位置は `Vector` のまま渡す・当たりは持たない＝`SpatialGrid`・1 匹ずつ選ぶ物や人と足元順で入り組む物は Sprite のまま・engine の `docs/performance.md`「2D で同じ絵が多い時の置き方」） |
| 群れ・大量の物の毎コマの計算が重い（1 匹ずつ前のコマの値だけで決まる） | `TaskPool.forEachChunk(rc, n, (lo, hi) -> …)` で区間に分けて並べる（書くのは自分の区間の番号の所だけ・作業用の配列は区間ごとに持つ・答えは区間の数に依らず同じ・ブラウザは 1 区間で動く） |
| 近くの物だけを引く（群れ・範囲の当たり） | `SpatialGrid.buildBy` + `foldNearIndex`（`f` はその場のラムダ） |
| 群れが同じ相手を追う（歩数の地図） | `FlowField.build` + `downhill` / `stepsAt`・`Clock.tick` |
| 動かない絵の一部が変わる（壊す・掘る）たびにコマが止まる | `App.withStaticLayers(w -> 区画ごとの { id, key, items = () -> .. })`（key は区画ごとの世代番号・`withStaticLayer` 1 枚を作り直さない・engine の `docs/performance.md`「静的層を区画に分ける」） |
| 2D の剛体を積む・転がす・押し合う（円・箱・凸多角形・sensor・光線） | World に `PhysicsWorld2d`（`RigidBody2d.dynamic(位置, Collider2d.circle(r))`）→ `App.withFixedStep` の後に `App.addPhysics2d({ physicsOf, withPhysics, clockOf, onEvents })`（step を自分で呼ばない・engine の `docs/physics.md`） |
| 2D の剛体の触れたを読む・描く | onEvents で `Emit.Events` に積み `Emit.since` で `CollisionEvent2d.startedPair`・描くのは `positionOf` か `interpolatedPoseOf(id, ctx#physicsAlpha, w#physics)`・向きは `Rot2` |
| 粒（花びら・火の粉）に触れたかを規則で取る | `Fx.particlesOfAll(now, bursts)` + `Fx.isTouching` |
| 遊んでいて重くなる（カクつき）の原因を探す | `bin/fge debug`（音なし `FLIX_GE_MUTE=1`）→ `debug/perf/hitches/<起動時刻>/f<コマ>/hitch.md` を読む（engine の `docs/performance.md` の 11 節） |
| カクつきを直したか確かめる | `POST /perf?path=<flow>`（`FLIX_GE_HIDDEN=1`）でシェーダーの数を比べる |
| 1 コマに 1 万個超を回すループが数に比べて重い | 1 個ぶんを `@DontInline` の def に出す・末尾呼び出しで終えない・多い列は `MutList.push`・見つけ方は `make lint-huge-methods` と `bin/fge osr-skipped`・コミットで `[lint-tailcall-loop]` の知らせが出たら末尾を `; ()` か値の式にする（候補で、小さな列なら無視してよい）（engine の `docs/performance.md` の 13 節） |
