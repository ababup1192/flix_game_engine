// Scene3d.Internal.Instances — 置いた物・ビルボード・集まりの内側の判定（骨・境界・lightmap の使えない理由・影を落とす大きさ・tint・視錐台の外）。Scene3d の同じ名前の関数の中身。

pub mod Scene3d.Internal.Instances {
    use Scene3d.{Billboard3d, BillboardFields, Instance3d, InstanceData, InstanceFields, Lightmap, Scene3dCmd, StaticGroup, billboardFieldsOf, billboardShadowMinFlat, billboardShadowOffsetOf, instanceFieldsOf, scene, shadowCasterFieldsOf, staticGroupFieldsOf}

    /// 置いた物が影の地図（太陽・スポット・点光源）に描かれるか: withInstanceCastShadows が偽でなく、材質が奥の透ける読み（SceneColor・SceneDepthDifference）を持たない。
    /// 奥が透けて見える物（水・ガラス）は影を落とさない方が正しく、書き忘れの余地が無いよう Spec から決める。
    // WhyNot: 映り込みだけの材質（Reflections.ScreenSpace）は外さない — 床・壁・車の下の影は消えない。
    pub def castsShadowFields(f: InstanceFields): Bool = f#castShadows and not seesThroughOf(f)

    /// 置いた物の材質が奥の透ける読みを持つか（材質の値ごとに初めて読んだ時に求めた Lazy）。
    def seesThroughOf(f: InstanceFields): Bool = match f#material {
        case None    => false
        case Some(m) => force Scene3d.materialFieldsOf(m)#seesThrough
    }

    pub def skinningOfFields(r: InstanceFields): Option[Pose3d.Pose3d] =
        Option.flatMap(p -> Option.flatMap(top ->
            if (top < Pose3d.jointCount(p)) Some(p) else None, Mesh3d.maxSkinJoint(r#mesh)), r#pose)

    pub def worldBoundsOfFields(r: InstanceFields): Option[Mesh3d.Bounds] =
        if (Option.nonEmpty(skinningOfFields(r)) or Mesh3d.vertexCount(r#mesh) == 0) None
        else Some(Mesh3d.boundsOfPoints(Mesh3d.cornersOf(Mesh3d.bounds(r#mesh)) |> List.map(Mat4.apply(r#world))))

    pub def lightmapProblem(f: InstanceFields): Option[String] =
        f#lightmap |> Option.flatMap(lm ->
            if (Option.isEmpty(f#material)) Some("scene3d: lightmap ${lm#texture} を付けた物に材質が無い — lightmap を使わずに描く（Scene3d.material で包む）")
            else if (Option.nonEmpty(skinningOfFields(f))) Some("scene3d: lightmap ${lm#texture} は骨つきの物には使わない — 今の光で描く")
            else if (Option.isEmpty(Mesh3d.uvs2(f#mesh))) Some("scene3d: lightmap ${lm#texture} を付けた形に 2 本目の uv が無い — lightmap を使わずに描く（glb の TEXCOORD_1 か Mesh3d.withUvs2）")
            else if (not String.startsWith(prefix = Texture3d.namePrefix(), lm#texture)) Some("scene3d: lightmap の名前 ${lm#texture} は場面の textures の絵（Texture3d.name）でない — lightmap を使わずに描く")
            else None)

    /// 影の地図に描く大きさが残るか（shadowCasterScale の成分が両方とも正）。
    pub def hasShadowCasterSize(f: BillboardFields): Bool = f#shadowCasterScale#x > 0.0 and f#shadowCasterScale#y > 0.0

    pub def tintedBy(c: Color, i: Instance3d): Instance3d =
        let InstanceData.InstanceData(f) = i;
        InstanceData.InstanceData({ tint = Color.rgb(f#tint#r * c#r, f#tint#g * c#g, f#tint#b * c#b) | f })

    pub def isOutsideFrustumFields(f: Frustum.Frustum, r: InstanceFields): Bool =
        if (Option.nonEmpty(skinningOfFields(r)) or Mesh3d.vertexCount(r#mesh) == 0) false
        else {
            let b = Mesh3d.bounds(r#mesh);
            not Frustum.intersectsBox(f, b#min, b#max, r#world)
        }

    pub def isBillboardOutsideFrustum(f: Frustum.Frustum, b: Billboard3d): Bool =
        let r = billboardFieldsOf(b);
        let reach = (a: Float64) -> Float64.max(Float64.abs(a), Float64.abs(1.0 - a));
        let rx = r#size#x * reach(r#anchor#x);
        let ry = r#size#y * reach(r#anchor#y);
        not Frustum.intersectsSphere(f, r#position, Num.sqrt(rx * rx + ry * ry))

    pub def lightmapOfFields(f: InstanceFields): Option[Lightmap] =
        if (Option.nonEmpty(lightmapProblem(f))) None
        else f#lightmap |> Option.map(lm -> { intensity = if (lm#intensity > 0.0 and not Float64.isInfinite(lm#intensity)) lm#intensity else 0.0,
                                              maxLevels = Int32.max(1, lm#maxLevels),
                                              uvRect = if (Scene3d.Internal.LightmapRect.isUsable(lm#uvRect)) lm#uvRect else Scene3d.Internal.LightmapRect.whole() | lm })

    pub def lightmapWarning(i: Instance3d): Option[String] =
        let f = instanceFieldsOf(i);
        match lightmapProblem(f) {
            case Some(line) => Some(line)
            case None       => f#lightmap |> Option.flatMap(lm -> Scene3d.Internal.LightmapRect.problemOf(lm#texture, lm#uvRect))
        }

    pub def skinningWarning(i: Instance3d): Option[String] =
        let r = instanceFieldsOf(i);
        Option.flatMap(p -> Option.flatMap(top -> {
            if (top < Pose3d.jointCount(p)) None
            else Some("scene3d: 形のジョイントの番号 ${top} が Pose のジョイントの数 ${Pose3d.jointCount(p)} 以上なので、曲げずに描く")
        }, Mesh3d.maxSkinJoint(r#mesh)), r#pose)

    pub def groupInstancesOf(g: StaticGroup): List[Instance3d] =
        let r = staticGroupFieldsOf(g);
        let white = r#tint#r == 1.0 and r#tint#g == 1.0 and r#tint#b == 1.0;
        r#items |> List.filterMap(match (key, i) ->
            if (Set.memberOf(key, r#removed)) None
            else if (white) Some(i)
            else Some(tintedBy(r#tint, i)))

    pub def billboardShadowRightOf(toward: Vec3.Vec3, fallback: Vec3.Vec3): Vec3.Vec3 =
        let hx = toward#x;
        let hz = toward#z;
        let len = Num.sqrt(hx * hx + hz * hz);
        if (len < 1.0e-6) fallback
        else Vec3.v3(0.0 - hz / len, 0.0, hx / len)

    pub def billboardShadowPointOf(f: BillboardFields, toward: Vec3.Vec3, v: Float64): Vec3.Vec3 =
        let flat = Float64.max(billboardShadowMinFlat(), Num.sqrt(toward#x * toward#x + toward#z * toward#z));
        let offset = billboardShadowOffsetOf(f) / flat;
        Vec3.v3(f#position#x + toward#x * offset, f#position#y + (f#anchor#y - v) * f#size#y + toward#y * offset, f#position#z + toward#z * offset)

    pub def shadowCastingBillboardsOf(frustum: Frustum.Frustum, scene: Scene3dCmd): List[BillboardFields] =
        scene#billboards |> List.filter(b -> { let f = billboardFieldsOf(b); f#castShadows and hasShadowCasterSize(f) } and not isBillboardOutsideFrustum(frustum, b))
            |> List.map(b -> shadowCasterFieldsOf(billboardFieldsOf(b)))
}
