// Plugin.PlatformerBody — 横スクロールの動き（重力・接地・ジャンプ・すり抜け床）。タイルに当たる純粋な関数と record（World も Doc も引かない）。
// 単位は px と秒。y は下向き。pos は足元（箱の下の辺の真ん中）で、size は当たりの箱の大きさ。
// 値は呼び手の Doc から Settings として渡す（defaults は始める時の目安）。物理（PhysicsWorld2d）は使わない:
// ジャンプの手触り（コヨーテ時間・先行入力・離した時の高さ）は速度を直に決める形が要るため。
//
// 例:
//   World の欄に body = PlatformerBody.init({ x = 40.0, y = 100.0 })・値は Doc から { gravity = doc#gravity, … | PlatformerBody.defaults() }
//   step:     let input = { move = 左右の -1 から 1, jump = if (押した瞬間) Jump.Pressed else if (押し続け) Jump.Held else Jump.Off, down = 下を押している };
//             { body = PlatformerBody.step(settings, solid, oneWay, tileSize, input, dt, w#body) | w }   // solid・oneWay は Grid.Cell -> Bool
//   View:     w#body#pos（足元）をそのまま基準に絵を置き、w#body#facing で左右を反転・w#body#onGround で空中の絵に替える
//             （※ pos は既に足元なので、スプライト高さ/2 を足すと床にめり込む。PxSprite の anchor が最下段なら pos#y - cell だけ引く）
pub mod Plugin.PlatformerBody {

    use fge::{Grid, Vec2}

    /// 調整値。cutJumpFactor は、ジャンプのボタンを離した時に上向きの速さを jumpSpeed のこの割合までに抑える（0 から 1）。
    pub type alias Settings = {
        gravity = Float64,
        runSpeed = Float64,
        accel = Float64,
        jumpSpeed = Float64,
        maxFall = Float64,
        coyoteSeconds = Float64,
        jumpBufferSeconds = Float64,
        cutJumpFactor = Float64,
        size = Vec2.Vec2
    }

    /// 体の状態。facing は 1 が右・-1 が左。coyoteLeft は縁を離れてからまだ跳べる残りの秒・bufferLeft は先行入力の残りの秒。
    pub type alias Body = {
        pos = Vec2.Vec2,
        vel = Vec2.Vec2,
        onGround = Bool,
        coyoteLeft = Float64,
        bufferLeft = Float64,
        facing = Float64
    }

    /// このフレームの入力。move は -1 から 1・jump は押し方（Jump）・down は下を押している。
    /// ジャンプの押し方: Off=押していない・Pressed=押した瞬間（押している間でもある）・Held=押し続けている。
    pub enum Jump with Eq {
        case Off
        case Pressed
        case Held
    }

    pub type alias Input = { move = Float64, jump = Jump, down = Bool }

    /// 1 度に進める時間の上限（秒）。これより長い dt は割って回す。
    /// WhyNot: 長い dt を 1 度に進めない。落ちる速さ × dt が 1 升を超えると、床を抜けて落ちる。
    def maxStep(): Float64 = 0.02

    /// 壁や床に触れているかを数える時の余り（px）。ちょうど境に立っていても隣のタイルを踏んだと数えない。
    def eps(): Float64 = 0.001

    /// 16px 升の横スクロール向けの目安（px と秒）。
    pub def defaults(): Settings =
        { gravity = 1500.0, runSpeed = 120.0, accel = 1200.0, jumpSpeed = 480.0, maxFall = 600.0,
          coyoteSeconds = 0.1, jumpBufferSeconds = 0.12, cutJumpFactor = 0.4, size = { x = 12.0, y = 14.0 } }

    /// 足元 pos に立って止まっている（右向き）。
    pub def init(pos: Vec2.Vec2): Body =
        { pos = pos, vel = Vec2.zero(), onGround = false, coyoteLeft = 0.0, bufferLeft = 0.0, facing = 1.0 }

    /// dt 秒進める（長い dt は割る）。solid は止める升・oneWay はすり抜け床（下からは通り、上から落ちると乗る）。
    pub def step(s: Settings, solid: Grid.Cell -> Bool, oneWay: Grid.Cell -> Bool, tileSize: Float64, input: Input, dt: Float64, body: Body): Body =
        stepWith({ apexSpeed = 0.0, apexGravity = 1.0, cornerPixels = 0, stepPixels = 0 },
            s, solid, oneWay, tileSize, input, dt, body)

