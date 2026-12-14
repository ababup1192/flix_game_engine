mod CityBench {
    use RenderPaint.Internal.WebGpuPaint
    import java.nio.ByteBuffer
    import java.lang.System

    def block(x: Float64, y: Float64, z: Float64, c: Color): Mesh3d.Mesh3d =
        Mesh3d.fromPolygons(Mesh3dShapes.box(Vec3.v3(x,y,z), c))

    def at(m: Mesh3d.Mesh3d, x: Float64, y: Float64, z: Float64): Scene3d.Instance3d =
        Scene3d.meshInstance(m, Mat4.translate(Vec3.v3(x,y,z)))

    def buildings(n: Int32, detailed: Bool): List[Scene3d.Instance3d] =
        let floor = block(78.0,0.2,74.0,Color.rgb(0.21,0.24,0.28));
        let wall = block(0.3,6.0,6.0,Color.rgb(0.67,0.45,0.35));
        let back = block(6.0,6.0,0.3,Color.rgb(0.48,0.51,0.58));
        let sill = block(0.12,0.75,0.82,Color.rgb(0.15,0.34,0.47));
        let crate = if (detailed) Mesh3d.fromPolygons(Mesh3dShapes.cylinder(0.36,0.36,0.8,1024,Color.rgb(0.65,0.43,0.18))) else block(0.7,0.8,0.7,Color.rgb(0.65,0.43,0.18));
        at(floor,0.0,-0.1,29.0) :: (List.range(0,n) |> List.flatMap(i -> {
            let row = i / 8;
            let x = if (n == 1) 0.0 else Int32.toFloat64(i - row * 8) * 9.0 - 31.5;
            let z = Int32.toFloat64(row) * 9.0;
            at(wall,x-3.0,3.0,z) :: at(wall,x+3.0,3.0,z) :: at(back,x,3.0,z+3.0) ::
            (List.range(0,32) |> List.map(j -> {
                let k = j / 4;
                let u = Int32.toFloat64(j - k * 4) * 1.25 - 1.875;
                if (k < 4) at(sill,x-3.18,Int32.toFloat64(k)*1.4+0.9,z+u)
                else at(crate,x+u,0.4,z+Int32.toFloat64(k)-5.5)
            }))
        }))

    // 小規模・固定・路地移動・遮蔽あり・遮蔽なし・室内の順。カメラは32コマ周期。
    pub def measure(): Unit \ IO =
        match WebGpuDevice.runDawn(() -> WebGpuDevice.requestDevice()) {
            case Err(msg) => println("ERROR ${msg}")
            case Ok(gpu) =>
                let p = WebGpuPaint.create(gpu, { designWidth = 1920, designHeight = 1080, clearColor = Color.rgb(0.06,0.1,0.2), width = 1920, height = 1080,
                    scene3d = Render3d.WebGpuRenderer.makeScenes }) |> WebGpuPaint.withGpuTimer;
                WebGpuPaint.setDiagnosticsEnabled(p,true);
                let pixels = ByteBuffer.allocateDirect(1920*1080*4);
                let post = Mesh3d.fromPolygons(Mesh3dShapes.cylinder(0.16,0.16,2.0,2048,Color.rgb(0.3,0.75,0.63)));
                List.range(0,6) |> List.forEach(mode -> {
                    let town = if (mode == 4) Nil else buildings(if (mode == 0) 1 else 64, mode == 5);
                    let variants = List.range(0,2) |> List.map(k -> List.append(town, List.range(0,if (mode == 3 or mode == 4) 3072 else 0) |> List.map(i -> {
                        let row = i / 64;
                        at(post, Int32.toFloat64(i-row*64)-31.5,1.0, Int32.toFloat64(row)+(if (mode == 4) -62.0 else 12.0)+0.03*Int32.toFloat64(k))
                    }))) |> List.toVector;
                    List.range(0,208) |> List.forEach(i -> {
                        let t = Int32.toFloat64(i - (i / 32)*32) / 32.0;
                        let camera = { eye = Vec3.v3(0.0,1.6,if (mode == 2 or mode == 5) t*48.0+16.0 else if (mode == 4) -70.0 else -6.0), yaw = if (mode == 2 or mode == 5) t*0.8 - 0.4 else -0.15,
                            pitch = 0.0, fovY = 1.0, near = 0.1, far = 100.0, lensShift = Vec2.zero(), roll = 0.0 };
                        let cmd = { at = Vec2.zero(), clip = None, scene = { instances = Vector.get(i - i/2*2,variants) | Scene3d.scene(camera,{x=1920.0,y=1080.0}) } };
                        let start = System.nanoTime();
                        WebGpuPaint.handleDraw3d(false,p,() -> Platform.Draw3d.drawScene3d(cmd));
                        WebGpuPaint.handleDraw2d(p,(_,_,_) -> (),() -> Platform.Draw2d.renderCommands(Nil,Nil,Nil,Nil));
                        WebGpuPaint.present(p,None);
                        let elapsed = System.nanoTime() - start;
                        let d = WebGpuPaint.consumeDiagnostics(p);
                        let samples = WebGpuPaint.takeGpuSamples(p);
                        if (i >= 112) {
                            println("CPU ${mode} ${i} ${d#submitNs} ${d#scene3dCounts#drawn} ${d#scene3dCounts#drawCalls} ${elapsed} ${d#scene3dCounts#instanceKinds#grouped}");
                            List.forEach(s -> println("GPU ${mode} ${s#gpuNs}"), samples)
                        } else ();
                        if (i >= 176 and i / 4 * 4 == i) {
                            WebGpuPaint.readFrame(p,pixels);
                            println("IMG ${mode} ${i} ${pixels.hashCode()}")
                        } else ()
                    })
                });
                WebGpuPaint.release(p);
                println("ERRORS ${gpu.errorCount()}");
                gpu.destroy()
        }
}
