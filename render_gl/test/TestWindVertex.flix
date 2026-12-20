// 風で揺らす材質（Scene3d.withWind）の、プログラムの版・鍵・記録・頂点シェーダーの字。GL を呼ばずに決まる所。
mod Render3d.TestWindVertex {
    use Render3d.Batch.{batchKeyOf}
    use Render3d.DrawMode
    use Render3d.ShaderLibrary.{collectionOfJson, collectionToJson, shapeKeys}

    def solidMaterial(): Scene3d.Material3d =
        Scene3d.material({ name = "wind", cycleRate = 0.0, bindings = Nil,
                           out = ShaderDoc.Out.Fill({ shade = ShaderDoc.Shade.Solid({ r = 0.3, g = 0.8, b = 0.2 }), alpha = ShaderDoc.Field.Const(1.0) }) })

    def windOf(strength: Float64): Scene3d.Wind = { strength = strength | Scene3d.defaultWind() }

    /// 時刻だけでプログラムは増えない。同じ材質を使う別の軌道と風を取り違えない。
    @Test
    def testMotionProgramsShareOnlyTheSamePath(): Unit \ Assert = region rc {
        let zero = MultiMesh3d.Signal.F(0.0);
        let one = MultiMesh3d.Signal.F(1.0);
        let animate = MultiMesh3d.animated(rc, {mesh=card(), count=1, material=solidMaterial(),color=_ -> Color.rgb(1.0,1.0,1.0),
            seed=_ -> 0.0}, (item, frame) -> {
                let x = item(s -> s);
                let t = frame(f -> f);
                offset -> {position=(if (offset) x+t else t,zero,zero),rotation=(zero,zero,zero),scale=(one,one,one)}
            });
        let fields = (offset,t) -> {
            let mm = animate(offset)(t);
            Scene3d.materialFieldsOf(Option.getWithDefault(solidMaterial(),MultiMesh3d.Backend.blocksOf(mm)#material))
        };
        let key = m -> Render3d.ProgramKey.materialKey(m,kindOf(m));
        let a = fields(false,0.0);
        let b = fields(false,1.0);
        let c = fields(true,0.0);
        let gl = Render3dGlsl.materialVertexSourceOf({skinned=false,uv=false,lightmap=false}, false,true);
        let web = Render3dWgsl.materialVertexSourceOf(false,false,false,false,true);
        Assert.assertTrue(key(a)==key(b) and key(a)!=key(c) and key(a)!=key(windFields(1.0))
            and Scene3d.Internal.Wind.uniformOf(a)!=Scene3d.Internal.Wind.uniformOf(b)
            and not String.contains(substr=Render3d.ShaderLibrary.motionPlaceholder(), Render3d.ShaderLibrary.withMotion(false,a,gl))
            and String.contains(substr="r3d_position, 1.0", Render3d.ShaderLibrary.withMotion(false,a,gl))
            and String.contains(substr="r3d_position, 1.0", Render3d.ShaderLibrary.withMotion(true,a,web)))
    }

    /// 風の uniform は上書きしない。個体の動きだけ CPU で解いて風を残す。
    @Test
    def testAnimatedWindKeepsVertexOffset(): Unit \ Assert = region rc {
        let material = Scene3d.withWind(windOf(0.7),solidMaterial());
        let zero = MultiMesh3d.Signal.F(0.0);
        let one = MultiMesh3d.Signal.F(1.0);
        let make = MultiMesh3d.animated(rc, {mesh=card(), count=1, material=material, color=_ -> Color.rgb(1.0,1.0,1.0), seed=i -> i},
            (_, frame) -> {
                let t = frame(x -> x);
                _ -> {position=(t,zero,zero),rotation=(zero,zero,zero),scale=(one,one,one)}
            });
        let animated = make(())(4.0);
        let r = MultiMesh3d.fieldsOf(animated);
        let mat = Scene3d.materialFieldsOf(Option.getWithDefault(solidMaterial(),r#material));
        Assert.assertTrue(Option.nonEmpty(MultiMesh3d.Backend.blocksOf(animated)#cpuMotion) and Vector.get(3,r#transforms) == 4.0
            and Scene3d.Internal.Wind.uniformOf(mat) == Scene3d.Internal.Wind.uniformOf(windFields(0.7)))
    }

    def windFields(strength: Float64): Scene3d.MaterialFields = Scene3d.materialFieldsOf(Scene3d.withWind(windOf(strength), solidMaterial()))

    def card(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)

    def cardDraw(): Render3d.MeshDraw =
        { fields = Scene3d.instanceFieldsOf(Scene3d.meshInstance(card(), Mat4.identity())), pose = None, poseRow = 0, culled = false }

    def kindOf(m: Scene3d.MaterialFields): Render3d.ProgramKey.ProgramKind =
        Render3d.ScenePlan.kindOf(false, Render3d.ProgramKey.defaultShaderVariant(), cardDraw(), m)

    def vertexKey(wind: Bool): Render3d.ShaderSourceKey =
        Render3d.ShaderSourceKey.MaterialVertex({ skinned = false, uv = true, lightmap = false, psx = false, wind = wind, tint = false })

    // ── 版と鍵 ──

    /// 風の材質は wind の版・風の無い材質は wind でない版。
    @Test
    def testKindFollowsMaterialWind(): Unit \ Assert =
        Assert.assertEq(expected = (true, false), (Render3d.ProgramKey.windOfKind(kindOf(windFields(0.2))), Render3d.ProgramKey.windOfKind(kindOf(Scene3d.materialFieldsOf(solidMaterial())))))

    /// 材質のプログラムの鍵は、風の版だけ +wind が付き、ほかは風の無い版と同じ字。
    @Test
    def testMaterialKeyAddsWindFlag(): Unit \ Assert =
        let m = windFields(0.2);
        let plain = Render3d.ProgramKey.materialKey(m, Render3d.TestKind.pack({ wind = false | Render3d.TestKind.unpack(kindOf(m)) }));
        Assert.assertEq(expected = String.replace(src = "3d", dst = "3d+wind", plain), Render3d.ProgramKey.materialKey(m, kindOf(m)))

    /// 材質の頂点の鍵の字は、風の版だけ末尾に +wind が付く。
    @Test
    def testVertexKeyStringAddsWindLast(): Unit \ Assert =
        Assert.assertEq(expected = ("material.vs+uv", "material.vs+uv+wind"),
                        (Render3d.ShaderSourceKey.toKeyString(vertexKey(false)), Render3d.ShaderSourceKey.toKeyString(vertexKey(true))))

    /// 風の値の違う材質は違う batch の鍵（1 回の draw に混ぜない）。
    @Test
    def testDifferentWindSplitsBatch(): Unit \ Assert =
        let keyOf = (m: Scene3d.MaterialFields) -> batchKeyOf(DrawMode.Instanced, cardDraw(), Some((m, kindOf(m))));
        Assert.assertTrue(keyOf(windFields(0.2)) != keyOf(windFields(0.4)))

    /// 同じ風の材質は同じ batch の鍵。
    @Test
    def testSameWindSharesBatch(): Unit \ Assert =
        let keyOf = (m: Scene3d.MaterialFields) -> batchKeyOf(DrawMode.Instanced, cardDraw(), Some((m, kindOf(m))));
        Assert.assertTrue(keyOf(windFields(0.2)) == keyOf(windFields(0.2)))

    /// 奥行きの書き出しでは、風の材質も材質のプログラムで描く（cutout でも両面でもない材質は形だけ）。
    @Test
    def testWindMaterialIsWantedInDepth(): Unit \ Assert =
        Assert.assertEq(expected = (true, false),
                        (Render3d.ScenePlan.isWantedInDepth(windFields(0.2)), Render3d.ScenePlan.isWantedInDepth(Scene3d.materialFieldsOf(solidMaterial()))))

    // ── 記録（web/shader-variants.json） ──

    /// 風の形を記録して読み直すと、風の形のまま戻る。
    @Test
    def testWindShapeRoundTrips(): Unit \ Assert =
        let c = shapeKeys(kindOf(windFields(0.2)), false, false);
        Assert.assertEq(expected = Ok(Map.keysOf(c#materialShapes)), collectionOfJson(collectionToJson(c)) |> Result.map(r -> Map.keysOf(r#materialShapes)))

    /// 風の無い形の記録の字に wind の欄は出ない。
    @Test
    def testPlainShapeDoesNotWriteWind(): Unit \ Assert =
        let c = shapeKeys(kindOf(Scene3d.materialFieldsOf(solidMaterial())), false, false);
        Assert.assertFalse(String.contains(substr = "wind", collectionToJson(c)))

    /// 風の形の記録から、風の材質の頂点の字の鍵が作られる。
    @Test
    def testWindShapeRequiresWindVertex(): Unit \ Assert =
        let c = shapeKeys(kindOf(windFields(0.2)), false, false);
        let names = Render3d.ShaderLibrary.requiredKeysOf(c) |> List.map(Render3d.ShaderSourceKey.toKeyString) |> List.toSet;
        Assert.assertTrue(Set.memberOf("material.vs+wind", names))

    // ── 頂点シェーダーの字 ──

    /// GLSL の頂点を動かす版は、uWindShape.w が 0 なら world に r3d_windOffset を足す。
    @Test
    def testGlslWindVertexAddsOffset(): Unit \ Assert =
        let source = Render3dGlsl.materialVertexSourceOf({ skinned = false, uv = true, lightmap = false }, false, true);
        Assert.assertTrue(String.contains(substr = ": r3d_windOffset(localPosition.xyz, r3d_rest, aColor, uTime, uWindWave, uWindShape);", source))

    /// GLSL の頂点を動かす版は、uWindShape.w が 1 なら world に r3d_waveOffset を足し、法線を r3d_waveNormal にする。
    @Test
    def testGlslWavesVertexReplacesNormal(): Unit \ Assert =
        let source = Render3dGlsl.materialVertexSourceOf({ skinned = false, uv = true, lightmap = false }, false, true);
        Assert.assertTrue(String.contains(substr = "r3d_waves ? r3d_waveOffset(r3d_rest, aColor, uTime, uWindWave, uWindShape)", source) and
                          String.contains(substr = "r3d_waves ? r3d_waveNormal(r3d_rest, aColor, uTime, uWindWave, uWindShape)", source))

    /// GLSL の風の無い版は r3d_windOffset を持たない。
    @Test
    def testGlslPlainVertexHasNoWind(): Unit \ Assert =
        Assert.assertFalse(String.contains(substr = "r3d_windOffset", Render3dGlsl.materialVertexSourceFor({ skinned = false, uv = true, lightmap = false }, false)))

    /// WGSL の風の版は group 1 の r3dDraw（drawBinding の番号）と sg の頭の uTime をvertex ステージで読む。
    @Test
    def testWgslWindVertexReadsGroup1(): Unit \ Assert =
        let source = Render3dWgsl.materialVertexSourceOf(true, false, false, false, true);
        Assert.assertTrue(String.contains(substr = "@group(1) @binding(${Render3dWgsl.drawBinding()}) var<uniform> r3dDraw: R3dDraw;", source)
                          and String.contains(substr = "sg.uTime, r3dDraw.uWindWave, r3dDraw.uWindShape", source))

    @Test
    def testWaveGridUsesFirstLinearTexture(): Unit \ Assert =
        let source = Render3dWgsl.materialVertexSourceOf(true,false,false,false,true);
        let spec = (Scene3d.materialFieldsOf(Scene3d.solidMaterial(Color.rgb(0.0,0.1,0.2))))#spec;
        Assert.assertEq(expected=source,Render3dWgsl.withWaveGrid(spec,source));
        let g = {name="height",origin=Vec2.v2(-4.0,-3.0),size=Vec2.v2(8.0,12.0),width=1.0/3.0};
        let water = Scene3d.WaveGrid.withGrid(g,spec);
        Assert.assertEq(expected=List#{("height",ShaderDoc.FilterMode.Linear)},ShaderDoc.texReads(water));
        let vertex = Render3dWgsl.withWaveGrid(water,source);
        Assert.assertTrue(String.contains(substr="r3d_offset.y += height",vertex));
        Assert.assertTrue(String.contains(substr="@binding(1) var r3dHeight:",vertex))
}
