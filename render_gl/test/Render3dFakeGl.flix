// 3D の描き手のテストが使う、呼び出しを控える偽の GL と、場面の組み立て。
mod Render3d.FakeGl {
    import fge.gl.GlContext
    import fge.gl.GlConst
    import fge.gl.RecordingGl
    import java.lang.Boolean
    import java.io.ByteArrayOutputStream
    import java.io.PrintStream
    import java.lang.Float
    import java.lang.Integer
    import java.lang.Object
    import java.lang.RuntimeException
    import java.lang.System
    import java.lang.reflect.InvocationHandler
    import java.lang.reflect.Method
    import java.lang.reflect.Proxy
    import java.nio.FloatBuffer
    import java.nio.IntBuffer

    pub def oneJointSkin(): Skin3d.Skin3d =
        let rest = { translation = Vec3.zero(), rotation = Quat.identity(), scale = Vec3.one() };
        match Skin3d.make({ names = Vector#{ "root" }, parents = Vector#{ -1 }, rest = Vector#{ rest }, inverseBinds = None, rootTransform = Mat4.identity() }) {
            case Ok(skin) => skin
            case Err(e)   => bug!(e)
        }

    /// ジョイント 1 本を x へ動かした姿勢（joint 行列の 13 個目の数が x）。
    pub def poseAt(x: Float64): Pose3d.Pose3d =
        let rest = { translation = Vec3.zero(), rotation = Quat.identity(), scale = Vec3.one() };
        Pose3d.compute(oneJointSkin(), Vector#{ { translation = Vec3.v3(x, 0.0, 0.0) | rest } })

    /// 控えた呼び出し。calls = 名前（新しい物が頭）・allocated = texImageRgba32f の高さ（新しい物が頭）・
    /// uploaded = texSubImageRgba32f の (行の数, 行ごとの x)（新しい物が頭）・uploadWidths = texSubImageRgba32f の幅（新しい物が頭）・
    /// textureLimit = getInteger が返すテクスチャの高さの上限・instanceWidths = 1 体ごとの値の texSubImageRgba32f の幅（新しい物が頭）・usedPrograms = useProgram へ渡した 0 でない番号（新しい物が頭）・instanceData = 1 体ごとの値のテクスチャへ上げた float の並び（新しい物が頭）・instanceBinds = 1 体ごとの値の unit へ貼ったテクスチャ（新しい物が頭）・
    /// instanceBases = uInstanceBase へ入れた値（新しい物が頭）・instanceCounts = drawElementsInstanced の instance 数（新しい物が頭）・
    /// jointBinds = joint の unit へ貼ったテクスチャ（新しい物が頭）・activeUnit = 今の unit・targets = 描き先へ戻した bindFramebuffer の番号（新しい物が頭）・
    /// texParams = texParameteri の (pname, param)（新しい物が頭）・attribs = enableVertexAttribArray の番号（新しい物が頭）・
    /// booleans = Bool を返す呼び出しの名前ごとの答え（無い名前は偽。prefersGpuMipmap を真にすると GPU の段の描き手になる）・
    /// viewports = viewport の (x, y, 幅, 高さ)（新しい物が頭）・depthTextures = texImageDepth24 の (幅, 高さ)（新しい物が頭）・
    /// depthArrays = texImageDepth24Array の (幅, 高さ, layer の数)（新しい物が頭）・attachedLayers = framebufferTextureLayer の layer の番号（新しい物が頭）・
    /// vec2s と vec3s = uniform2f と uniform3f へ渡した値（新しい物が頭）・floatBuffers = bufferData へ FloatBuffer で送った float の列（新しい物が頭）。
    pub type alias Recorded = { floatBuffers = Ref[List[List[Float32]], Global], calls = Ref[List[String], Global], allocated = Ref[List[Int32], Global], uploaded = Ref[List[(Int32, List[Float32])], Global],
                            uploadWidths = Ref[List[Int32], Global], textureLimit = Ref[Int32, Global], instanceData = Ref[List[List[Float32]], Global], instanceWidths = Ref[List[Int32], Global], usedPrograms = Ref[List[Int32], Global], instanceBinds = Ref[List[Int32], Global],
                            instanceBases = Ref[List[Int32], Global], instanceCounts = Ref[List[Int32], Global], jointBinds = Ref[List[Int32], Global],
                            activeUnit = Ref[Int32, Global], targets = Ref[List[Int32], Global], texParams = Ref[List[(Int32, Int32)], Global],
                            attribs = Ref[List[Int32], Global], booleans = Ref[Map[String, Bool], Global],
                            viewports = Ref[List[(Int32, Int32, Int32, Int32)], Global], depthTextures = Ref[List[(Int32, Int32)], Global],
                            depthArrays = Ref[List[(Int32, Int32, Int32)], Global], attachedLayers = Ref[List[Int32], Global],
                            vec2s = Ref[List[(Float32, Float32)], Global], vec3s = Ref[List[(Float32, Float32, Float32)], Global] }

    pub def freshRecorded(): Recorded \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { floatBuffers = Ref.fresh(Global, Nil), calls = Ref.fresh(Global, Nil), allocated = Ref.fresh(Global, Nil), uploaded = Ref.fresh(Global, Nil), uploadWidths = Ref.fresh(Global, Nil), textureLimit = Ref.fresh(Global, 4096),
          instanceData = Ref.fresh(Global, Nil), instanceWidths = Ref.fresh(Global, Nil), usedPrograms = Ref.fresh(Global, Nil), instanceBinds = Ref.fresh(Global, Nil), instanceBases = Ref.fresh(Global, Nil), instanceCounts = Ref.fresh(Global, Nil),
          jointBinds = Ref.fresh(Global, Nil), activeUnit = Ref.fresh(Global, 0), targets = Ref.fresh(Global, Nil), texParams = Ref.fresh(Global, Nil),
          attribs = Ref.fresh(Global, Nil), booleans = Ref.fresh(Global, Map.empty()), viewports = Ref.fresh(Global, Nil), depthTextures = Ref.fresh(Global, Nil),
          depthArrays = Ref.fresh(Global, Nil), attachedLayers = Ref.fresh(Global, Nil),
          vec2s = Ref.fresh(Global, Nil), vec3s = Ref.fresh(Global, Nil) }
    }

    /// getUniformLocation("uInstanceBase") の番号。
    pub def instanceBaseLocation(): Int32 = 77

    pub def intArg(args: Array[Object, Global], i: Int32): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let boxed = Array.get(i, args);
        (unchecked_cast(boxed as Integer)).intValue()
    }

