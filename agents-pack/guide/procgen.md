### 自動生成（プロシージャル）
summary: 地形・ダンジョン・島・町・花など、遊ぶたびに変わる物を seed から作る（部品の選び方・作る順・検査・自然に見せる決まり）
keywords: 自動生成, プロシージャル, ランダム生成, seed, 地形, 島, 山, 町, 道, ダンジョン, 洞窟, 毎回変わる
> この節は `bin/fge guide procgen` で丸ごと読んでよい（作り始める前に 1 回）

| やりたいこと | 使う道具 |
|---|---|
| 自動生成・プロシージャル・手続き生成（procedural）・ランダム生成で、遊ぶたびに毎回変わる物を seed から作る（最初に読む） | `bin/fge guide procgen`（部品の選び方・作る順・検査・見本のコード）。部品が無い物も同じ型で自作する |
| ダンジョン・迷宮・迷路・dungeon（部屋と通路）を自動生成 | `bin/fge plugin add grid-level --example` → `GridLevelExample.dungeon(columns, rows, seed)` を写して直す。部屋の数・大きさを階ごとに変える |
| 洞窟を自動生成（上から見る・3D） | `grid-level` の `buildCave`。壁はマスの箱で描かず、2D は下の「壁」、3D は `outlineOf` の線から面と当たりを作る |
| 横から見る洞窟・ステージの自動生成（ジャンプで届くか） | `grid-level` の `buildCave` + `platformer-body`。`GridLevel.check` は隣のマスだけなので、届くかは `PlatformerBody.step` を操作ごとに回して調べる（下の `landingsFrom`）。`solid` は `Vector` を引く（`Set` だと遅い）。はしごは自作する |
| 地形（terrain・heightmap）・島・山・丘・峡谷を自動生成（3D 地形） | 専用の部品は無い。高さの関数 `(x, z) -> y` を `Noise` で作る（主峰に低い峰を 1〜3 つ重ね、数・向き・高さ・尾根の本数を seed で変える）→ 0.6 m ほどの点の格子に控える → `Mesh3d.fromArrays`（頂点色・塊に分ける）。`Camera3d` の `far` は既定 100 なので広い島は伸ばす |
| 坂・でこぼこの地面の上を歩く（高さの地形の当たり・三人称） | 足元に、地面に接する傾いた箱を毎コマ 1 枚作り、`CharacterBody3d.moveAndSlide`・`ThirdPerson.stepWith` の `moving` に渡す。入れない急な坂と海は、動いた後に戻す（下の見本） |
| 町・村・街・道・家並みを自動生成 | 専用の部品は無い。中心から曲がる道を伸ばす → 枝道 → 道の両側に敷地（場所・向き・大きさ）を重ならずに並べる → 敷地に家。玄関まで歩けるかは `grid-level` の `check`、空き地の緑は `scatter` |
| 花・敵・武器・宝石・惑星など、1 つずつ違う物を自動生成（個体差・かけ合わせ） | 番号 → 性質の record を `Hash01.at(番号, 性質の番号)` で決め、描く関数は record だけを見る。種類と主な色は下の「散らす」で偏りを防ぐ。かけ合わせは形を片親・色をもう片親・大きさを中間に |
| 木・岩・草・小物をばらけて置く（自動配置） | `bin/fge plugin add scatter --example`。`Plugin.Scatter.place(密度の関数, area)`。密度は道・家・水で 0 にする。種類分けは `assignKinds` |
| 自動生成の seed を決める・同じ seed で同じ物を出す（seed の取り方） | 乱数の状態を持たず `Hash01.at`・`Noise` に seed を渡す。遊ぶたびに変えるなら、始めるを押した時の `World` の時計から seed を作る（flow の再生でも同じになる） |
| 自動生成した結果の置き場と、生成の重さ（待ち・固まる） | 結果は seed と一緒に `World` に持ち、毎コマ作らない。重いなら「作っています」を 1 コマ描いてから次のコマで作る。`BackgroundLoad` はファイルを読む口で、計算は裏に回せない |
| 行けない場所・失敗した間取りを作り直す（生成の検査） | 作る → 検査 → だめなら別の seed、を 1 つの関数にし、使えた seed も返す（下の `firstGood`）。テストは seed 12 個以上で「目的地に着ける」「戻れない穴が無い」 |
| 自動生成の壁・岩・水ぎわを 2D で描く（マス目を見せない） | 角ごとに `DualGrid.resolve` → `Material.place`（下の見本）。`jitter` は px で、丸い角には効かない。重ねる物は z を分ける（同じ z は書いた順にならない） |
| 自動生成が不自然・どれも似る・繰り返しに見える | 骨組みから変える（峰・部屋・道の本数と向きを seed で選ぶ）→ 大きい形 → 細かい凹凸の順に足す。丸い山 1 つ・等間隔・同じ部品の列にしない。seed 6 個を並べた絵で見比べて直す |

