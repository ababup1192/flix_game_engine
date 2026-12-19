// Render3d.Internal.GlPrograms — GL の 3D の描き手が使う shader の program（lit・depth・billboard・blit・空・骨つき）を組む所と、uniform の位置・texture の unit の結び付け。

pub mod Render3d.Internal.GlPrograms {
    import fge.gl.GlConst
    import fge.gl.GlContext
    use Render3d.ShaderLibrary.{ShaderSources, glslOrBug}
    use Render3d.ProgramKey.{defaultShaderVariant}
    use Render3d.GlMaterial.{blankTextureId}
    use Render3d.Uniforms.{R3dUniform, put1i}
    use Render3d.{ProgramUniforms, ShaderSourceKey, SkinnedPrograms, blankTextureUnit, environmentTextureUnit, instanceTextureUnit, jointTextureUnit}
    use Render3d.GlState.{Programs, State}

    /// プログラムを初めて要る時に組む。組めなかったプログラムは 0 になり、その描き物は描かない（ゲームは止めない）。
    pub def programsOf(gl: GlContext, state: State): Programs \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { programsRef = programsRef | _ } = state;
        match Ref.get(programsRef) {
            case Some(p) => p
            case None    => buildProgramsOnce(gl, state, programsRef)
        }
    }

    pub def buildProgramsOnce(gl: GlContext, state: State, programsRef: Ref[Option[Programs], Global]): Programs \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { shaders = shaders | _ } = state;
        let made = buildPrograms(gl, shaders);
        gl.activeTexture(GlConst.TEXTURE0 + blankTextureUnit());
        gl.bindTexture(GlConst.TEXTURE_2D, blankTextureId(gl, state));
        Render3d.GlShadow.bindBlankPointShadow(gl, state);
        gl.activeTexture(GlConst.TEXTURE0);
        Ref.put(Some(made), programsRef);
        made
    }

    pub def buildPrograms(gl: GlContext, shaders: ShaderSources): Programs \ IO =
        let v = defaultShaderVariant();
        let glsl = glslOrBug(shaders);
        let lit = compileProgram(gl, glsl(ShaderSourceKey.LitVertex(false, false)), glsl(ShaderSourceKey.LitFragment(v)), "scene3d:lit");
        let depth = compileProgram(gl, glsl(ShaderSourceKey.MeshVertex(false)), glsl(ShaderSourceKey.DepthFragment), "scene3d:depth");
        let billboard = compileProgram(gl, glsl(ShaderSourceKey.BillboardVertex(v, Render3dShaders.BillboardRight.ByUniform)), glsl(ShaderSourceKey.BillboardFragment(v)),
                                       "scene3d:billboard");
        let blit = compileProgram(gl, glsl(ShaderSourceKey.BlitVertex), glsl(ShaderSourceKey.BlitFragment), "scene3d:blit");
        bindDataTextureUnits(gl, lit);
        bindDataTextureUnits(gl, depth);
        bindUnits(gl, billboard, (R3dUniform.Image, 0) :: Nil);
        let (quadVao, quadVbo) = buildQuad(gl);
        let (billboardVao, billboardVbo) = Render3d.GlRows.buildBillboardVao(gl, quadVbo);
        { lit = lit, depth = depth, billboard = billboard, blit = blit, quadVao = quadVao, quadVbo = quadVbo,
          billboardVao = billboardVao, billboardVbo = billboardVbo, billboardBuf = RenderBuf.make(gl, 64 * Render3d.SceneList.billboardValueFloats()) }

    /// 空のプログラムを初めて要る時に組む。組めなかったプログラムは 0（空を描かず、地の色も塗らない）。
    pub def skyProgramOf(gl: GlContext, state: State): ProgramUniforms \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { skyRef = skyRef, shaders = shaders | _ } = state;
        match Ref.get(skyRef) {
            case Some(p) => p
            case None =>
                let made = compileProgram(gl, glslOrBug(shaders, ShaderSourceKey.SkyVertex), glslOrBug(shaders, ShaderSourceKey.SkyFragment), "scene3d:sky");
                bindUnits(gl, made, (R3dUniform.EnvMap, environmentTextureUnit()) :: Nil);
                Ref.put(Some(made), skyRef);
                made
        }
    }

    /// 骨つきの版を初めて要る時に組む。組めなかったプログラムは 0（骨つきの物はその種類だけ描かない）。
    pub def skinnedProgramsOf(gl: GlContext, state: State): SkinnedPrograms \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { skinnedRef = skinnedRef, shaders = shaders | _ } = state;
        match Ref.get(skinnedRef) {
            case Some(p) => p
            case None =>
                let made = buildSkinnedPrograms(gl, shaders);
                Ref.put(Some(made), skinnedRef);
                made
        }
    }

    pub def buildSkinnedPrograms(gl: GlContext, shaders: ShaderSources): SkinnedPrograms \ IO =
        let glsl = glslOrBug(shaders);
        let lit = compileProgram(gl, glsl(ShaderSourceKey.LitVertex(true, false)), glsl(ShaderSourceKey.LitFragment(defaultShaderVariant())), "scene3d:lit:skin");
        let depth = compileProgram(gl, glsl(ShaderSourceKey.MeshVertex(true)), glsl(ShaderSourceKey.DepthFragment), "scene3d:depth:skin");
        bindDataTextureUnits(gl, lit);
        bindDataTextureUnits(gl, depth);
        { lit = lit, depth = depth }

    /// 置いた物のプログラムの uInstanceTexture と、骨つきの版の uJointTexture をそれぞれの unit へ向ける（プログラムごとに 1 回。組めなかったプログラムは何もしない）。
    pub def bindDataTextureUnits(gl: GlContext, p: ProgramUniforms): Unit \ IO =
        bindUnits(gl, p, (R3dUniform.InstanceTexture, instanceTextureUnit()) :: (R3dUniform.JointTexture, jointTextureUnit()) :: Nil)

    /// プログラム p の sampler の uniform を (handle, unit) の unit へ向ける（プログラムごとに 1 回。組めなかったプログラムは何もしない）。
    pub def bindUnits(gl: GlContext, p: ProgramUniforms, units: List[(R3dUniform, Int32)]): Unit \ IO =
        if (p#program == 0) ()
        else {
            gl.useProgram(p#program);
            units |> List.forEach(uu -> put1i(gl, p#locs, fst(uu), snd(uu)));
            gl.useProgram(0)
        }

    pub def compile(gl: GlContext, vertex: String, fragment: String, label: String): Int32 \ IO =
        match RenderShader.tryCreateProgram(gl, vertex, fragment, label) {
            case Some(p) => p
            case None =>
                Log.warnThen("scene3d: プログラム '${label}' が組めなかった — この種類の 3D の描き物は描かない", 0)
        }

    /// vertex と fragment のプログラムを組み、その GLSL が宣言した uniform の location を引く（組めなければ program が 0）。
    pub def compileProgram(gl: GlContext, vertex: String, fragment: String, label: String): ProgramUniforms \ IO =
        programUniformsOf(gl, compile(gl, vertex, fragment, label), vertex :: fragment :: Nil)

    /// 組んだプログラム program と、その GLSL の字 sources が宣言した uniform の location。
    // WhyNot: 組めなかったプログラム（0）の location を GL に聞かない — 0 は GL のプログラムでないので、聞いても −1 が返るだけで GL への呼び出しが増える。
    pub def programUniformsOf(gl: GlContext, program: Int32, sources: List[String]): ProgramUniforms \ IO =
        { program = program, locs = if (program == 0) Render3d.Uniforms.noLocations() else Render3d.Uniforms.locationsOf(gl, program, sources) }

    /// 四角の 6 頂点（角の 0〜1。y は下向き = 絵の上が 0）。ビルボードと Design の重ねで共有する。
    pub def buildQuad(gl: GlContext): (Int32, Int32) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let vao = gl.createVertexArray();
        let vbo = gl.createBuffer();
        let corners = Array#{
            0.0f32, 0.0f32,  1.0f32, 0.0f32,  1.0f32, 1.0f32,
            0.0f32, 0.0f32,  1.0f32, 1.0f32,  0.0f32, 1.0f32
        } @ Global;
        gl.bindVertexArray(vao);
        gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
        gl.bufferData(GlConst.ARRAY_BUFFER, corners, GlConst.STATIC_DRAW);
        gl.enableVertexAttribArray(0);
        gl.vertexAttribPointer(0, 2, GlConst.FLOAT, false, 8, 0);
        gl.bindBuffer(GlConst.ARRAY_BUFFER, 0);
        gl.bindVertexArray(0);
        (vao, vbo)
    }
}
