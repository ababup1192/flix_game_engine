mod Render3d.GlState {
    import fge.gl.GlConst
    import fge.gl.GlContext
    use Render3d.ShaderLibrary.{ShaderSources}
    use Render3d.ScenePlan.{PlanCaps}
    use Render3d.Counts.{count, countDrawCallAt}
    use Render3d.Uniforms.{R3dUniform, UniformLocations, put1i, put2f, put3f, putMatrix4}
    use Render3d.{MaterialEntry, MeshEntry, PreloadState, ProgramUniforms, ShadowTarget, SkinnedPrograms, missingBillboardTextureLine}

    /// billboardVao = 板の VAO（location 0 = 四角の角・1〜4 = 板ごとの値）・billboardVbo = 板ごとの値の VBO・billboardBuf = それへ送る前に詰める入れ物。
    // WhyNot: 板ごとの値の attribute を quadVao に持たせない — quadVao は Design の重ねも使い、そちらは location 1〜4 を読まない。
    pub type alias Programs = { lit = ProgramUniforms, depth = ProgramUniforms, billboard = ProgramUniforms, blit = ProgramUniforms, quadVao = Int32, quadVbo = Int32,
                            billboardVao = Int32, billboardVbo = Int32, billboardBuf = RenderBuf.Buf }

    /// 3D の描き手の状態（GL の文脈ごとに 1 つ）。meshes = 形の置き場の表（番号と上限）・meshEntriesRef = 表の番号 → GPU に置いたメッシュ。
    pub type alias State = {
        meshes = Render3d.MeshTable.Table,
        meshEntriesRef = Ref[Map[Int32, MeshEntry], Global],
        // 場面の絵を GPU に持つ量の上限（バイト）。
        textureByteBudget = Int64,
        // 場面の絵の置き場の枚数の上限（project.json の scene3dTextureBudgetCount）。
        textureCountBudget = Int32,
        // [新しい鍵を上げたコマが続いた数, 知らせ済みなら 1, このコマで新しい鍵を上げたら 1]。
        uploadStreak = Array[Int32, Global],
        // uploadStreak と同じ形の、材質のプログラムを新しく組んだコマの続き。
        materialStreak = Array[Int32, Global],
        // 初めての場面で組む（3D を使わないゲームは GLSL のコンパイルを払わない）。
        programsRef = Ref[Option[Programs], Global],
        // 骨つきの物を初めて描く時に組む（ジョイントを使わない場面は骨つきの版のコンパイルを払わない）。
        skinnedRef = Ref[Option[SkinnedPrograms], Global],
        // 空を初めて描く時に組む（空を使わない場面は空のプログラムのコンパイルを払わない）。
        skyRef = Ref[Option[ProgramUniforms], Global],
        screenPasses = Render3d.GlScreenPasses.Data,
        // 変種の頂点の色のプログラム（(variantKeyOf, 骨つきか) → location）。その変種の場面を初めて描く時に組む。
        variantLitRef = Ref[Map[(String, Bool), ProgramUniforms], Global],
        // 変種のビルボードのプログラム（variantKeyOf → location）。
        variantBillboardRef = Ref[Map[String, ProgramUniforms], Global],
        // Design の解像度の描き先の寿命の表（(そのコマの Design の場面の並びの番号, 形式の名前) → FBO。形が同じなら使い回す）。
        designTargets = Render3d.SceneTargets.Table[(Int32, String), RenderTargetGl.Entry],
        // 見つからないと知らせたビルボードのテクスチャの名前。
        missingTexturesRef = Ref[Set[String], Global],
        // "3d:" + spec の名前 → 材質のプログラム（2D の Shader 面のキャッシュとは分ける）。
        materialsRef = Ref[Map[String, MaterialEntry], Global],
        // 鍵から外れた材質のプログラム。同じコマの先の物がまだ使うので、endFrame で消す。
        retiredMaterialsRef = Ref[List[Int32], Global],
        // 同じコマで中身の違う材質が同じ名前で来たと知らせた鍵。
        thrashWarnedRef = Ref[Set[String], Global],
        // 材質の uTime（秒）。prepareScenes が毎回置く。
        timeHolder = Array[Float64, Global],
        // 影の地図の描き先の寿命の表（鍵 = (mapSize, 同じ prepareScenes の中で同じ mapSize の何枚目か)）。
        shadowMaps = Render3d.ShadowMaps.Table,
        // 影の地図の鍵 → FBO。
        shadowTargetsRef = Ref[Map[Render3d.ShadowMaps.Key, ShadowTarget], Global],
        // 場面の絵と段つきの写しの表（番号・上限・試し直し）。
        textures3d = Render3d.TextureTable3d.Table,
        // 絵の表の番号 → GL のテクスチャ。
        textureIdsRef = Ref[Map[Int32, Int32], Global],
        // 材質の値の並びの元（Render3d.MaterialValues。計画が行の values を書く時に引く）。
        layoutsRef = Render3d.MaterialValues.Layouts,
        // 材質の絵の sampler（[Repeat Nearest, Repeat Linear, Clamp Nearest, Clamp Linear] の段なし 4 つ・段つき 4 つ。0 は未作成）。
        materialSamplers = Array[Int32, Global],

        // 見つからない材質の絵に貼る 1 × 1 の透明な黒（0 は未作成）。
        blankTexture = Array[Int32, Global],
        // 点光源の影が無い間、その unit に貼っておく 1 × 1 × 1 の深度の 2d-array（0 は未作成）。
        blankDepthArray = Array[Int32, Global],

        // 前に takeCounts してからの数・CPU の区間の時間・組んだ材質のプログラムと、区間を測る時計（FrameDiagnostics.Diagnostics.scene3dCounts の元）。
        counts = Render3d.Counts.Holders,
        // 先に上げた物の控え。
        preloadRef = Ref[PreloadState, Global],
        // joint texture の置き場。
        joints = Render3d.GlRows.DataTexture.DataTextures,
        // 1 体ごとの値のテクスチャの置き場。
        instances = Render3d.GlRows.DataTexture.DataTextures,
        // 計画の側の状態（置いた物の描き方と知らせ済みの鍵。GL の物を持たない）。
        planner = Render3d.ScenePlan.Planner,
        // 動かない物の集まりの持ち越し（Render3d.GlStatic）。
        statics = Render3d.GlStatic.StaticCache,
        // シェーダーの字を引く API（PC はその場で作る・ブラウザは書き出しの時に作った表）。
        shaders = ShaderSources,
        // 続けて描く MultiMesh の詰めた並びの控え（Render3d.InstanceValues.MultiCarry）。
        multiCarry = Render3d.InstanceValues.MultiCarry
    }

    // ── 決まりの数 ──

    /// 前半の行の番号を振る表（世代 gen）。
    pub def tablesOf(gl: GlContext, state: State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO): Render3d.SceneList.Tables \ IO =
        let { meshes = meshes, textures3d = textures3d, layoutsRef = layoutsRef | _ } = state;
        { meshes = meshes, textures = textures3d, layouts = layoutsRef, gen = gen, gpuMip = gl.prefersGpuMipmap(), textureOf = textureOf, flipsTargetV = true }

    /// 計画が backend に聞く描き先の能力。
    pub def planCapsOf(gl: GlContext, state: State): PlanCaps \ IO =
        let { joints = joints | _ } = state;
        { alphaToOne = gl.hasAlphaToOne(), poseRowLimit = Render3d.GlRows.DataTexture.rowLimit(gl, joints) }

    pub def warnSceneOnce(state: State, key: String, message: String): Unit \ IO = Render3d.ScenePlan.warnOnce(state#planner, key, message)

    // ── 置いた物 ──

    def putColor(gl: GlContext, locs: UniformLocations, u: R3dUniform, c: Color): Unit \ IO =
        put3f(gl, locs, u, RenderUtil.f32(c#r), RenderUtil.f32(c#g), RenderUtil.f32(c#b))

    /// 場面の色（tint・空の色）を線形へ戻してから入れる（光の色・ambient・かすみは lightDataOf）。
    pub def putLinearizedColor(gl: GlContext, locs: UniformLocations, u: R3dUniform, c: Color): Unit \ IO =
        putColor(gl, locs, u, Texture3d.srgbToLinearColor(c))

    /// uDepthRange へ (near, range) を入れる。
    pub def putDepthRange(gl: GlContext, locs: UniformLocations, depthRange: { near = Float64, range = Float64 }): Unit \ IO =
        put2f(gl, locs, R3dUniform.DepthRange, RenderUtil.f32(depthRange#near), RenderUtil.f32(Float64.max(0.000001, depthRange#range)))

    pub def useMeshProgram(gl: GlContext, p: ProgramUniforms, view: Array[Float32, Global], proj: Array[Float32, Global]): Unit \ IO =
        gl.useProgram(p#program);
        putMatrix4(gl, p#locs, R3dUniform.View, view);
        putMatrix4(gl, p#locs, R3dUniform.Proj, proj)

    /// 置き場の形 mesh = (VAO, 添え字の数) の、1 体ごとの値の first 番から count 体を 1 回の instanced draw で描く（どちらかが 0 以下なら何もしない）。
    /// why = 分かれた理由の Counts.breakSlotOf の番号（数えるだけ）。
    pub def drawMeshRange(gl: GlContext, state: State, locs: UniformLocations, why: Int32, mesh: (Int32, Int32), first: Int32, count: Int32): Unit \ IO =
        let (vao, indexCount) = mesh;
        if (indexCount <= 0 or count <= 0) ()
        else {
            put1i(gl, locs, R3dUniform.InstanceBase, first);
            gl.bindVertexArray(vao);
            gl.drawElementsInstanced(GlConst.TRIANGLES, indexCount, GlConst.UNSIGNED_INT, 0, count);
            countDrawCallAt(state#counts, why)
        }

    pub def warnMissingTexture(state: State, name: String): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { missingTexturesRef = missingTexturesRef | _ } = state;
        let warned = Ref.get(missingTexturesRef);
        if (Set.memberOf(name, warned)) ()
        else {
            Ref.put(Set.insert(name, warned), missingTexturesRef);
            Log.warn(missingBillboardTextureLine(name))
        }
    }

    pub def putVec3(gl: GlContext, locs: UniformLocations, u: R3dUniform, v: Vec3.Vec3): Unit \ IO =
        put3f(gl, locs, u, RenderUtil.f32(v#x), RenderUtil.f32(v#y), RenderUtil.f32(v#z))

    // ── プログラム ──
}
