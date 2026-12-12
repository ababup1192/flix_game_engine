// Scene3d.Internal.Instances — 置いた物・ビルボード・集まりの内側の判定（骨・境界・lightmap の使えない理由・影を落とす大きさ・tint・視錐台の外）。Scene3d の同じ名前の関数の中身。

pub mod Scene3d.Internal.Instances {
    use Scene3d.{Billboard3d, BillboardFields, Instance3d, InstanceData, InstanceFields, Lightmap, Scene3dCmd, StaticGroup, billboardFieldsOf, instanceFieldsOf, scene, staticGroupFieldsOf}
    use Scene3d.Backend.{billboardShadowMinFlat, billboardShadowOffsetOf, shadowCasterFieldsOf}

    /// 置いた物が影の地図（太陽・スポット・点光源）に描かれるか: withInstanceCastShadows が偽でなく、材質が奥の透ける読み（SceneColor・SceneDepthDifference）を持たない。
    /// 奥が透けて見える物（水・ガラス）は影を落とさない方が正しく、書き忘れの余地が無いよう Spec から決める。
    // WhyNot: 映り込みだけの材質（Reflections.ScreenSpace）は外さない — 床・壁・車の下の影は消えない。
    pub def castsShadowFields(f: InstanceFields): Bool = f#castShadows and not seesThroughOf(f)

    /// 画素の模様で透かしている物か（withDitherOpacity・withDitherComplement のどちらでも。既定の 1 だけが偽）。
    // WhyNot: `>= 1.0` や `< 1.0` で比べない — 補い（1 超）が「透かしていない」に混ざり、つないだ形が全部同じ割合になる。
    pub def isDitheredFields(f: InstanceFields): Bool = f#ditherOpacity != 1.0

