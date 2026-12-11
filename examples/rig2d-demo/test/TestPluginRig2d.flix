// Plugin.Rig2d の単体テスト（外部ファイル・ゲームの Mod を引かない純粋テスト）。
mod TestPluginRig2d {

    use fge::{Color, Rect2}
    use Plugin.Rig2d

    def sampleJson(): String =
        let q = s -> String.replace(src = "'", dst = "\"", s);
        q("{'aspect': 0.75,"
        + "'bones': ["
        + "  {'name': 'root', 'parent': -1, 'x': 0.5, 'y': 1.0},"
        + "  {'name': 'head', 'parent': 0,  'x': 0.5, 'y': 0.25}"
        + "],"
        + "'parts': ["
        + "  {'name': 'head', 'slot': 'base', 'variant': 'default', 'fillTex': 't_head', 'rimTex': 't_head',"
        + "   'verts': [[0.5,0.25,0.5,0.5,1,1.0,1,0.0,1,0.0],[0.6,0.25,1.0,0.5,1,1.0,1,0.0,1,0.0],[0.5,0.35,0.5,1.0,1,1.0,1,0.0,1,0.0]],"
        + "   'tris': [0,1,2]},"
        + "  {'name': 'hair_back', 'slot': 'base', 'variant': 'default', 'fillTex': 't_back', 'rimTex': 't_back',"
        + "   'verts': [[0.5,0.25,0.5,0.5,1,1.0,1,0.0,1,0.0],[0.6,0.25,1.0,0.5,1,1.0,1,0.0,1,0.0],[0.5,0.35,0.5,1.0,1,1.0,1,0.0,1,0.0]],"
        + "   'tris': [0,1,2]},"
        + "  {'name': 'eyes_open', 'slot': 'eyes', 'variant': 'open', 'fillTex': 't_eo', 'rimTex': 't_eo',"
        + "   'verts': [[0.45,0.25,0.0,0.0,1,1.0,1,0.0,1,0.0],[0.55,0.25,1.0,0.0,1,1.0,1,0.0,1,0.0],[0.5,0.30,0.5,1.0,1,1.0,1,0.0,1,0.0]],"
        + "   'tris': [0,1,2]},"
        + "  {'name': 'eyes_smile', 'slot': 'eyes', 'variant': 'smile', 'fillTex': 't_es', 'rimTex': 't_es',"
        + "   'verts': [[0.45,0.25,0.0,0.0,1,1.0,1,0.0,1,0.0],[0.55,0.25,1.0,0.0,1,1.0,1,0.0,1,0.0],[0.5,0.30,0.5,1.0,1,1.0,1,0.0,1,0.0]],"
        + "   'tris': [0,1,2]}"
        + "]}")

    def testRect(): Rect2.Rect2 = { position = { x = 0.0, y = 0.0 }, size = { x = 300.0, y = 400.0 } }

    def white(): Color = { r = 1.0, g = 1.0, b = 1.0 }

