pub mod Plugin.ThirdPerson {
    use fge::{CharacterBody3d, CollisionShape3d, CollisionWorld3d, Num, Vec3}

    /// forward と strafe は -1〜1。yaw は視点の絶対角（rad、0 は +Z）。jump は押した瞬間。
    pub type alias Input = { forward = Float64, strafe = Float64, yaw = Float64, jump = Bool }

    /// 速さは m/s、旋回は rad/s、時間は秒。jumpSpeed が 0 ならジャンプ無効。
    pub type alias Settings = { body = CharacterBody3d.Settings, speed = Float64, turnRate = Float64,
                                jumpSpeed = Float64, windup = Float64, landing = Float64 }

    pub def settings(): Settings =
        { body = CharacterBody3d.settings(0.3, 1.8), speed = 4.0, turnRate = 12.0,
          jumpSpeed = 4.5, windup = 0.0, landing = 0.15 }

    /// groundDistance は接地中の実移動距離。flight は滞空秒、windup と landing は残り秒。
    pub type alias State = { body = CharacterBody3d.Body, heading = Float64, groundDistance = Float64,
                             moving = Bool, jumping = Bool, windup = Float64, landing = Float64, flight = Float64 }

    pub def stateAt(feet: Vec3.Vec3, yaw: Float64): State =
        { body = CharacterBody3d.bodyAt(feet), heading = yaw, groundDistance = 0.0, moving = false,
          jumping = false, windup = 0.0, landing = 0.0, flight = 0.0 }

    pub def step(world: CollisionWorld3d.CollisionWorld3d, config: Settings, input: Input, dt: Float64, s: State): State =
        stepWith(world, Nil, config, input, dt, s)

    def wrapPi(a: Float64): Float64 = a - Num.tau() * Float64.floor((a + Num.pi()) / Num.tau())

    /// moving に動く障害物を渡せる。空中からの開始位置を保つため、初回も遠くの床へスナップしない。
    pub def stepWith(world: CollisionWorld3d.CollisionWorld3d, moving: List[CollisionShape3d.Box3d],
                     config: Settings, input: Input, dt: Float64, s: State): State =
        if (dt <= 0.0) s else {
            let yaw = input#yaw;
            let wishX = input#forward * Num.sin(yaw) + input#strafe * Num.cos(yaw);
            let wishZ = input#forward * Num.cos(yaw) - input#strafe * Num.sin(yaw);
            let len = Num.sqrt(wishX * wishX + wishZ * wishZ);
            let scale = config#speed / Float64.max(1.0, len);
            let start = if (input#jump and s#flight == 0.0 and not CharacterBody3d.isOnFloor(s#body)) {
                let snapped = CharacterBody3d.snapToFloor(world, moving, config#body, s#body);
                if (Float64.abs(snapped#feet#y - s#body#feet#y) < 0.0001) snapped else s#body
            } else s#body;
            let grounded = CharacterBody3d.isOnFloor(start);
            let pressed = grounded and input#jump and config#jumpSpeed > 0.0 and s#windup == 0.0;
            let prep = if (pressed) config#windup else s#windup;
            let launch = grounded and (pressed or prep > 0.0) and prep <= dt + 0.00001;
            let initial = if (launch) { footing = CharacterBody3d.Footing.Airborne(config#jumpSpeed) | start } else start;
            let body = CharacterBody3d.moveAndSlide(world, moving, config#body, Vec3.v3(wishX * scale, 0.0, wishZ * scale), dt, initial);
            let floor = CharacterBody3d.isOnFloor(body);
            let moved = Num.sqrt(Float64.pow(base = body#feet#x - s#body#feet#x, 2.0) + Float64.pow(base = body#feet#z - s#body#feet#z, 2.0));
            let turn = config#turnRate * dt;
            let heading = if (len < 0.01) s#heading else s#heading + Num.clamp(0.0 - turn, turn, wrapPi(Num.atan2(wishX, wishZ) - s#heading));
            { body = body, heading = heading, moving = moved > 0.00001,
              groundDistance = s#groundDistance + (if (floor) moved else 0.0),
              jumping = not floor and (launch or s#jumping),
              windup = if (floor and not launch) Float64.max(0.0, prep - dt) else 0.0,
              flight = if (floor) 0.0 else s#flight + dt,
              landing = if (not floor) 0.0 else if (s#flight > 0.1) config#landing else Float64.max(0.0, s#landing - dt) }
        }
}
