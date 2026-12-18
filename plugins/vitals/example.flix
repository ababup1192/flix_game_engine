// Vitals.init で初期化。毎フレーム経過秒を渡す。接触時だけ押し返すベクトルを渡し、被弾成立時に SE を鳴らす。
mod VitalsExample {
    use Plugin.Vitals
    use fge::{Vec2}

    pub def step(v: Vitals.Vitals, dt: Float64, contact: Option[Vec2.Vec2]): (Vitals.Vitals, Bool) =
        let current = Vitals.tick(dt, v);
        match contact {
            case None => (current, false)
            case Some(knock) => Vitals.hurt(1, knock, 0.5, current)
        }
}