    /// 置いた物の材質が奥の透ける読みを持つか（材質の値ごとに初めて読んだ時に求めた Lazy）。
    def seesThroughOf(f: InstanceFields): Bool = match f#material {
        case None    => false
        case Some(m) => force Scene3d.materialFieldsOf(m)#seesThrough
    }

    pub def skinningOfFields(r: InstanceFields): Option[Pose3d.Pose3d] =
        Option.flatMap(p -> Option.flatMap(top ->
            if (top < Pose3d.jointCount(p)) Some(p) else None, Mesh3d.maxSkinJoint(r#mesh)), r#pose)

    pub def worldBoundsOfFields(r: InstanceFields): Option[Mesh3d.Bounds] =
        if (isNeverCulledFields(r)) None
        else Some(worldBoxOf(Mesh3d.bounds(r#mesh), Mat4.asRows(r#world)))

    /// 箱 b の 8 つの角を行列 m（Mat4.asRows の行優先の 16 個）で写して囲む箱。
    /// Mesh3d.boundsOfPoints(Mesh3d.cornersOf(b) |> List.map(Mat4.apply(m))) とビットまで同じ値を返す:
    /// 角の順は cornersOf と同じ・写す式は Mat4.apply と同じ順に左から足す・畳み方は reduceLeft と同じ（最初の角を初値にして Float64.min(acc, 次)）。
    // WhyNot: cornersOf と List.map と boundsOfPoints で書かない — 角と写した点の List・軸ごとの List（6 本）と、apply の中の
    //   cell の返す値の箱を、置いた物 1 個ごとに毎コマ作る（plans の frame-alloc）。
    // WhyNot: ±∞ から畳まない・Math.min や < に替えない — Float64.min は `if (x <= y) x else y` なので −0.0 と NaN では引数の順で答えが変わる。
    //   今の畳み方と同じ順・同じ関数で畳まないと、境目の値の最後の桁や符号が変わる。
    // WhyNot: 行列の欄を角ごとに Vector.get で読まない — 12 個を頭で 1 回だけ読む。
    def worldBoxOf(b: Mesh3d.Bounds, m: Vector[Float64]): Mesh3d.Bounds =
        let m00 = Vector.get(0, m);  let m01 = Vector.get(1, m);  let m02 = Vector.get(2, m);  let m03 = Vector.get(3, m);
        let m10 = Vector.get(4, m);  let m11 = Vector.get(5, m);  let m12 = Vector.get(6, m);  let m13 = Vector.get(7, m);
        let m20 = Vector.get(8, m);  let m21 = Vector.get(9, m);  let m22 = Vector.get(10, m); let m23 = Vector.get(11, m);
        let lx = b#min#x; let ly = b#min#y; let lz = b#min#z;
        let hx = b#max#x; let hy = b#max#y; let hz = b#max#z;
        // 角 0〜7 = cornersOf の順（x → y → z の順に lo / hi を替える）。
        let x0 = m00 * lx + m01 * ly + m02 * lz + m03; let y0 = m10 * lx + m11 * ly + m12 * lz + m13; let z0 = m20 * lx + m21 * ly + m22 * lz + m23;
        let x1 = m00 * hx + m01 * ly + m02 * lz + m03; let y1 = m10 * hx + m11 * ly + m12 * lz + m13; let z1 = m20 * hx + m21 * ly + m22 * lz + m23;
        let x2 = m00 * lx + m01 * hy + m02 * lz + m03; let y2 = m10 * lx + m11 * hy + m12 * lz + m13; let z2 = m20 * lx + m21 * hy + m22 * lz + m23;
        let x3 = m00 * hx + m01 * hy + m02 * lz + m03; let y3 = m10 * hx + m11 * hy + m12 * lz + m13; let z3 = m20 * hx + m21 * hy + m22 * lz + m23;
        let x4 = m00 * lx + m01 * ly + m02 * hz + m03; let y4 = m10 * lx + m11 * ly + m12 * hz + m13; let z4 = m20 * lx + m21 * ly + m22 * hz + m23;
        let x5 = m00 * hx + m01 * ly + m02 * hz + m03; let y5 = m10 * hx + m11 * ly + m12 * hz + m13; let z5 = m20 * hx + m21 * ly + m22 * hz + m23;
        let x6 = m00 * lx + m01 * hy + m02 * hz + m03; let y6 = m10 * lx + m11 * hy + m12 * hz + m13; let z6 = m20 * lx + m21 * hy + m22 * hz + m23;
        let x7 = m00 * hx + m01 * hy + m02 * hz + m03; let y7 = m10 * hx + m11 * hy + m12 * hz + m13; let z7 = m20 * hx + m21 * hy + m22 * hz + m23;
        let minX = Float64.min(Float64.min(Float64.min(Float64.min(Float64.min(Float64.min(Float64.min(x0, x1), x2), x3), x4), x5), x6), x7);
        let minY = Float64.min(Float64.min(Float64.min(Float64.min(Float64.min(Float64.min(Float64.min(y0, y1), y2), y3), y4), y5), y6), y7);
        let minZ = Float64.min(Float64.min(Float64.min(Float64.min(Float64.min(Float64.min(Float64.min(z0, z1), z2), z3), z4), z5), z6), z7);
        let maxX = Float64.max(Float64.max(Float64.max(Float64.max(Float64.max(Float64.max(Float64.max(x0, x1), x2), x3), x4), x5), x6), x7);
        let maxY = Float64.max(Float64.max(Float64.max(Float64.max(Float64.max(Float64.max(Float64.max(y0, y1), y2), y3), y4), y5), y6), y7);
        let maxZ = Float64.max(Float64.max(Float64.max(Float64.max(Float64.max(Float64.max(Float64.max(z0, z1), z2), z3), z4), z5), z6), z7);
        { min = Vec3.v3(minX, minY, minZ), max = Vec3.v3(maxX, maxY, maxZ) }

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

    // WhyNot: 末尾を intersectsBox の呼び出しにしない — 続きの入れ物を物ごとに作る（docs/performance.md の 13 節）。
    pub def isOutsideFrustumFields(f: Frustum.Frustum, r: InstanceFields): Bool =
        if (isNeverCulledFields(r)) false
        else {
            let b = Mesh3d.bounds(r#mesh);
            if (Frustum.intersectsBox(f, b#min, b#max, r#world)) false else true
        }

    /// 不透明かつ頂点変位・発光を持たない物の AABB 最近接点が eye から fogFar より遠いか。
    pub def isBeyondFog(eye: Vec3.Vec3, fogFar: Float64, i: Scene3d.Instance3d): Bool =
        let fields = Scene3d.instanceFieldsOf(i);
        let skip = Scene3d.Backend.isBlendedFields(fields) or (fields#material |> Option.exists(m -> {
            let mf = Scene3d.materialFieldsOf(m);
            Option.nonEmpty(mf#worldPositionOffset) or Option.nonEmpty(mf#emission)
        }));
        if (skip) false
        else match worldBoundsOfFields(fields) {
            case None    => false
            case Some(b) =>
                let dx = Float64.max(0.0, Float64.max(b#min#x - eye#x, eye#x - b#max#x));
                let dy = Float64.max(0.0, Float64.max(b#min#y - eye#y, eye#y - b#max#y));
                let dz = Float64.max(0.0, Float64.max(b#min#z - eye#z, eye#z - b#max#z));
                dx * dx + dy * dy + dz * dz > fogFar * fogFar
        }

    /// 視錐台で間引かない物か（骨つき・頂点の無い形）。world の箱も持たない（worldBoundsOfFields が None）。
    def isNeverCulledFields(r: InstanceFields): Bool = isSkinnedFields(r) or Mesh3d.vertexCount(r#mesh) == 0

    // WhyNot: 骨つきかを skinningOfFields で見ない — Option と閉包を物ごとに作り、影の面ごとに通る道で割り当てが積もる。
    // skinningOfFields が Some になるか（姿勢があり、形の使うジョイントの番号の最大が姿勢のジョイントの数より小さい）。
    def isSkinnedFields(r: InstanceFields): Bool = match r#pose {
        case None    => false
        case Some(p) => isJointInRange(Mesh3d.maxSkinJoint(r#mesh), Pose3d.jointCount(p))
    }

    def isJointInRange(top: Option[Int32], count: Int32): Bool = match top {
        case Some(t) => t < count
        case None    => false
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
