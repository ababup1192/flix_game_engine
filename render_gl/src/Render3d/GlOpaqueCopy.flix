// Render3d.GlOpaqueCopy — GL の 3D の描き手の不透明の写し。不透明の物を描き終えた場面の色と深度から、写しの絵（RGBA16F の 1 枚・rgb = 色・a = 目からの直線の距離）を作り、
// 写しの後の組（葉 SceneColor・SceneDepthDifference を読む材質）が使う unit に貼る。式は Render3d.OpaqueCopyPass（WebGPU と同じ木）。
// 手順: 場面の描き先の色と深度を glBlitFramebuffer（NEAREST）で 1 標本の絵（色 RGBA16F・深度 DEPTH24_STENCIL8）へ写す → 全画面の三角形の pass が 1 枚に詰める。
// 標本つきの描き先は、同じ座標のまま描き先と同じ形式の中継（Resolve）へまとめてから stage へ写す（標本つきから形式の違う絵へも、矩形の違う blit も INVALID_OPERATION）。
// 絵の大きさは場面の矩形（viewport）と同じで、写しの絵の原点が矩形の左下。
// RGBA16F の FBO を作れない機種（WebGL2 で EXT_color_buffer_float が無い）は写しを作らず、葉は「何も無い」写し（色 0・距離が half の最大）を読んで 0 と 1000 を返す。
pub mod Render3d.GlOpaqueCopy {
    import fge.gl.GlConst
    import fge.gl.GlContext
    import java.nio.ByteBuffer
    import java.nio.ByteOrder
    use Render3d.{PixelBox}
    use Render3d.GlState.{State}
    use Render3d.GlOpaqueCopy.Internal.{MsaaSource, Resolve, cachedLimit, isCopyable, keyOf, roundedExtent}

    /// 写しの絵を貼る texture unit（材質の絵 0〜5・法線マップ・lightmap・環境マップ・mask の 15 までの外）。
    pub def copyTextureUnit(): Int32 = 16

    /// 写しの作業の絵。width × height = 場面の矩形の大きさ・stage = 色と深度を受ける FBO（color = RGBA16F・depth = DEPTH24_STENCIL8）・
    /// out = 写しの絵（copy）を描く FBO・mips = 写しの絵の段 1 から先を描く FBO（段の順）・
    /// resolve = 標本つきの描き先を標本なしへまとめる中継（標本なしの描き先は None）。
    pub type alias Targets = { width = Int32, height = Int32, stage = Int32, color = Int32, depth = Int32, out = Int32, copy = Int32, mips = List[Int32], resolve = Option[Resolve] }

    /// 作業の絵の置き場。(鍵, 作業の絵) を新しく使った順に並べる（先頭が最新。作れなかった機種は None を覚え、毎コマ試し直さない）。
    // WhyNot: Map にしない — 枠は数枠で、Map.remove の単相化が wasm を数 KB 増やす。
    pub type alias Cache = Ref[List[(String, Option[Targets])], Global]

