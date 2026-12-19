// TestRender3dSceneUniforms — GL の描き手が場面の値（目・光・影・時刻・出す物）を pass の中でプログラムごとに 1 回だけ置き、
// それでも draw の直前にプログラムが持つ uniform の値が描く物ごとに正しい事を、uniform をプログラムごとに覚える偽の GL で固定する。
// 材質の絵を場面 1 つの中で名前と使い方ごとに 1 回だけ引く事も、同じ偽の GL の場面で固定する。
mod Render3d.TestSceneUniforms {
    import fge.gl.GlConst
    import fge.gl.GlContext
    import fge.gl.RecordingGl
    import java.lang.Boolean
    import java.util.Arrays
    import java.util.Objects
    import java.lang.Integer
    import java.lang.Object
    import java.lang.reflect.InvocationHandler
    import java.lang.reflect.Method
    import java.lang.reflect.Proxy
    import java.nio.FloatBuffer
    import java.nio.IntBuffer
    use Render3d.FakeGl.{camera, cmdOf, dest, intArg, paintNumbered, stringArg}

    /// 偽の GL が覚える物。program = 今のプログラム・values = (プログラム, location) → 最後に入れた値の字・names = uniform の名前 → location・
    /// sets = uniform の名前ごとに値を入れた回数・draws = draw ごとの「プログラム: その時の uniform の全部」（新しい物が頭）。
    type alias Sim = { program = Ref[Int32, Global], values = Ref[Map[(Int32, Int32), String], Global], names = Ref[Map[String, Int32], Global],
                       locNames = Ref[Map[Int32, String], Global], sets = Ref[Map[String, Int32], Global], draws = Ref[List[String], Global] }

    def freshSim(): Sim \ IO = unsafe { Read[Global], Write[Global] } as IO {
        { program = Ref.fresh(Global, 0), values = Ref.fresh(Global, Map.empty()), names = Ref.fresh(Global, Map.empty()),
          locNames = Ref.fresh(Global, Map.empty()), sets = Ref.fresh(Global, Map.empty()), draws = Ref.fresh(Global, Nil) }
    }

