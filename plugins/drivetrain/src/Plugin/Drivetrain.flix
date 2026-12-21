pub mod Plugin.Drivetrain {
    use fge::Num

    pub type alias Motor = { constant = Float64, resistance = Float64, rotorInertia = Float64,
        thermalCapacity = Float64, cooling = Float64, tempCoefficient = Float64 }
    pub type alias Battery = { voltage = Float64, resistance = Float64, capacityAh = Float64 }
    pub type alias Config = { motor = Motor, battery = Battery, reduction = Float64,
        wheelInertia = Float64, radius = Float64, substeps = Int32 }
    pub type alias Input = { powered = Bool, normalForce = Float64, friction = Float64,
        speed = Float64, mass = Float64, externalTorque = Float64 }
    pub type alias State = { wheelSpeed = Float64, charge = Float64, temperatureRise = Float64 }
    pub type alias Output = { state = State, impulse = Float64, peakTorque = Float64,
        wheelAngleDelta = Float64, peakAngleDelta = Float64, current = Float64, terminalVoltage = Float64 }

    def finite(x: Float64): Bool = not Float64.isNan(x) and not Float64.isInfinite(x)
    def valid(c: Config, u: Input, t: Float64, s: State): Bool =
        let m = c#motor;
        let b = c#battery;
        c#substeps>=1 and c#substeps<=1024 and
        List.forAll(x -> finite(x) and x>0.0,
            List#{m#constant,m#resistance,m#rotorInertia,m#thermalCapacity,b#capacityAh,
                c#reduction,c#wheelInertia,c#radius,u#mass,t}) and
        List.forAll(x -> finite(x) and x>=0.0,
            List#{b#voltage,b#resistance,m#cooling,m#tempCoefficient,u#normalForce,
                u#friction,s#charge,s#temperatureRise}) and
        s#charge<=1.0 and finite(u#speed) and finite(u#externalTorque) and finite(s#wheelSpeed)

    def contact(c: Config, u: Input, dt: Float64, speed: Float64, momentum: Float64, inertia: Float64): Float64 =
        let limit = dt*u#normalForce*u#friction;
        let j = (c#radius*momentum - inertia*speed)/(c#radius*c#radius + inertia/u#mass);
        Float64.max(-limit,Float64.min(limit,j))

    def advance(c: Config, u: Input, dt: Float64, prev: Output): Output =
        let m = c#motor;
        let b = c#battery;
        let s = prev#state;
        let k = m#constant*c#reduction;
        let inertia = c#wheelInertia + m#rotorInertia*c#reduction*c#reduction;
        let winding = m#resistance*(1.0 + m#tempCoefficient*s#temperatureRise);
        let ohms = winding + b#resistance;
        let speed = u#speed + prev#impulse/u#mass;
        let momentum = inertia*s#wheelSpeed + dt*u#externalTorque;
        // WhyNot: 開放・残量制限時は逆起電力の項を残すと架空の制動がかかる。
        let coupled = inertia + dt*k*k/ohms;
        let driven = momentum + dt*k*b#voltage/ohms;
        let trial = contact(c,u,dt,speed,driven,coupled);
        let demand = (b#voltage - k*(driven - c#radius*trial)/coupled)/ohms;
        let capacity = b#capacityAh*3600.0;
        let current = if (u#powered) Float64.min(s#charge*capacity/dt,Float64.max(0.0,demand)) else 0.0;
        let total = momentum + dt*k*current;
        let impulse = contact(c,u,dt,speed,total,inertia);
        let omega = (total - c#radius*impulse)/inertia;
        let torque = c#wheelInertia*(omega - s#wheelSpeed)/dt + c#radius*impulse/dt - u#externalTorque;
        let heat = (m#thermalCapacity*s#temperatureRise + dt*current*current*winding)/(m#thermalCapacity + dt*m#cooling);
        let remaining = Float64.max(0.0,s#charge - dt*current/capacity);
        let angle = prev#wheelAngleDelta + omega*dt;
        { state = { wheelSpeed = omega, charge = remaining, temperatureRise = heat },
          impulse = prev#impulse + impulse, peakTorque = Float64.max(prev#peakTorque,Float64.abs(torque)),
          wheelAngleDelta = angle, peakAngleDelta = if (Float64.abs(torque) > prev#peakTorque) angle else prev#peakAngleDelta,
          current = current, terminalVoltage = b#voltage - current*b#resistance }

    def integrate(c: Config, u: Input, dt: Float64, n: Int32, prev: Output): Option[Output] =
        if (n==0) Some(prev) else {
            let a = advance(c,u,dt,prev);
            if (finite(a#wheelAngleDelta) and finite(a#current) and finite(a#terminalVoltage) and finite(a#peakTorque) and finite(a#impulse)
                and finite(a#state#wheelSpeed) and finite(a#state#temperatureRise) and finite(a#state#charge))
                integrate(c,u,dt,n - 1,a)
            else None
        }

    /// 角速度は出力軸の rad/s、接地力積は車体前方を正とする N·s。異常な入力は None。
    pub def step(c: Config, u: Input, dt: Float64, s: State): Option[Output] =
        if (not valid(c,u,dt,s)) None else
        integrate(c,u,dt/Int32.toFloat64(c#substeps),c#substeps,
            { state = s, impulse = 0.0, peakTorque = 0.0, wheelAngleDelta = 0.0, peakAngleDelta = 0.0,
              current = 0.0, terminalVoltage = c#battery#voltage })

    /// 過負荷になった出力ギヤの歯番号。開始角はラジアン。0 は歯 0 の先端側境界で、正方向に番号を振る。
    /// WhyNot: ステップの最後の角度で判定すると、高回転時にピーク荷重を受けていない歯まで進んでしまう。
    pub def overloadedTooth(teeth: Int32, startAngle: Float64, limit: Float64, output: Output): Option[Int32] =
        let turns = (startAngle + output#peakAngleDelta) / (2.0 * Num.pi());
        if (teeth < 1 or not finite(turns) or not finite(limit) or limit <= 0.0 or output#peakTorque <= limit) None
        else {
            let index = Num.floorInt((turns - Float64.floor(turns)) * Int32.toFloat64(teeth));
            Some(Int32.min(teeth - 1, index))
        }
}