    pub def freshCache(): Cache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.fresh(Global, Nil)
    }

    /// 奥に何も無い写し（色 0・距離 65504 の 1 画素）の置き場（0 は未作成）。写しを作らない時と、写しを作る前に描く物（持ち越した集まり）が読む。
    pub type alias EmptyCache = Ref[Option[Int32], Global]

    pub def freshEmptyCache(): EmptyCache \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.fresh(Global, None)
    }

    /// 奥に何も無い写しの絵（なければ作る）。half の 65504 = 0x7BFF。
    pub def emptyCopyOf(gl: GlContext, cache: EmptyCache): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Ref.get(cache) {
            case Some(t) => t
            case None    =>
                let tex = gl.createTexture();
                gl.activeTexture(GlConst.TEXTURE0);
                gl.bindTexture(GlConst.TEXTURE_2D, tex);
                let halves = ByteBuffer.allocateDirect(8).order(ByteOrder.nativeOrder()).asShortBuffer();
                discard halves.put(Array#{0i16, 0i16, 0i16, 31743i16} @ Global);
                discard halves.flip();
                gl.texImageRgba16fLevel(0, 1, 1, halves);
                setFilter(gl, GlConst.NEAREST);
                gl.bindTexture(GlConst.TEXTURE_2D, 0);
                Ref.put(Some(tex), cache);
                tex
        }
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
    pub def halfTexture(gl: GlContext, w: Int32, h: Int32, filter: Int32): Int32 \ IO =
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

    /// 標本つきの描き先の色（形式 format）を resolve する絵（全画素 0）。R32Float の描き先は写さないので None。
    def resolveTexture(gl: GlContext, w: Int32, h: Int32, format: RenderTarget.Format): Option[Int32] \ IO =
        match format {
            case RenderTarget.Format.Rgba16Float => Some(halfTexture(gl, w, h, GlConst.NEAREST))
            case RenderTarget.Format.Rgba8Unorm  =>
                let tex = gl.createTexture();
                gl.activeTexture(GlConst.TEXTURE0);
                gl.bindTexture(GlConst.TEXTURE_2D, tex);
                gl.texImageArgbZero(w, h);
                setFilter(gl, GlConst.NEAREST);
                gl.bindTexture(GlConst.TEXTURE_2D, 0);
                Some(tex)
            case RenderTarget.Format.R32Float    => None
        }

    /// 中継を作る。FBO が完成しなければ全部消して None。
    def createResolve(gl: GlContext, source: MsaaSource): Option[Resolve] \ IO =
        resolveTexture(gl, source#extentW, source#extentH, source#format) |> Option.flatMap(color -> createResolveOn(gl, source, color))

    def createResolveOn(gl: GlContext, source: MsaaSource, color: Int32): Option[Resolve] \ IO =
        let depth = depthTexture(gl, source#extentW, source#extentH);
        let fbo = gl.createFramebuffer();
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, fbo);
        gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.COLOR_ATTACHMENT0, GlConst.TEXTURE_2D, color, 0);
        gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.DEPTH_STENCIL_ATTACHMENT, GlConst.TEXTURE_2D, depth, 0);
        let status = gl.checkFramebufferStatus(GlConst.FRAMEBUFFER);
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, 0);
        let made = { fbo = fbo, color = color, depth = depth, extentW = source#extentW, extentH = source#extentH };
        if (status == GlConst.FRAMEBUFFER_COMPLETE) Some(made) else { destroyResolve(gl, made); None }

    def destroyResolve(gl: GlContext, r: Resolve): Unit \ IO =
        gl.deleteFramebuffer(r#fbo);
        gl.deleteTexture(r#color);
        gl.deleteTexture(r#depth)

    /// 作業の絵を作る。msaa = 標本つきの描き先なら、その中継も作る。FBO が完成しなければ全部消して None。
    /// topLevel = 写しの色のmipの一番小さい段（0 はmipなし）。
    def create(gl: GlContext, w: Int32, h: Int32, msaa: Option[MsaaSource], topLevel: Int32): Option[Targets] \ IO =
        let color = halfTexture(gl, w, h, GlConst.NEAREST);
        let depth = depthTexture(gl, w, h);
        let copy = halfTexture(gl, w, h, GlConst.LINEAR);
        let stage = gl.createFramebuffer();
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, stage);
        gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.COLOR_ATTACHMENT0, GlConst.TEXTURE_2D, color, 0);
        gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.DEPTH_STENCIL_ATTACHMENT, GlConst.TEXTURE_2D, depth, 0);
        let stageStatus = gl.checkFramebufferStatus(GlConst.FRAMEBUFFER);
        let out = gl.createFramebuffer();
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, out);
        gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.COLOR_ATTACHMENT0, GlConst.TEXTURE_2D, copy, 0);
        let outStatus = gl.checkFramebufferStatus(GlConst.FRAMEBUFFER);
        let mips = if (topLevel > 0) createMips(gl, copy, w, h, topLevel) else Nil;
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, 0);
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, 0);
        let resolve = msaa |> Option.flatMap(m -> createResolve(gl, m));
        let made = { width = w, height = h, stage = stage, color = color, depth = depth, out = out, copy = copy, mips = mips, resolve = resolve };
        let resolved = Option.isEmpty(msaa) or Option.nonEmpty(resolve);
        if (stageStatus == GlConst.FRAMEBUFFER_COMPLETE and outStatus == GlConst.FRAMEBUFFER_COMPLETE and resolved) Some(made)
        else { destroy(gl, made); None }

    /// 写しの絵 copy に段 1 から topLevel までの置き場を足し、段ごとの FBO を返す。
    def createMips(gl: GlContext, copy: Int32, w: Int32, h: Int32, topLevel: Int32): List[Int32] \ IO =
        gl.activeTexture(GlConst.TEXTURE0);
        gl.bindTexture(GlConst.TEXTURE_2D, copy);
        Render3d.Material.mipSizesOf(w, h) |> List.take(topLevel + 1) |> List.zipWithIndex |> List.drop(1) |> List.forEach(match (level, (lw, lh)) -> {
            gl.texImageRgba16fLevel(level, lw, lh, ByteBuffer.allocateDirect(lw * lh * 8).order(ByteOrder.nativeOrder()).asShortBuffer())
        });
        gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_MAX_LEVEL, topLevel);
        gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_MIN_FILTER, GlConst.LINEAR_MIPMAP_LINEAR);
        gl.bindTexture(GlConst.TEXTURE_2D, 0);
        List.range(1, topLevel + 1) |> List.map(level -> {
            let fbo = gl.createFramebuffer();
            gl.bindFramebuffer(GlConst.FRAMEBUFFER, fbo);
            gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.COLOR_ATTACHMENT0, GlConst.TEXTURE_2D, copy, level);
            fbo
        })

    def destroy(gl: GlContext, t: Targets): Unit \ IO =
        gl.deleteFramebuffer(t#stage);
        gl.deleteFramebuffer(t#out);
        t#mips |> List.forEach(fbo -> gl.deleteFramebuffer(fbo));
        t#resolve |> Option.forEach(r -> destroyResolve(gl, r));
        gl.deleteTexture(t#color);
        gl.deleteTexture(t#depth);
        gl.deleteTexture(t#copy)

    /// 大きさ w × h の作業の絵（msaa = 標本つきの描き先の中継の形）。無ければ作る。作れない機種は 1 回知らせて None。
    def targetsOf(gl: GlContext, state: State, w: Int32, h: Int32, msaa: Option[MsaaSource], topLevel: Int32): Option[Targets] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let cache = state#screenPasses#copy;
        let key = keyOf(w, h, msaa);
        let held = Ref.get(cache);
        match List.find(e -> fst(e) == key, held) {
            case Some((_, found)) =>
                // WhyNot: mip の有無を鍵に入れない — 同じ矩形で、辿る写しと、辿らない写しや volume の深度とが、作業の絵を 2 組持つことになる。
                let entry = found |> Option.map(t -> if (topLevel > 0 and List.isEmpty(t#mips)) { mips = createMips(gl, t#copy, w, h, topLevel) | t } else t);
                Ref.put((key, entry) :: List.filter(e -> fst(e) != key, held), cache);
                entry
            case None =>
                let kept = List.take(cachedLimit() - 1, held);
                List.drop(cachedLimit() - 1, held) |> List.forEach(e -> snd(e) |> Option.forEach(t -> destroy(gl, t)));
                let made = create(gl, w, h, msaa, topLevel);
                Ref.put((key, made) :: kept, cache);
                if (Option.isEmpty(made))
                    Render3d.ScenePlan.warnOnce(state#planner, "@screen-effects-no-float-target",
                        "@screen-effects-no-float-target この描き先は RGBA16F の FBO を作れない（不透明の写しを作れず、SceneColor は 0・SceneDepthDifference は 1000 を返す）")
                else ();
                made
        }
    }

    /// 場面の描き先の FBO source（DEPTH24_STENCIL8 の深度つき。msaa = 標本つきならその色の形式）の矩形 rect から写しの絵を作り、その絵（texture の番号）を返す（作れない機種は None）。
    /// proj = 射影の行列（列優先 16 個）。描き終えたら FBO を source・viewport を rect・scissor を scissor・深度とカリングを有効に戻す
    /// （blend と depthMask は場面の描き始めと同じ: blend 無効・depthMask 有効）。
    // WhyNot: 標本つきの描き先から標本をまとめる blit の読みと書きの矩形を変えない — GLES 3.0（WebGL2）は読み手が標本つきの時に同じ (X0, Y0)-(X1, Y1) を求め、違えば INVALID_OPERATION になる。
    //   中継は場面の矩形の右上までを覆う大きさで作り、同じ座標で受けてから、標本なしどうしの blit で矩形を原点へ詰める（こちらは座標が違ってよい）。
    // WhyNot: 標本つきの色を stage の RGBA16F へ直に blit しない — 標本つきの読み手は書き手と形式が同じでないと INVALID_OPERATION になる。描き先と同じ形式の中継へまとめてから読む。
    pub def make(gl: GlContext, state: State, source: Int32, rect: PixelBox, scissor: PixelBox, msaa: Option[RenderTarget.Format], proj: Array[Float32, Global], topLevel: Int32): Option[Int32] \ IO =
        // WhyNot: 矩形が描き先の左下の外へはみ出す場面は標本つきでは写さない — 中継の左下が描き先の原点で、負の座標は同じ座標で受けられない。
        if (Option.exists(f -> not isCopyable(f), msaa) or (Option.nonEmpty(msaa) and (rect#x < 0 or rect#y < 0))) None
        else {
            targetsOf(gl, state, rect#width, rect#height, msaa |> Option.map(msaaSourceOf(rect)), topLevel) |> Option.map(t -> {
                stageFrom(gl, source, rect, t, GlConst.COLOR_BUFFER_BIT + GlConst.DEPTH_BUFFER_BIT);
                drawCopy(gl, state, t, proj);
                if (topLevel > 0) downsampleCopy(gl, state, t) else ();
                restoreScene(gl, source, rect, scissor);
                t#copy
            })
        }

    /// 色の写しを使う半透明材質がこの後にも描かれるため、copy への pass は行わない。
    pub def depthForVolumes(gl: GlContext, state: State, source: Int32, rect: PixelBox, scissor: PixelBox,
                            msaa: Option[RenderTarget.Format]): Option[Int32] \ IO =
        if (Option.exists(f -> not isCopyable(f), msaa) or (Option.nonEmpty(msaa) and (rect#x < 0 or rect#y < 0))) None
        else {
            let result = targetsOf(gl, state, rect#width, rect#height, msaa |> Option.map(msaaSourceOf(rect)), 0) |> Option.map(t -> {
                stageFrom(gl, source, rect, t, GlConst.DEPTH_BUFFER_BIT);
                t#depth
            });
            restoreScene(gl, source, rect, scissor);
            result
        }

    /// 標本つきの描き先（色の形式 format）の矩形 rect を受ける中継の形。
    def msaaSourceOf(rect: PixelBox, format: RenderTarget.Format): MsaaSource =
        { format = format, extentW = roundedExtent(rect#x + rect#width), extentH = roundedExtent(rect#y + rect#height) }

    /// 描き先 source の矩形 rect の色と深度を、座標 (dx, dy) から rect と同じ大きさで drawFbo へ写す（NEAREST）。
    def blitRect(gl: GlContext, rect: PixelBox, readFbo: Int32, drawFbo: Int32, dx: Int32, dy: Int32, mask: Int32): Unit \ IO =
        gl.bindFramebuffer(GlConst.READ_FRAMEBUFFER, readFbo);
        gl.bindFramebuffer(GlConst.DRAW_FRAMEBUFFER, drawFbo);
        gl.blitFramebuffer(rect#x, rect#y, rect#x + rect#width, rect#y + rect#height, dx, dy, dx + rect#width, dy + rect#height,
                           mask, GlConst.NEAREST)

    /// 描き先 source の矩形 rect の色と深度を t の stage へ写す（標本つきは中継を通す）。
    def stageFrom(gl: GlContext, source: Int32, rect: PixelBox, t: Targets, mask: Int32): Unit \ IO =
        gl.disable(GlConst.SCISSOR_TEST);
        match t#resolve {
            case None    => blitRect(gl, rect, source, t#stage, 0, 0, mask)
            case Some(r) => blitRect(gl, rect, source, r#fbo, rect#x, rect#y, mask); blitRect(gl, rect, r#fbo, t#stage, 0, 0, mask)
        }

    /// 場面の描き始めの状態（FBO・viewport・scissor・深度とカリング）へ戻す。
    def restoreScene(gl: GlContext, source: Int32, rect: PixelBox, scissor: PixelBox): Unit \ IO =
        gl.bindFramebuffer(GlConst.FRAMEBUFFER, source);
        gl.viewport(rect#x, rect#y, rect#width, rect#height);
        gl.enable(GlConst.SCISSOR_TEST);
        gl.scissor(scissor#x, scissor#y, scissor#width, scissor#height);
        gl.enable(GlConst.DEPTH_TEST);
        gl.enable(GlConst.CULL_FACE)

    /// pass の program の uniform name の場所（字に無ければ None）。
    def locationOf(prog: Render3d.GlScreenPasses.Program, name: String): Option[Int32] = Map.get(name, prog#locs)

    /// 写しの絵の段 1 から先を、1 つ上の段から順に描く。frag の字が無ければ段 0 だけを読ませる。
    // WhyNot: glGenerateMipmap を使わない — 画面の値のまま平均するので、明るい所の映り込みがにじむほど暗くなる。縮め方もドライバごとに違う。
    // WhyNot: 読む段を TEXTURE_MAX_LEVEL で 1 つに絞らない — 描く段が読める範囲の外に出ると FBO が完成しない（GLES 3.0）。
    //   BASE_LEVEL と mip を使わない filter なら、読むのは 1 つ上の段だけになり、描く段と重ならない。
    def downsampleCopy(gl: GlContext, state: State, t: Targets): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let prog = Render3d.GlScreenPasses.programOf(gl, state, Render3d.ScreenPasses.ScreenPassKind.OpaqueCopyDownsample);
        gl.activeTexture(GlConst.TEXTURE0);
        gl.bindTexture(GlConst.TEXTURE_2D, t#copy);
        if (prog#program == 0) gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_MAX_LEVEL, 0)
        else {
            gl.disable(GlConst.DEPTH_TEST);
            gl.disable(GlConst.CULL_FACE);
            gl.disable(GlConst.BLEND);
            gl.useProgram(prog#program);
            locationOf(prog, Render3d.OpaqueCopyPass.colorName()) |> Option.forEach(loc -> gl.uniform1i(loc, 0));
            gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_MIN_FILTER, GlConst.NEAREST);
            gl.bindVertexArray(Render3d.Internal.GlPrograms.programsOf(gl, state)#quadVao);
            List.zip(t#mips, List.drop(1, Render3d.Material.mipSizesOf(t#width, t#height))) |> List.zipWithIndex |> List.forEach(match (above, (fbo, (lw, lh))) -> {
                gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_BASE_LEVEL, above);
                gl.bindFramebuffer(GlConst.FRAMEBUFFER, fbo);
                gl.viewport(0, 0, lw, lh);
                locationOf(prog, Render3d.OpaqueCopyPass.frameName()) |> Option.forEach(loc -> gl.uniform4f(loc, 0.0f32, 0.0f32, Int32.toFloat32(lw), Int32.toFloat32(lh)));
                gl.drawArrays(GlConst.TRIANGLES, 0, 3)
            });
            gl.bindVertexArray(0);
            gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_BASE_LEVEL, 0);
            gl.texParameteri(GlConst.TEXTURE_2D, GlConst.TEXTURE_MIN_FILTER, GlConst.LINEAR_MIPMAP_LINEAR);
            gl.useProgram(0)
        };
        gl.bindTexture(GlConst.TEXTURE_2D, 0)
    }

    /// 作業の色と深度（stage）を、写しの pass で copy へ詰める。
    def drawCopy(gl: GlContext, state: State, t: Targets, proj: Array[Float32, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let prog = Render3d.GlScreenPasses.programOf(gl, state, Render3d.ScreenPasses.ScreenPassKind.OpaqueCopy);
        if (prog#program == 0) ()
        else {
            gl.bindFramebuffer(GlConst.FRAMEBUFFER, t#out);
            gl.viewport(0, 0, t#width, t#height);
            gl.disable(GlConst.DEPTH_TEST);
            gl.disable(GlConst.CULL_FACE);
            gl.disable(GlConst.BLEND);
            gl.useProgram(prog#program);
            let put4 = (name: String, x: Float32, y: Float32, z: Float32, w: Float32) -> match locationOf(prog, name) {
                case Some(loc) => gl.uniform4f(loc, x, y, z, w)
                case None      => ()
            };
            put4(Render3d.OpaqueCopyPass.paramsName(), Array.get(0, proj), Array.get(5, proj), Array.get(10, proj), Array.get(14, proj));
            put4(Render3d.OpaqueCopyPass.frameName(), 0.0f32, 0.0f32, Int32.toFloat32(t#width), Int32.toFloat32(t#height));
            put4(Render3d.OpaqueCopyPass.shiftName(), Array.get(8, proj), Array.get(9, proj), 0.0f32, 0.0f32);
            locationOf(prog, Render3d.OpaqueCopyPass.colorName()) |> Option.forEach(loc -> gl.uniform1i(loc, 0));
            locationOf(prog, Render3d.OpaqueCopyPass.depthName()) |> Option.forEach(loc -> gl.uniform1i(loc, 1));
            gl.activeTexture(GlConst.TEXTURE0);
            gl.bindTexture(GlConst.TEXTURE_2D, t#color);
            gl.activeTexture(GlConst.TEXTURE0 + 1);
            gl.bindTexture(GlConst.TEXTURE_2D, t#depth);
            gl.bindVertexArray(Render3d.Internal.GlPrograms.programsOf(gl, state)#quadVao);
            gl.drawArrays(GlConst.TRIANGLES, 0, 3);
            gl.bindVertexArray(0);
            gl.bindTexture(GlConst.TEXTURE_2D, 0);
            gl.activeTexture(GlConst.TEXTURE0);
            gl.bindTexture(GlConst.TEXTURE_2D, 0);
            gl.useProgram(0)
        }
    }
}
