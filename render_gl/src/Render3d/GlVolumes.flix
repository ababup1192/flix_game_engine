pub mod Render3d.GlVolumes {
    import fge.gl.GlConst
    import fge.gl.GlContext
    use Render3d.{PixelBox}
    use Render3d.GlState.{State}
    use Render3d.GlScreenPasses.Program

    pub def hasGlVolumes(volumes: List[Scene3d.RayVolume]): Bool =
        List.exists(v -> v#language == Scene3d.RayLanguage.Glsl, volumes)

    def programOf(gl: GlContext, state: State, volume: Scene3d.RayVolume): Program \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let cache = state#screenPasses#volumes;
        let entries = Ref.get(cache);
        let src = volume#source;
        match List.find(kv -> fst(kv) == src, entries) {
            case Some(hit) =>
                Ref.put(hit :: List.filter(kv -> fst(kv) != src, entries), cache);
                snd(hit)
            case None =>
                let vertex = Render3d.ShaderLibrary.glslOrBug(state#shaders, Render3d.ShaderSourceKey.SkyVertex);
                let program = Render3d.Internal.GlPrograms.compile(gl, vertex, Render3d.VolumeShaders.volumeGlsl(src), "volume:" + volume#name);
                let names = "fgeViewport" :: "fgeEye" :: "fgeRay" :: "fgeRight" :: "fgeUp" :: "fgeClip" ::
                    "fgeInverse" :: "fgeDepth" :: "fgeSteps" :: "fgeLow" :: "fgeHigh" :: "fgeTint" :: "fgeParams" :: Nil;
                let locs = if (program == 0) Map.empty() else names |> List.map(n -> (n, gl.getUniformLocation(program,n))) |> List.toMap;
                let made = {program = program, locs = locs};
                List.drop(15,entries) |> List.forEach(kv -> {
                    let old = snd(kv);
                    if (old#program != 0) gl.deleteProgram(old#program) else ()
                });
                Ref.put((src,made) :: List.take(15,entries),cache);
                made
        }
    }

    /// 縮小率は縦横それぞれの整数倍率。通常の描画と同じ順序で全ボリュームを1枚に描く。
    pub def draw(gl: GlContext, state: State, scene: Scene3d.Scene3dCmd, rect: PixelBox, scissor: PixelBox,
                 dest: Int32, depth: Int32): Unit \ IO =
        let divisor = Int32.max(1, Int32.min(8, scene#volumeDivisor));
        if (divisor == 1) drawVolumes(gl, state, scene, rect, depth)
        else {
            let w = Int32.max(1, (rect#width + divisor - 1) / divisor);
            let h = Int32.max(1, (rect#height + divisor - 1) / divisor);
            let program = compositeProgram(gl, state);
            let target = if (program#program == 0) None else targetOf(gl, state, w, h);
            match target {
                case None =>
                    gl.bindFramebuffer(GlConst.FRAMEBUFFER, dest);
                    drawVolumes(gl, state, scene, rect, depth)
                case Some(t) =>
                    gl.bindFramebuffer(GlConst.FRAMEBUFFER, t#fbo);
                    gl.viewport(0, 0, w, h);
                    gl.scissor(0, 0, w, h);
                    gl.clearColor(0.0f32, 0.0f32, 0.0f32, 0.0f32);
                    gl.clear(GlConst.COLOR_BUFFER_BIT);
                    drawVolumes(gl, state, scene, { x = 0, y = 0, width = w, height = h }, depth);
                    gl.bindFramebuffer(GlConst.FRAMEBUFFER, dest);
                    gl.viewport(rect#x, rect#y, rect#width, rect#height);
                    gl.scissor(scissor#x, scissor#y, scissor#width, scissor#height);
                    composite(gl, state, scene#camera, program, rect, t#tex, depth)
            }
        }

    def targetOf(gl: GlContext, state: State, w: Int32, h: Int32): Option[Render3d.GlScreenPasses.MaskTarget] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let cache = state#screenPasses#volumeTarget;
        match Ref.get(cache) {
            case Some((cw, ch, target)) if cw == w and ch == h => target
            case previous =>
                previous |> Option.forEach(entry -> {
                    let (_, _, target) = entry;
                    target |> Option.forEach(t -> { gl.deleteFramebuffer(t#fbo); gl.deleteTexture(t#tex) })
                });
                gl.activeTexture(GlConst.TEXTURE0);
                let old = gl.getInteger(0x8069);
                let tex = Render3d.GlOpaqueCopy.halfTexture(gl, w, h, GlConst.NEAREST);
                gl.bindTexture(GlConst.TEXTURE_2D, old);
                let fbo = gl.createFramebuffer();
                gl.bindFramebuffer(GlConst.FRAMEBUFFER, fbo);
                gl.framebufferTexture2D(GlConst.FRAMEBUFFER, GlConst.COLOR_ATTACHMENT0, GlConst.TEXTURE_2D, tex, 0);
                let target = if (gl.checkFramebufferStatus(GlConst.FRAMEBUFFER) == GlConst.FRAMEBUFFER_COMPLETE)
                    Some({ fbo = fbo, tex = tex })
                else { gl.deleteFramebuffer(fbo); gl.deleteTexture(tex); None };
                Ref.put(Some((w, h, target)), cache);
                target
        }
    }

    def compositeProgram(gl: GlContext, state: State): Program \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let cache = state#screenPasses#programs;
        let key = "volume-upsample";
        match Map.get(key, Ref.get(cache)) {
            case Some(p) => p
            case None =>
                let vertex = Render3d.ShaderLibrary.glslOrBug(state#shaders, Render3d.ShaderSourceKey.SkyVertex);
                let id = Render3d.Internal.GlPrograms.compile(gl, vertex, Render3d.VolumeShaders.upsampleGlsl(), key);
                let names = "image" :: "opaqueDepth" :: "origin" :: "clip" :: Nil;
                let locs = if (id == 0) Map.empty() else names |> List.map(n -> (n, gl.getUniformLocation(id, n))) |> List.toMap;
                let p = { program = id, locs = locs };
                Ref.put(Map.insert(key, p, Ref.get(cache)), cache);
                p
        }
    }

    def composite(gl: GlContext, state: State, cam: Camera3d.Camera3d, program: Program, rect: PixelBox, color: Int32, depth: Int32): Unit \ IO =
        let imageUnit = Render3d.GlScreenPasses.maskTextureUnit();
        let depthUnit = Render3d.GlOpaqueCopy.copyTextureUnit();
        gl.activeTexture(GlConst.TEXTURE0 + imageUnit);
        let oldImage = gl.getInteger(0x8069);
        gl.bindTexture(GlConst.TEXTURE_2D, color);
        gl.activeTexture(GlConst.TEXTURE0 + depthUnit);
        let oldDepth = gl.getInteger(0x8069);
        gl.bindTexture(GlConst.TEXTURE_2D, depth);
        let loc = n -> Map.getWithDefault(n, -1, program#locs);
        gl.useProgram(program#program);
        gl.uniform1i(loc("image"), imageUnit);
        gl.uniform1i(loc("opaqueDepth"), depthUnit);
        gl.uniform2f(loc("origin"), Int32.toFloat32(rect#x), Int32.toFloat32(rect#y));
        gl.uniform2f(loc("clip"), RenderUtil.f32(cam#near), RenderUtil.f32(cam#far));
        gl.disable(GlConst.DEPTH_TEST);
        gl.disable(GlConst.CULL_FACE);
        gl.depthMask(false);
        gl.enable(GlConst.BLEND);
        gl.blendFuncSeparate(GlConst.ONE, GlConst.ONE_MINUS_SRC_ALPHA, GlConst.ONE, GlConst.ONE_MINUS_SRC_ALPHA);
        gl.bindVertexArray(Render3d.Internal.GlPrograms.programsOf(gl, state)#quadVao);
        gl.drawArrays(GlConst.TRIANGLES, 0, 3);
        gl.bindVertexArray(0);
        gl.useProgram(0);
        gl.disable(GlConst.BLEND);
        gl.depthMask(true);
        gl.enable(GlConst.CULL_FACE);
        gl.enable(GlConst.DEPTH_TEST);
        gl.bindTexture(GlConst.TEXTURE_2D, oldDepth);
        gl.activeTexture(GlConst.TEXTURE0 + imageUnit);
        gl.bindTexture(GlConst.TEXTURE_2D, oldImage);
        gl.activeTexture(GlConst.TEXTURE0)

    def drawVolumes(gl: GlContext, state: State, scene: Scene3d.Scene3dCmd, rect: PixelBox, depth: Int32): Unit \ IO =
        let unit = Render3d.GlOpaqueCopy.copyTextureUnit();
        gl.activeTexture(GlConst.TEXTURE0 + unit);
        // GL_TEXTURE_BINDING_2D はこの後の屈折材質が読む写しを指していることがある。
        let previous = gl.getInteger(0x8069);
        gl.bindTexture(GlConst.TEXTURE_2D,depth);
        gl.disable(GlConst.CULL_FACE);
        gl.disable(GlConst.DEPTH_TEST);
        gl.depthMask(false);
        gl.enable(GlConst.BLEND);
        gl.blendFuncSeparate(GlConst.ONE,GlConst.ONE_MINUS_SRC_ALPHA,GlConst.ONE,GlConst.ONE_MINUS_SRC_ALPHA);
        gl.bindVertexArray(Render3d.Internal.GlPrograms.programsOf(gl,state)#quadVao);
        let cam = scene#camera;
        let {forward = forward, right = right, up = up} = Scene3d.Backend.skyBasisOf(scene);
        let axis = Camera3d.forward(cam);
        let distance = v -> Vec3.dot(Vec3.sub(Mat4.apply(v#world,Vec3.mul(Vec3.add(v#low,v#high),0.5)),cam#eye),axis);
        let supported = List.filter(v -> v#language == Scene3d.RayLanguage.Glsl, scene#rayVolumes);
        let sorted = Sort.sortStableBy(v -> 0.0 - distance(v), supported);
        sorted |> List.forEach(v -> {
            let shader = programOf(gl,state,v);
            if (shader#program == 0) () else Mat4.inverse(v#world) |> Option.forEach(inv -> {
                let loc = n -> Map.getWithDefault(n,-1,shader#locs);
                let f = RenderUtil.f32;
                let put = (name: String, vec: Vec3.Vec3) -> gl.uniform3f(loc(name),f(vec#x),f(vec#y),f(vec#z));
                gl.useProgram(shader#program);
                gl.uniform4f(loc("fgeViewport"),Int32.toFloat32(rect#x),Int32.toFloat32(rect#y),Int32.toFloat32(rect#width),Int32.toFloat32(rect#height));
                put("fgeRay",forward); put("fgeRight",right); put("fgeUp",up); put("fgeEye",cam#eye);
                put("fgeLow",v#low); put("fgeHigh",v#high);
                gl.uniform3f(loc("fgeParams"),f(v#time),f(v#emission),f(v#density));
                gl.uniform3f(loc("fgeTint"),f(v#tint#r),f(v#tint#g),f(v#tint#b));
                gl.uniform2f(loc("fgeClip"),f(cam#near),f(cam#far));
                gl.uniformMatrix4fv(loc("fgeInverse"),false,Render3d.matrixArray(inv));
                gl.uniform1i(loc("fgeSteps"),Int32.max(1,Int32.min(192,v#steps)));
                gl.uniform1i(loc("fgeDepth"),unit);
                gl.drawArrays(GlConst.TRIANGLES,0,3)
            })
        });
        gl.bindVertexArray(0);
        gl.useProgram(0);
        gl.disable(GlConst.BLEND);
        gl.enable(GlConst.DEPTH_TEST);
        gl.enable(GlConst.CULL_FACE);
        gl.depthMask(true);
        gl.bindTexture(GlConst.TEXTURE_2D,previous);
        gl.activeTexture(GlConst.TEXTURE0)

}