作る順: 高さか間取り → 道 → 敷地 → 地面をならす → 着けるかの検査 → 木や敵の配置。
道の勾配は、ならした後にもう一度確かめる。3D の水は、海の底まで地形を続ける（切ると端が四角く見える）。
登山道は、地面の高さに沿わせて 1 歩ごとの上りだけを抑える（道のりに比例した高さにすると、低い所が高い土手になる）。頂上は先に平らな広さを決め、道はそのふちで終える。山を何周も回すとどの島も渦巻きになるので、峰の間や尾根を通す道も混ぜる。
道や砂浜の境は、三角 1 枚に 1 色だとギザギザに見える。頂点ごとに色を求めて混ぜる（色は格子の点で 1 回だけ計算する）。真上からの絵も描き、まっすぐな段差が無いかを見る。

```flix
/// 使えるまで seed を変えて作り直す。seed を 1 ずつずらすと、隣の seed と同じ物が出る。
def firstGood(tries: Int32, seed: Int32, build: Int32 -> Option[a]): Option[{ seed = Int32, value = a }] =
    if (tries <= 0) None
    else match build(seed) {
        case Some(value) => Some({ seed = seed, value = value })
        case None        => firstGood(tries - 1, seed + 100003, build)
    }

/// 遊び始めた時の時計（秒）から seed を作る。
def seedAt(seconds: Float64): Int32 =
    Float64.tryToInt32(seconds * 9973.0) |> Option.map(n -> Int32.modulo(n, 90001) + 1) |> Option.getWithDefault(1)

/// 散らす: 続いた番号で同じ種類が並ばない。step は count と公約数を持たない数（例 count 8 なら 3）。色は別の step で引く。
def kindOf(number: Int32, step: Int32, count: Int32): Int32 = Int32.modulo(number * step, count)
```

2D の壁（`isWall` はマス (列, 行) が壁か・`corners` は画面に入る角。水は `HeightProfile.Flat`）:

```flix
def walls(tile: Float64, isWall: ((Int32, Int32)) -> Bool, corners: List[(Int32, Int32)], z: Int32): List[Render.PlacedItem] =
    let spec = { fill = Color.rgb8(74, 70, 82), edgeWidth = 2.0, forceStyle = None, jitter = 3.0, surface = Nil, blotch = None, mottle = 0.0,
        edge = Material.EdgeKind.ByNormal({ top = Color.rgb8(132, 126, 140), side = Color.rgb8(74, 70, 82), shade = Color.rgb8(40, 37, 48) }),
        height = Material.HeightProfile.Lifted({ height = 8.0, front = Color.rgb8(52, 48, 60), shade = Color.rgb8(34, 31, 42), clipToFloor = true }) };
    corners |> List.flatMap(corner -> {
        let (i, j) = corner;
        let around = { tl = isWall((i - 1, j - 1)), tr = isWall((i, j - 1)), bl = isWall((i - 1, j)), br = isWall((i, j)) };
        if (not (around#tl or around#tr or around#bl or around#br)) Nil
        else {
            // 石積みは square を大きく、岩は round を 0.4 ほどに。
            let style = DualGrid.styleAt({ round = 0.4, square = 0.0 }, corner);
            Material.place(spec, DualGrid.resolve({ tile = tile, corner = corner, style = style, jitter = spec#jitter }, around),
                DualGrid.originOf(tile, corner), { fill = z, stroke = z + 1 })
        }
    })
```