    def locationOf(sim: Sim, name: String): Int32 \ IO = unsafe { Read[Global], Write[Global] } as IO {
        match Map.get(name, Ref.get(sim#names)) {
        case Some(loc) => loc
        case None      =>
            let loc = 1000 + Map.size(Ref.get(sim#names));
            Ref.put(Map.insert(name, loc, Ref.get(sim#names)), sim#names);
            Ref.put(Map.insert(loc, name, Ref.get(sim#locNames)), sim#locNames);
            loc
    }
    }

    def argText(o: Object): String \ IO =
        if (Objects.isNull(o)) "null"
        else if (o.getClass().getName() == "[F") Arrays.toString((unchecked_cast(o as Array[Float32, Global]): Array[Float32, Global]))
        else o.toString()

    def noteUniform(sim: Sim, call: String, args: Array[Object, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let loc = intArg(args, 0);
        let text = call + ":" + (List.range(1, Array.length(args)) |> List.map(i -> argText(Array.get(i, args))) |> String.intercalate(","));
        Ref.put(Map.insert((Ref.get(sim#program), loc), text, Ref.get(sim#values)), sim#values);
        let name = Map.getWithDefault(loc, "?", Ref.get(sim#locNames));
        Ref.put(Map.insertWith((a, b) -> a + b, name, 1, Ref.get(sim#sets)), sim#sets)
    }

    def noteDraw(sim: Sim): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let p = Ref.get(sim#program);
        let held = Ref.get(sim#values) |> Map.toList |> List.filterMap(kv -> {
            let ((program, loc), text) = kv;
            if (program == p) Some(Map.getWithDefault(loc, "?", Ref.get(sim#locNames)) + "=" + text) else None
        });
        Ref.put("${p}: " + String.intercalate(" ", held) :: Ref.get(sim#draws), sim#draws)
    }

    def note(sim: Sim, call: String, args: Array[Object, Global]): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        if (String.startsWith(prefix = "uniform", call)) noteUniform(sim, call, args)
        else match call {
            case "useProgram" => Ref.put(intArg(args, 0), sim#program)
            case "drawElementsInstanced" => noteDraw(sim)
            case "drawArraysInstanced"   => noteDraw(sim)
            case "drawArrays"            => noteDraw(sim)
            case _ => ()
        }
    }

    /// uniform の location を名前ごとに別の番号で返し、uniform をプログラムごとに覚える GL（ほかの答えは Render3d.FakeGl.recordingGl と同じ）。
    def simGl(sim: Sim): GlContext \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let next = Ref.fresh(Global, 1);
        let answers = new InvocationHandler {
            def invoke(_this: InvocationHandler, _proxy: Object, method: Method, args: Array[Object, Global]): Object \ IO = unsafe { Read[Global], Write[Global] } as IO {
                let name = method.getName();
                note(sim, name, args);
                match method.getReturnType().getName() {
                    case "int" if String.startsWith(prefix = "create", name) =>
                        Ref.put(Ref.get(next) + 1, next);
                        checked_cast(Integer.valueOf(Ref.get(next)))
                    case "int" if name == "getUniformLocation"     => checked_cast(Integer.valueOf(locationOf(sim, stringArg(args, 1))))
                    case "int" if name == "checkFramebufferStatus" => checked_cast(Integer.valueOf(GlConst.FRAMEBUFFER_COMPLETE))
                    case "int" if name == "getInteger"             => checked_cast(Integer.valueOf(4096))
                    case "int"                                     => checked_cast(Integer.valueOf(1))
                    case "boolean"                                 => checked_cast(Boolean.valueOf(false))
                    case "java.nio.IntBuffer"                      => checked_cast(IntBuffer.allocate(Int32.max(1, intArg(args, 0))))
                    case "java.nio.FloatBuffer"                    => checked_cast(FloatBuffer.allocate(intArg(args, 0)))
                    case _                                         => checked_cast(null)
                }
            }
        };
        let recording = (new RecordingGl(unchecked_cast(null as GlContext))).getClass();
        unchecked_cast(Proxy.newProxyInstance(recording.getClassLoader(), recording.getInterfaces(), answers) as GlContext)
    }

    def quadAt(x: Float64): Mesh3d.Mesh3d =
        let flat = Mesh3d.fromPolygons({ points = Vec3.v3(x * 0.25 - 1.0, 0.0, 0.0) :: Vec3.v3(x * 0.25 - 0.8, 0.0, 0.0) :: Vec3.v3(x * 0.25 - 1.0, 0.2, 0.0) :: Nil, color = { r = 1.0, g = 1.0, b = 1.0 } } :: Nil);
        match Mesh3d.withUvs(Vector#{ 0.0, 0.0, 1.0, 0.0, 0.0, 1.0 }, flat) {
            case Ok(m)  => m
            case Err(e) => bug!(e)
        }

    def textured(): Scene3d.Material3d = Scene3d.texturedMaterial("chars", ShaderDoc.FilterMode.Nearest)

    def texturedAt(x: Float64): Scene3d.Instance3d = Scene3d.meshInstance(quadAt(x), Mat4.identity()) |> Scene3d.withMaterial(textured())

    def plainAt(x: Float64): Scene3d.Instance3d = Scene3d.meshInstance(quadAt(x), Mat4.identity())

    def blendedAt(x: Float64): Scene3d.Instance3d =
        Scene3d.meshInstance(quadAt(x), Mat4.identity()) |> Scene3d.withMaterial(textured() |> Scene3d.withAlphaBlend(true))

    /// 同じ材質の持ち越した集まり 2 つ・同じ材質の場面の物・頂点の色の物・半透明の物 2 つ（同じ材質）の場面。
    def mixedScene(): Scene3d.Scene3dCmd =
        let base = Scene3d.scene(camera(), { x = 64.0, y = 64.0 });
        let a = Scene3d.staticGroup("a", ("a1", texturedAt(1.0)) :: ("a2", texturedAt(2.0)) :: Nil);
        let b = Scene3d.staticGroup("b", ("b1", texturedAt(3.0)) :: Nil);
        { instances = texturedAt(4.0) :: plainAt(5.0) :: blendedAt(6.0) :: blendedAt(7.0) :: Nil, groups = a :: b :: Nil, time = 1.5 | base }

    def depthScene(): Scene3d.Scene3dCmd = { output = Scene3d.Output.Depth({ near = 0.5, range = 20.0 }) | mixedScene() }

    /// 同じ描き手で scenes を frames コマ描き、最後のコマの draw ごとの uniform（描いた順）と、そのコマに uniform の名前ごとに値を入れた回数。
    def lastFrameOf(frames: Int32, scenes: List[Scene3d.Scene3dCmd]): (List[String], Map[String, Int32]) \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let sim = freshSim();
        let gl = simGl(sim);
        let state = Render3d.FakeGl.freshState();
        List.range(1, frames + 1) |> List.forEach(gen -> {
            Ref.put(Nil, sim#draws);
            Ref.put(Map.empty(), sim#sets);
            paintNumbered(gl, state, Int32.toInt64(gen), Render3d.FakeGl.charsTexture, dest(), scenes |> List.map(cmdOf))
        });
        (List.reverse(Ref.get(sim#draws)), Ref.get(sim#sets))
    }

    /// 前のコマから描く物（持ち越した集まりが 2 つとも出来上がったコマ）の数。
    def settledFrames(): Int32 = 4

    /// 同じ描き手で scenes を frames コマ描き、全部のコマを通して uniform の名前ごとに値を入れた回数。
    def setsOverFrames(frames: Int32, scenes: List[Scene3d.Scene3dCmd]): Map[String, Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let sim = freshSim();
        let gl = simGl(sim);
        let state = Render3d.FakeGl.freshState();
        List.range(1, frames + 1) |> List.forEach(gen ->
            paintNumbered(gl, state, Int32.toInt64(gen), Render3d.FakeGl.charsTexture, dest(), scenes |> List.map(cmdOf)));
        Ref.get(sim#sets)
    }

    // 光が変わらない間は、光（uAmbient）をプログラムごとに最初の 1 回だけ置く（コマを重ねても増えない・絵の材質・頂点の色・半透明の絵の材質の 3 本まで）。
    @Test
    def testLightsArePutOncePerProgramAcrossFrames(): Unit \ {Assert, IO} =
        let n = setsOverFrames(settledFrames(), mixedScene() :: Nil) |> Map.get("uAmbient");
        Assert.assertTrue(n |> Option.exists(k -> k >= 1 and k <= 3))

    // 場面を 2 つ描いても、同じ光はプログラムごとに最初の 1 回のまま。
    @Test
    def testSecondSceneKeepsSameLights(): Unit \ {Assert, IO} =
        let one = setsOverFrames(settledFrames(), mixedScene() :: Nil);
        let two = setsOverFrames(settledFrames(), mixedScene() :: mixedScene() :: Nil);
        Assert.assertEq(expected = Map.get("uAmbient", one), Map.get("uAmbient", two))

    // 落ち着いたコマは、変わらない光を 1 本も置き直さない。
    @Test
    def testSettledFrameDoesNotPutLightsAgain(): Unit \ {Assert, IO} =
        let (_, sets) = lastFrameOf(settledFrames(), mixedScene() :: Nil);
        Assert.assertEq(expected = None, Map.get("uAmbient", sets))

    // 色の pass の draw の直前に、どのプログラムも場面の光と目（uAmbient・uView）を持っている。
    @Test
    def testEveryDrawSeesSceneValues(): Unit \ {Assert, IO} =
        let (draws, _) = lastFrameOf(settledFrames(), mixedScene() :: Nil);
        let lit = draws |> List.filter(d -> String.contains(substr = "uInstanceBase", d));
        Assert.assertTrue(not List.isEmpty(lit) and List.forAll(d -> String.contains(substr = "uAmbient=", d) and String.contains(substr = "uView=", d), lit))

    // 奥行きを書き出す場面でも、draw の直前の材質のプログラムは uDepthOut と uDepthRange を持っている。
    @Test
    def testDepthDrawsSeeDepthRange(): Unit \ {Assert, IO} =
        let (draws, _) = lastFrameOf(settledFrames(), depthScene() :: Nil);
        let lit = draws |> List.filter(d -> String.contains(substr = "uInstanceBase", d));
        Assert.assertTrue(not List.isEmpty(lit) and List.forAll(d -> String.contains(substr = "uDepthRange=", d), lit))

    /// 同じ絵の材質の物 n 個（形はばらばら）の場面を 2 コマ描き、2 コマ目に絵を引いた回数（段の作り方を GL に聞いた回数 prefersGpuMipmap）。
    def textureLookupsOf(n: Int32): Int32 \ IO =
        let log = Render3d.FakeGl.freshRecorded();
        let gl = Render3d.FakeGl.recordingGl(log);
        let state = Render3d.FakeGl.freshState();
        let scene = { instances = List.range(0, n) |> List.map(i -> texturedAt(Int32.toFloat64(i))) | Scene3d.scene(camera(), { x = 64.0, y = 64.0 }) };
        paintNumbered(gl, state, 1i64, Render3d.FakeGl.charsTexture, dest(), cmdOf(scene) :: Nil);
        let before = Render3d.FakeGl.timesCalled("prefersGpuMipmap", log);
        paintNumbered(gl, state, 2i64, Render3d.FakeGl.charsTexture, dest(), cmdOf(scene) :: Nil);
        Render3d.FakeGl.timesCalled("prefersGpuMipmap", log) - before

    // 場面 1 つの中で同じ絵を貼る物が増えても、絵を引くのは名前と使い方ごとに 1 回（上げる時に引いた物を貼る時に読む）。
    @Test
    def testSameTextureIsLookedUpOncePerScene(): Unit \ {Assert, IO} =
        Assert.assertEq(expected = textureLookupsOf(2), textureLookupsOf(6))
}
