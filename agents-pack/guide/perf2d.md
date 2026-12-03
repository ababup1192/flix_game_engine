### 2D の重さ・物理
summary: 2D の重さ・物理・近くの物だけ引く・毎コマの診断
keywords: withDiagnostics, SpatialGrid, FlowField, withStaticLayers, PhysicsWorld2d, DontInline, ヒッチ, Fx.touches
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| GPU と CPU の 1 コマの時間を debug 表示する | `app \|> App.withDiagnostics` → View か HUD で `ctx#diagnostics` → `FrameDiagnostics.summaryLines`（自前で nanoTime を測らない。GPU は 16 コマに 1 回測った値が続けて入る。毎コマ測るのは `FLIX_GE_GPU_TIMER_EVERY=1`） |
| 敵が多くて 1 コマが重い（規則の計算と描くのを重ねて縮める） | `app \|> App.withPipelinedRendering`（効果の無い `App[w, {}]` だけ。画面は 1 コマ前の World を描き、入力が画面に出るまでが 1 コマ遅れる。自前でスレッドを立てない）・60 fps より上を測るのは `FLIX_GE_NO_VSYNC=1`（垂直同期を待たない） |
| たくさんの物から近くの物だけを引く（群れの押し合い・範囲の当たり） | `SpatialGrid.buildBy` + `foldNearIndex`（`f` はその場のラムダ） |
| 群れが同じ相手を追う・共有の歩数の地図（塗り直しは秒で間引く） | `FlowField.build` + `downhill` / `stepsAt`・間引きは `Clock.tick` |
| 2D の動かない絵（影・壁・地形の多角形）の一部だけが変わる（置き物を壊す・掘る）たびにコマが止まる | `App.withStaticLayers(w -> 区画ごとの { id, key, items = () -> .. })`（key が変わった区画だけ GPU へ上げ直す・区画は 16〜32 マス角・key は World に持つ区画ごとの世代番号・items はサンク。全体の key を変えて `withStaticLayer` 1 枚を作り直さない・engine の `docs/performance.md` の「静的層を区画に分ける」） |
| F3 の診断の行を出す・出さないを切り替える | World には切り替えの `Bool` だけを置き、行は View か HUD で `ctx#diagnostics \|> Option.map(FrameDiagnostics.summaryLines)` から描く（系で `frame#diagnostics` を World へ写すと lint-forbid の `frame-diagnostics-in-system` が止める。再生と食い違うため） |
| 2D の剛体を積む・転がす・押し合う・触れたら合わせる（円・箱・凸多角形・眠り・sensor・光線） | World の欄に `PhysicsWorld2d`（`empty`・`insert(EntityId, RigidBody2d.dynamic(位置, Collider2d.circle(r)))`）→ `App.withFixedStep` の後に `App.addPhysics2d({ physicsOf, withPhysics, clockOf, onEvents })`（出来事は onEvents で `Emit.Events` に積み、系は `Emit.since` で `CollisionEvent2d.startedPair` を読む・step を自分で呼ばない・描くのは `positionOf` か `interpolatedPoseOf(id, ctx#physicsAlpha, w#physics)`・向きは `Rot2`・engine の `docs/physics.md`） |
| 粒（花びら・火の粉）に触れたかを規則で取る | `Fx.particlesOfAll(now, bursts)`（絵と同じ式の番号と中心）+ `Fx.touches` |
| 遊んでいて重くなる（動いた瞬間のカクつき）の原因を探す・直したか確かめる | `bin/fge debug`（音なしは `FLIX_GE_MUTE=1`）で遊ぶと重いコマだけ `debug/perf/hitches/<起動時刻>/f<コマ>/hitch.md` に出る（`bin/fge status` に件数）→ 読んで直す → 同じ手を `POST /perf?path=<flow>`（隠しウィンドウは `FLIX_GE_HIDDEN=1`）で流し、作ったシェーダーの数で比べる（engine の `docs/performance.md` の 11 節） |
| 1 コマに 1 万個を超える物を回すループが、数に比べて重い（物が多くて重い時の書き方） | 1 個ぶんを `@DontInline` の def に出す・ループから直に呼ぶ関数を別の関数の呼び出しで終えない（末尾呼び出しは Thunk を返す）・多い列は `MutList.push`。見つけ方は `make lint-huge-methods` と `bin/fge osr-skipped`（engine の `docs/performance.md` の 13 節） |