横から見る洞窟は、主人公より小さいマス（主人公 10×14 px なら 8 px）で作ると四角い段が目立たない。立てる所は体の大きさ分のマスが空いているかで決める。`Assist` の `stepPixels` は床に立っている時は段を越えさせないので、`PlatformerBody.step` の前に 1 マスの段へ持ち上げる（遊びと到達の検査の両方で使う）:

```flix
/// 床を歩いていて 1 マスの段に当たる時、段の上へ持ち上げた体。頭がつかえる所では元のまま。
def stepUp(solid: Grid.Cell -> Bool, tile: Float64, s: PlatformerBody.Settings, input: PlatformerBody.Input, dt: Float64, b: PlatformerBody.Body): PlatformerBody.Body =
    let half = s#size#x / 2.0;
    let toCell = v -> Float64.tryToInt32(Float64.floor(v / tile)) |> Option.getWithDefault(0);
    let blocked = (left, right, foot) ->
        List.range(toCell(left), toCell(right) + 1) |> List.exists(x ->
            List.range(toCell(foot - s#size#y), toCell(foot - 0.01) + 1) |> List.exists(y -> solid({ x = x, y = y })));
    let ahead = b#pos#x + input#move * (s#runSpeed * dt + 0.5);
    let left = Float64.min(ahead, b#pos#x) - half + 0.01;
    let right = Float64.max(ahead, b#pos#x) + half - 0.01;
    let lifted = b#pos#y - tile;
    if (b#onGround and input#move != 0.0 and blocked(left, right, b#pos#y) and not blocked(left, right, lifted))
        { pos = { y = lifted | b#pos } | b }
    else b
```

登山道のまわりをならす。一番近い道の高さだけに合わせると、近い道が切り替わる線でまっすぐな崖ができる。近い点ほど重くした平均にし、効く幅を決める:

```flix
/// ground = 元の高さ・trail = 道の点 (x, 高さ, z) を 0.5 m ほどの間隔で並べた物・inner = 平らな半分の幅・outer = 元の地面に戻る距離。
def blendTrail(trail: Vector[Vec3.Vec3], inner: Float64, outer: Float64, x: Float64, z: Float64, ground: Float64): Float64 =
    let (total, weight, near) = Vector.foldLeft((acc, p) -> {
        let (sum, w, best) = acc;
        let d2 = (p#x - x) * (p#x - x) + (p#z - z) * (p#z - z);
        let k = 1.0 / ((d2 + 0.05) * (d2 + 0.05));
        (sum + k * p#y, w + k, Float64.min(best, d2))
    }, (0.0, 0.0, 1.0e18), trail);
    if (weight <= 0.0) ground
    else {
        let t = Num.clamp(0.0, 1.0, (Num.sqrt(near) - inner) / (outer - inner));
        let keep = t * t * (3.0 - 2.0 * t);
        (total / weight) * (1.0 - keep) + ground * keep
    }
```

高さの地形を歩く（`heightAt` は描いた面と同じ高さを返す関数・`isDry` は海や盤の外でない所）:

