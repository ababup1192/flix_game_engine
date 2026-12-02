// Render3d.GlOpaqueCopy — GL の 3D の描き手の不透明の写し。不透明の物を描き終えた場面の色と深度から、写しの絵（RGBA16F の 1 枚・rgb = 色・a = 目からの直線の距離）を作り、
// 写しの後の組（葉 SceneColor・SceneDepthDifference を読む材質）が使う unit に貼る。式は Render3d.OpaqueCopyPass（WebGPU と同じ木）。
// 手順: 場面の描き先の色と深度を glBlitFramebuffer（NEAREST）で 1 標本の絵（色 RGBA16F・深度 DEPTH24_STENCIL8）へ写す → 全画面の三角形の pass が 1 枚に詰める。
// 標本つきの描き先は、深度を stage へ直に resolve し、色は描き先と同じ形式の絵（resolveTex）へ resolve する（標本つきから形式の違う絵への blit は INVALID_OPERATION）。
// 絵の大きさは場面の矩形（viewport）と同じで、写しの絵の原点が矩形の左下。
// RGBA16F の FBO を作れない機種（WebGL2 で EXT_color_buffer_float が無い）は写しを作らず、葉は「何も無い」写し（色 0・距離が half の最大）を読んで 0 と 1000 を返す。
pub mod Render3d.GlOpaqueCopy {
    import fge.gl.GlConst
    import fge.gl.GlContext
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    use Render3d.{PixelBox, State}

    /// 写しの絵を貼る texture unit（材質の絵 0〜5・法線マップ・lightmap・環境マップ・mask の 15 までの外）。
    pub def copyTextureUnit(): Int32 = 16

    /// 写しの作業の絵。width × height = 場面の矩形の大きさ・stage = 色と深度を受ける FBO（color = RGBA16F・depth = DEPTH24_STENCIL8）・
    /// out = 写しの絵（copy）を描く FBO・resolveFbo と resolveTex = 標本つきの描き先の色を resolve する絵（標本なしの描き先は 0）。
    pub type alias Targets = { width = Int32, height = Int32, stage = Int32, color = Int32, depth = Int32, out = Int32, copy = Int32, resolveFbo = Int32, resolveTex = Int32 }

    /// 作業の絵の置き場（大きさか、標本つきの描き先の色の形式が変わったら作り直す）。作れなかった機種は (w, h, 形式, None) を覚え、毎コマ試し直さない。
    pub type alias Cache = Ref[Option[(Int32, Int32, Option[RenderTarget.Format], Option[Targets])], Static]

    pub def freshCache(): Cache \ IO = Ref.fresh(Static, None)

    /// 奥に何も無い写し（色 0・距離 65504 の 1 画素）の置き場（0 は未作成）。写しを作らない時と、写しを作る前に描く物（持ち越した集まり）が読む。
    pub type alias EmptyCache = Ref[Option[Int32], Static]

    pub def freshEmptyCache(): EmptyCache \ IO = Ref.fresh(Static, None)

