// Render3d.Internal.GlMeshes — 形の頂点を GL の buffer へ上げる所（頂点・骨・2 本目の uv・面の値・接線）と、形の入れ物の引き。

pub mod Render3d.Internal.GlMeshes {
    import fge.gl.GlConst
    import fge.gl.GlContext
    use Render3d.Counts.{Counter, count}
    use Render3d.{MeshEntry, SkinBuffers}
    use Render3d.GlState.{State}

    /// 形の表で引き（無ければ番号を振って上げる）、GPU に置いたメッシュを返す。どちらでも lastUsed を今の世代にする。
    pub def meshEntry(gl: GlContext, state: State, gen: Int64, mesh: Mesh3d.Mesh3d): MeshEntry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { meshes = meshes, meshEntriesRef = meshEntriesRef | _ } = state;
        let slot = Render3d.MeshTable.slotOf(meshes, gen, mesh);
        // WhyNot: 置き場に有る形でも MeshTable.ensure を通さない — 毎コマ全部の行で meshAllocator の閉包 2 つの record を作るだけになる。
        if (Array.get(0, slot#vertexCount) >= 0) meshEntryIn(meshEntriesRef, slot#handle)
        else meshEntryIn(meshEntriesRef, Render3d.MeshTable.ensure(meshes, meshAllocator(gl, state), gen, mesh))
    }

    /// 形の表の番号 handle のメッシュ（Render3d.SceneList の形の番号の欄。行を流す前に meshEntry で上げてある）。
    /// 上げていない番号は添え字 0 の空の形（drawMeshRange が描かずに飛ばす）。
    pub def meshEntryAt(state: State, handle: Int32): MeshEntry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let { meshEntriesRef = meshEntriesRef | _ } = state;
        meshEntryIn(meshEntriesRef, handle)
    }

    pub def meshEntryIn(meshEntriesRef: Ref[Map[Int32, MeshEntry], Static], handle: Int32): MeshEntry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Map.get(handle, Ref.get(meshEntriesRef)) |> Option.getWithDefault(
            { vao = 0, vbo = 0, ibo = 0, skin = None, surface = None, tangents = Array#{0} @ Static, uv2 = None, tint = None, indexCount = 0, vertexCount = 0 })
    }

    /// 形の表（Render3d.MeshTable）へ渡す、GL のメッシュを作る・捨てる関数の組。
    pub def meshAllocator(gl: GlContext, state: State): Render3d.MeshTable.MeshAllocator =
        let { uploadStreak = uploadStreak, counts = counts, meshEntriesRef = meshEntriesRef | _ } = state;
        { create = (handle, mesh) -> unsafe { Read[Global], Write[Global] } as IO {
              Array.put(1, 2, uploadStreak);
              count(counts, Counter.MeshUploads, 1);
              let made = uploadMesh(gl, mesh);
              Ref.put(Map.insert(handle, made, Ref.get(meshEntriesRef)), meshEntriesRef);
              made#vertexCount
          },
          destroy = handle -> unsafe { Read[Global], Write[Global] } as IO {
              Map.get(handle, Ref.get(meshEntriesRef)) |> Option.forEach(deleteMesh(gl));
              Ref.put(Map.remove(handle, Ref.get(meshEntriesRef)), meshEntriesRef)
          },
          ensureTangents = (_, _) -> () }

    /// 形を GPU へ上げる（位置・法線・色を 9 個ずつ交互に並べた vbo と、添え字の ibo）。
    pub def uploadMesh(gl: GlContext, mesh: Mesh3d.Mesh3d): MeshEntry \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let n = Mesh3d.vertexCount(mesh);
        let vertices = interleave(mesh, n);
        let indices = Mesh3d.indices(mesh);
        let indexArray = Array.repeat(Static, Int32.max(1, Vector.length(indices)), 0);
        indices |> Vector.forEachWithIndex((i, v) -> Array.put(v, i, indexArray));
        let vao = gl.createVertexArray();
        let vbo = gl.createBuffer();
        let ibo = gl.createBuffer();
        gl.bindVertexArray(vao);
        gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
        gl.bufferData(GlConst.ARRAY_BUFFER, vertices, GlConst.STATIC_DRAW);
        gl.enableVertexAttribArray(0);
        gl.vertexAttribPointer(0, 3, GlConst.FLOAT, false, 36, 0);
        gl.enableVertexAttribArray(1);
        gl.vertexAttribPointer(1, 3, GlConst.FLOAT, false, 36, 12);
        gl.enableVertexAttribArray(2);
        gl.vertexAttribPointer(2, 3, GlConst.FLOAT, false, 36, 24);
        let skin = uploadSkin(gl, mesh);
        let surface = uploadSurface(gl, mesh);
        let uv2 = uploadUv2(gl, mesh);
        let tint = uploadVertexTints(gl, mesh);
        gl.bindBuffer(GlConst.ELEMENT_ARRAY_BUFFER, ibo);
        gl.bufferData(GlConst.ELEMENT_ARRAY_BUFFER, indexArray, GlConst.STATIC_DRAW);
        gl.bindVertexArray(0);
        gl.bindBuffer(GlConst.ARRAY_BUFFER, 0);
        gl.bindBuffer(GlConst.ELEMENT_ARRAY_BUFFER, 0);
        { vao = vao, vbo = vbo, ibo = ibo, skin = skin, surface = surface, tangents = Array#{0} @ Static, uv2 = uv2, tint = tint, indexCount = Vector.length(indices),
          vertexCount = n }
    }

