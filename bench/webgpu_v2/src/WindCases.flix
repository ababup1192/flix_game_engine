// 風で揺らす材質の場面: bench/scene3d の部屋の床に草の板（MultiMesh3d・instances・staticGroup）を立て、場面の time を 0 でない値にして GL と WebGPU で比べる。
// 草は全部同じ形と同じ材質の木で、instances の草だけ風の幅が倍（値の違う風の材質を 1 回の draw に混ぜると、片方の幅で揺れる）。
mod V2Wind {

    /// 部屋の 1 m（bench/scene3d の Room の長さの単位）。
    def meter(): Float64 = 16.0

    /// 根元が原点で高さ 1 m・幅 0.3 m の、目の側を向く白い板。
    def card(): Mesh3d.Mesh3d =
        let p = (x: Float64, y: Float64) -> Vec3.v3(x * meter(), y * meter(), 0.0);
        Mesh3d.fromPolygons({ points = p(-0.15, 0.0) :: p(-0.15, 1.0) :: p(0.15, 1.0) :: p(0.15, 0.0) :: Nil, color = Color.rgb(1.0, 1.0, 1.0) } :: Nil)

    /// 幅 strength（m）の風の草の材質（両面）。
    def grass(strength: Float64): Scene3d.Material3d =
        Scene3d.material({ name = "v2:grass", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid(Color.rgb(0.35, 0.8, 0.25)), alpha = ShaderDoc.Field.Const(1.0) }) })
            |> Scene3d.withDoubleSided(true)
            |> Scene3d.withWind({ direction = { x = 1.0, y = 0.3 }, strength = strength * meter(), frequency = 0.5, wavelength = 3.0 * meter(),
                                  weight = Scene3d.WindWeight.Height(meter()) })

    def at(x: Float64, z: Float64): Mat4.Mat4 = Mat4.translate(Vec3.v3(x * meter(), 0.0, z * meter()))

    /// 部屋（正面）の床に草を立てた場面（時刻 0.7 秒）。grouped なら instances の草も staticGroup へ移す。
    pub def room(kit: Room.Kit, grouped: Bool): Scene3d.Scene3dCmd =
        let r = Room.scene(kit, 0.0);
        let field = MultiMesh3d.build(card(), 12, i -> at(2.6 + Int32.toFloat64(Int32.remainder(i, 4)) * 0.45, 2.0 + Int32.toFloat64(i / 4) * 0.6))
            |> MultiMesh3d.withMaterial(grass(0.25));
        let tall = List.range(0, 4) |> List.map(i -> Scene3d.meshInstance(card(), at(4.6 + Int32.toFloat64(i) * 0.35, 2.3 + Int32.toFloat64(i) * 0.4))
            |> Scene3d.withMaterial(grass(0.5)));
        let short = List.range(0, 4) |> List.map(i -> Scene3d.meshInstance(card(), at(3.0 + Int32.toFloat64(i) * 0.4, 3.6 + Int32.toFloat64(i) * 0.3))
            |> Scene3d.withMaterial(grass(0.25)));
        let scene = { instances = List.append(r#instances, tall), multiMeshes = field :: r#multiMeshes, time = 0.7 | r };
        let items = short |> List.mapWithIndex((i, x) -> ("grass${i}", x));
        if (grouped) { groups = Scene3d.staticGroup("wind", items ::: (tall |> List.mapWithIndex((i, x) -> ("tall${i}", x)))) :: r#groups,
                       instances = r#instances | scene }
        else { groups = Scene3d.staticGroup("wind", items) :: r#groups | scene }
}