    pub def floatArg(args: Array[Object, Global], i: Int32): Float32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let boxed = Array.get(i, args);
        (unchecked_cast(boxed as Float)).floatValue()
    }

    pub def stringArg(args: Array[Object, Global], i: Int32): String \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let boxed = Array.get(i, args);
        unchecked_cast(boxed as String)
    }

    pub def bufferArg(args: Array[Object, Global], i: Int32): FloatBuffer \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let boxed = Array.get(i, args);
        unchecked_cast(boxed as FloatBuffer)
    }

    pub def note(log: Recorded, name: String, args: Array[Object, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.put(name :: Ref.get(log#calls), log#calls);
        let onJointUnit = Ref.get(log#activeUnit) == GlConst.TEXTURE0 + Render3d.jointTextureUnit();
        let onInstanceUnit = Ref.get(log#activeUnit) == GlConst.TEXTURE0 + Render3d.instanceTextureUnit();
        match name {
            case "texImageRgba32f" if onJointUnit => Ref.put(intArg(args, 1) :: Ref.get(log#allocated), log#allocated)
            case "texSubImageRgba32f" if onJointUnit =>
                let rowCount = intArg(args, 3);
                let pixels = bufferArg(args, 4);
                let stride = intArg(args, 2) * 4;
                Ref.put(intArg(args, 2) :: Ref.get(log#uploadWidths), log#uploadWidths);
                Ref.put((rowCount, List.range(0, rowCount) |> List.map(r -> pixels.get(r * stride + 12))) :: Ref.get(log#uploaded), log#uploaded)
            case "texSubImageRgba32f" =>
                let pixels = bufferArg(args, 4);
                let floats = List.range(0, pixels.limit()) |> List.map(i -> pixels.get(i));
                Ref.put(intArg(args, 2) :: Ref.get(log#instanceWidths), log#instanceWidths);
                Ref.put(floats :: Ref.get(log#instanceData), log#instanceData)
            case "activeTexture"   => Ref.put(intArg(args, 0), log#activeUnit)
            case "bindTexture" if onJointUnit    => Ref.put(intArg(args, 1) :: Ref.get(log#jointBinds), log#jointBinds)
            case "bindTexture" if onInstanceUnit => Ref.put(intArg(args, 1) :: Ref.get(log#instanceBinds), log#instanceBinds)
            case "uniform1i"       =>
                if (intArg(args, 0) == instanceBaseLocation()) Ref.put(intArg(args, 1) :: Ref.get(log#instanceBases), log#instanceBases) else ()
            case "useProgram"      => if (intArg(args, 0) != 0) Ref.put(intArg(args, 0) :: Ref.get(log#usedPrograms), log#usedPrograms) else ()
            case "drawElementsInstanced" => Ref.put(intArg(args, 4) :: Ref.get(log#instanceCounts), log#instanceCounts)
            case "bindFramebuffer" => Ref.put(intArg(args, 1) :: Ref.get(log#targets), log#targets)
            case "texParameteri"   => Ref.put((intArg(args, 1), intArg(args, 2)) :: Ref.get(log#texParams), log#texParams)
            case "enableVertexAttribArray" => Ref.put(intArg(args, 0) :: Ref.get(log#attribs), log#attribs)
            case "viewport"        => Ref.put((intArg(args, 0), intArg(args, 1), intArg(args, 2), intArg(args, 3)) :: Ref.get(log#viewports), log#viewports)
            case "texImageDepth24" => Ref.put((intArg(args, 0), intArg(args, 1)) :: Ref.get(log#depthTextures), log#depthTextures)
            case "texImageDepth24Array" => Ref.put((intArg(args, 0), intArg(args, 1), intArg(args, 2)) :: Ref.get(log#depthArrays), log#depthArrays)
            case "framebufferTextureLayer" => Ref.put(intArg(args, 4) :: Ref.get(log#attachedLayers), log#attachedLayers)
            case "uniform2f"       => Ref.put((floatArg(args, 1), floatArg(args, 2)) :: Ref.get(log#vec2s), log#vec2s)
            case "uniform3f"       => Ref.put((floatArg(args, 1), floatArg(args, 2), floatArg(args, 3)) :: Ref.get(log#vec3s), log#vec3s)
            case "bufferData"      => noteFloatBuffer(log, args)
            case _ => ()
        }
    }

    /// bufferData の 2 番目の引数が FloatBuffer なら、送った範囲の float を log#floatBuffers へ足す（float[] と int[] の版は数えない）。
    def noteFloatBuffer(log: Recorded, args: Array[Object, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (not String.contains(substr = "FloatBuffer", Array.get(1, args).getClass().getName())) ()
        else {
            let fb = bufferArg(args, 1);
            Ref.put((List.range(fb.position(), fb.limit()) |> List.map(i -> fb.get(i))) :: Ref.get(log#floatBuffers), log#floatBuffers)
        }
    }

    /// bufferData で送った板の値（Render3d.SceneList.billboardValueFloats 個ずつ）の、欄 at から n 個の組の並び（送った順は問わない）。
    pub def boardValuesAt(log: Recorded, at: Int32, n: Int32): List[List[Float32]] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let stride = Render3d.SceneList.billboardValueFloats();
        Ref.get(log#floatBuffers) |> List.flatMap(floats -> {
            let arr = List.toVector(floats);
            List.range(0, Vector.length(arr) / stride) |> List.map(k -> List.range(0, n) |> List.map(i -> Vector.get(k * stride + at + i, arr)))
        })
    }

    /// uniform の名前ごとに別の location（本物の GL と同じく、違う名前は違う location）。77 は instanceBaseLocation が使う。
    def uniformLocationOf(known: MutMap[String, Int32, Global], firstLocation: Int32, name: String): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match MutMap.get(name, known) {
        case Some(at) => at
        case None     => let at = firstLocation + MutMap.size(known); MutMap.put(name, at, known); at
    }
    }

    /// 何も描かない GL。create で始まる呼び出しは連番、FBO の検査は完成、テクスチャの高さの上限は log#textureLimit、
    /// Bool は log#booleans の答え、uniform の location は名前ごとに別の番号、ほかは 1 と偽を返す。
    pub def recordingGl(log: Recorded): GlContext \ IO = recordingGlWithLocationBase(log, 100)

    /// recordingGl の、uniform の location を firstLocation から振る版（ブラウザ版のように大きい location を返す GL）。
    pub def recordingGlWithLocationBase(log: Recorded, firstLocation: Int32): GlContext \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let next = Ref.fresh(Global, 1);
        let uniformLocations = MutMap.empty(Global);
        let answers = new InvocationHandler {
            def invoke(_this: InvocationHandler, _proxy: Object, method: Method, args: Array[Object, Global]): Object \ IO = unsafe { Read[Global], Write[Global] } as IO {
                let name = method.getName();
                note(log, name, args);
                let asksInstanceBase = name == "getUniformLocation" and stringArg(args, 1) == "uInstanceBase";
                match method.getReturnType().getName() {
                    case "int" if String.startsWith(prefix = "create", name) =>
                        Ref.put(Ref.get(next) + 1, next);
                        checked_cast(Integer.valueOf(Ref.get(next)))
                    case "int" if name == "checkFramebufferStatus" => checked_cast(Integer.valueOf(GlConst.FRAMEBUFFER_COMPLETE))
                    case "int" if name == "getInteger"             => checked_cast(Integer.valueOf(Ref.get(log#textureLimit)))
                    case "int" if asksInstanceBase                 => checked_cast(Integer.valueOf(instanceBaseLocation()))
                    case "int" if name == "getUniformLocation"     => checked_cast(Integer.valueOf(uniformLocationOf(uniformLocations, firstLocation, stringArg(args, 1))))
                    case "int"                                     => checked_cast(Integer.valueOf(1))
                    case "boolean"                                 => checked_cast(Boolean.valueOf(Map.getWithDefault(name, false, Ref.get(log#booleans))))
                    case "java.nio.IntBuffer"                      => checked_cast(IntBuffer.allocate(Int32.max(1, intArg(args, 0))))
                    case "java.nio.FloatBuffer"                    => checked_cast(FloatBuffer.allocate(intArg(args, 0)))
                    case _                                         => checked_cast(null)
                }
            }
        };
        let recording = (new RecordingGl(unchecked_cast(null as GlContext))).getClass();
        unchecked_cast(Proxy.newProxyInstance(recording.getClassLoader(), recording.getInterfaces(), answers) as GlContext)
    }

    pub def freshState(): Render3d.GlState.State \ IO = Render3d.GlRenderer.fresh({ megabytes = 1, count = 1 }, Render3d.DrawMode.Instanced, Render3d.ShaderLibrary.withoutRecording(Render3dShaders.makeRuntimeProvider()))

    pub def freshOneByOne(): Render3d.GlState.State \ IO = Render3d.GlRenderer.fresh({ megabytes = 1, count = 1 }, Render3d.DrawMode.OneByOne, Render3d.ShaderLibrary.withoutRecording(Render3dShaders.makeRuntimeProvider()))

    /// f が標準エラーへ書いた字（f が投げた例外はそのまま投げ直す）。
    pub def stderrOf(f: Unit -> Unit \ IO): String \ IO =
        let saved = System.err;
        let buffer = new ByteArrayOutputStream();
        System.setErr(new PrintStream(buffer, true, "UTF-8"));
        let failure = try { f(); None } catch { case ex: RuntimeException => Some(ex) };
        System.setErr(saved);
        failure |> Option.forEach(ex -> throw ex);
        buffer.toString("UTF-8")

    /// ジョイント 1 本で曲げる三角形。
    pub def skinnedTriangle(): Mesh3d.Mesh3d =
        match Mesh3d.fromArrays({ positions = Vector#{ 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0 }, normals = Vector#{ 0.0, 0.0, -1.0, 0.0, 0.0, -1.0, 0.0, 0.0, -1.0 },
                                  colors = Vector#{ 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0 }, indices = Vector#{ 0, 1, 2 },
                                  skin = Some({ joints = Vector#{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, weights = Vector#{ 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0 } }) }) {
            case Ok(mesh) => mesh
            case Err(e)   => bug!(e)
        }

    pub def skinnedAt(pose: Pose3d.Pose3d): Scene3d.Instance3d =
        Scene3d.meshInstance(skinnedTriangle(), Mat4.identity()) |> Scene3d.withPose(pose)

    pub def camera(): Camera3d.Camera3d =
        { eye = Vec3.v3(0.0, 0.0, -5.0), yaw = 0.0, pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 }

    pub def sceneOf(instances: List[Scene3d.Instance3d]): Scene3d.Scene3dCmd =
        { instances = instances | Scene3d.scene(camera(), { x = 64.0, y = 64.0 }) }

    pub def cmdOf(scene: Scene3d.Scene3dCmd): Scene3d.RenderCmd =
        { scene = scene, at = Vec2.zero(), clip = None }

    pub def shadowSpot(): Scene3d.SpotLight =
        { position = Vec3.v3(0.0, 5.0, 0.0), target = Vec3.zero(), fovY = 1.0, innerFovY = None, color = { r = 1.0, g = 1.0, b = 1.0 },
          intensity = 1.0, range = 40.0, shadow = Some({ mapSize = 64, bias = 0.001, pcfRadius = 0, strength = 1.0 }) }

    pub def dest(): Scene3dRenderer.Dest = { framebuffer = 0, format = RenderTarget.Format.Rgba8Unorm, samples = 1, measure = (_, f) -> f() }

    /// HDR の Pass の中で準備する時の描き先。
    pub def passDest(): Scene3dRenderer.Dest = { framebuffer = 7, format = RenderTarget.Format.Rgba16Float, samples = 4, measure = (_, f) -> f() }

    pub def noTexture(_name: String): Option[Scene3dRenderer.RegisteredTexture] \ IO = checked_ecast(None)

    pub def viewport(): Scene3dRenderer.Viewport = { x = 0, y = 0, width = 64, height = 64, scaleX = 1.0, scaleY = 1.0 }

    /// Render3d.GlRenderer.prepareNumbered を世代 gen・絵の引き先 textureOf・描き先 target で呼ぶ。
    // WhyNot: テストから Render3d.GlRenderer.prepareNumbered を直に呼ばない — 準備の本体が呼ぶ所ごとにインライン展開され、テストの def ごとに同じ大きなコードが書き写される。
    @DontInline
    pub def prepare(gl: GlContext, state: Render3d.GlState.State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                    target: Scene3dRenderer.Dest, cmds: List[Scene3d.RenderCmd]): Scene3dRenderer.Prepared \ IO =
        Render3d.GlRenderer.prepareNumbered(gl, state, gen, textureOf, target, cmds)

    /// 世代 gen の 1 回の prepare で場面を準備して、全部の場面を描く。
    @DontInline
    pub def paintNumbered(gl: GlContext, state: Render3d.GlState.State, gen: Int64, textureOf: String -> Option[Scene3dRenderer.RegisteredTexture] \ IO,
                          target: Scene3dRenderer.Dest, cmds: List[Scene3d.RenderCmd]): Unit \ IO =
        let prepared = prepare(gl, state, gen, textureOf, target, cmds);
        List.range(0, List.length(cmds)) |> List.forEach(i -> prepared#draw(viewport(), i))

    /// 1 回の prepare で場面を準備して、全部の場面を描く。
    pub def paintTo(gl: GlContext, state: Render3d.GlState.State, target: Scene3dRenderer.Dest, cmds: List[Scene3d.RenderCmd]): Unit \ IO =
        paintNumbered(gl, state, 1i64, noTexture, target, cmds)

    /// 全体の登録の絵 "chars"（番号 3）だけがある絵の引き先。
    pub def charsTexture(name: String): Option[Scene3dRenderer.RegisteredTexture] \ IO =
        checked_ecast(if (name == "chars") Some({ texId = 3, width = 16.0, height = 16.0, renderTarget = false, flipped = false, version = "" }) else None)

    /// 新しい State で、絵 "chars" を引ける 1 回の prepare で場面を準備して描く。
    pub def paintWithChars(log: Recorded, scene: Scene3d.Scene3dCmd): Unit \ IO =
        paintNumbered(recordingGl(log), freshState(), 1i64, charsTexture, dest(), cmdOf(scene) :: Nil)

    pub def paint(gl: GlContext, state: Render3d.GlState.State, cmds: List[Scene3d.RenderCmd]): Unit \ IO = paintTo(gl, state, dest(), cmds)

    pub def timesCalled(name: String, log: Recorded): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.get(log#calls) |> List.count(called -> called == name)
    }

    pub def plainTriangle(): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons({ points = Vec3.v3(0.0, 0.0, 0.0) :: Vec3.v3(1.0, 0.0, 0.0) :: Vec3.v3(0.0, 1.0, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil)
}
