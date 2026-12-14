// MultiMesh3d.Internal — 3D の場面（Scene3d）の部品 MultiMesh3d の、描き手が見た目の仕事を置き換える口。

/// MultiMesh3d の中身のうち、見た目の仕事（Simulation3d）から体を求める所（描き手と engine_tools 専用。ゲームからは呼ばない）。
pub mod MultiMesh3d.Internal {
    use MultiMesh3d.{MultiMeshData}

    /// 体の変換を sim から描き手が求める MultiMesh（transforms は空なので countOf は 0。描き手が置き換えるまで何も無い物に見える）。
    // WhyNot: countOf を宣言の数にしない — countOf で回して transforms を引く所が範囲の外を引く。置き換えない読む所は空として見るだけにする。
    pub def withSimulation(mesh: Mesh3d.Mesh3d, sim: Simulation3d.Simulation3d[Simulation3d.Elements]): MultiMesh3d.MultiMesh3d =
        MultiMeshData.MultiMeshData({ mesh = mesh, transforms = Vector.empty(), colors = None, material = None, blendRequested = false, cpuMotion = None,
                                      bounds = None, simulation = Some(sim), castShadows = true })

    /// mm の見た目の仕事の宣言（withSimulation で作った物と、描き手が asExternalInstances で置き換えた物）。
    pub def simulationOf(mm: MultiMesh3d.MultiMesh3d): Option[Simulation3d.Simulation3d[Simulation3d.Elements]] =
        MultiMesh3d.Backend.blocksOf(mm)#simulation

    /// 1 体ごとの値を GPU の外の buffer から写す描き手（WebGPU）の置き換え: 体の数を zeros（体の数 × 12 個の 0 の並び・描き手が使い回す）で表し、
    /// 境界を宣言の箱に形の大きさを足した物にする。値は描き手が写すので transforms の中身は読まれない。
    pub def asExternalInstances(zeros: Vector[Float64], mm: MultiMesh3d.MultiMesh3d): MultiMesh3d.MultiMesh3d =
        let r = MultiMesh3d.Backend.blocksOf(mm);
        let bounds = r#simulation |> Option.flatMap(sim -> reachOf(r#mesh) |> Option.map(reach -> {
            let b = Simulation3d.Internal.fieldsOf(sim)#bounds;
            let pad = Vec3.v3(reach, reach, reach);
            { min = Vec3.sub(b#min, pad), max = Vec3.add(b#max, pad) }
        }));
        let box = if (Vector.isEmpty(zeros)) None else bounds;
        MultiMeshData.MultiMeshData({ transforms = Vector#{ { first = 0, rows = zeros, bounds = box } }, colors = None, bounds = box | r })

    /// 体の状態 state（Simulation3d.Internal.Cpu の並び）を解いた MultiMesh（GL・WebGL2・CPU の描き出しの置き換え。宣言は外す）。
    def withState(p: Simulation3d.Internal.FlockParams, state: Vector[Float32], mm: MultiMesh3d.MultiMesh3d): MultiMesh3d.MultiMesh3d =
        let r = MultiMesh3d.Backend.blocksOf(mm);
        let solved = Simulation3d.Internal.Cpu.transformsOf(p, state);
        let n = Vector.length(solved#transforms) / 12;
        let bounds = region rc {
            let a = Vector.toArray(rc, solved#transforms);
            let acc = Array#{ Float64.maxValue(), Float64.maxValue(), Float64.maxValue(), Float64.minValue(), Float64.minValue(), Float64.minValue() } @ rc;
            MultiMesh3d.boundsOf(r#mesh, a, acc, n)
        };
        MultiMeshData.MultiMeshData({ transforms = Vector#{ { first = 0, rows = solved#transforms, bounds = bounds } }, colors = Some(solved#colors), bounds = bounds, simulation = None | r })

    /// cache を持たない描き手（CPU の描き出しの 1 枚撮り）の置き換え: 宣言の時刻の状態を始点から求めて解く。宣言の無い物はそのまま。
    pub def solveOnCpu(mm: MultiMesh3d.MultiMesh3d): MultiMesh3d.MultiMesh3d = match simulationOf(mm) {
        case None => mm
        case Some(sim) =>
            withState(Simulation3d.Internal.Cpu.paramsOf(Simulation3d.Internal.cpuCountOf(sim), sim), Simulation3d.Internal.Cpu.stateAt(sim), mm)
    }

    /// 形の頂点の、形の原点からの遠さの上限（頂点の無い形は None）。体は回すだけで伸ばさないので、群れの箱にこれを足せば形まで囲める。
    def reachOf(mesh: Mesh3d.Mesh3d): Option[Float64] =
        if (Mesh3d.vertexCount(mesh) == 0) None
        else {
            let (c, radius) = MultiMesh3d.centerAndRadiusOf(Mesh3d.bounds(mesh));
            Some(Vec3.length(c) + radius)
        }
}