    @Test
    def testFromJsonParsesBonesAndParts(): Unit \ Assert =
        let n = Rig2d.fromJson(sampleJson()) |> Option.map(m -> Vector.length(m#bones) + List.length(m#parts)) |> Option.getWithDefault(0);
        Assert.assertEq(expected = 6, n)

    @Test
    def testStepSpringConvergesToTarget(): Unit \ Assert =
        def runSteps(i: Int32, s: Rig2d.Spring): Rig2d.Spring =
            if (i <= 0) s else runSteps(i - 1, Rig2d.stepSpring(s, 10.0, 40.0, 8.0, 0.016));
        let endS = runSteps(200, Rig2d.springZero());
        Assert.assertTrue(Float64.abs(endS#pos - 10.0) < 0.05)

    @Test
    def testEvalClipReachesFinalKeyframe(): Unit \ Assert =
        let clip: Rig2d.Clip = {
            duration = 1.0,
            keys = { at = 1.0, pose = Map#{ "head" => Rig2d.rotPose(12.0) } } :: Nil
        };
        let p = Rig2d.evalClip(clip, Map.empty(), 1.5);
        let deg = Map.get("head", p) |> Option.map(bp -> bp#deg) |> Option.getWithDefault(0.0);
        Assert.assertTrue(Float64.abs(deg - 12.0) < 0.001)

    @Test
    def testAxis3DZeroAnglePreservesRestPosition(): Unit \ Assert =
        let m = Rig2d.fromJson(sampleJson()) |> Option.getWithDefault({ aspect = 0.75, bones = Vector.empty(), parts = Nil });
        let wb = Rig2d.computeWorldBones(m, Map.empty(), testRect());
        let ax: Rig2d.Axis3D = {
            targets = Set#{"head"},
            cx = 0.5, cy = 0.25, yawDeg = 0.0, pitchDeg = 0.0, focal = 2.0,
            depth = Rig2d.DepthProfile.Sphere(0.5, 0.25, 0.2, 0.2, 0.1)
        };
        let headPart = List.head(m#parts) |> Option.getWithDefault({ name = "", slot = "", variant = "", fillTex = "", rimTex = "", verts = Vector.empty(), tris = Vector.empty() });
        let v0 = Rig2d.evaluatePart3D(wb, ax :: Nil, Nil, m#aspect, headPart, testRect()) |> List.head |> Option.map(v -> v#pos#x) |> Option.getWithDefault(0.0);
        Assert.assertTrue(Float64.abs(v0 - 150.0) < 0.01)

    @Test
    def testAxis3DYawMovesFrontRightAndBackLeft(): Unit \ Assert =
        let m = Rig2d.fromJson(sampleJson()) |> Option.getWithDefault({ aspect = 0.75, bones = Vector.empty(), parts = Nil });
        let wb = Rig2d.computeWorldBones(m, Map.empty(), testRect());
        let frontAx: Rig2d.Axis3D = {
            targets = Set#{"head"},
            cx = 0.5, cy = 0.25, yawDeg = 10.0, pitchDeg = 0.0, focal = 2.0,
            depth = Rig2d.DepthProfile.Sphere(0.5, 0.25, 0.2, 0.2, 0.1)
        };
        let backAx: Rig2d.Axis3D = {
            targets = Set#{"hair_back"},
            cx = 0.5, cy = 0.25, yawDeg = 10.0, pitchDeg = 0.0, focal = 2.0,
            depth = Rig2d.DepthProfile.Flat(-0.05)
        };
        let headP = m#parts |> List.find(p -> p#name == "head") |> Option.getWithDefault({ name = "", slot = "", variant = "", fillTex = "", rimTex = "", verts = Vector.empty(), tris = Vector.empty() });
        let backP = m#parts |> List.find(p -> p#name == "hair_back") |> Option.getWithDefault({ name = "", slot = "", variant = "", fillTex = "", rimTex = "", verts = Vector.empty(), tris = Vector.empty() });
        let fx = Rig2d.evaluatePart3D(wb, frontAx :: backAx :: Nil, Nil, m#aspect, headP, testRect()) |> List.head |> Option.map(v -> v#pos#x) |> Option.getWithDefault(0.0);
        let bx = Rig2d.evaluatePart3D(wb, frontAx :: backAx :: Nil, Nil, m#aspect, backP, testRect()) |> List.head |> Option.map(v -> v#pos#x) |> Option.getWithDefault(0.0);
        Assert.assertTrue(fx > 150.0 and bx < 150.0)

    @Test
    def testSlotSelectionDrawsOnlyActiveVariant(): Unit \ Assert =
        let m = Rig2d.fromJson(sampleJson()) |> Option.getWithDefault({ aspect = 0.75, bones = Vector.empty(), parts = Nil });
        let slots = Map#{ "eyes" => { now = "smile", prev = None, xf = 1.0 } };
        let items = Rig2d.renderColorParts(m, Map.empty(), slots, testRect(), white(), 1.0, 10);
        // base 2 parts (head, hair_back) + active eyes variant (eyes_smile) = 3 items
        Assert.assertEq(expected = 3, List.length(items))

    @Test
    def testLipSyncSilentWhenNotTalking(): Unit \ Assert =
        Assert.assertEq(expected = 0, Rig2d.lipSyncLevel(1.25, false))

    @Test
    def testBlinkStageTransitionsThroughHalfOpen(): Unit \ Assert =
        Assert.assertEq(expected = 1, Rig2d.blinkStage(3.54))

}
