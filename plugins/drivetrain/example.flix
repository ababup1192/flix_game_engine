// 車体の固定更新から呼び、戻り値の state と speed を次の更新に渡します。
// 初回は wheelSpeed と temperatureRise を 0.0、charge を 1.0 にします。
mod DrivetrainExample {
    use Plugin.Drivetrain

    pub def advance(c: Drivetrain.Config, u: Drivetrain.Input, dt: Float64, s: Drivetrain.State):
            Option[{ state = Drivetrain.State, speed = Float64, motorSpeed = Float64 }] =
        Option.map(a -> { state = a#state, speed = u#speed + a#impulse/u#mass,
            motorSpeed = c#reduction*a#state#wheelSpeed },Drivetrain.step(c,u,dt,s))
}