    /// ジョイントの番号と重みを、bind 中の VAO の location 3・4 へ上げる（ジョイントの無い形は None・何もしない）。
    /// 骨の無い版のプログラムはこの 2 つを宣言しないので、同じ VAO のまま曲げずに描ける。
    pub def uploadSkin(gl: GlContext, mesh: Mesh3d.Mesh3d): Option[SkinBuffers] \ IO =
        Mesh3d.skinJoints(mesh) |> Option.flatMap(joints ->
            Mesh3d.skinWeights(mesh) |> Option.map(weights -> uploadSkinArrays(gl, joints, weights)))

    pub def uploadSkinArrays(gl: GlContext, joints: Vector[Int32], weights: Vector[Float64]): SkinBuffers \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let jointArray = Array.repeat(Static, Int32.max(1, Vector.length(joints)), 0);
        joints |> Vector.forEachWithIndex((i, j) -> Array.put(j, i, jointArray));
        let weightArray = Array.repeat(Static, Int32.max(1, Vector.length(weights)), 0.0f32);
        weights |> Vector.forEachWithIndex((i, w) -> Array.put(RenderUtil.f32(w), i, weightArray));
        let jointVbo = gl.createBuffer();
        gl.bindBuffer(GlConst.ARRAY_BUFFER, jointVbo);
        gl.bufferData(GlConst.ARRAY_BUFFER, jointArray, GlConst.STATIC_DRAW);
        gl.enableVertexAttribArray(3);
        // WhyNot: glVertexAttribPointer で渡さない — float に直されて、シェーダーの ivec4 では番号として読めない。
        gl.vertexAttribIPointer(3, 4, GlConst.INT, 16, 0);
        let weightVbo = gl.createBuffer();
        gl.bindBuffer(GlConst.ARRAY_BUFFER, weightVbo);
        gl.bufferData(GlConst.ARRAY_BUFFER, weightArray, GlConst.STATIC_DRAW);
        gl.enableVertexAttribArray(4);
        gl.vertexAttribPointer(4, 4, GlConst.FLOAT, false, 16, 0);
        { joints = jointVbo, weights = weightVbo }
    }

    /// 2 本目の uv（lightmap を読む UV）を、bind 中の VAO の location 7 へ別の vbo で上げる（2 本目の uv の無い形は None・何もしない）。
    // WhyNot: 位置・法線・色や uv とタンジェントの vbo に混ぜない — 2 本目の uv の無い形の頂点バッファの中身を変えない。
    pub def uploadUv2(gl: GlContext, mesh: Mesh3d.Mesh3d): Option[Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Mesh3d.uvs2(mesh) |> Option.map(uvs -> {
            let data = Array.repeat(Static, Int32.max(1, Vector.length(uvs)), 0.0f32);
            uvs |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, data));
            let vbo = gl.createBuffer();
            gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
            gl.bufferData(GlConst.ARRAY_BUFFER, data, GlConst.STATIC_DRAW);
            gl.enableVertexAttribArray(7);
            gl.vertexAttribPointer(7, 2, GlConst.FLOAT, false, 8, 0);
            vbo
        })
    }

    /// 頂点ごとの線形の tint（Mesh3d.Internal.vertexTintsOf）を、bind 中の VAO の location 8 へ別の vbo で上げる（tint の無い形は None・何もしない）。
    /// location 8 を宣言しない版のプログラム（頂点の tint の無い版）は、同じ VAO のまま描ける。
    // WhyNot: 位置・法線・色の vbo に混ぜない — tint の無い形の stride と頂点バッファの中身を変えない（uploadUv2 と同じ）。
    pub def uploadVertexTints(gl: GlContext, mesh: Mesh3d.Mesh3d): Option[Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Mesh3d.Internal.vertexTintsOf(mesh) |> Option.map(tints -> {
            let data = Array.repeat(Static, Int32.max(1, Vector.length(tints)), 0.0f32);
            tints |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, data));
            let vbo = gl.createBuffer();
            gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
            gl.bufferData(GlConst.ARRAY_BUFFER, data, GlConst.STATIC_DRAW);
            gl.enableVertexAttribArray(8);
            gl.vertexAttribPointer(8, 3, GlConst.FLOAT, false, 12, 0);
            vbo
        })
    }

    /// uv を、bind 中の VAO の location 5 へ上げる（uv の無い形は None・何もしない）。
    /// 頂点の色と骨の無い版のプログラムは uv とタンジェントを宣言しないので、同じ VAO のまま描ける。
    pub def uploadSurface(gl: GlContext, mesh: Mesh3d.Mesh3d): Option[Int32] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Mesh3d.uvs(mesh) |> Option.map(uvs -> {
            let data = Array.repeat(Static, Int32.max(1, Vector.length(uvs)), 0.0f32);
            uvs |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, data));
            let vbo = gl.createBuffer();
            gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
            gl.bufferData(GlConst.ARRAY_BUFFER, data, GlConst.STATIC_DRAW);
            gl.enableVertexAttribArray(5);
            gl.vertexAttribPointer(5, 2, GlConst.FLOAT, false, 8, 0);
            vbo
        })
    }

    /// 形 mesh のタンジェントを、置き場の VAO の location 6 へ上げる（上げてある・uv の無い形は何もしない）。法線マップの材質で描く前に呼ぶ。
    /// uv つきで法線マップの無いプログラムも aTangent を宣言するが、読んだ値は色に効かないので、上げていない間の既定の値のままで同じ絵になる。
    pub def ensureTangents(gl: GlContext, state: State, gen: Int64, mesh: Mesh3d.Mesh3d): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let entry = meshEntry(gl, state, gen, mesh);
        if (Array.get(0, entry#tangents) != 0) ()
        else Mesh3d.tangents(mesh) |> Option.forEach(tangents -> {
            let data = Array.repeat(Static, Int32.max(1, Vector.length(tangents)), 0.0f32);
            tangents |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), i, data));
            let vbo = gl.createBuffer();
            gl.bindVertexArray(entry#vao);
            gl.bindBuffer(GlConst.ARRAY_BUFFER, vbo);
            gl.bufferData(GlConst.ARRAY_BUFFER, data, GlConst.STATIC_DRAW);
            gl.enableVertexAttribArray(6);
            gl.vertexAttribPointer(6, 4, GlConst.FLOAT, false, 16, 0);
            gl.bindVertexArray(0);
            gl.bindBuffer(GlConst.ARRAY_BUFFER, 0);
            Array.put(vbo, 0, entry#tangents)
        })
    }

    pub def interleave(mesh: Mesh3d.Mesh3d, n: Int32): Array[Float32, Static] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        let out = Array.repeat(Static, Int32.max(1, n * 9), 0.0f32);
        let put = (offset: Int32, values: Vector[Float64]) ->
            values |> Vector.forEachWithIndex((i, v) -> Array.put(RenderUtil.f32(v), (i / 3) * 9 + offset + Int32.remainder(i, 3), out));
        put(0, Mesh3d.positions(mesh));
        put(3, Mesh3d.normals(mesh));
        put(6, Mesh3d.colors(mesh));
        out
    }

    pub def deleteMesh(gl: GlContext, entry: MeshEntry): Unit \ IO = unsafe { Read[Global], Write[Global] } as IO {
        gl.deleteVertexArray(entry#vao);
        gl.deleteBuffer(entry#vbo);
        gl.deleteBuffer(entry#ibo);
        entry#skin |> Option.forEach(s -> {
            gl.deleteBuffer(s#joints);
            gl.deleteBuffer(s#weights)
        });
        entry#surface |> Option.forEach(vbo -> gl.deleteBuffer(vbo));
        if (Array.get(0, entry#tangents) != 0) gl.deleteBuffer(Array.get(0, entry#tangents)) else ();
        entry#uv2 |> Option.forEach(vbo -> gl.deleteBuffer(vbo));
        entry#tint |> Option.forEach(vbo -> gl.deleteBuffer(vbo))
    }
}
