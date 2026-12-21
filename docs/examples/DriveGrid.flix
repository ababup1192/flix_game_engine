// 1 秒の直線加速。係数は検証用の仮定値。実車のカタログ値ではありません。
mod DriveGrid {
    use Plugin.Drivetrain
    use Plugin.ParamSweep

    def simulate(c: Drivetrain.Config, u: Drivetrain.Input, s: Drivetrain.State, n: Int32): Option[(Float64, Float64)] =
        if (n == 0) Some((u#speed, s#temperatureRise))
        else match Drivetrain.step(c, u, 1.0 / 120.0, s) {
            case None => None
            case Some(a) => simulate(c, { speed = u#speed + a#impulse / u#mass | u }, a#state, n - 1)
        }

    def trial(row: List[Int32]): Unit \ IO = match row {
        case gear :: motor :: cell :: load :: Nil =>
            let ratio = 3.5 + 0.25 * Int32.toFloat64(gear);
            let k = 0.0011 + 0.0001 * Int32.toFloat64(motor);
            let r = 0.04 + 0.03 * Int32.toFloat64(cell);
            let mass = 0.11 + 0.01 * Int32.toFloat64(load);
            let c = { motor = { constant = k, resistance = 0.65, rotorInertia = 0.00000008,
                              thermalCapacity = 8.0, cooling = 0.1, tempCoefficient = 0.0039 },
                      battery = { voltage = 2.6, resistance = r, capacityAh = 0.95 },
                      reduction = ratio, wheelInertia = 0.000002, radius = 0.013, substeps = 4 };
            let u = { powered = true, normalForce = mass * 9.81, friction = 0.8, speed = 0.0,
                      mass = mass, externalTorque = -0.0008 };
            let s = { wheelSpeed = 0.0, charge = 1.0, temperatureRise = 0.0 };
            let result = match simulate(c, u, s, 120) {
                case None => List#{"error", "error"}
                case Some((speed, rise)) => List#{"${speed}", "${rise}"}
            };
            println(ParamSweep.csvRow(List#{"${ratio}", "${k}", "${r}", "${mass}"} ++ result))
        case _ => println("invalid row")
    }

    pub def report(): Unit \ IO =
        println(ParamSweep.csvRow(List#{"ratio", "Nm_A", "ohm", "kg", "m_s", "rise_K"}));
        match ParamSweep.fold(560, List#{5, 7, 4, 4}, (), (_, row) -> trial(row)) {
            case Ok(_) => ()
            case Err(e) => println("${e}")
        }
}