    /// 奥に何も無い写しの絵（なければ作る）。half の 65504 = 0x7BFF。
    pub def emptyCopyOf(gl: GlContext, cache: EmptyCache): Int32 \ IO =
        match Ref.get(cache) {
            case Some(t) => t
            case None    =>
                let tex = gl.createTexture();
                gl.activeTexture(GlConst.TEXTURE0);
                gl.bindTexture(GlConst.TEXTURE_2D, tex);
                let halves = ByteBuffer.allocateDirect(8).order(ByteOrder.nativeOrder()).asShortBuffer();
                discard halves.put(Array#{0i16, 0i16, 0i16, 31743i16} @ Static);
                discard halves.flip();
                gl.texImageRgba16fLevel(0, 1, 1, halves);
                setFilter(gl, GlConst.NEAREST);
                gl.bindTexture(GlConst.TEXTURE_2D, 0);
                Ref.put(Some(tex), cache);
                tex
        }

    /// 写しの絵 tex を copyTextureUnit() に貼る（0 は外す）。
    pub def bind(gl: GlContext, tex: Int32): Unit \ IO =
        gl.activeTexture(GlConst.TEXTURE0 + copyTextureUnit());
        gl.bindTexture(GlConst.TEXTURE_2D, tex);
        gl.activeTexture(GlConst.TEXTURE0)

    def setFilter(gl: GlContext, filter: Int32): Unit \ IO =
        gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_WRAP_S, GlConst.CLAMP_TO_EDGE);
        gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_WRAP_T, GlConst.CLAMP_TO_EDGE);
        gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_MIN_FILTER, filter);
        gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_MAG_FILTER, filter)

    /// 全画素 0 の RGBA16F の絵（filter で読む）。
    def halfTexture(gl: GlContext, w: Int32, h: Int32, filter: Int32): Int32 \ IO =
        let tex = gl.createTexture();
        gl.activeTexture(GlConst.TEXTURE0);
        gl.bindTexture(GlConst.TEXTURE_2D, tex);
        gl.texImageRgba16fZero(w, h);
        setFilter(gl, filter);
        gl.bindTexture(GlConst.TEXTURE_2D, 0);
        tex

    def depthTexture(gl: GlContext, w: Int32, h: Int32): Int32 \ IO =
        let tex = gl.createTexture();
        gl.activeTexture(GlConst.TEXTURE0);
        gl.bindTexture(GlConst.TEXTURE_2D, tex);
        gl.texImageDepth24Stencil8(w, h);
        setFilter(gl, GlConst.NEAREST);
        gl.bindTexture(GlConst.TEXTURE_2D, 0);
        tex

    /// 標本つきの描き先の色（形式 format）を resolve する絵（全画素 0）。
    def resolveTexture(gl: GlContext, w: Int32, h: Int32, format: RenderTarget.Format): Int32 \ IO =
        match format {
            case RenderTarget.Format.Rgba16Float => halfTexture(gl, w, h, GlConst.NEAREST)
            case _                               =>
                let tex = gl.createTexture();
                gl.activeTexture(GlConst.TEXTURE0);
                gl.bindTexture(GlConst.TEXTURE_2D, tex);
                gl.texImageArgbZero(w, h);
                setFilter(gl, GlConst.NEAREST);
                gl.bindTexture(GlConst.TEXTURE_2D, 0);
                tex
        }

    /// 作業の絵を作る。msaa = 標本つきの描き先の色の形式（あれば resolve の絵も作る）。FBO が完成しなければ全部消して None。
    def create(gl: GlContext, w: Int32, h: Int32, msaa: Option[RenderTarget.Format]): Option[Targets] \ IO =
        let color = halfTexture(gl, w, h, GlConst.NEAREST);
        let depth = depthTexture(gl, w, h);
        let copy = halfTexture(gl, w, h, GlConst.LINEAR);
        let resolveTex = match msaa {
            case Some(format) => resolveTexture(gl, w, h, format)
            case None         => 0
        };
        let stage = gl.createFramebuffer();
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, stage);
        gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.COLOR_ATTACHMENT0, GlConst.TEXTURE_2D, color, 0);
        gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.DEPTH_STENCIL_ATTACHMENT, GlConst.TEXTURE_2D, depth, 0);
        let stageStatus = gl.checkFramebufferStatus(GlConst.FRAMEBUFFER);
        let out = gl.createFramebuffer();
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, out);
        gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.COLOR_ATTACHMENT0, GlConst.TEXTURE_2D, copy, 0);
        let outStatus = gl.checkFramebufferStatus(GlConst.FRAMEBUFFER);
        let (resolveFbo, resolveStatus) = if (resolveTex == 0) (0, GlConst.FRAMEBUFFER_COMPLETE)
            else {
                let fbo = gl.createFramebuffer();
                gl.bindFramebuffer(GlConst.FRAMEBUFFER, fbo);
                gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.COLOR_ATTACHMENT0, GlConst.TEXTURE_2D, resolveTex, 0);
                (fbo, gl.checkFramebufferStatus(GlConst.FRAMEBUFFER))
            };
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, 0);
        let made = { width = w, height = h, stage = stage, color = color, depth = depth, out = out, copy = copy, resolveFbo = resolveFbo, resolveTex = resolveTex };
        if (stageStatus == GlConst.FRAMEBUFFER_COMPLETE and outStatus == GlConst.FRAMEBUFFER_COMPLETE and resolveStatus == GlConst.FRAMEBUFFER_COMPLETE) Some(made)
        else { destroy(gl, made); None }

    def destroy(gl: GlContext, t: Targets): Unit \ IO =
        gl.deleteFramebuffer(t#stage);
        gl.deleteFramebuffer(t#out);
        if (t#resolveFbo != 0) gl.deleteFramebuffer(t#resolveFbo) else ();
        if (t#resolveTex != 0) gl.deleteTexture(t#resolveTex) else ();
        gl.deleteTexture(t#color);
        gl.deleteTexture(t#depth);
        gl.deleteTexture(t#copy)

    /// 大きさ w × h の作業の絵（大きさか msaa が変わったら作り直す）。作れない機種は 1 回知らせて None。
    def targetsOf(gl: GlContext, state: State, w: Int32, h: Int32, msaa: Option[RenderTarget.Format]): Option[Targets] \ IO =
        let cache = state#screenPasses#copy;
        match Ref.get(cache) {
            case Some((cw, ch, cm, made)) if cw == w and ch == h and cm == msaa => made
            case old =>
                old |> Option.forEach(e -> { let (_, _, _, made) = e; made |> Option.forEach(t -> destroy(gl, t)) });
                let made = create(gl, w, h, msaa);
                Ref.put(Some((w, h, msaa, made)), cache);
                if (Option.isEmpty(made))
                    Render3d.ScenePlan.warnOnce(state#planner, "@screen-effects-no-float-target",
                        "@screen-effects-no-float-target この描き先は RGBA16F の FBO を作れない（不透明の写しを作れず、SceneColor は 0・SceneDepthDifference は 1000 を返す）")
                else ();
                made
        }

    /// 場面の描き先の FBO source（DEPTH24_STENCIL8 の深度つき。msaa = 標本つきならその色の形式）の矩形 rect から写しの絵を作り、その絵（texture の番号）を返す（作れない機種は None）。
    /// proj = 射影の行列（列優先 16 個）。描き終えたら FBO を source・viewport を rect・scissor を scissor・深度とカリングを有効に戻す
    /// （blend と depthMask は場面の描き始めと同じ: blend 無効・depthMask 有効）。
    // WhyNot: blit の読み先を矩形の大きさへ詰めて原点へ置く — 標本つきの描き先から標本をまとめる blit は読みと書きの矩形が同じ大きさでないと INVALID_OPERATION になる。
    // WhyNot: 標本つきの色を stage の RGBA16F へ直に blit しない — 標本つきの読み手は書き手と形式が同じでないと INVALID_OPERATION になる。描き先と同じ形式の絵へ resolve してから読む。
    pub def make(gl: GlContext, state: State, source: Int32, rect: PixelBox, scissor: PixelBox, msaa: Option[RenderTarget.Format], proj: Array[Float32, Static]): Option[Int32] \ IO =
        targetsOf(gl, state, rect#width, rect#height, msaa) |> Option.map(t -> {
            gl.disable(GlConst.SCISSOR_TEST);
            gl.bindFramebuffer(GlConst.READ_FRAMEBUFFER, source);
            let blit = (drawFbo: Int32, mask: Int32) -> {
                gl.bindFramebuffer(GlConst.DRAW_FRAMEBUFFER, drawFbo);
                gl.blitFramebuffer(rect#x, rect#y, rect#x + rect#width, rect#y + rect#height, 0, 0, rect#width, rect#height, mask, GlConst.NEAREST)
            };
            if (Option.isEmpty(msaa)) blit(t#stage, GlConst.COLOR_BUFFER_BIT + GlConst.DEPTH_BUFFER_BIT)
            else { blit(t#stage, GlConst.DEPTH_BUFFER_BIT); blit(t#resolveFbo, GlConst.COLOR_BUFFER_BIT) };
            drawCopy(gl, state, t, proj);
            gl.bindFramebuffer(GlConst.FRAMEBUFFER, source);
            gl.viewport(rect#x, rect#y, rect#width, rect#height);
            gl.enable(GlConst.SCISSOR_TEST);
            gl.scissor(scissor#x, scissor#y, scissor#width, scissor#height);
            gl.enable(GlConst.DEPTH_TEST);
            gl.enable(GlConst.CULL_FACE);
            t#copy
        })

    /// 作業の色と深度（stage）を、写しの pass で copy へ詰める。
    def drawCopy(gl: GlContext, state: State, t: Targets, proj: Array[Float32, Static]): Unit \ IO =
        let prog = Render3d.GlScreenPasses.programOf(gl, state, Render3d.ScreenPasses.ScreenPassKind.OpaqueCopy);
        if (prog#program == 0) ()
        else {
            gl.bindFramebuffer(GlConst.FRAMEBUFFER, t#out);
            gl.viewport(0, 0, t#width, t#height);
            gl.disable(GlConst.DEPTH_TEST);
            gl.disable(GlConst.CULL_FACE);
            gl.disable(GlConst.BLEND);
            gl.useProgram(prog#program);
            let put4 = (name: String, x: Float32, y: Float32, z: Float32, w: Float32) -> match Map.get(name, prog#locs) {
                case Some(loc) => gl.uniform4f(loc, x, y, z, w)
                case None      => ()
            };
            put4(Render3d.OpaqueCopyPass.paramsName(), Array.get(0, proj), Array.get(5, proj), Array.get(10, proj), Array.get(14, proj));
            put4(Render3d.OpaqueCopyPass.frameName(), 0.0f32, 0.0f32, Int32.toFloat32(t#width), Int32.toFloat32(t#height));
            Map.get(Render3d.OpaqueCopyPass.colorName(), prog#locs) |> Option.forEach(loc -> gl.uniform1i(loc, 0));
            Map.get(Render3d.OpaqueCopyPass.depthName(), prog#locs) |> Option.forEach(loc -> gl.uniform1i(loc, 1));
            gl.activeTexture(GlConst.TEXTURE0);
            gl.bindTexture(GlConst.TEXTURE_2D, if (t#resolveTex != 0) t#resolveTex else t#color);
            gl.activeTexture(GlConst.TEXTURE0 + 1);
            gl.bindTexture(GlConst.TEXTURE_2D, t#depth);
            gl.bindVertexArray(Render3d.Internal.Programs.programsOf(gl, state)#quadVao);
            gl.drawArrays(GlConst.TRIANGLES, 0, 3);
            gl.bindVertexArray(0);
            gl.bindTexture(GlConst.TEXTURE_2D, 0);
            gl.activeTexture(GlConst.TEXTURE0);
            gl.bindTexture(GlConst.TEXTURE_2D, 0);
            gl.useProgram(0)
        }

    /// 持っている物を手放す。
    pub def release(gl: GlContext, state: State): Unit \ IO =
        let d = state#screenPasses;
        Ref.get(d#copy) |> Option.forEach(e -> { let (_, _, _, made) = e; made |> Option.forEach(t -> destroy(gl, t)) });
        Ref.put(None, d#copy);
        Ref.get(d#emptyCopy) |> Option.forEach(t -> gl.deleteTexture(t));
        Ref.put(None, d#emptyCopy)
}