```flix
def normalAt(heightAt: (Float64, Float64) -> Float64, x: Float64, z: Float64): Vec3.Vec3 =
    let d = 0.05;
    let sx = (heightAt(x + d, z) - heightAt(x - d, z)) / (2.0 * d);
    let sz = (heightAt(x, z + d) - heightAt(x, z - d)) / (2.0 * d);
    Vec3.normalized(Vec3.v3(0.0 - sx, 1.0, 0.0 - sz))

/// 足元の地面に接する箱。
def groundBox(heightAt: (Float64, Float64) -> Float64, x: Float64, z: Float64): CollisionShape3d.Box3d =
    let n = normalAt(heightAt, x, z);
    let ax = Vec3.normalized(Vec3.v3(n#y, 0.0 - n#x, 0.0));
    let half = Vec3.v3(1.5, 0.5, 1.5);
    { center = Vec3.sub(Vec3.v3(x, heightAt(x, z), z), Vec3.mul(n, 0.5)), ax = ax, ay = n, az = Vec3.cross(ax, n), half = half }

/// 1 コマ歩く。45 度より急な坂と海へは入らず、ふちに沿って進む。
def walkOn(heightAt: (Float64, Float64) -> Float64, isDry: (Float64, Float64) -> Bool, world: CollisionWorld3d.CollisionWorld3d,
           s: CharacterBody3d.Settings, motion: Vec3.Vec3, dt: Float64, body: CharacterBody3d.Body): CharacterBody3d.Body =
    let before = body#feet;
    let moved = CharacterBody3d.moveAndSlide(world, groundBox(heightAt, before#x, before#z) :: Nil, s, motion, dt, body);
    let isOpen = (x, z) -> isDry(x, z) and normalAt(heightAt, x, z)#y >= 0.7071;
    let at = (x, z) -> { feet = Vec3.v3(x, heightAt(x, z), z) | body };
    let after = moved#feet;
    if (isOpen(after#x, after#z)) moved
    else if (isOpen(after#x, before#z)) at(after#x, before#z)
    else if (isOpen(before#x, after#z)) at(before#x, after#z)
    else body
```

三人称は、`moveAndSlide` の所を `ThirdPerson.stepWith(world, groundBox(..) :: Nil, 設定, 入力, dt, state)` に替え、戻す時は `state#body` の `feet` を直す。
追従カメラは地面の高さを知らないので、目の位置が `heightAt` + 0.4 m より低ければそこまで上げる（しないと斜面に潜る）。

横から見るステージの、1 手で着けるマス（マスは (列, 行)。`isDeadly` はとげに触れたか）:

```flix
def landingsFrom(s: PlatformerBody.Settings, solid: Grid.Cell -> Bool, oneWay: Grid.Cell -> Bool, isDeadly: PlatformerBody.Body -> Bool,
                 tile: Float64, cell: (Int32, Int32)): List[(Int32, Int32)] =
    // (初めの向き, 0.3 秒後からの向き, ジャンプを押すコマ数)。壁ぎわで真上に跳んでから横へ動く手も入れる。
    let turns = (-1.0, -1.0) :: (-1.0, 0.0) :: (0.0, -1.0) :: (0.0, 1.0) :: (1.0, 0.0) :: (1.0, 1.0) :: Nil;
    let plans = List.flatMap(hold -> List.map(d -> (fst(d), snd(d), hold), turns), 0 :: 5 :: 30 :: Nil);
    let index = v -> Float64.tryToInt32(Float64.floor(v / tile)) |> Option.getWithDefault(0);
    let cellOf = p -> (index(p#x), index(p#y - 1.0));
    let (column, row) = cell;
    let start = PlatformerBody.init(Vec2.v2((Int32.toFloat64(column) + 0.5) * tile, Int32.toFloat64(row + 1) * tile));
    def go(frame, plan, body) = {
        let (first, later, hold) = plan;
        let jump = if (frame >= hold) PlatformerBody.Jump.Off else if (frame == 0) PlatformerBody.Jump.Pressed else PlatformerBody.Jump.Held;
        let next = PlatformerBody.step(s, solid, oneWay, tile, { move = if (frame > 18) later else first, jump = jump, down = false }, 1.0 / 60.0, body);
        if (frame >= 200 or isDeadly(next)) None
        else if (next#onGround and frame > 2 and cellOf(next#pos) != cell) Some(cellOf(next#pos))
        else go(frame + 1, plan, next)
    };
    plans |> List.filterMap(plan -> go(0, plan, { onGround = true | start })) |> List.distinct
```

入口から `landingsFrom` をたどって着ける所を集め、一番深い所を出口にする。次に手を逆向きにたどり、出口へ行けないマスが残れば（落ちたら戻れない穴）、別の seed で作り直す。
Flix の予約語 `from`・`to`・`run`・`spawn` は引数の名前に使えない。`sin`・`cos`・`sqrt` は `Num` にある。
