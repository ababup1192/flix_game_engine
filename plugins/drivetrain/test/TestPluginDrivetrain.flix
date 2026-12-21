mod TestPluginDrivetrain {
    use Plugin.Drivetrain

    def config(): Drivetrain.Config =
        { motor = { constant = 0.001, resistance = 0.5, rotorInertia = 0.00000004,
              thermalCapacity = 8.0, cooling = 0.1, tempCoefficient = 0.0039 },
          battery = { voltage = 3.0, resistance = 0.1, capacityAh = 1.0 },
          reduction = 4.0, wheelInertia = 0.000001, radius = 0.013, substeps = 8 }

    def input(): Drivetrain.Input =
        { powered = true, normalForce = 1.0, friction = 0.7, speed = 0.0, mass = 0.13, externalTorque = 0.0 }

    def initial(): Drivetrain.State = { wheelSpeed = 0.0, charge = 1.0, temperatureRise = 0.0 }

    @Test
    def airborne(): Unit \ Assert =
        let u = { normalForce = 0.0 | input() };
        Assert.assertTrue(match Drivetrain.step(config(),u,0.01,initial()) {
            case Some(a) => a#impulse==0.0 and a#state#wheelSpeed>0.0
            case None => false
        })

    @Test
    def loadSlowsMotor(): Unit \ Assert =
        let air = Drivetrain.step(config(),{ normalForce = 0.0 | input() },0.01,initial());
        let road = Drivetrain.step(config(),input(),0.01,initial());
        Assert.assertTrue(match (air,road) {
            case (Some(a),Some(b)) => a#state#wheelSpeed>b#state#wheelSpeed and b#current>a#current
            case _ => false
        })

    @Test
    def tractionLimit(): Unit \ Assert =
        let u = input();
        Assert.assertTrue(match Drivetrain.step(config(),u,0.01,initial()) {
            case Some(a) => a#impulse>0.0 and a#impulse<=0.01*u#normalForce*u#friction+0.000000001
            case None => false
        })

    @Test
    def discharge(): Unit \ Assert =
        let c = config();
        Assert.assertTrue(match Drivetrain.step(c,input(),0.01,initial()) {
            case Some(a) => a#state#charge<1.0 and a#state#temperatureRise>0.0 and a#terminalVoltage<c#battery#voltage
            case None => false
        })

    @Test
    def reflectedInertia(): Unit \ Assert =
        let c = config();
        let u = { powered = false, normalForce = 0.0, externalTorque = 0.001 | input() };
        let inertia = c#wheelInertia + c#motor#rotorInertia*c#reduction*c#reduction;
        Assert.assertTrue(match Drivetrain.step(c,u,0.01,initial()) {
            case Some(a) => Float64.abs(a#state#wheelSpeed - 0.01*u#externalTorque/inertia)<0.00000001 and a#peakTorque>0.0
            case None => false
        })

    @Test
    def coastingContactConservesMomentum(): Unit \ Assert =
        let c = config();
        let u = { powered = false, speed = 0.01 | input() };
        Assert.assertTrue(match Drivetrain.step(c,u,0.01,initial()) {
            case Some(a) => a#impulse<0.0 and Float64.abs(u#speed + a#impulse/u#mass - c#radius*a#state#wheelSpeed)<0.000000001
            case None => false
        })

    @Test
    def emptyPack(): Unit \ Assert =
        Assert.assertTrue(match Drivetrain.step(config(),input(),0.01,{ charge = 0.0 | initial() }) {
            case Some(a) => a#current==0.0 and a#state#wheelSpeed==0.0
            case None => false
        })

    @Test
    def invalidGear(): Unit \ Assert =
        Assert.assertTrue(match Drivetrain.step({ reduction = 0.0 | config() },input(),0.01,initial()) {
            case None => true
            case Some(_) => false
        })

    @Test
    def overloadAtPeak(): Unit \ Assert =
        match Drivetrain.step(config(), input(), 0.01, initial()) {
            case Some(a) =>
                let angle = -0.1 - a#peakAngleDelta;
                Assert.assertEq(expected = Some(7), Drivetrain.overloadedTooth(8, angle, a#peakTorque * 0.5, a))
            case None => bug!("invalid drive")
        }

    @Test
    def withinTorqueLimit(): Unit \ Assert =
        match Drivetrain.step(config(), input(), 0.01, initial()) {
            case Some(a) => Assert.assertTrue(Option.isEmpty(Drivetrain.overloadedTooth(8, 0.0, a#peakTorque, a)))
            case None => bug!("invalid drive")
        }
}
