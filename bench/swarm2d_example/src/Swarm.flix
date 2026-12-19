// Swarm — 群れの 1 コマの規則と描き方の実例。
// WhyNot: 乱数・時計を読まない。同じ入力から同じ群れになり、並べ方（区間の数）を変えても答えが変わらないことをテストで言える。
mod Swarm {
    use fge::{MultiMesh2d, Num, Render, SpatialGrid, TaskPool}

    /// xs・ys = 1 匹ずつの位置・target = 全員が追う点。
    pub type alias Swarm = { xs = Vector[Float64], ys = Vector[Float64], target = (Float64, Float64) }

    def radius(): Float64 = 12.0

    def speed(): Float64 = 1.0

    pub def start(n: Int32): Swarm =
        let spread = (rate, size) -> Vector.range(0, n) |> Vector.map(i -> size * fract(Int32.toFloat64(i) * rate));
        { xs = spread(0.7548776662, 640.0), ys = spread(0.5698402910, 360.0), target = (320.0, 180.0) }

    def fract(x: Float64): Float64 = x - Float64.floor(x)

    /// 1 コマ進める。区間に分けて並べる（書くのは自分の区間の番号の所だけ・読むのは前のコマの値だけ）。
    pub def step(swarm: Swarm): Swarm = region rc {
        advance(rc, swarm, (rc1, n, f) -> TaskPool.forEachChunk(rc1, n, f))
    }

    /// step と同じ規則を 1 区間で順に流す。並べても答えが同じことの比べ用。
    pub def stepInOrder(swarm: Swarm): Swarm = region rc {
        advance(rc, swarm, (_, n, f) -> f(0, n))
    }

    def advance(rc: Region[r], swarm: Swarm, split: (Region[r], Int32, (Int32, Int32) -> Unit \ Read[r] + Write[r]) -> Unit \ Read[r] + Write[r]): Swarm \ { Read[r], Write[r] } =
        let xs = swarm#xs;
        let ys = swarm#ys;
        let n = Vector.length(xs);
        let grid = SpatialGrid.build(2.0 * radius(), xs, ys);
        let nextXs = Array.repeat(rc, n, 0.0);
        let nextYs = Array.repeat(rc, n, 0.0);
        split(rc, n, (lo, hi) -> moveRange(grid, swarm, nextXs, nextYs, lo, hi));
        { xs = Array.toVector(nextXs), ys = Array.toVector(nextYs) | swarm }

    // WhyNot: foldNearIndex の f はその場のラムダで書く。変数に入れて持ち回ると内側のループへ畳み込まれず遅くなる。
    def moveRange(grid: SpatialGrid.SpatialGrid, swarm: Swarm, nextXs: Array[Float64, r], nextYs: Array[Float64, r],
                  i: Int32, hi: Int32): Unit \ Write[r] =
        if (i >= hi) ()
        else {
            let x = Vector.get(i, swarm#xs);
            let y = Vector.get(i, swarm#ys);
            let (pushX, pushY) = SpatialGrid.foldNearIndex(grid, x, y, radius(), (0.0, 0.0),
                (acc, j, otherX, otherY) -> pushAway(i, x, y, acc, j, otherX, otherY));
            let (tx, ty) = swarm#target;
            let dx = tx - x;
            let dy = ty - y;
            let distance = Float64.max(1.0, Num.sqrt(dx * dx + dy * dy));
            Array.put(x + speed() * dx / distance + pushX, i, nextXs);
            Array.put(y + speed() * dy / distance + pushY, i, nextYs);
            moveRange(grid, swarm, nextXs, nextYs, i + 1, hi)
        }

    /// 近い仲間から離れる力を足す（近いほど強い・自分は飛ばす）。
    def pushAway(self: Int32, x: Float64, y: Float64, acc: (Float64, Float64), other: Int32, otherX: Float64, otherY: Float64): (Float64, Float64) =
        let (pushX, pushY) = acc;
        let dx = x - otherX;
        let dy = y - otherY;
        let distance = Num.sqrt(dx * dx + dy * dy);
        if (other == self or distance <= 0.0) acc
        else {
            let strength = 1.5 * (radius() - distance) / (radius() * distance);
            (pushX + dx * strength, pushY + dy * strength)
        }

    /// 1 匹ずつ Sprite を作らず、同じ絵の群れを 1 つの item にして z に置く。向きは目標のほう。
    pub def draw(texture: String, zIndex: Int32, swarm: Swarm): Render.PlacedItem =
        let (tx, ty) = swarm#target;
        let turns = Vector.zip(swarm#xs, swarm#ys) |> Vector.map(p -> Num.atan2(ty - snd(p), tx - fst(p)) / Num.tau());
        Render.multiMesh2d(MultiMesh2d.build(texture, None, swarm#xs, swarm#ys) |> MultiMesh2d.withRotations(turns), zIndex)
}
