// Render3d.Internal.GlSceneSetup — 場面 1 つの描き始め（描く矩形・背景）と空を描く所・描き終わり。

pub mod Render3d.Internal.GlSceneSetup {
    import fge.gl.GlConst
    import fge.gl.GlContext
    use Render3d.Internal.GlPrograms.{programsOf, skyProgramOf}
    use Render3d.Counts.{BatchBreak, countDrawCall}
    use Render3d.Uniforms.{R3dUniform, put1f, put1i, put4f}
    use Render3d.{PixelBox}
    use Render3d.GlState.{State, putLinearizedColor, putVec3, warnSceneOnce}

    /// 深度を使い始める: viewport と scissor を合わせ、地の色と深度を scissor の中だけ消し、深度とカリングを有効にする。
    pub def beginScene(gl: GlContext, viewport: PixelBox, scissor: PixelBox, background: Option[Color]): Unit \ IO =
        gl.viewport(viewport#x, viewport#y, viewport#width, viewport#height);
        gl.enable(GlConst.SCISSOR_TEST);
        gl.scissor(scissor#x, scissor#y, scissor#width, scissor#height);
        background |> Option.forEach(c -> {
            gl.clearColor(RenderUtil.f32(c#r), RenderUtil.f32(c#g), RenderUtil.f32(c#b), 1.0f32);
            gl.clear(GlConst.COLOR_BUFFER_BIT)
        });
        gl.depthMask(true);
        gl.clearDepth(1.0);
        gl.clear(GlConst.DEPTH_BUFFER_BIT);
        gl.enable(GlConst.DEPTH_TEST);
        gl.depthFunc(GlConst.LESS);
        gl.enable(GlConst.CULL_FACE);
        gl.frontFace(GlConst.CW);
        gl.cullFace(GlConst.BACK);
        gl.disable(GlConst.BLEND)

    /// 場面の sky が Some なら、今の scissor の中を空で塗る（深度は書かない・深度の判定もしない）。beginScene の後に呼ぶ。
    /// Output.Depth では白（一番奥）。sky と background が両方 Some なら 1 回だけ知らせる（background は beginScene に渡さない）。
    pub def drawSky(gl: GlContext, state: State, viewport: PixelBox, scene: Scene3d.Scene3dCmd): Unit \ IO =
        Scene3d.Backend.skyWarning(scene) |> Option.forEach(line -> warnSceneOnce(state, "@sky+background", line));
        Scene3d.Backend.drawnSkyOf(scene) |> Option.forEach(sky -> {
            let sp = skyProgramOf(gl, state);
            if (sp#program == 0) ()
            else {
                let locs = sp#locs;
                let f = Scene3d.skyFieldsOf(sky);
                let basis = Scene3d.Backend.skyBasisOf(scene);
                gl.disable(GlConst.DEPTH_TEST);
                gl.disable(GlConst.CULL_FACE);
                gl.useProgram(sp#program);
                put4f(gl, locs, R3dUniform.Viewport, Int32.toFloat32(viewport#x), Int32.toFloat32(viewport#y),
                      Int32.toFloat32(viewport#width), Int32.toFloat32(viewport#height));
                putVec3(gl, locs, R3dUniform.Forward, basis#forward);
                putVec3(gl, locs, R3dUniform.Right, basis#right);
                putVec3(gl, locs, R3dUniform.Up, basis#up);
                putLinearizedColor(gl, locs, R3dUniform.Zenith, f#zenith);
                putLinearizedColor(gl, locs, R3dUniform.Horizon, f#horizon);
                putLinearizedColor(gl, locs, R3dUniform.Ground, f#ground);
                put1f(gl, locs, R3dUniform.Curve, RenderUtil.f32(Scene3d.Backend.skyCurveOf(sky)));
                let skySun = Render3d.Light.skySunUniformsOf(Some(sky));
                Render3d.GlLight.putSkySun(gl, locs, skySun#direction, skySun#disk, skySun#glow);
                let background = Scene3d.Backend.backgroundEnvironmentOf(scene);
                put1i(gl, locs, R3dUniform.EnvOn, if (Option.isEmpty(background)) 0 else 1);
                put1f(gl, locs, R3dUniform.EnvIntensity, RenderUtil.f32(background |> Option.map(Scene3d.Backend.environmentIntensityOf) |> Option.getWithDefault(0.0)));
                put1i(gl, locs, R3dUniform.EnvSrgb, Render3d.Light.environmentSrgbOf(background));
                put1i(gl, locs, R3dUniform.DepthOut, match scene#output {
                    case Scene3d.Output.Color    => 0
                    case Scene3d.Output.Depth(_) => 1
                });
                // WhyNot: 空の三角形のために空の VAO を作らない — GL core は draw の時に何かの VAO を求め、四角の VAO の属性は空の頂点シェーダーが読まない。
                gl.bindVertexArray(programsOf(gl, state)#quadVao);
                gl.drawArrays(GlConst.TRIANGLES, 0, 3);
                countDrawCall(state#counts, BatchBreak.Sky);
                gl.bindVertexArray(0);
                gl.useProgram(0);
                gl.enable(GlConst.CULL_FACE);
                gl.enable(GlConst.DEPTH_TEST)
            }
        })

    /// 深度とカリングを切り、blend を 2D の既定（Normal）へ、program と VAO を外す。
    pub def endScene(gl: GlContext): Unit \ IO =
        gl.disable(GlConst.DEPTH_TEST);
        gl.disable(GlConst.CULL_FACE);
        gl.depthMask(true);
        gl.enable(GlConst.BLEND);
        RenderSprite.applyBlend(gl, DrawCmd.BlendMode.Normal);
        gl.useProgram(0);
        gl.bindVertexArray(0)
}