    pub type alias Assist = { apexSpeed = Float64, apexGravity = Float64, cornerPixels = Int32, stepPixels = Int32 }

    /// apexSpeed は px/秒、apexGravity は重力倍率。stepPixels は段差を許すアクション中だけ指定する。
    pub def stepWith(assist: Assist, s: Settings, solid: Grid.Cell -> Bool, oneWay: Grid.Cell -> Bool,
                     tileSize: Float64, input: Input, dt: Float64, body: Body): Body =
        let n = Float64.ceil(dt / maxStep());
        let count = Float64.tryToInt32(n) |> Option.getWithDefault(1);
        let h = dt / Int32.toFloat64(Int32.max(1, count));
        let first = { bufferLeft = if (input#jump == Jump.Pressed) s#jumpBufferSeconds else body#bufferLeft | body };
        List.foldLeft((b, _) -> substep(assist, s, solid, oneWay, tileSize, input, h, b), first, List.range(0, Int32.max(1, count)))

    /// h 秒の 1 刻み: 横の速さ → ジャンプ → 重力 → 横に動かす → 縦に動かす。
    def substep(assist: Assist, s: Settings, solid: Grid.Cell -> Bool, oneWay: Grid.Cell -> Bool, ts: Float64, input: Input, h: Float64, b: Body): Body =
        let target = input#move * s#runSpeed;
        let vx = approach(b#vel#x, target, s#accel * h);
        let coyote = if (b#onGround) s#coyoteSeconds else Float64.max(0.0, b#coyoteLeft - h);
        let buffer = Float64.max(0.0, b#bufferLeft - h);
        let jumps = buffer > 0.0 and coyote > 0.0;
        let vyJump = if (jumps) 0.0 - s#jumpSpeed else b#vel#y;
        let vyCut = if (input#jump == Jump.Off and vyJump < 0.0) Float64.max(vyJump, 0.0 - s#jumpSpeed * s#cutJumpFactor) else vyJump;
        let scale = if (input#jump != Jump.Off and not b#onGround and assist#apexSpeed > 0.0 and Float64.abs(vyCut) <= assist#apexSpeed)
            Float64.max(0.01, Float64.min(1.0, assist#apexGravity)) else 1.0;
        let vy = Float64.min(s#maxFall, vyCut + s#gravity * scale * h);
        let facing = if (input#move > 0.0) 1.0 else if (input#move < 0.0) -1.0 else b#facing;
        let direct = moveX(s, solid, ts, vx * h, b#pos, vx);
        let moved = if (assist#stepPixels <= 0 or vx == 0.0 or snd(direct) != 0.0) direct else {
            let rise = b#pos#y - Int32.toFloat64(tileY(ts, b#pos#y)) * ts;
            if (rise <= 0.0 or rise > Int32.toFloat64(assist#stepPixels)) direct else {
                let lifted = moveY(s, solid, oneWay, ts, true, -rise, b#pos, -1.0);
                let retry = moveX(s, solid, ts, vx * h, fst(lifted), vx);
                if (snd(snd(lifted)) == 0.0 or snd(retry) == 0.0) direct else retry
            }
        };
        let vertical = moveY(s, solid, oneWay, ts, input#down, vy * h, fst(moved), vy);
        let fallen = if (assist#cornerPixels <= 0 or vy >= 0.0 or snd(snd(vertical)) != 0.0) vertical else {
            let pos = fst(moved);
            let left = pos#x - s#size#x / 2.0;
            let right = pos#x + s#size#x / 2.0;
            let dxL = Int32.toFloat64(tileX(ts, right - eps())) * ts - right;
            let dxR = Int32.toFloat64(tileX(ts, left) + 1) * ts - left;
            let offsets = if (dxR < Float64.abs(dxL)) List#{dxR, dxL} else List#{dxL, dxR};
            // 終点だけの検査では途中にある壁をすり抜ける。
            List.foldLeft((result, dx) ->
                if (snd(snd(result)) != 0.0 or Float64.abs(dx) > Int32.toFloat64(assist#cornerPixels)) result else {
                    let shifted = moveX(s, solid, ts, dx, pos, dx);
                    let retry = moveY(s, solid, oneWay, ts, input#down, vy * h, fst(shifted), vy);
                    if (snd(shifted) == 0.0 or snd(snd(retry)) == 0.0) result else retry
                }, vertical, offsets)
        };
        { pos = fst(fallen), vel = { x = snd(moved), y = snd(snd(fallen)) }, onGround = fst(snd(fallen)),
          coyoteLeft = if (jumps) 0.0 else coyote, bufferLeft = if (jumps) 0.0 else buffer, facing = facing }

    /// v を target へ最大 delta だけ近づける。
    def approach(v: Float64, target: Float64, delta: Float64): Float64 =
        if (v < target) Float64.min(target, v + delta) else Float64.max(target, v - delta)

    def tileX(ts: Float64, x: Float64): Int32 = Grid.cellAt(ts, { x = x, y = 0.0 })#x

    def tileY(ts: Float64, y: Float64): Int32 = Grid.cellAt(ts, { x = 0.0, y = y })#y

    /// 最初に true になる升の番号（なければ None）。
    def firstTile(blocked: Int32 -> Bool, indices: List[Int32]): Option[Int32] = List.find(blocked, indices)

    /// 横へ dx 動く。壁に当たればその手前で止まり、横の速さは 0 になる。
    def moveX(s: Settings, solid: Grid.Cell -> Bool, ts: Float64, dx: Float64, pos: Vec2.Vec2, vx: Float64): (Vec2.Vec2, Float64) =
        let half = s#size#x / 2.0;
        let rows = List.range(tileY(ts, pos#y - s#size#y), tileY(ts, pos#y - eps()) + 1);
        let hitsCol = c -> List.exists(r -> solid({ x = c, y = r }), rows);
        if (dx > 0.0) {
            let edge = pos#x + half;
            let cols = List.range(tileX(ts, edge - eps()) + 1, tileX(ts, edge + dx) + 1);
            match firstTile(hitsCol, cols) {
                case Some(c) => ({ x = Int32.toFloat64(c) * ts - half | pos }, 0.0)
                case None    => ({ x = pos#x + dx | pos }, vx)
            }
        } else if (dx < 0.0) {
            let edge = pos#x - half;
            let cols = List.reverse(List.range(tileX(ts, edge + dx), tileX(ts, edge + eps())));
            match firstTile(hitsCol, cols) {
                case Some(c) => ({ x = Int32.toFloat64(c + 1) * ts + half | pos }, 0.0)
                case None    => ({ x = pos#x + dx | pos }, vx)
            }
        } else (pos, vx)

    /// 縦へ dy 動く。戻りは (足元, (接地したか, 縦の速さ))。落ちる時は床の上で止まり、上へ行く時は天井の下で止まる。
    def moveY(s: Settings, solid: Grid.Cell -> Bool, oneWay: Grid.Cell -> Bool, ts: Float64, down: Bool, dy: Float64,
              pos: Vec2.Vec2, vy: Float64): (Vec2.Vec2, (Bool, Float64)) =
        let half = s#size#x / 2.0;
        let cols = List.range(tileX(ts, pos#x - half), tileX(ts, pos#x + half - eps()) + 1);
        if (dy > 0.0) {
            let feet = pos#y;
            let landsOn = r -> List.exists(c -> solid({ x = c, y = r }) or (not down and oneWay({ x = c, y = r }) and feet <= Int32.toFloat64(r) * ts + eps()), cols);
            let rows = List.range(tileY(ts, feet - eps()) + 1, tileY(ts, feet + dy) + 1);
            match firstTile(landsOn, rows) {
                case Some(r) => ({ y = Int32.toFloat64(r) * ts | pos }, (true, 0.0))
                case None    => ({ y = feet + dy | pos }, (false, vy))
            }
        } else if (dy < 0.0) {
            let head = pos#y - s#size#y;
            let hitsRow = r -> List.exists(c -> solid({ x = c, y = r }), cols);
            let rows = List.reverse(List.range(tileY(ts, head + dy), tileY(ts, head + eps())));
            match firstTile(hitsRow, rows) {
                case Some(r) => ({ y = Int32.toFloat64(r + 1) * ts + s#size#y | pos }, (false, 0.0))
                case None    => ({ y = pos#y + dy | pos }, (false, vy))
            }
        } else (pos, (false, vy))
}
